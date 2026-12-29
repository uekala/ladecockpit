"""Reicht es bis morgen? Abends ein Blick auf den nächsten Tag.

* Strecke: was du an diesem Wochentag in den letzten ``WEEKS`` Wochen üblicherweise gefahren bist, aus dem
  Kilometerstand: der Median, damit eine einzelne lange Reise nicht zählt (Tage ohne Fahrt zählen mit 0).
  Bundesweite Feiertage zählen wie ein Sonntag, wenn die Zeitzone ``Europe/Berlin`` ist.
* Temperatur: die Tiefst- und Höchsttemperatur aus der Vorhersage einer Wetter-Entität in Home Assistant
  (``HA_ENT_WEATHER``, sonst ``HA_ENT_OUTSIDE_TEMP``, wenn das eine ``weather.``-Entität ist), sonst der
  Durchschnitt der letzten 24 Stunden.
* Verbrauch bei dieser Temperatur: aus *Verbrauch nach Außentemperatur* (dein Akkuverlust pro 100 km im
  passenden Temperaturbereich), sonst dein mittlerer Verbrauch; dazu der übliche Standverlust für einen Tag.

Fällt der Akku dabei voraussichtlich unter die Untergrenze, steht ein Tipp im Cockpit, und um
``TOMORROW_HOUR`` Uhr (Standard 20) gibt es einmal am Tag eine Benachrichtigung in Home Assistant und das
Event ``ladecockpit_notice`` (``kind: tomorrow``), mit dem günstigsten Ladestopp, wenn Ladecockpit einen kennt.
``TOMORROW_NOTIFY=0`` schaltet die Benachrichtigung ab.
"""
from __future__ import annotations

import asyncio
import logging
import time
from collections.abc import Awaitable, Callable
from datetime import UTC, date, datetime, timedelta
from statistics import median

from . import i18n, notices, stats
from .config import Settings
from .db import DB
from .homeassistant import HAClient

log = logging.getLogger("ladecockpit.tomorrow")

WEEKS = 8
MIN_WEEKS = 3               # so viele Wochen Kilometerstand braucht der Wochentag
MIN_KM = 5.0                # weniger fährst du an dem Tag meist nicht: kein Hinweis
EVENT = "ladecockpit_notice"
KV_KEY = "tomorrow_notified"
NOTIFY_ID = "ladecockpit_tomorrow"
CHECK_EVERY_S = 600
FORECAST_TTL_S = 3600


def easter(year: int) -> date:
    """Ostersonntag (gregorianisch, Verfahren nach Meeus/Jones/Butcher)."""
    a, (b, c) = year % 19, divmod(year, 100)
    d, e = divmod(b, 4)
    h = (19 * a + b - d - (b - (b + 8) // 25 + 1) // 3 + 15) % 30
    i, k = divmod(c, 4)
    n = (32 + 2 * e + 2 * i - h - k) % 7
    month, rest = divmod(h + n - 7 * ((a + 11 * h + 22 * n) // 451) + 114, 31)
    return date(year, month, rest + 1)


def is_holiday(day: date) -> bool:
    """Bundesweiter Feiertag in Deutschland. Feiertage einzelner Länder zählen als normale Werktage."""
    if (day.month, day.day) in ((1, 1), (5, 1), (10, 3), (12, 25), (12, 26)):
        return True
    # Karfreitag, Ostermontag, Christi Himmelfahrt, Pfingstmontag
    return (day - easter(day.year)).days in (-2, 1, 39, 50)


def day_kind(day: date, tz) -> int:
    """Wochentag (Montag = 0); ein Feiertag zählt wie Sonntag, aber nur in der Zeitzone Europe/Berlin."""
    return 6 if getattr(tz, "key", None) == "Europe/Berlin" and is_holiday(day) else day.weekday()


def weekday_km(odo: list[tuple[datetime, float]], tz, day: date) -> tuple[float, int] | None:
    """(übliche km an so einem Tag, gezählte Tage) aus den letzten WEEKS Wochen; None, wenn zu wenig Verlauf.
    Der Tag direkt davor ist noch nicht zu Ende und zählt nicht."""
    if len(odo) < 2:
        return None
    first = odo[0][0].astimezone(tz).date()
    days = stats.daily_distance(odo, tz)
    past = (day - timedelta(days=n) for n in range(2, WEEKS * 7 + 1))
    same = [d for d in past if d >= first and day_kind(d, tz) == day_kind(day, tz)]
    if len(same) < MIN_WEEKS:
        return None
    return median(days.get(d, 0.0) for d in same), len(same)


def pct_per_km(climate: dict | None, temp: float | None, fallback: float | None) -> float | None:
    """Akkuverlust in % pro km bei dieser Temperatur: der passende Bereich, sonst der nächste, sonst ``fallback``."""
    bands = (climate or {}).get("bands") or []
    if temp is None or not bands:
        return fallback

    def dist(b):
        lo = b["from"] if b["from"] is not None else -99
        hi = b["to"] if b["to"] is not None else 99
        return 0 if lo <= temp < hi else min(abs(temp - lo), abs(temp - hi))

    return min(bands, key=dist)["pct_per_100"] / 100


def check(*, odo: list[tuple[datetime, float]], soc: float | None, floor: int, climate: dict | None,
          fallback_pct_km: float | None, standby_pct_day: float | None, temp: float | None,
          temp_source: str | None, tz, now: datetime) -> dict | None:
    """{"date", "km", "days", "temp", "temp_source", "pct", "soc", "end_soc", "floor", "low"} für morgen."""
    if soc is None:
        return None
    tomorrow = now.astimezone(tz).date() + timedelta(days=1)
    wk = weekday_km(odo, tz, tomorrow)
    rate = pct_per_km(climate, temp, fallback_pct_km)
    if wk is None or rate is None:
        return None
    km, n = wk
    pct = km * rate + (standby_pct_day or 0.0)
    end = soc - pct
    return {"date": tomorrow.isoformat(), "km": round(km), "days": n,
            "temp": round(temp, 1) if temp is not None else None, "temp_source": temp_source,
            "pct": round(pct, 1), "soc": round(soc), "end_soc": round(end), "floor": floor,
            "low": km >= MIN_KM and end < floor}


def forecast_temp(service_response: dict | None, entity: str, tz, now: datetime) -> float | None:
    """Mittel aus Tiefst- und Höchstwert für morgen aus der Antwort von weather.get_forecasts."""
    items = ((service_response or {}).get(entity) or {}).get("forecast") or []
    tomorrow = now.astimezone(tz).date() + timedelta(days=1)
    for f in items:
        try:
            day = datetime.fromisoformat(str(f.get("datetime")).replace("Z", "+00:00")).astimezone(tz).date()
        except ValueError:
            continue
        if day != tomorrow:
            continue
        hi, lo = f.get("temperature"), f.get("templow")
        vals = [float(v) for v in (hi, lo) if isinstance(v, int | float)]
        return round(sum(vals) / len(vals), 1) if vals else None
    return None


class Forecast:
    """Die Temperatur für morgen aus Home Assistant, höchstens einmal pro Stunde abgefragt."""

    def __init__(self, settings: Settings, ha: HAClient):
        self.s = settings
        self.ha = ha
        self._at = 0.0
        self._value: float | None = None

    @property
    def entity(self) -> str | None:
        if self.s.ent_weather:
            return self.s.ent_weather
        return self.s.ent_outside_temp if self.s.ent_outside_temp.startswith("weather.") else None

    async def temp(self, now: datetime) -> float | None:
        if not self.entity or not getattr(self.ha, "configured", False):
            return None
        if time.time() - self._at < FORECAST_TTL_S:
            return self._value
        self._at = time.time()
        response = await self.ha.service_response("weather", "get_forecasts",
                                                  {"entity_id": self.entity, "type": "daily"})
        self._value = forecast_temp(response, self.entity, self.s.tz, now)
        return self._value


def notice(t: dict, plan: dict | None, lang: str) -> dict:
    day = datetime.fromisoformat(t["date"])
    weekday = i18n.WEEKDAYS.get(lang, i18n.WEEKDAYS["en"])[day.weekday()]
    key = "tomorrow_notice_temp" if t.get("temp") is not None else "tomorrow_notice"
    text = i18n.t(lang, key, day=weekday, km=t["km"], temp=i18n.num(lang, t["temp"] or 0, 0), pct=round(t["pct"]),
                  soc=t["soc"], end=max(0, t["end_soc"]), floor=t["floor"])
    if plan and plan.get("text"):
        text += " " + plan["text"]
    return {"kind": "tomorrow", "title": i18n.t(lang, "tomorrow_notice_title"), "text": text, **t}


class TomorrowNotifier:
    """Meldet einmal am Abend, wenn der Akku morgen voraussichtlich unter die Untergrenze fällt."""

    def __init__(self, settings: Settings, db: DB, ha: HAClient, build: Callable[[], Awaitable[dict]]):
        self.s = settings
        self.db = db
        self.ha = ha
        self.build = build

    async def run_forever(self) -> None:
        await asyncio.sleep(180)
        while True:
            try:
                await self.check()
            except Exception:  # beim nächsten Mal
                log.exception("Tomorrow check failed")
            await asyncio.sleep(CHECK_EVERY_S)

    async def check(self, now: datetime | None = None) -> dict | None:
        now = now or datetime.now(UTC)
        if not self.s.tomorrow_notify or not getattr(self.ha, "configured", False):
            return None
        local = now.astimezone(self.s.tz)
        today = local.date().isoformat()
        if local.hour < self.s.tomorrow_hour or self.db.kv_get(KV_KEY) == today:
            return None
        d = await self.build()
        t = d.get("tomorrow")
        if (d.get("status") or {}).get("charging"):
            self.db.kv_set(KV_KEY, today)        # lädt gerade: nichts zu melden
            return None
        if not t or not t.get("low"):
            if local.hour >= self.s.tomorrow_hour + 1:
                self.db.kv_set(KV_KEY, today)    # eine Stunde lang auf frische Werte warten, dann Ruhe
            return None
        msg = notice(t, (d.get("forecast") or {}).get("plan"), self.s.lang)
        if not await self.ha.fire_event(EVENT, msg):
            return None
        await notices.announce(self.db, self.ha, NOTIFY_ID, msg["title"], msg["text"], hours=10)
        self.db.kv_set(KV_KEY, today)
        log.info("Tomorrow notice: %s km, end at %s %%", t["km"], t["end_soc"])
        return msg
