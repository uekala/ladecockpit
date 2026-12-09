"""Reise-Knopf: ein Tipp stellt das Ladelimit im Auto auf 100 %, nach der Abfahrt stellt Ladecockpit es zurück.

Wie carlimit nur über Home Assistant (``number.set_value`` auf der Ladelimit-Entität der Tesla-Integration),
nie direkt an Tesla, und nur, wenn jemand den Knopf drückt.

„Nach der Fahrt“ heißt hier: nach der Abfahrt mit vollem Akku. Die 100 % braucht man für die erste Etappe;
danach soll das Auto nicht wieder auf 100 % laden – weder abends daheim nach einer kurzen Fahrt noch über
Nacht am Hotel. Die Reise endet deshalb,
  1. sobald das Auto nach dem Laden mindestens DEPART_KM gefahren ist („geladen“ heißt: der Akku ist seit dem
     Tipp um mindestens CHARGED_RISE Punkte gestiegen oder steht bei CHARGED_AT %; war er beim Tipp schon so
     voll, zählt das auch), oder
  2. wenn das Auto WAIT_DAYS nach dem Tipp noch nicht losgefahren ist (die Reise fällt aus; ein voller Akku
     soll nicht tagelang stehen), oder
  3. wenn man auf „Reise beenden“ tippt.
Am Supercharger unterwegs gilt damit wieder das normale Limit; wer für eine lange Etappe mehr braucht,
tippt den Knopf einfach noch einmal.

Zurück geht es auf das Ladelimit der Jahreszeit, wenn „Ladelimit auch im Auto setzen“ an ist, sonst auf das
Limit, das vor der Reise im Auto stand. Steht das Auto ohne Empfang (Tiefgarage), holt Ladecockpit das Setzen
und das Zurückstellen nach, sobald es sich wieder meldet (Takt wie carlimit.due)."""
from __future__ import annotations

import json
import logging
from datetime import datetime, timedelta

from . import carlimit, carstate, config
from .config import Settings
from .db import DB

log = logging.getLogger("ladecockpit.trip")
KEY = "trip"             # die laufende Reise (siehe start)
LAST_KEY = "trip_last"   # wie die letzte Reise endete: {"ended": …, "reason": …, "back": 80}
TARGET = 100             # Ladelimit für die Reise
DEPART_KM = 5.0          # so weit muss das Auto nach dem Laden gefahren sein, damit es als abgefahren gilt
CHARGED_RISE = 3.0       # Prozentpunkte über dem Stand beim Tipp: das Auto hat für die Reise geladen
CHARGED_AT = 97.0        # … oder der Akku ist praktisch voll
WAIT_DAYS = 3            # ohne Abfahrt endet die Reise nach so vielen Tagen


def load(db: DB) -> dict | None:
    try:
        trip = json.loads(db.kv_get(KEY) or "null")
    except ValueError:
        return None
    return trip if isinstance(trip, dict) and trip.get("since") else None


def _save(db: DB, trip: dict | None) -> None:
    db.kv_set(KEY, json.dumps(trip) if trip else "")


def active(db: DB) -> bool:
    return load(db) is not None


def back_target(settings: Settings, db: DB, now: datetime, trip: dict | None = None) -> int:
    """Auf dieses Limit stellt Ladecockpit nach der Reise zurück."""
    s = config.with_window(settings, db.kv_get(config.WINDOW_KEY))
    season = s.charge_window(now)[1]
    before = (trip or {}).get("before")
    return season if s.limit_to_car or not before else int(before)


def _reading(db: DB, key: str) -> tuple[datetime, float] | None:
    return db.last_reading(key)


async def _write(db: DB, ha, value: int) -> bool | None:
    """Das Limit im Auto setzen. None: steht schon so, True: gesetzt, False: nicht erreichbar."""
    target = carlimit.entity(db)
    if not target:
        return False
    car = carstate.load(db.kv_get("vehicle_state")).get("charge_limit")
    if car and round(car) == value:
        return None
    ok = await ha.call_service("number", "set_value", {"entity_id": target, "value": value},
                               timeout=carlimit.CALL_TIMEOUT)
    if ok:
        log.info("Charge limit of the car set to %s %% for a trip (%s)", value, target)
    else:
        log.warning("Could not set the charge limit of the car to %s %% via Home Assistant", value)
    return bool(ok)


async def start(settings: Settings, db: DB, ha, now: datetime) -> str:
    """Reise-Knopf gedrückt. Ergebnis: "set", "unchanged" (steht schon auf 100 %), "failed" (Auto nicht
    erreichbar – der Watcher holt es nach) oder "no_entity" (Home Assistant hat keine Ladelimit-Entität)."""
    if not carlimit.entity(db):
        return "no_entity"
    trip = load(db)
    if trip is None or trip.get("ending"):
        car = carstate.load(db.kv_get("vehicle_state")).get("charge_limit")
        soc, odo = _reading(db, "soc"), _reading(db, "odometer")
        keep = trip or {}
        trip = {"since": now.isoformat(timespec="seconds"), "target": TARGET,
                # Lief noch das Zurückstellen der letzten Reise, gilt deren Limit von vorher weiter.
                "before": keep.get("before") or (round(car) if car and round(car) != TARGET else None),
                "soc": soc[1] if soc else None, "odo": None, "set": False, "charged": False, "ending": None}
        if soc and soc[1] >= CHARGED_AT:
            trip["charged"] = True
            trip["odo"] = odo[1] if odo else None
    db.kv_set(LAST_KEY, "")
    result = await _write(db, ha, TARGET)
    if result is not False:
        trip["set"] = True
    _save(db, trip)
    return "unchanged" if result is None else "set" if result else "failed"


async def stop(settings: Settings, db: DB, ha, now: datetime, reason: str = "manual") -> str:
    """Reise beenden und das Limit zurückstellen. "set"/"unchanged", "failed" (der Watcher holt es nach)
    oder "none" (es lief keine Reise)."""
    trip = load(db)
    if trip is None:
        return "none"
    trip["ending"] = trip.get("ending") or reason
    _save(db, trip)
    return await _finish(settings, db, ha, now, trip)


async def _finish(settings: Settings, db: DB, ha, now: datetime, trip: dict) -> str:
    back = back_target(settings, db, now, trip)
    result = await _write(db, ha, back) if trip.get("set") else None
    if result is False:
        return "failed"
    _save(db, None)
    db.kv_set(LAST_KEY, json.dumps({"ended": now.isoformat(timespec="seconds"), "reason": trip["ending"],
                                    "back": back}))
    # Für carlimit: dieses Limit steht jetzt im Auto, die Jahreszeit muss es nicht noch einmal setzen.
    db.kv_set(carlimit.APPLIED_KEY, json.dumps({"target": back, "at": now.isoformat(timespec="seconds")}))
    return "unchanged" if result is None else "set"


def progress(db: DB, trip: dict, now: datetime) -> str | None:
    """Den Stand der Reise aus Akku und Kilometerstand fortschreiben. Gibt den Grund zurück, wenn sie
    endet ("departed" oder "expired"), sonst None."""
    since = datetime.fromisoformat(trip["since"])
    soc, odo = _reading(db, "soc"), _reading(db, "odometer")
    if not trip.get("charged") and soc and soc[0] >= since:
        start = trip.get("soc")
        if soc[1] >= CHARGED_AT or (start is not None and soc[1] - start >= CHARGED_RISE):
            trip["charged"] = True
    if trip.get("charged") and odo:
        if trip.get("odo") is None:
            trip["odo"] = odo[1]           # ab hier zählt die Abfahrt
        elif odo[1] - trip["odo"] >= DEPART_KM:
            return "departed"
    if now - since >= timedelta(days=WAIT_DAYS):
        return "expired"
    return None


async def tick(settings: Settings, db: DB, ha, now: datetime) -> str | None:
    """Vom Watcher bei jeder Abfrage (wenn fällig, siehe carlimit.due). Gibt "failed" zurück, wenn Home
    Assistant oder das Auto nicht erreichbar war, sonst das Ergebnis oder None."""
    trip = load(db)
    if trip is None:
        return None
    if not trip.get("ending"):
        if not trip.get("set"):
            result = await _write(db, ha, TARGET)
            if result is False:
                if progress(db, trip, now) == "expired":   # nie erreicht: nichts zurückzustellen
                    trip["ending"] = "expired"
                    return await _finish(settings, db, ha, now, trip)
                _save(db, trip)
                return "failed"
            trip["set"] = True
        reason = progress(db, trip, now)
        _save(db, trip)
        if not reason:
            return None
        trip["ending"] = reason
        _save(db, trip)
        log.info("Trip over (%s), setting the charge limit back", reason)
    return await _finish(settings, db, ha, now, trip)


def view(settings: Settings, db: DB, now: datetime) -> dict | None:
    """Für Cockpit, Handy-App und Home Assistant: die laufende Reise oder None.
    phase: "pending" (100 % noch nicht im Auto), "charging" (wartet aufs Laden), "ready" (voll, wartet auf
    die Abfahrt), "ending" (Zurückstellen steht noch aus)."""
    trip = load(db)
    if trip is None:
        return None
    since = datetime.fromisoformat(trip["since"])
    phase = ("ending" if trip.get("ending") else "pending" if not trip.get("set")
             else "ready" if trip.get("charged") else "charging")
    return {"active": True, "target": trip.get("target", TARGET), "back": back_target(settings, db, now, trip),
            "since": trip["since"], "until": (since + timedelta(days=WAIT_DAYS)).isoformat(timespec="seconds"),
            "phase": phase}
