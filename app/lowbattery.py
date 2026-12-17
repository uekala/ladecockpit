"""Akku niedrig: einmal melden, wenn der Akku sich der Untergrenze nähert.

Die Schwelle ist die Untergrenze des Ladefensters (im Winter die Winter-Untergrenze) plus ``LOW_MARGIN``
Prozentpunkte (Standard 5). Fällt der Akku darunter und lädt das Auto nicht, gibt es eine Benachrichtigung
und das Event ``ladecockpit_notice`` (``kind: low``) mit Akku, Reichweite und einem Vorschlag: freie Plätze an
den Superchargern in der Nähe, wenn Tesla sie gerade nennt, sonst der günstigste Ladetermin. Wieder scharf
wird die Meldung erst, wenn der Akku mindestens ``REARM`` Prozentpunkte über der Schwelle war (meist nach dem
Laden). So kommt je Entladung genau eine Meldung, auch wenn der Wert um die Schwelle schwankt.

Nur ein frischer Akkustand aus Home Assistant zählt, nicht der letzte bekannte Wert eines Autos ohne Empfang.
``LOW_NOTIFY=0`` schaltet die Meldung ab.
"""
from __future__ import annotations

import asyncio
import logging
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime

from . import i18n, nearby, notices
from .config import Settings
from .db import DB
from .homeassistant import HAClient

log = logging.getLogger("ladecockpit.lowbattery")

EVENT = "ladecockpit_notice"
KV_KEY = "low_battery_armed"
NOTIFY_ID = "ladecockpit_low_battery"
REARM = 5
CHECK_EVERY_S = 300


def threshold(floor: int, margin: int) -> int:
    return floor + max(0, margin)


def notice(status: dict, sites: list[dict], plan: dict | None, unit: str, lang: str) -> dict:
    """Titel und Text der Meldung; ``sites`` sind die Supercharger in der Nähe (nearby.parse)."""
    soc, floor = round(status["soc"]), status["floor"]
    rng = status.get("range")
    if rng is not None:
        text = i18n.t(lang, "low_notice_range", soc=soc, range=i18n.num(lang, rng, 0), unit=unit, floor=floor)
    else:
        text = i18n.t(lang, "low_notice", soc=soc, floor=floor)
    free = nearby.tip(sites)
    if free:
        listed = ", ".join(i18n.t(lang, "nearby_entry", site=x["name"], free=x["free"], total=x["total"] or "?",
                                  km=i18n.num(lang, x["km"] or 0, 0)) for x in free)
        text += " " + i18n.t(lang, "low_notice_nearby", sites=listed)
    elif plan and plan.get("text"):
        text += " " + plan["text"]
    return {"kind": "low", "title": i18n.t(lang, "low_notice_title"), "text": text, "soc": soc, "floor": floor,
            "range": rng, "free_sites": [x["name"] for x in free]}


class LowBatteryNotifier:
    """Meldet je Entladung einmal, dass der Akku die Schwelle unterschritten hat."""

    def __init__(self, settings: Settings, db: DB, ha: HAClient, build: Callable[[], Awaitable[dict]]):
        self.s = settings
        self.db = db
        self.ha = ha
        self.build = build

    async def run_forever(self) -> None:
        await asyncio.sleep(240)
        while True:
            try:
                await self.check()
            except Exception:  # beim nächsten Mal
                log.exception("Low battery check failed")
            await asyncio.sleep(CHECK_EVERY_S)

    async def check(self, now: datetime | None = None) -> dict | None:
        now = now or datetime.now(UTC)
        if not self.s.low_notify or not getattr(self.ha, "configured", False):
            return None
        d = await self.build()
        status = d.get("status") or {}
        soc, floor = status.get("soc"), status.get("floor")
        if soc is None or floor is None or status.get("soc_source") != "live":
            return None                          # nur ein frischer Wert, nicht der letzte bekannte
        limit = threshold(floor, self.s.low_margin)
        armed = self.db.kv_get(KV_KEY, "1") == "1"
        if soc >= limit + REARM or status.get("charging"):
            if not armed and soc >= limit + REARM:
                self.db.kv_set(KV_KEY, "1")
            return None
        if soc >= limit or not armed:
            return None
        sites = (d.get("nearby") or {}).get("sites") or []
        msg = notice(status, sites, (d.get("forecast") or {}).get("plan"), d.get("distance_unit") or "km",
                     self.s.lang)
        if not await self.ha.fire_event(EVENT, msg):
            return None                          # Home Assistant nicht erreichbar: beim nächsten Mal
        await notices.announce(self.db, self.ha, NOTIFY_ID, msg["title"], msg["text"], hours=12)
        self.db.kv_set(KV_KEY, "0")
        log.info("Low battery notice at %s %% (threshold %s %%)", msg["soc"], limit)
        return msg
