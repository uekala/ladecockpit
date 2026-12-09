"""Ladeplan aus dem Kalender: Reicht der Akku für die Termine der nächsten Tage?

Ladecockpit liest die Termine der Kalender in ``HA_ENT_CALENDAR`` (eine oder mehrere ``calendar.``-Entitäten
von Home Assistant, mit Komma getrennt) für die nächsten ``CALENDAR_DAYS`` Tage. Für jeden Termin mit Ort:

1. Nominatim (OpenStreetMap) macht aus dem Ort eine Koordinate. Gesendet wird nur der Ort, nie der Titel.
2. OSRM berechnet die Strecke von der Zone „Home“ (auf etwa 100 m gerundet) dorthin; hin und zurück zählt.
3. Mit deinem Verbrauch bei der aktuellen Temperatur wird daraus der Akkubedarf, und mit dem üblichen
   Verbrauch pro Tag bis zum Termin der voraussichtliche Akkustand vorher.

Kommst du dabei unter die Untergrenze, steht ein Tipp im Cockpit („lade vorher auf mindestens …“), und
etwa anderthalb Tage vorher gibt es einmal eine Benachrichtigung in Home Assistant und das Event
``ladecockpit_notice`` (``kind: calendar``). Jeder Ort wird nur einmal gesucht und gespeichert.
``MAP_LOOKUP=0`` schaltet die Kartendienste ab, ``CALENDAR_NOTIFY=0`` die Benachrichtigung.

Daten © OpenStreetMap-Mitwirkende, ODbL. Routen: OSRM (project-osrm.org).
"""
from __future__ import annotations

import asyncio
import json
import logging
import math
import re
import time
from collections.abc import Awaitable, Callable
from datetime import UTC, date, datetime, timedelta

import httpx

from . import i18n
from .config import Settings
from .db import DB
from .homeassistant import HAClient
from .osm import NOMINATIM, USER_AGENT, distance_m

log = logging.getLogger("ladecockpit.calendar")

OSRM = "https://router.project-osrm.org/route/v1/driving"
PAUSE_S = 1.1               # zwischen zwei Anfragen an die geteilten Dienste
PER_REFRESH = 4             # so viele neue Orte je Abfrage
REFRESH_S = 1800            # Kalender höchstens alle 30 Minuten lesen
RETRY = timedelta(days=7)   # ein Ort, den die Karte nicht kannte: danach erneut suchen
KEEP = timedelta(days=180)  # gespeicherte Orte so lange behalten
ROAD_FACTOR = 1.3           # ohne Route: Luftlinie mal diesem Faktor
MIN_KM = 10.0               # näher (einfache Strecke) ist kein Thema
MILE_KM = 1.609344
ALL_DAY_HOUR = 8            # ganztägige Termine: los geht es um diese Uhrzeit
NOTIFY_AHEAD = timedelta(hours=36)
CHECK_EVERY_S = 1800
EVENT = "ladecockpit_notice"
KV_PLACES = "calendar_places"
KV_NOTIFIED = "calendar_notified"
NOTIFY_ID = "ladecockpit_calendar"
_COORDS = re.compile(r"^\s*(-?\d{1,2}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)\s*$")


class Unavailable(Exception):
    """Ein Kartendienst hat nicht geantwortet; bei der nächsten Abfrage erneut versuchen."""


def entities(value: str) -> list[str]:
    return [e.strip() for e in (value or "").split(",") if e.strip().startswith("calendar.")]


def parse_start(raw: dict | str | None, tz) -> tuple[datetime, bool] | None:
    """(Beginn, ganztägig) aus dem start-Feld der Kalender-API."""
    if isinstance(raw, dict):
        raw = raw.get("dateTime") or raw.get("date")
    if not raw:
        return None
    text = str(raw)
    try:
        if len(text) == 10:
            day = date.fromisoformat(text)
            return datetime(day.year, day.month, day.day, ALL_DAY_HOUR, tzinfo=tz).astimezone(UTC), True
        when = datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None
    if when.tzinfo is None:
        when = when.replace(tzinfo=tz)
    return when.astimezone(UTC), False


def place_key(location: str) -> str:
    return " ".join(location.casefold().split())


def short_place(location: str) -> str:
    """„Musterstraße 1, 20095 Hamburg, Deutschland“ → „Hamburg“; sonst der erste Teil."""
    parts = [p.strip() for p in location.split(",") if p.strip()]
    for p in parts[1:]:
        m = re.match(r"^\d{4,5}\s+(.+)$", p)
        if m:
            return m.group(1)
    return parts[0] if parts else location


def plan(events: list[dict] | None, *, soc: float | None, rate_pct_day: float | None, pct_km: float | None,
         floor: int, now: datetime, tz, unit: str = "km") -> dict | None:
    """{"trips": [...], "next_low"} – je Termin mit Strecke: Bedarf, Akku vorher und danach, nötiger Ladestand.

    Ohne Laden zwischendurch: Termine nacheinander ziehen vom selben Akku ab, dazu der übliche Verbrauch
    pro Tag bis zum Termin. ``pct_km`` gilt je Einheit des Kilometerstands (km oder mi)."""
    if soc is None or pct_km is None or not events:
        return None
    trips = []
    used = 0.0
    for e in sorted(events, key=lambda x: x["start"]):
        start = datetime.fromisoformat(e["start"])
        km = e.get("km")
        if start <= now or km is None or km < MIN_KM:
            continue
        days = (start - now).total_seconds() / 86400
        before = max(0.0, soc - (rate_pct_day or 0.0) * days - used)
        dist = km / MILE_KM if unit == "mi" else km
        pct = 2 * dist * pct_km
        end = before - pct
        need = min(100, math.ceil(pct + floor))
        local = start.astimezone(tz)
        trips.append({"start": e["start"], "date": local.date().isoformat(), "time": local.strftime("%H:%M"),
                      "all_day": bool(e.get("all_day")), "title": e.get("title") or "", "place": e.get("place") or "",
                      "km": round(dist), "approx": bool(e.get("approx")), "pct": round(pct, 1),
                      "soc_before": round(before), "end_soc": round(end), "need": need,
                      "stop": pct + floor > 100, "low": end < floor})
        used += pct
    if not trips:
        return None
    low = next((t for t in trips if t["low"]), None)
    return {"trips": trips, "next_low": low, "unit": unit}


def _day(lang: str, t: dict, now: datetime, tz) -> str:
    day = date.fromisoformat(t["date"])
    today = now.astimezone(tz).date()
    if day == today:
        return i18n.t(lang, "today")
    if day == today + timedelta(days=1):
        return i18n.t(lang, "tomorrow")
    return i18n.WEEKDAYS.get(lang, i18n.WEEKDAYS["en"])[day.weekday()]


def text(lang: str, t: dict, now: datetime, tz, unit: str = "km") -> str:
    when = _day(lang, t, now, tz) + ("" if t["all_day"] else f" {t['time']}")
    key = "cal_stop" if t["stop"] else "cal_low"
    return i18n.t(lang, key, title=t["title"] or t["place"], place=t["place"], when=when, km=2 * t["km"], unit=unit,
                  pct=round(t["pct"]), soc=t["soc_before"], need=t["need"])


class Calendar:
    """Termine mit Strecke, aus den Kalendern von Home Assistant; höchstens alle REFRESH_S gelesen."""

    def __init__(self, settings: Settings, db: DB, ha: HAClient,
                 transport: httpx.AsyncBaseTransport | None = None, pause_s: float = PAUSE_S):
        self.s = settings
        self.db = db
        self.ha = ha
        self.transport = transport
        self.pause_s = pause_s
        self._at = 0.0
        self._events: list[dict] | None = None
        self._lock = asyncio.Lock()

    @property
    def active(self) -> bool:
        return bool(entities(self.s.ent_calendar)) and getattr(self.ha, "configured", False)

    async def events(self, now: datetime) -> list[dict] | None:
        if not self.active:
            return None
        async with self._lock:
            if time.time() - self._at >= REFRESH_S:
                self._at = time.time()
                try:
                    self._events = await self.refresh(now)
                except Exception:  # beim nächsten Mal
                    log.exception("Calendar refresh failed")
        return self._events

    async def refresh(self, now: datetime) -> list[dict]:
        end = now + timedelta(days=self.s.calendar_days)
        raw: list[dict] = []
        for eid in entities(self.s.ent_calendar):
            raw += await self.ha.calendar_events(eid, now, end) or []
        found = []
        for item in raw:
            location = str(item.get("location") or "").strip()
            start = parse_start(item.get("start"), self.s.tz)
            if not location or not start or start[0] <= now:
                continue
            found.append({"start": start[0].isoformat(), "all_day": start[1],
                          "title": str(item.get("summary") or "").strip(), "location": location,
                          "place": short_place(location)})
        home = await self._home()
        places = self._load()
        asked = 0
        for e in found:
            e["km"] = None
            if not home:
                continue
            key = place_key(e["location"])
            hit = places.get(key)
            if not _fresh(hit, home, now) and self.s.map_lookup and asked < PER_REFRESH:
                try:
                    hit = await self._lookup(e["location"], home, asked)
                except Unavailable as err:
                    log.info("Map service unavailable for a calendar place: %s", err)
                    break
                asked += 1
                hit["at"] = now.isoformat()
                hit["home"] = list(home)
                places[key] = hit
            if hit and hit.get("km") is not None:
                e["km"], e["approx"] = hit["km"], bool(hit.get("approx"))
        if asked:
            self._save(places, now)
        for e in found:
            e.pop("location", None)     # die genaue Adresse bleibt hier, ins Cockpit kommt nur der Ortsname
        return found

    async def _home(self) -> tuple[float, float] | None:
        state = await self.ha.state("zone.home")
        attrs = (state or {}).get("attributes") or {}
        try:
            return round(float(attrs["latitude"]), 3), round(float(attrs["longitude"]), 3)
        except (KeyError, TypeError, ValueError):
            return None

    def _load(self) -> dict:
        try:
            data = json.loads(self.db.kv_get(KV_PLACES) or "{}")
        except ValueError:
            return {}
        return data if isinstance(data, dict) else {}

    def _save(self, places: dict, now: datetime) -> None:
        keep = {}
        for k, v in places.items():
            try:
                if now - datetime.fromisoformat(v["at"]) < KEEP:
                    keep[k] = v
            except (KeyError, TypeError, ValueError):
                continue
        self.db.kv_set(KV_PLACES, json.dumps(keep, ensure_ascii=False))

    async def _lookup(self, location: str, home: tuple[float, float], asked: int) -> dict:
        """{"lat", "lon", "km", "approx"} oder {"km": None}, wenn die Karte den Ort nicht kennt."""
        async with httpx.AsyncClient(timeout=httpx.Timeout(30), transport=self.transport,
                                     headers={"User-Agent": USER_AGENT}) as client:
            try:
                m = _COORDS.match(location)
                if m:
                    spot = float(m.group(1)), float(m.group(2))
                else:
                    if asked:
                        await asyncio.sleep(self.pause_s)
                    r = await client.get(NOMINATIM, params={"format": "jsonv2", "limit": "1", "q": location})
                    if r.status_code != 200:
                        raise Unavailable(f"Nominatim answered {r.status_code}")
                    hits = r.json()
                    if not hits:
                        return {"km": None}
                    spot = float(hits[0]["lat"]), float(hits[0]["lon"])
                await asyncio.sleep(self.pause_s)
                r = await client.get(f"{OSRM}/{home[1]},{home[0]};{spot[1]},{spot[0]}",
                                     params={"overview": "false"})
                routes = r.json().get("routes") if r.status_code == 200 else None
            except (httpx.HTTPError, ValueError, KeyError, TypeError) as e:
                raise Unavailable(str(e) or type(e).__name__) from e
        if routes:
            return {"lat": spot[0], "lon": spot[1], "km": round(routes[0]["distance"] / 1000, 1), "approx": False}
        line = distance_m(home[0], home[1], spot[0], spot[1]) / 1000 * ROAD_FACTOR
        return {"lat": spot[0], "lon": spot[1], "km": round(line, 1), "approx": True}


def _fresh(hit: dict | None, home: tuple[float, float], now: datetime) -> bool:
    if not hit or list(home) != hit.get("home"):
        return False
    if hit.get("km") is not None:
        return True
    try:
        return now - datetime.fromisoformat(hit["at"]) < RETRY
    except (KeyError, ValueError):
        return False


def notice(lang: str, t: dict, now: datetime, tz, unit: str = "km") -> dict:
    return {"kind": "calendar", "title": i18n.t(lang, "cal_notice_title"), "text": text(lang, t, now, tz, unit), **t}


class CalendarNotifier:
    """Meldet einmal je Termin, etwa anderthalb Tage vorher, wenn der Akku dafür nicht reicht."""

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
                log.exception("Calendar check failed")
            await asyncio.sleep(CHECK_EVERY_S)

    def _notified(self, now: datetime) -> dict:
        try:
            data = json.loads(self.db.kv_get(KV_NOTIFIED) or "{}")
        except ValueError:
            data = {}
        out = {}
        for k, v in (data if isinstance(data, dict) else {}).items():
            try:
                if datetime.fromisoformat(v) > now - timedelta(days=2):
                    out[k] = v
            except (TypeError, ValueError):
                continue
        return out

    async def check(self, now: datetime | None = None) -> dict | None:
        now = now or datetime.now(UTC)
        if not self.s.calendar_notify or not entities(self.s.ent_calendar) or not getattr(self.ha, "configured", False):
            return None
        d = await self.build()
        trips = ((d.get("calendar") or {}).get("trips")) or []
        if (d.get("status") or {}).get("charging"):
            return None                # lädt gerade: später noch einmal schauen
        done = self._notified(now)
        for t in trips:
            key = f"{t['start']}|{t['place']}"
            start = datetime.fromisoformat(t["start"])
            if not t["low"] or key in done or start - now > NOTIFY_AHEAD:
                continue
            msg = notice(self.s.lang, t, now, self.s.tz, (d.get("calendar") or {}).get("unit") or "km")
            if not await self.ha.fire_event(EVENT, msg):
                return None
            await self.ha.call_service("persistent_notification", "create", {
                "notification_id": NOTIFY_ID, "title": msg["title"], "message": msg["text"]})
            done[key] = t["start"]
            self.db.kv_set(KV_NOTIFIED, json.dumps(done))
            log.info("Calendar notice: %s km round trip, %s %% needed", 2 * t["km"], round(t["pct"]))
            return msg
        return None
