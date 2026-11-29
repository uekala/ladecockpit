"""Fragt Home Assistant (lokal, kostenlos) nach Akku, Reichweite, Kilometerstand und Ladezustand.

* Speichert Messwerte, damit Ladecockpit eine eigene Historie hat – der zuletzt bekannte Akkustand
  bleibt, wenn das Auto offline ist (z. B. in einer Tiefgarage), und die Monatsstrecke
  funktioniert ohne Helfer in HA.
* Erkennt das Ende einer Ladung und startet eine kurze Folge von Tesla-Abgleichen,
  damit die Rechnung innerhalb von Minuten da ist. Dafür ist keine Automation in HA nötig.
"""
from __future__ import annotations

import asyncio
import itertools
import logging
from datetime import UTC, datetime, timedelta

from .config import Settings
from .db import DB
from .homeassistant import INVALID_STATES, HAClient
from .sync import SyncService

log = logging.getLogger("ladecockpit.watcher")

# Einen neuen Messwert speichern, wenn sich der Wert mindestens so weit bewegt hat oder eine Stunde vergangen ist.
MIN_DELTA = {"soc": 1.0, "range": 2.0, "odometer": 0.5, "temp": 0.5, "fuel_cost": 0.01, "fuel_litres": 0.01,
             "fuel_price": 0.001}
ROLE = {"soc": "soc", "range": "range", "odometer": "odometer", "temp": "outside_temp",
        "fuel_cost": "fuel_cost_total", "fuel_litres": "fuel_litres_total", "fuel_price": "fuel_price"}
MAX_AGE = timedelta(hours=1)
# Die Tanksummen bewegen sich nur beim Tanken: ein Messwert am Tag reicht.
MAX_AGE_FOR = {"fuel_cost": timedelta(days=1), "fuel_litres": timedelta(days=1)}
# Während das Auto lädt, öfter abfragen, damit Web-App und Handy-App dem Akku eng folgen.
FAST_POLL_SECONDS = 10
HOME_MIN_STEP_KWH = 0.05
HOME_MAX_STEP_KWH = 100.0
KEEP_DAYS = 400
# Lücken im Kilometerstand (Ladecockpit lief nicht, Neuinstallation, Umzug) aus der Langzeitstatistik
# von Home Assistant füllen, damit Monatsstrecke und Verbrauch vollständig sind.
BACKFILL_DAYS = 365
BACKFILL_GAP = timedelta(hours=3)
BACKFILL_MIN_DELTA = 1.0
BACKFILL_MAX_GAPS = 30


class Watcher:
    def __init__(self, settings: Settings, db: DB, ha: HAClient, sync: SyncService):
        self.s = settings
        self.db = db
        self.ha = ha
        self.sync = sync
        self.latest: dict | None = None
        self._last_prune: datetime | None = None

    async def run_forever(self) -> None:
        try:
            await self.seed_from_history()
        except Exception:
            log.exception("Could not read history from Home Assistant")
        try:
            await self.backfill_odometer()
        except Exception:
            log.exception("Could not fill odometer gaps from Home Assistant")
        while True:
            try:
                await self.poll_once()
            except Exception:  # keep polling
                log.exception("Polling Home Assistant failed")
            await asyncio.sleep(self.interval())

    def interval(self) -> int:
        state = ((self.latest or {}).get("raw") or {}).get("charging") or ""
        if state.strip().lower() == self.s.charging_value.strip().lower():
            return min(self.s.ha_poll_seconds, FAST_POLL_SECONDS)
        return self.s.ha_poll_seconds

    async def poll_once(self, now: datetime | None = None) -> dict:
        now = now or datetime.now(UTC)
        live = await self.ha.live()
        self.latest = live
        values = live.get("values", {})

        for key in ("soc", "range", "odometer", "temp", "fuel_cost", "fuel_litres", "fuel_price"):
            value = values.get(ROLE[key])
            if value is None:
                continue
            last = self.db.last_reading(key)
            max_age = MAX_AGE_FOR.get(key, MAX_AGE)
            if last is None or abs(last[1] - value) >= MIN_DELTA[key] or now - last[0] >= max_age:
                self.db.add_reading(key, value, now)

        self._check_charging(live.get("raw", {}).get("charging"))
        self._track_home(values, live.get("units", {}), now)

        if self._last_prune is None or now - self._last_prune > timedelta(days=1):
            self.db.prune_readings(now - timedelta(days=KEEP_DAYS))
            self._last_prune = now
        return live

    async def seed_from_history(self, now: datetime | None = None) -> int:
        """Neuinstallation: die letzten Tage aus dem Verlauf von HA übernehmen, damit Akkustand,
        Prognose und Strecke sofort erscheinen statt erst, wenn das Auto online war."""
        now = now or datetime.now(UTC)
        roles = self.ha.entities()
        added = 0
        for key in ("soc", "range", "odometer", "temp", "fuel_price"):
            entity = roles.get(ROLE[key])
            if not entity or entity.startswith("weather.") or self.db.last_reading(key) is not None:
                continue
            kept: list[tuple[datetime, float]] = []
            for ts, value in await self.ha.history(entity, now - timedelta(days=10)):
                if not kept or abs(kept[-1][1] - value) >= MIN_DELTA[key] or ts - kept[-1][0] >= MAX_AGE:
                    kept.append((ts, value))
            for ts, value in kept:
                self.db.add_reading(key, value, ts)
            added += len(kept)
            if kept:
                log.info("Took %d %s values from the Home Assistant history", len(kept), key)
        return added

    async def backfill_odometer(self, now: datetime | None = None) -> int:
        """Fehlende Kilometerstände aus der Langzeitstatistik von Home Assistant nachtragen.

        Gefüllt werden die Zeit vor dem ersten eigenen Messwert und Lücken von mehr als drei Stunden,
        in denen das Auto gefahren ist. Übernommen werden nur Werte, die zwischen die Nachbarn passen."""
        now = now or datetime.now(UTC)
        entity = self.ha.entities().get("odometer")
        if not entity or not hasattr(self.ha, "statistics"):
            return 0
        start = now - timedelta(days=BACKFILL_DAYS)
        own = self.db.readings_since("odometer", start)
        gaps: list[tuple[datetime, datetime, float | None, float | None]] = []
        if not own:
            gaps.append((start, now, None, None))
        else:
            if own[0][0] - start > BACKFILL_GAP:
                gaps.append((start, own[0][0], None, own[0][1]))
            for (t1, a), (t2, b) in itertools.pairwise(own):
                if t2 - t1 > BACKFILL_GAP and b - a >= BACKFILL_MIN_DELTA:
                    gaps.append((t1, t2, a, b))
        added = 0
        for t1, t2, low, high in gaps[-BACKFILL_MAX_GAPS:]:
            kept: list[tuple[datetime, float]] = []
            for ts, value in await self.ha.statistics(entity, t1, t2):
                if not t1 < ts < t2 or (low is not None and value < low) or (high is not None and value > high):
                    continue
                if kept and (value < kept[-1][1] or value - kept[-1][1] < MIN_DELTA["odometer"]):
                    continue
                if low is not None and not kept and value - low < MIN_DELTA["odometer"]:
                    continue
                kept.append((ts, value))
            for ts, value in kept:
                self.db.add_reading("odometer", value, ts)
            added += len(kept)
        if added:
            log.info("Filled %d odometer values from the Home Assistant statistics", added)
        return added

    def _track_home(self, values: dict, units: dict, now: datetime) -> None:
        """Laden zu Hause: speichern, was der Wallbox-Zähler seit der letzten Abfrage dazugezählt hat, mit
        dem Strompreis dieses Moments (damit dynamische Tarife richtig bewertet werden)."""
        meter = values.get("home_energy")
        if meter is None:
            return
        unit = (units.get("home_energy") or "kWh").lower()
        meter *= {"wh": 0.001, "mwh": 1000.0}.get(unit, 1.0)
        last = self.db.kv_get("home_meter")
        if last is None:
            self.db.kv_set("home_meter", str(meter))
            return
        delta = meter - float(last)
        if delta < 0 or delta > HOME_MAX_STEP_KWH:
            self.db.kv_set("home_meter", str(meter))  # Zähler getauscht oder zurückgesetzt: ab hier neu beginnen
            return
        if delta < HOME_MIN_STEP_KWH:
            return  # keep the old mark, small steps add up
        self.db.kv_set("home_meter", str(meter))
        self.db.add_reading("home_kwh", delta, now)
        price = values.get("home_price") or self.s.home_price
        if price is not None:
            self.db.add_reading("home_cost", delta * price, now)

    def _check_charging(self, state: str | None) -> None:
        if not state or state.lower() in INVALID_STATES:
            return  # Auto offline: letzten gültigen Zustand behalten, vergleichen, wenn es zurück ist
        previous = self.db.kv_get("last_charging_state")
        charging = self.s.charging_value.lower()
        if previous is not None and previous.lower() == charging and state.lower() != charging:
            log.info("Charging ended (%s → %s) – looking for the invoice", previous, state)
            self.sync.trigger_burst()
        if state != previous:
            self.db.kv_set("last_charging_state", state)
