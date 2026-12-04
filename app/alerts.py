"""Standverlust-Alarm: Meldung, wenn das Auto bei der letzten Standzeit ungewöhnlich viel Akku verloren hat.

Ausgewertet wird die jüngste Standzeit aus stats.standby (ab 6 Stunden ohne Laden). Hat sie mindestens
``STANDBY_ALERT_PCT`` Prozent am Tag gekostet (Standard 3, 0 schaltet ab) oder ist das Auto dabei mindestens
``WAKES`` Mal aufgewacht, gibt es
* einen Tipp oben in Web-App und Handy-App (solange die Standzeit höchstens drei Tage her ist),
* einmal je Standzeit das Event ``ladecockpit_standby_alert`` und eine Benachrichtigung in Home Assistant,
jeweils mit dem Hauptverursacher, soweit die Zustände aus Home Assistant ihn erkennen lassen.
"""
from __future__ import annotations

import asyncio
import logging
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime, timedelta

from . import i18n
from .config import Settings
from .db import DB
from .homeassistant import HAClient

log = logging.getLogger("ladecockpit.alerts")

EVENT = "ladecockpit_standby_alert"
KV_KEY = "standby_alert_end"
CHECK_EVERY_S = 900
WAKES = 8                      # so oft aufgewacht in einer Standzeit ist auffällig
WAKES_MIN_PCT_DAY = 1.0        # … aber nur, wenn es auch Akku gekostet hat
SHOW_DAYS = 3                  # so lange steht der Tipp
EVENT_MAX_AGE = timedelta(hours=36)   # ältere Standzeiten (Neuinstallation) nicht mehr melden
CAUSES = ("sentry", "climate", "cop", "heater", "awake")


def _period_for(standby: dict) -> dict | None:
    """Die jüngste Standzeit mit ihrer Aufteilung in Stunden je Zustand (aus drain.recent), wenn vorhanden."""
    last = standby.get("last")
    if not last:
        return None
    end = datetime.fromisoformat(last["end"])
    for p in (standby.get("drain") or {}).get("recent") or []:
        if abs(datetime.fromisoformat(p["end"]) - end) <= timedelta(minutes=5):
            return {**last, "split": p}
    return {**last, "split": None}


def _cause(period: dict, parts: list[dict]) -> tuple[str | None, float | None]:
    """Was in dieser Standzeit am meisten Strom gebraucht hat: Stunden je Zustand mal seine Leistung."""
    split = period.get("split")
    if not split:
        return None, None
    kw = {p["key"]: p["kw"] for p in parts}
    use = {k: (split.get("awake_only") if k == "awake" else split.get(k) or 0.0) * kw.get(k, 0.0) for k in CAUSES}
    total = sum(use.values()) + (split.get("sleep") or 0.0) * kw.get("sleep", 0.015)
    key = max(use, key=use.get)
    if total <= 0 or use[key] <= 0:
        return None, None
    return key, use[key] / total


def standby_alert(standby: dict | None, threshold: float, lang: str, now: datetime) -> dict | None:
    """Event-Daten für die jüngste Standzeit, wenn sie auffällig war; sonst None."""
    if not standby or threshold <= 0:
        return None
    period = _period_for(standby)
    if not period:
        return None
    end = datetime.fromisoformat(period["end"])
    wakes = (period.get("split") or {}).get("wakes")
    heavy = period["pct_day"] >= threshold
    restless = wakes is not None and wakes >= WAKES and period["pct_day"] >= WAKES_MIN_PCT_DAY
    if not (heavy or restless):
        return None
    cause, share = _cause(period, (standby.get("drain") or {}).get("parts") or [])
    text = i18n.t(lang, "alert_standby", pct=i18n.num(lang, period["pct"], 1), h=i18n.num(lang, period["hours"], 0),
                  day=i18n.num(lang, period["pct_day"], 1))
    if wakes and wakes >= WAKES:
        text += " " + i18n.t(lang, "alert_wakes", n=wakes)
    if cause and share and share >= 0.25:
        text += " " + i18n.t(lang, f"alert_cause_{cause}", share=round(share * 100))
    return {
        "start": period["start"], "end": period["end"], "hours": period["hours"], "pct": period["pct"],
        "pct_day": period["pct_day"], "kwh": period.get("kwh"), "wakes": wakes, "cause": cause,
        "cause_share": round(share, 2) if share else None, "threshold": threshold,
        "age_hours": round((now - end).total_seconds() / 3600, 1),
        "title": i18n.t(lang, "alert_standby_title"), "text": text,
    }


def insight(alert: dict | None) -> dict | None:
    if not alert or alert["age_hours"] > SHOW_DAYS * 24:
        return None
    return {"kind": "standby_alert", "text": alert["text"], "action": {"go": "standby"}}


class StandbyAlerter:
    """Meldet jede auffällige Standzeit einmal an Home Assistant."""

    def __init__(self, settings: Settings, db: DB, ha: HAClient, build: Callable[[], Awaitable[dict]]):
        self.s = settings
        self.db = db
        self.ha = ha
        self.build = build

    async def run_forever(self) -> None:
        await asyncio.sleep(120)
        while True:
            try:
                await self.check()
            except Exception:  # später erneut
                log.exception("Standby alert check failed")
            await asyncio.sleep(CHECK_EVERY_S)

    async def check(self, now: datetime | None = None) -> dict | None:
        now = now or datetime.now(UTC)
        if self.s.standby_alert_pct <= 0 or not getattr(self.ha, "configured", False):
            return None
        d = await self.build()
        alert = standby_alert(d.get("standby"), self.s.standby_alert_pct, self.s.lang, now)
        if not alert or self.db.kv_get(KV_KEY) == alert["end"]:
            return None
        if now - datetime.fromisoformat(alert["end"]) > EVENT_MAX_AGE:
            self.db.kv_set(KV_KEY, alert["end"])
            return None
        if not await self.ha.fire_event(EVENT, alert):
            return None                         # Home Assistant nicht erreichbar: beim nächsten Mal
        await self.ha.call_service("persistent_notification", "create", {
            "notification_id": "ladecockpit_standby_alert", "title": alert["title"], "message": alert["text"]})
        self.db.kv_set(KV_KEY, alert["end"])
        log.info("Standby alert: %s %% a day over %s h", alert["pct_day"], alert["hours"])
        return alert
