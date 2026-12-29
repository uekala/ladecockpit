"""Den Wächter-Modus je Ort schalten – nur auf Wunsch und nur über Home Assistant.

An sicheren Orten (Zonen von Home Assistant, z. B. „Home“ oder „Arbeit“ mit der Tiefgarage) schaltet
Ladecockpit den Wächter-Modus aus, an allen anderen Orten ein: ``switch.turn_off``/``switch.turn_on`` auf dem
Wächter-Schalter der Tesla-Integration. Den Ort liest es aus deren Standort-Tracker
(``device_tracker.…_standort``), dessen Zustand die Zone ist, in der das Auto steht.

Geschaltet wird einmal je Abstellen: Ladecockpit merkt sich den Ort, an dem es zuletzt geschaltet hat, und
vergisst ihn, sobald das Auto fährt. Schaltest du den Wächter danach von Hand um, bleibt das bis zum nächsten
Abstellen so. Während der Fahrt wird nichts geschaltet.

Ohne Empfang (Tiefgarage) erreicht kein Befehl das Auto. Ladecockpit versucht es dann nicht immer wieder
(jeder Weckversuch kostet bei Tesla Guthaben), sondern erst, wenn das Auto sich wieder meldet – und nur, wenn
es dann noch am selben Ort steht. Fährt es schon, ist der Befehl hinfällig. Der Wächter selbst läuft im Auto
auch ohne Empfang weiter; was beim Einfahren an war, bleibt also an.

Solange jemand im Auto sitzt, wird der Wächter nicht eingeschaltet, sondern erst nach dem Aussteigen.
Schlägt das Schalten bei wachem Auto fehl, wachsen die Abstände bis zum nächsten Versuch (siehe due)."""
from __future__ import annotations

import json
import logging
from datetime import datetime, timedelta

from . import carlimit, carstate, drain
from .config import Settings
from .db import DB

log = logging.getLogger("ladecockpit.sentry")
SETTINGS_KEY = "sentry_auto"        # {"on": true, "zones": ["Home", "Arbeit"]}: in der App eingestellt
APPLIED_KEY = "sentry_applied"      # {"place": "Arbeit", "sentry": false, "at": "…"}: zuletzt geschaltet
DRIVING = ""                        # applied.place während der Fahrt: beim nächsten Abstellen neu schalten
AWAY = ("not_home", "away")         # Zustand des Trackers außerhalb aller Zonen
CALL_TIMEOUT = carlimit.CALL_TIMEOUT
MAX_ZONES = 20

RETRY_MAX = timedelta(minutes=60)


def due(tried: datetime | None, fails: int, db: DB, now: datetime) -> bool:
    """Darf der Watcher es (wieder) versuchen? Nach einem Fehlschlag bei wachem Auto nach 5, 10, 20, 40, dann
    alle 60 Minuten; schläft es oder hat keinen Empfang, wie beim Ladelimit nur alle zwölf Stunden. Fährt das
    Auto, immer: dann wird nichts geschaltet, aber das nächste Abstellen beginnt von vorn."""
    if tried is None:
        return True
    state = carstate.load(db.kv_get("vehicle_state"))
    if carstate.shift_value(state.get("shift")) == 0.0:
        return True
    if state.get("awake") is not True:
        return now - tried >= carlimit.RETRY_ASLEEP
    return now - tried >= min(RETRY_MAX, carlimit.RETRY_AWAKE * 2 ** min(max(fails, 1) - 1, 10))


def _names(raw) -> list[str]:
    if isinstance(raw, str):
        raw = raw.replace(";", ",").split(",")
    if not isinstance(raw, list):
        return []
    out: list[str] = []
    for item in raw:
        name = str(item or "").strip()[:60]
        if name and name.casefold() not in (n.casefold() for n in out):
            out.append(name)
    return out[:MAX_ZONES]


def options(settings: Settings, db: DB) -> dict:
    """Eingeschaltet und sichere Zonen: aus der App, sonst SENTRY_AUTO/SENTRY_SAFE_ZONES."""
    try:
        saved = json.loads(db.kv_get(SETTINGS_KEY) or "null")
    except ValueError:
        saved = None
    if isinstance(saved, dict):
        return {"on": saved.get("on") is True, "zones": _names(saved.get("zones"))}
    return {"on": settings.sentry_auto, "zones": _names(settings.sentry_safe_zones)}


def clean(raw: dict) -> dict:
    """In der App Eingestelltes prüfen. Wirft ValueError mit einem Satz für die Antwort."""
    zones = _names(raw.get("zones"))
    on = raw.get("on") is True
    if on and not zones:
        raise ValueError("Choose at least one safe zone.")
    return {"on": on, "zones": zones}


def entity(db: DB) -> str | None:
    """Der Wächter-Schalter der Tesla-Integration, wenn Home Assistant ihn hat und er eingeschaltet ist."""
    source = drain.load_sources(db.kv_get("car_entities")).get("sentry") or {}
    eid = source.get("entity") or ""
    return None if source.get("disabled") or not eid.startswith("switch.") else eid


def has_location(db: DB) -> bool:
    source = drain.load_sources(db.kv_get("car_entities")).get("location") or {}
    return bool(source.get("entity")) and not source.get("disabled")


def is_safe(place: str, zones: list[str]) -> bool:
    """Steht das Auto in einer der sicheren Zonen? Der Tracker meldet die Zone von HA mit ihrem Namen,
    die Heimzone als "home"."""
    p = place.strip().casefold()
    if p in AWAY:
        return False
    for zone in zones:
        z = zone.strip().casefold().removeprefix("zone.")
        if p == z or (z in ("home", "zuhause") and p == "home"):
            return True
    return False


def applied(db: DB) -> dict:
    try:
        data = json.loads(db.kv_get(APPLIED_KEY) or "{}")
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def _record(db: DB, place: str, sentry: bool | None, now: datetime) -> None:
    db.kv_set(APPLIED_KEY, json.dumps({"place": place, "sentry": sentry, "at": now.isoformat(timespec="seconds")}))


async def apply(settings: Settings, db: DB, ha, now: datetime, *, force: bool = False) -> str:
    """Den Wächter für den Ort schalten, an dem das Auto gerade abgestellt ist. ``force``: der Nutzer hat
    gerade gespeichert – auch schalten, wenn an diesem Ort schon einmal geschaltet wurde oder jemand im Auto sitzt.

    Ergebnis: "disabled" (nicht gewünscht), "no_entity", "driving", "unknown" (Ort nicht bekannt, z. B. ohne
    Empfang), "unchanged" (hier schon geschaltet oder steht schon so), "occupied" (einschalten erst nach dem
    Aussteigen), "on"/"off" (eingeschaltet/ausgeschaltet) oder "failed" (Home Assistant oder das Auto nicht erreichbar; siehe due)."""
    opts = options(settings, db)
    if not opts["on"]:
        return "disabled"
    target = entity(db)
    if not target:
        return "no_entity"
    state = carstate.load(db.kv_get("vehicle_state"))
    if carstate.shift_value(state.get("shift")) == 0.0:
        if applied(db).get("place") != DRIVING:
            _record(db, DRIVING, None, now)
        return "driving"
    place = state.get("location")
    if not isinstance(place, str) or not place.strip():
        return "unknown"
    if not force and applied(db).get("place") == place:
        return "unchanged"
    wanted = not is_safe(place, opts["zones"])
    if state.get("sentry") is wanted:
        _record(db, place, wanted, now)
        return "unchanged"
    if wanted and not force and state.get("present") is True:
        return "occupied"
    service = "turn_on" if wanted else "turn_off"
    if not await ha.call_service("switch", service, {"entity_id": target}, timeout=CALL_TIMEOUT):
        log.warning("Could not switch Sentry Mode %s at %s via Home Assistant: %s", "on" if wanted else "off",
                    place, getattr(ha, "last_call_error", None) or "unknown reason")
        return "failed"
    log.info("Sentry Mode switched %s at %s via Home Assistant (%s)", "on" if wanted else "off", place, target)
    _record(db, place, wanted, now)
    return "on" if wanted else "off"


def view(settings: Settings, db: DB, zones: list[dict] | None = None) -> dict:
    """Was die Apps im Dialog „Wächter-Modus“ zeigen."""
    opts = options(settings, db)
    last = applied(db)
    state = carstate.load(db.kv_get("vehicle_state"))
    return {**opts, "available": bool(entity(db)) and has_location(db),
            "known_zones": zones or [],
            "place": state.get("location"), "sentry": state.get("sentry"),
            "last": last if last.get("place") else None}
