"""Weitere Werte der Tesla-Integration in Home Assistant, die Ladecockpit nur liest:

* Leistung und Fahrstufe (P) – für den Standverlust (drain.py, stats.standby)
* Ladelimit, Ladestrom und Phasen – Ladelimit live statt fester Einstellung, Laden zu Hause
* aktives Navigationsziel mit Akkustand bei Ankunft
* Reifendruck und Reifendruck-Warnungen
* ob das Auto gerade vorkonditioniert (Akkuheizung, Vorklimatisieren, Klima) und wie warm es innen ist
* Standort (Zone von Home Assistant) und Wächter-Schalter – für sentry.py

Die Entitäten werden wie die Zustände des Standverlusts im Entitätsregister gefunden (drain.discover).
Gespeichert wird nur der letzte Stand (kv "vehicle_state"), Leistung und Fahrstufe zusätzlich als
Messwerte ("st_power", "st_shift").
"""
from __future__ import annotations

import json
from datetime import datetime, timedelta

from .homeassistant import as_float

WHEELS = ("fl", "fr", "rl", "rr")
KEYS: dict[str, tuple[str, ...]] = {
    "power": ("drive_state_power",),
    "shift": ("drive_state_shift_state",),
    "charge_limit": ("charge_state_charge_limit_soc",),
    "charge_current": ("charge_state_charge_current_request",),
    "charger_current": ("charge_state_charger_actual_current",),
    "phases": ("charge_state_charger_phases",),
    "trip_charging": ("charge_state_trip_charging",),             # lädt nur für die Weiterfahrt zum Navi-Ziel
    "destination": ("drive_state_active_route_destination",),
    "arrival_soc": ("drive_state_active_route_energy_at_arrival",),
    "arrival_min": ("drive_state_active_route_minutes_to_arrival",),
    **{f"tpms_warn_{w}": (f"vehicle_state_tpms_soft_warning_{w}",) for w in WHEELS},
    **{f"tpms_{w}": (f"vehicle_state_tpms_pressure_{w}",) for w in WHEELS},
    "awake": ("state",),
    "precondition": ("climate_state_is_preconditioning",),
    "heater": ("charge_state_battery_heater_on",),
    "climate": ("climate_state_is_climate_on", "driver_temp", "primary"),
    "inside_temp": ("climate_state_inside_temp",),
    "present": ("vehicle_state_is_user_present",),
    "location": ("location",),                                   # Zone von HA: "home", "Arbeit", "not_home"
    "sentry": ("vehicle_state_sentry_mode", "sentry_mode"),       # nur der Schalter (sentry.py)
}
DOMAINS: dict[str, tuple[str, ...]] = {
    k: ("number",) if k in ("charge_limit", "charge_current")
    else ("device_tracker",) if k == "location"
    else ("switch",) if k == "sentry"
    else ("binary_sensor",) if k in ("phases", "trip_charging", "precondition", "heater", "present") or k.startswith("tpms_warn_")
    else ("binary_sensor", "sensor") if k == "awake"
    else ("binary_sensor", "climate") if k == "climate"
    else ("sensor",)
    for k in KEYS
}
TEXT = ("shift", "destination", "location")
BINARY = ("phases", "trip_charging", "precondition", "heater", "present", "sentry",
          *(f"tpms_warn_{w}" for w in WHEELS))
# Zustände, die nicht nur on/off kennen: Klima (off/heat_cool/…), Auto (online/asleep/…)
OFF = ("off", "false", "asleep", "sleeping", "offline", "0")
# Fahrt und Laden ändern sich schnell: ältere Werte zeigt Ladecockpit nicht mehr.
FRESH = timedelta(minutes=15)
KEEP = ("charge_limit",)       # bleibt auch offline gültig
POWER_STEP = 0.5               # Tesla meldet die Leistung in ganzen kW
MAX_AGE = timedelta(hours=1)


def value(key: str, state: str | None, attrs: dict | None = None):
    """HA-Zustand → Zahl, Text oder bool; None, wenn er nichts taugt."""
    s = str(state if state is not None else "").strip()
    if s.lower() in ("", "unknown", "unavailable", "none"):
        return None
    if key in BINARY:
        return s.lower() == "on"
    if key in ("awake", "climate"):
        return s.lower() not in OFF
    if key in TEXT:
        return s
    return as_float(s)


def tpms_unit(attrs: dict | None) -> str:
    return str((attrs or {}).get("unit_of_measurement") or "bar")


def merge(old: dict, new: dict, now: datetime) -> dict:
    """Neuer Stand: frische Werte überschreiben, Ladelimit und Reifendrücke bleiben auch offline."""
    out = {k: v for k, v in (old or {}).items() if k in KEEP or k.startswith("tpms_") or k.startswith("unit_")}
    out.update({k: v for k, v in new.items() if v is not None})
    if any(v is not None for k, v in new.items() if not k.startswith("unit_")):
        out["ts"] = now.isoformat(timespec="seconds")
    elif old and old.get("ts"):
        out["ts"] = old["ts"]
    return out


def load(raw: str | None) -> dict:
    try:
        data = json.loads(raw or "{}")
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def view(state: dict, now: datetime, lang: str = "de") -> dict | None:
    """Was Web-App und Handy-App zeigen: Navigation und Laden nur, solange der Stand frisch ist."""
    if not state:
        return None
    ts = state.get("ts")
    try:
        fresh = bool(ts) and now - datetime.fromisoformat(ts) <= FRESH
    except ValueError:
        fresh = False
    out: dict = {"as_of": ts, "charge_limit": state.get("charge_limit")}
    if fresh and state.get("destination"):
        out["route"] = {"destination": state["destination"], "arrival_soc": state.get("arrival_soc"),
                        "minutes": state.get("arrival_min")}
    if fresh and state.get("trip_charging") is True:
        out["trip_charging"] = True
    # Beim Gleichstromladen meldet Tesla immer 0 A, das sagt nichts.
    if fresh and state.get("charge_current") is not None and state.get("charger_current") != 0:
        out["charging"] = {"current_request": state.get("charge_current"),
                           "current": state.get("charger_current"),
                           "phases": 3 if state.get("phases") else 1 if state.get("phases") is False else None}
    cond = conditioning(state) if fresh else None
    if cond:
        out["conditioning"] = cond
    tires = {w: state.get(f"tpms_{w}") for w in WHEELS if state.get(f"tpms_{w}") is not None}
    warn = [w for w in WHEELS if state.get(f"tpms_warn_{w}")]
    if tires or warn:
        out["tires"] = {"pressure": tires, "warn": warn, "unit": state.get("unit_tpms") or "bar"}
    return out


def conditioning(state: dict) -> dict | None:
    """Heizt der Akku vor oder wird der Innenraum vorklimatisiert? Nur im Stand und solange das Auto wach ist.

    Schläft das Auto, zeigt HA oft noch den letzten Wert – dann läuft aber nichts mehr. Beim Fahren oder
    wenn jemand im Auto sitzt, läuft die Klimaanlage ganz normal, das ist keine Vorkonditionierung. Per App
    eingeschaltetes Klima meldet Tesla oft nicht als „preconditioning“, deshalb zählt es auch."""
    if state.get("awake") is False or shift_value(state.get("shift")) == 0.0:
        return None
    battery = state.get("heater") is True
    cabin = state.get("precondition") is True or (state.get("climate") is True and state.get("present") is not True)
    if not battery and not cabin:
        return None
    inside, target = state.get("inside_temp"), state.get("climate_target")
    if not cabin or target is None or (inside is not None and abs(inside - target) < 1):
        target = None           # Ziel erreicht oder nur der Akku: nur die Innentemperatur zeigen
    return {"battery": battery, "cabin": cabin, "inside_temp": inside, "target_temp": target}


def shift_value(state) -> float | None:
    """Fahrstufe → 1 (P, geparkt), 0 (D/R/N, fährt), None (unbekannt)."""
    s = str(state or "").strip().upper()
    if s in ("P", "PARK"):
        return 1.0
    if s in ("D", "R", "N", "DRIVE", "REVERSE", "NEUTRAL"):
        return 0.0
    return None
