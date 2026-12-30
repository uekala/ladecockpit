"""Fragt Home Assistant (lokal, kostenlos) nach Akku, Reichweite, Kilometerstand und Ladezustand.

* Speichert Messwerte, damit Ladecockpit eine eigene Historie hat – der zuletzt bekannte Akkustand
  bleibt, wenn das Auto offline ist (z. B. in einer Tiefgarage), und die Monatsstrecke
  funktioniert ohne Helfer in HA.
* Stößt beim Schnellladen die Tesla-Integration in HA alle paar Minuten zu einer Abfrage an, denn von
  selbst fragt sie das Auto nur alle 10 Minuten ab – so steht das Ladeende nach Minuten statt nach bis
  zu 10 Minuten im Cockpit.
* Erkennt das Ende einer Ladung und startet eine kurze Folge von Tesla-Abgleichen,
  damit die Rechnung innerhalb von Minuten da ist. Dafür ist keine Automation in HA nötig.
"""
from __future__ import annotations

import asyncio
import itertools
import json
import logging
from datetime import UTC, datetime, timedelta

from . import carlimit, carstate, curve, drain, i18n, notices, sentry, trip
from .config import Settings
from .db import DB
from .homeassistant import INVALID_STATES, HAClient, as_float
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
# Die Tesla-Integration (Tesla Fleet) fragt das Auto nur alle 10 Minuten ab. Beim Schnellladen bittet
# Ladecockpit HA alle CHARGE_REFRESH_SECONDS um eine Abfrage (homeassistant.update_entity), damit das
# Ladeende schnell ankommt. Jede Abfrage kostet bei Tesla etwa 0,002 $; an der Wallbox (unter
# REFRESH_MIN_KW) bleibt es beim Takt der Integration, und nach REFRESH_MAX hört Ladecockpit auf.
REFRESH_MIN_KW = 25.0
REFRESH_MAX = timedelta(hours=2)
HOME_MIN_STEP_KWH = 0.05
HOME_MAX_STEP_KWH = 100.0
KEEP_DAYS = 400
# Lücken im Kilometerstand (Ladecockpit lief nicht, Neuinstallation, Umzug) aus der Langzeitstatistik
# von Home Assistant füllen, damit Monatsstrecke und Verbrauch vollständig sind.
BACKFILL_DAYS = 365
BACKFILL_GAP = timedelta(hours=3)
BACKFILL_MIN_DELTA = 1.0
BACKFILL_MAX_GAPS = 30
# Akkustand und Außentemperatur aus der Zeit vor dem ersten eigenen Messwert, stundenweise aus HA. Eigene
# Schlüssel, weil Stundenwerte für Ladetempo, kWh je Prozent, Akku-Gesundheit und Standverlust zu grob sind.
STAT_KEY = {"soc": "soc_stat", "temp": "temp_stat"}
# Wie oft das Entitätsregister nach Wächter, Klima usw. durchsucht wird (neu aktivierte Entitäten).
DRAIN_DISCOVER_EVERY = timedelta(hours=1)
# Liefert HA für Akku, Reichweite und Kilometerstand nur „unbekannt“, ist das Auto für Tesla nicht
# erreichbar: meist steht es ohne Empfang (Tiefgarage), seltener hängt die Tesla-Integration. Ein
# schlafendes Auto behält seine letzten Werte. Nach STALE_AFTER zeigt Ladecockpit das ruhig an (letzter
# Stand, geschätzter Akku); ein Problem mit Benachrichtigung wird es erst nach CAR_OFFLINE_ALERT_H.
STALE_ROLES = ("soc", "range", "odometer")
STALE_AFTER = timedelta(hours=2)
STALE_KEY = "car_stale_since"
STALE_NOTIFIED_KEY = "car_stale_notified"
STALE_NOTIFICATION_ID = "ladecockpit_car_stale"


def car_stale_since(db: DB, now: datetime) -> datetime | None:
    """Seit wann HA keine Werte vom Auto liefert, sobald das mindestens STALE_AFTER her ist."""
    since = db.kv_get(STALE_KEY)
    if not since:
        return None
    start = datetime.fromisoformat(since)
    return start if now - start >= STALE_AFTER else None


def car_stale_alert(db: DB, settings: Settings, now: datetime) -> bool:
    """Das Auto meldet sich schon so lange nicht, dass es ein Problem ist (CAR_OFFLINE_ALERT_H, 0 = nie)."""
    since = car_stale_since(db, now)
    hours = settings.car_offline_alert_h
    return bool(since and hours > 0 and now - since >= max(STALE_AFTER, timedelta(hours=hours)))


def _local(ts: datetime, settings: Settings) -> str:
    t = ts.astimezone(settings.tz)
    return f"{t:%d.%m. %H:%M}" if settings.lang == "de" else f"{t:%b} {t.day}, {t:%H:%M}"


def battery_points(rows: list[tuple[datetime, dict]]) -> list[tuple[datetime, float]]:
    """Akkustand aus Tiefst- und Höchstwert je Stunde. Fällt er, ist der Tiefstwert der Stand am Ende. Liegt
    der Höchstwert über dem vorigen Stand, wurde geladen: erst der Tiefstwert, dann der Höchstwert."""
    out: list[tuple[datetime, float]] = []
    for ts, r in rows:
        low, high = r["min"], r["max"]
        if low is None or high is None:
            continue
        last = out[-1][1] if out else None
        if last is not None and high > last:
            if low < last:
                out.append((ts - timedelta(minutes=30), low))
            out.append((ts, high))
        else:
            out.append((ts, low))
    return out


class Watcher:
    def __init__(self, settings: Settings, db: DB, ha: HAClient, sync: SyncService):
        self.s = settings
        self.db = db
        self.ha = ha
        self.sync = sync
        self.latest: dict | None = None
        self._last_prune: datetime | None = None
        self._last_discover: datetime | None = None
        self._refresh_started: datetime | None = None
        self._last_refresh: datetime | None = None
        self.limit_tried: datetime | None = None   # letzter Fehlschlag beim Setzen des Ladelimits
        self.sentry_tried: datetime | None = None  # letzter Fehlschlag beim Schalten des Wächter-Modus
        self.sentry_fails = 0                      # Fehlschläge in Folge seit dem Abstellen (siehe sentry.due)
        self.trip_tried: datetime | None = None    # dasselbe für den Reise-Knopf

    async def run_forever(self) -> None:
        try:
            await self.seed_from_history()
        except Exception:
            log.exception("Could not read history from Home Assistant")
        try:
            await self.discover_drain()
            await self.seed_states()
        except Exception:
            log.exception("Could not read the car states from Home Assistant")
        try:
            await self.backfill_odometer()
        except Exception:
            log.exception("Could not fill odometer gaps from Home Assistant")
        try:
            await self.backfill_car()
        except Exception:
            log.exception("Could not read earlier battery and temperature values from Home Assistant")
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

        try:
            if self._last_discover is None or now - self._last_discover >= DRAIN_DISCOVER_EVERY:
                await self.discover_drain(now)
            await self._track_states(now)
            await self._track_car(now)
        except Exception:  # Zustände sind nur eine Ergänzung
            log.exception("Reading the car states failed")

        if live.get("available"):
            await self._track_stale(live.get("raw", {}), now)
        self._check_charging(live.get("raw", {}).get("charging"))
        self._track_charge_power(live, now)
        try:
            await self._refresh_while_charging(live, now)
        except Exception:
            log.exception("Asking Home Assistant to refresh the car failed")
        try:
            # Jahreszeitwechsel oder ein neues Ladefenster: das Limit auch im Auto setzen, wenn gewünscht.
            # Steht es ohne Empfang, wartet Ladecockpit, bis es sich wieder meldet.
            if carlimit.due(self.limit_tried, self.db, now):
                failed = await carlimit.apply(self.s, self.db, self.ha, now) == "failed"
                self.limit_tried = now if failed else None
        except Exception:
            log.exception("Setting the charge limit of the car failed")
        try:
            # Reise-Knopf: 100 % setzen, falls das Auto beim Tipp nicht erreichbar war, und nach der Abfahrt
            # zurückstellen. Ohne Empfang wartet es wie oben, bis das Auto sich wieder meldet.
            if trip.active(self.db) and carlimit.due(self.trip_tried, self.db, now):
                failed = await trip.tick(self.s, self.db, self.ha, now) == "failed"
                self.trip_tried = now if failed else None
        except Exception:
            log.exception("Updating the trip failed")
        try:
            # Wächter-Modus je Ort, wenn gewünscht: einmal je Abstellen; ohne Empfang erst, wenn das Auto zurück ist.
            if sentry.due(self.sentry_tried, self.sentry_fails, self.db, now):
                self.sentry_result(await sentry.apply(self.s, self.db, self.ha, now), now)
        except Exception:
            log.exception("Switching Sentry Mode failed")
        self._track_home(values, live.get("units", {}), now)

        if self._last_prune is None or now - self._last_prune > timedelta(days=1):
            self.db.prune_readings(now - timedelta(days=KEEP_DAYS))
            self._last_prune = now
        return live

    def sentry_result(self, result: str, now: datetime) -> None:
        """Nach sentry.apply: Fehlschläge zählen, damit die Abstände wachsen; nach Erfolg oder Fahrt von vorn."""
        self.sentry_tried = now if result == "failed" else None
        if result == "failed":
            self.sentry_fails += 1
        elif result not in ("occupied", "unknown"):
            self.sentry_fails = 0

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

    async def _track_stale(self, raw: dict, now: datetime) -> None:
        """Merken, seit wann HA vom Auto nur „unbekannt“ liefert; nach CAR_OFFLINE_ALERT_H einmal benachrichtigen."""
        present = [raw[r] for r in STALE_ROLES if r in raw]
        if not present:
            return
        stale = all(str(v).strip().lower() in INVALID_STATES for v in present)
        since = self.db.kv_get(STALE_KEY)
        if not stale:
            if since:
                self.db.kv_del(STALE_KEY)
                if self.db.kv_get(STALE_NOTIFIED_KEY):
                    self.db.kv_del(STALE_NOTIFIED_KEY)
                    if self.s.notify_problems:
                        await notices.withdraw(self.db, self.ha, STALE_NOTIFICATION_ID)
                    log.info("Home Assistant has values from the car again")
            return
        if not since:
            self.db.kv_set(STALE_KEY, now.isoformat(timespec="seconds"))
            return
        start = datetime.fromisoformat(since)
        if not car_stale_alert(self.db, self.s, now) or self.db.kv_get(STALE_NOTIFIED_KEY):
            return
        self.db.kv_set(STALE_NOTIFIED_KEY, "1")
        log.warning("Home Assistant has had no values from the car since %s", since)
        if self.s.notify_problems:
            await notices.announce(self.db, self.ha, STALE_NOTIFICATION_ID, i18n.t(self.s.lang, "problem_title"),
                                   i18n.t(self.s.lang, "problem_car_stale", since=_local(start, self.s)),
                                   kind="problems")

    def drain_sources(self) -> dict[str, dict]:
        return drain.load_sources(self.db.kv_get("drain_entities"))

    def car_sources(self) -> dict[str, dict]:
        return drain.load_sources(self.db.kv_get("car_entities"))

    async def _track_car(self, now: datetime) -> None:
        """Ladelimit, Ladestrom, Navigation, Reifendruck: letzter Stand; Leistung und Fahrstufe als Messwerte."""
        sources = self.car_sources()
        if not sources:
            return
        items = await asyncio.gather(*(self.ha.state(v["entity"]) for v in sources.values()))
        new: dict = {}
        for key, item in zip(sources, items, strict=False):
            if not item:
                continue
            attrs = item.get("attributes") or {}
            new[key] = carstate.value(key, item.get("state"), attrs)
            if key == "climate":
                new["climate_target"] = as_float(attrs.get("temperature"))
            if key == "tpms_fl" and attrs.get("unit_of_measurement"):
                new["unit_tpms"] = attrs["unit_of_measurement"]
        old = carstate.load(self.db.kv_get("vehicle_state"))
        state = carstate.merge(old, new, now)
        if state != old:
            self.db.kv_set("vehicle_state", json.dumps(state))
        shift = carstate.shift_value(new.get("shift"))
        if shift is not None:
            self._store_state("st_shift", shift, now)
        power = new.get("power")
        if power is not None and power >= 0 and shift != 0.0:      # nur im Stand; negativ = lädt
            self._store_state("st_power", float(power), now)

    def _track_charge_power(self, live: dict, now: datetime) -> None:
        """Ladekurve: die Ladeleistung beim Laden speichern, am Ende einmal 0 kW."""
        state = (live.get("raw", {}).get("charging") or "").strip().lower()
        power = live.get("values", {}).get("charge_power")
        last = self.db.last_reading(curve.KEY)
        if state == self.s.charging_value.strip().lower() and power is not None:
            kw = curve.to_kw(float(power), live.get("units", {}).get("charge_power"))
            if last is None or abs(last[1] - kw) >= curve.MIN_DELTA_KW or now - last[0] >= curve.MAX_AGE:
                self.db.add_reading(curve.KEY, kw, now)
        elif state and state not in INVALID_STATES and last is not None and last[1] > 0:
            self.db.add_reading(curve.KEY, 0.0, now)

    async def _refresh_while_charging(self, live: dict, now: datetime) -> bool:
        """Beim Schnellladen HA bitten, das Auto jetzt abzufragen. True, wenn angestoßen."""
        seconds = self.s.charge_refresh_seconds
        entity = self.s.ent_charging
        if seconds <= 0 or not entity or not getattr(self.ha, "configured", False):
            return False
        state = (live.get("raw", {}).get("charging") or "").strip().lower()
        if state != self.s.charging_value.strip().lower():
            self._refresh_started = None
            return False
        power = live.get("values", {}).get("charge_power")
        if power is not None and 0 < curve.to_kw(float(power), live.get("units", {}).get("charge_power")) < REFRESH_MIN_KW:
            return False  # Wechselstrom: lange Ladung, 10 Minuten Verzug fallen kaum auf
        if self._refresh_started is None:
            self._refresh_started = now
        if now - self._refresh_started >= REFRESH_MAX:
            return False
        if self._last_refresh is not None and now - self._last_refresh < timedelta(seconds=seconds):
            return False
        self._last_refresh = now
        return await self.ha.call_service("homeassistant", "update_entity", {"entity_id": entity})

    def _store_state(self, name: str, value: float, now: datetime) -> None:
        last = self.db.last_reading(name)
        if last is None or last[1] != value or now - last[0] >= MAX_AGE:
            self.db.add_reading(name, value, now)

    async def discover_drain(self, now: datetime | None = None) -> dict[str, dict]:
        """Im Entitätsregister von HA die Entitäten für wach/schlafend, Wächter, Klima usw. suchen."""
        self._last_discover = now or datetime.now(UTC)
        if not getattr(self.ha, "configured", False):
            return {}
        registry = await self.ha.entity_registry() if hasattr(self.ha, "entity_registry") else None
        if registry is None:
            if not self.s.drain_overrides:
                return self.drain_sources()
            registry = []
        car = {k: v for k, v in drain.discover(registry, self.s.ent_soc, {}, carstate.KEYS, carstate.DOMAINS).items()
               if not v["disabled"]}
        if registry and car != self.car_sources():
            self.db.kv_set("car_entities", json.dumps(car))
            log.info("More car values from Home Assistant: %s", ", ".join(sorted(car)) or "none")
        sources = drain.discover(registry, self.s.ent_soc, self.s.drain_overrides)
        old = self.drain_sources()
        if sources != old:
            self.db.kv_set("drain_entities", json.dumps(sources))
            found = ", ".join(f"{k}={v['entity']}" + (" (disabled)" if v["disabled"] else "")
                              for k, v in sources.items()) or "none"
            log.info("Car states for the standby loss: %s", found)
        return sources

    async def _track_states(self, now: datetime) -> None:
        sources = {k: v for k, v in self.drain_sources().items() if k in drain.STATES}
        if not sources:
            return
        items = await asyncio.gather(*(self.ha.state(v["entity"]) for v in sources.values()))
        for key, item in zip(sources, items, strict=False):
            if not item:
                continue
            value = drain.state_value(key, item.get("state"))
            if value is None:
                continue
            name = drain.READING[key]
            last = self.db.last_reading(name)
            if last is None or last[1] != value or now - last[0] >= MAX_AGE:
                self.db.add_reading(name, value, now)

    async def seed_states(self, now: datetime | None = None) -> int:
        """Die Zustände der letzten 10 Tage aus dem Verlauf von HA übernehmen (nur beim ersten Mal)."""
        now = now or datetime.now(UTC)
        added = 0
        for key, src in self.drain_sources().items():
            if key not in drain.STATES or src.get("disabled") or self.db.last_reading(drain.READING[key]):
                continue
            last = None
            for ts, state in await self.ha.history_states(src["entity"], now - timedelta(days=10)):
                value = drain.state_value(key, state)
                if value is None or value == last:
                    continue
                self.db.add_reading(drain.READING[key], value, ts)
                last = value
                added += 1
        if added:
            log.info("Took %d car states from the Home Assistant history", added)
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

    async def _earlier_points(self, key: str, entity: str, start: datetime, end: datetime) -> list[tuple[datetime, float]]:
        rows = [(ts, r) for ts, r in await self.ha.statistics_rows(entity, start, end) if ts < end]
        if key == "soc":
            return battery_points(rows)
        return [(ts - timedelta(minutes=30), r["mean"]) for ts, r in rows if r["mean"] is not None]

    async def _car_temp_entity(self) -> str | None:
        """Die Außentemperatur des Autos aus dem Entitätsregister von HA, nur zum Nachtragen."""
        registry = await self.ha.entity_registry() if hasattr(self.ha, "entity_registry") else None
        found = drain.discover(registry or [], self.s.ent_soc, {}, {"temp": ("climate_state_outside_temp",)},
                               {"temp": ("sensor",)})
        return found["temp"]["entity"] if "temp" in found else None

    async def backfill_car(self, now: datetime | None = None) -> int:
        """Akkustand und Außentemperatur vor dem ersten eigenen Messwert einmalig aus der Langzeitstatistik holen."""
        now = now or datetime.now(UTC)
        start = now - timedelta(days=BACKFILL_DAYS)
        roles = self.ha.entities()
        added = 0
        for key, stat_key in STAT_KEY.items():
            entity = roles.get(ROLE[key])
            own = self.db.readings_since(key, start)
            if not entity or not own or own[0][0] - start <= BACKFILL_GAP or self.db.last_reading(stat_key):
                continue
            points = await self._earlier_points(key, entity, start, own[0][0])
            if not points and key == "temp":     # etwa eine Wetter-Entität: HA führt für sie keine Statistik
                car = await self._car_temp_entity()
                points = await self._earlier_points(key, car, start, own[0][0]) if car else []
                if not points:
                    log.info("Home Assistant has no earlier outside temperatures")
            for ts, value in points:
                self.db.add_reading(stat_key, value, ts)
            added += len(points)
            if points:
                log.info("Took %d earlier %s values from the Home Assistant statistics", len(points), key)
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
