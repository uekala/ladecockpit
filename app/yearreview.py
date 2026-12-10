"""Dein Tesla-Jahr: ein Rückblick auf das Kalenderjahr aus Rechnungen und Kilometerstand.

Im Dezember und bis Mitte Januar steht er als Tipp oben, am 31. Dezember um ``YEAR_HOUR`` Uhr (18) gibt es
einmal eine Benachrichtigung in Home Assistant und das Event ``ladecockpit_notice`` (``kind: year``).
Im Januar zeigt der Rückblick das Vorjahr, sonst das laufende Jahr bis heute. ``YEAR_NOTIFY=0`` schaltet
die Benachrichtigung ab.
"""
from __future__ import annotations

import asyncio
import logging
from collections import Counter
from collections.abc import Awaitable, Callable
from datetime import UTC, date, datetime

from . import i18n, stats
from .config import Settings
from .db import DB
from .homeassistant import HAClient
from .vehicle import session_kw

log = logging.getLogger("ladecockpit.year")

MIN_SESSIONS = 3              # weniger Ladungen im Jahr: kein Rückblick
TIP_FROM = (12, 20)           # ab 20. Dezember als Tipp …
TIP_UNTIL = (1, 15)           # … bis 15. Januar
YEAR_HOUR = 18
EVENT = "ladecockpit_notice"
KV_KEY = "year_notified"
NOTIFY_ID = "ladecockpit_year"
CHECK_EVERY_S = 1800


def which_year(now_local: datetime) -> int:
    """Im Januar das Vorjahr, sonst das laufende Jahr."""
    return now_local.year - 1 if now_local.month == 1 else now_local.year


def tip_time(now_local: datetime) -> bool:
    md = (now_local.month, now_local.day)
    return md >= TIP_FROM or md <= TIP_UNTIL


def review(year: int, *, sessions: list[dict], months: list[dict], odo: list[tuple[datetime, float]], tz,
           fuel_consumption: float | None, now_local: datetime, prev: dict | None = None) -> dict | None:
    """Zahlen des Jahres.

    ``sessions``: die Ladungen des Jahres (mit ``_local``), ``months``: je Monat {key, distance, savings,
    home_kwh, home_cost}, ``prev``: dieselben Summen des Vorjahres ({cost, distance}) oder None."""
    items = [x for x in sessions if x["_local"].year == year]
    if len(items) < MIN_SESSIONS:
        return None
    kwh = sum(x["kwh"] for x in items) + sum(m.get("home_kwh") or 0.0 for m in months)
    cost = sum(x["total"] for x in items) + sum(m.get("home_cost") or 0.0 for m in months)
    dists = [m["distance"] for m in months if m.get("distance")]
    distance = round(sum(dists)) if dists else None
    savings = [m["savings"] for m in months if m.get("savings") is not None]
    saved = round(sum(savings), 2) if savings else None
    litres = round(distance * fuel_consumption / 100) if distance and fuel_consumption else None

    sites = Counter(x.get("site") for x in items if x.get("site"))
    favorite = None
    if sites:
        name, n = sites.most_common(1)[0]
        favorite = {"site": name, "sessions": n}
    fast = [(x, kw) for x in items if x["kwh"] >= 10 and (kw := session_kw(x))]
    fastest = None
    if fast:
        x, kw = max(fast, key=lambda p: p[1])
        fastest = {"kw": round(kw), "site": x.get("site"), "date": x["_local"].date().isoformat()}
    paid = [x for x in items if x["kwh"] >= 5 and x.get("charge_cost")]
    cheapest = None
    if paid:
        x = min(paid, key=lambda s: s["charge_cost"] / s["kwh"])
        cheapest = {"price": round(x["charge_cost"] / x["kwh"], 4), "site": x.get("site"),
                    "date": x["_local"].date().isoformat()}

    days = {d: km for d, km in stats.daily_distance(odo, tz).items() if d.year == year}
    longest = None
    if days:
        d, km = max(days.items(), key=lambda kv: kv[1])
        if km >= 1:
            longest = {"km": round(km), "date": d.isoformat()}
    top_month = None
    with_km = [m for m in months if m.get("distance")]
    if with_km:
        m = max(with_km, key=lambda r: r["distance"])
        top_month = {"key": m["key"], "km": round(m["distance"])}
    weekday = Counter(x["_local"].weekday() for x in items).most_common(1)[0][0]
    night = sum(1 for x in items if x["_local"].hour >= 20 or x["_local"].hour < 6)

    per_100 = round(cost / distance * 100, 2) if distance and distance >= 100 else None
    change = None
    if prev and per_100 is not None and prev.get("distance") and prev["distance"] >= 100 and prev.get("cost"):
        before = prev["cost"] / prev["distance"] * 100
        change = round((per_100 / before - 1) * 100) if before else None
    return {
        "year": year, "complete": now_local.date() > date(year, 12, 31),
        "sessions": len(items), "kwh": round(kwh), "cost": round(cost, 2),
        "avg_price": round(cost / kwh, 4) if kwh else None, "distance": distance, "per_100": per_100,
        "per_100_change": change, "saved": saved, "litres": litres, "sites": len(sites),
        "favorite": favorite, "fastest": fastest, "cheapest": cheapest, "longest_day": longest,
        "top_month": top_month, "weekday": weekday, "night_pct": round(night / len(items) * 100),
    }


def summary(lang: str, y: dict, unit: str, money: Callable[[float], str]) -> str:
    """Ein Satz für Tipp und Benachrichtigung."""
    key = "year_saved" if y.get("saved") and y["saved"] > 0 else "year_plain"
    text = i18n.t(lang, key, year=y["year"], km=i18n.num(lang, y["distance"] or 0, 0), unit=unit,
                  n=y["sessions"], cost=money(y["cost"]), saved=money(y.get("saved") or 0))
    if y.get("favorite"):
        text += " " + i18n.t(lang, "year_favorite", site=y["favorite"]["site"], n=y["favorite"]["sessions"])
    return text


class YearNotifier:
    """Am 31. Dezember ab YEAR_HOUR einmal der Jahresrückblick als Benachrichtigung."""

    def __init__(self, settings: Settings, db: DB, ha: HAClient, build: Callable[[], Awaitable[dict]]):
        self.s = settings
        self.db = db
        self.ha = ha
        self.build = build

    async def run_forever(self) -> None:
        await asyncio.sleep(300)
        while True:
            try:
                await self.check()
            except Exception:  # beim nächsten Mal
                log.exception("Year check failed")
            await asyncio.sleep(CHECK_EVERY_S)

    async def check(self, now: datetime | None = None) -> dict | None:
        now = now or datetime.now(UTC)
        if not self.s.year_notify or not getattr(self.ha, "configured", False):
            return None
        local = now.astimezone(self.s.tz)
        if (local.month, local.day) != (12, 31) or local.hour < YEAR_HOUR:
            return None
        if self.db.kv_get(KV_KEY) == str(local.year):
            return None
        d = await self.build()
        y = d.get("year_review")
        if not y or y.get("year") != local.year:
            return None
        msg = {"kind": "year", "title": i18n.t(self.s.lang, "year_notice_title", year=y["year"]),
               "text": (d.get("year_review_text") or ""), **{k: y[k] for k in ("year", "sessions", "distance", "cost", "saved")}}
        if not msg["text"] or not await self.ha.fire_event(EVENT, msg):
            return None
        await self.ha.call_service("persistent_notification", "create", {
            "notification_id": NOTIFY_ID, "title": msg["title"], "message": msg["text"]})
        self.db.kv_set(KV_KEY, str(local.year))
        log.info("Year review sent for %s", y["year"])
        return msg
