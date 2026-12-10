"""Monatsbudget für Ladekosten.

Du legst in der App (oder mit ``BUDGET_MONTH``) fest, wie viel Laden im Monat kosten darf. Ladecockpit
zählt, was der Monat bisher gekostet hat (Rechnungen und Laden zu Hause, wie im Monatsüberblick), und
rechnet mit deinem Laden der letzten 30 Tage hoch, wo der Monat landet. Droht er über das Budget zu laufen
oder ist es schon überschritten, steht ein Tipp im Monatsüberblick, und je Monat gibt es höchstens eine
Benachrichtigung „droht“ und eine „überschritten“ in Home Assistant mit dem Event ``ladecockpit_notice``
(``kind: budget``). ``BUDGET_NOTIFY=0`` schaltet die Benachrichtigung ab.
"""
from __future__ import annotations

import asyncio
import calendar
import json
import logging
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime

from . import i18n
from .config import Settings
from .db import DB
from .homeassistant import HAClient

log = logging.getLogger("ladecockpit.budget")

KV_AMOUNT = "budget"
KV_NOTIFIED = "budget_notified"
EVENT = "ladecockpit_notice"
NOTIFY_ID = "ladecockpit_budget"
WARN_FROM_DAY = 7           # davor ist die Hochrechnung zu unsicher für eine Warnung
WARN_MARGIN = 1.05          # gewarnt wird, wenn die Hochrechnung mindestens 5 % über dem Budget liegt
MAX_AMOUNT = 100_000
CHECK_EVERY_S = 1800


def amount(settings: Settings, db: DB) -> float | None:
    """Das Budget: aus der App, sonst BUDGET_MONTH; None = aus."""
    raw = db.kv_get(KV_AMOUNT)
    if raw:
        try:
            value = json.loads(raw).get("amount")
        except (ValueError, AttributeError):
            value = None
        return float(value) if isinstance(value, int | float) and value > 0 else None
    return settings.budget_month if settings.budget_month > 0 else None


def clean(value) -> float | None:
    """Ein Betrag aus der App: Zahl über 0 (auf Cent gerundet) oder None/0 für aus."""
    if value is None or value == 0:
        return None
    if isinstance(value, bool) or not isinstance(value, int | float):
        raise ValueError("amount must be a number")
    if not 0 < value <= MAX_AMOUNT:
        raise ValueError(f"amount must be between 0 and {MAX_AMOUNT}")
    return round(float(value), 2)


def save(db: DB, value: float | None) -> None:
    """In der App gespeichert; {"amount": null} schaltet auch ein BUDGET_MONTH ab."""
    db.kv_set(KV_AMOUNT, json.dumps({"amount": value}))


def reset(db: DB) -> None:
    db.kv_set(KV_AMOUNT, "")


def status(budget: float | None, *, spent: float, last30_cost: float | None, now_local: datetime) -> dict | None:
    """{"amount", "spent", "pct", "projected", "projected_pct", "left", "per_day_left", "days_left", "state"}.

    ``state``: "over" (schon überschritten), "warn" (Hochrechnung darüber) oder "ok"."""
    if not budget:
        return None
    days = calendar.monthrange(now_local.year, now_local.month)[1]
    elapsed = now_local.day - 1 + now_local.hour / 24
    days_left = max(0.0, days - elapsed)
    rate = (last30_cost or 0.0) / 30
    projected = spent + rate * days_left
    left = budget - spent
    if spent > budget:
        state = "over"
    elif now_local.day >= WARN_FROM_DAY and projected >= budget * WARN_MARGIN:
        state = "warn"
    else:
        state = "ok"
    return {"amount": round(budget, 2), "spent": round(spent, 2), "pct": round(spent / budget * 100),
            "projected": round(projected, 2), "projected_pct": round(projected / budget * 100),
            "left": round(left, 2), "per_day_left": round(left / days_left, 2) if left > 0 and days_left >= 1 else None,
            "days_left": round(days_left), "state": state}


def text(lang: str, b: dict, month: str, money: Callable[[float], str]) -> str | None:
    if b["state"] == "over":
        return i18n.t(lang, "budget_over", month=month, spent=money(b["spent"]), amount=money(b["amount"]),
                      more=money(b["spent"] - b["amount"]))
    if b["state"] == "warn":
        return i18n.t(lang, "budget_warn", month=month, spent=money(b["spent"]), amount=money(b["amount"]),
                      projected=money(b["projected"]), more=money(b["projected"] - b["amount"]))
    return None


class BudgetNotifier:
    """Je Monat höchstens einmal „droht“ und einmal „überschritten“."""

    def __init__(self, settings: Settings, db: DB, ha: HAClient, build: Callable[[], Awaitable[dict]]):
        self.s = settings
        self.db = db
        self.ha = ha
        self.build = build

    async def run_forever(self) -> None:
        await asyncio.sleep(360)
        while True:
            try:
                await self.check()
            except Exception:  # beim nächsten Mal
                log.exception("Budget check failed")
            await asyncio.sleep(CHECK_EVERY_S)

    def _done(self, month: str) -> list[str]:
        try:
            data = json.loads(self.db.kv_get(KV_NOTIFIED) or "{}")
        except ValueError:
            return []
        return list(data.get(month) or []) if isinstance(data, dict) else []

    async def check(self, now: datetime | None = None) -> dict | None:
        now = now or datetime.now(UTC)
        if not self.s.budget_notify or not getattr(self.ha, "configured", False):
            return None
        if amount(self.s, self.db) is None:
            return None
        d = await self.build()
        b = d.get("budget")
        if not b or b["state"] == "ok" or not d.get("budget_text"):
            return None
        month = now.astimezone(self.s.tz).strftime("%Y-%m")
        done = self._done(month)
        if b["state"] in done or (b["state"] == "warn" and "over" in done):
            return None
        title = i18n.t(self.s.lang, "budget_title_over" if b["state"] == "over" else "budget_title_warn")
        msg = {"kind": "budget", "title": title, "text": d["budget_text"], **b}
        if not await self.ha.fire_event(EVENT, msg):
            return None
        await self.ha.call_service("persistent_notification", "create", {
            "notification_id": NOTIFY_ID, "title": title, "message": msg["text"]})
        self.db.kv_set(KV_NOTIFIED, json.dumps({month: [*done, b["state"]]}))
        log.info("Budget notice (%s): %s of %s", b["state"], b["spent"], b["amount"])
        return msg
