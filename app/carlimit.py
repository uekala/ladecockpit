"""Das Ladelimit des Ladefensters auch im Auto setzen – nur auf Wunsch (Schalter im Dialog „Ladefenster“
oder SOC_TARGET_TO_CAR) und nur über Home Assistant: ``number.set_value`` auf der Ladelimit-Entität der
Tesla-Integration. Ladecockpit selbst schickt weiterhin keine Befehle an Tesla.

Gesetzt wird, wenn sich das gewünschte Limit ändert: beim Speichern des Ladefensters und beim Wechsel der
Jahreszeit. Dazwischen bleibt ein von Hand gewähltes Limit (z. B. 100 % für eine Reise) unangetastet."""
from __future__ import annotations

import json
import logging
from datetime import datetime, timedelta

from . import carstate, config, drain
from .config import Settings
from .db import DB

log = logging.getLogger("ladecockpit.carlimit")
APPLIED_KEY = "car_limit_applied"      # {"target": 80, "at": "…"}: das zuletzt ans Auto gegebene Limit
# Nach einem Fehlschlag (Tiefgarage ohne Empfang, Auto offline) wartet Ladecockpit, bis das Auto sich von
# selbst wieder meldet, statt es immer wieder zu wecken: jeder Weckversuch kostet bei Tesla Guthaben.
RETRY_AWAKE = timedelta(minutes=5)     # das Auto ist wach: gleich noch einmal, aber nicht im Sekundentakt
RETRY_ASLEEP = timedelta(hours=12)     # sonst selten – falls Home Assistant den Wachzustand nicht kennt
CALL_TIMEOUT = 45                      # die Integration weckt das Auto erst auf


def entity(db: DB) -> str | None:
    """Die Ladelimit-Entität der Tesla-Integration, wenn Home Assistant sie hat und sie eingeschaltet ist."""
    source = drain.load_sources(db.kv_get("car_entities")).get("charge_limit") or {}
    return None if source.get("disabled") else source.get("entity") or None


def applied(db: DB) -> int | None:
    """Das Limit, das Ladecockpit zuletzt ans Auto gegeben (oder dort schon vorgefunden) hat."""
    try:
        return int(json.loads(db.kv_get(APPLIED_KEY) or "{}").get("target"))
    except (ValueError, TypeError, AttributeError):
        return None


def _car_limit(db: DB) -> int | None:
    limit = carstate.load(db.kv_get("vehicle_state")).get("charge_limit")
    return round(limit) if limit else None


async def apply(settings: Settings, db: DB, ha, now: datetime, *, force: bool = False) -> str:
    """Das Limit der Jahreszeit ans Auto geben, wenn es fällig ist. ``settings`` ohne das gespeicherte
    Ladefenster (es wird hier gelesen). ``force``: der Nutzer hat gerade gespeichert – auch setzen, wenn
    dieses Limit schon einmal gesetzt und danach im Auto geändert wurde.

    Ergebnis: "off" (nicht gewünscht), "trip" (eine Reise läuft, siehe trip.py), "no_entity", "unchanged" (steht schon so oder ist nicht fällig),
    "set" oder "failed" (Home Assistant oder das Auto nicht erreichbar; der Watcher holt es nach, siehe due)."""
    s = config.with_window(settings, db.kv_get(config.WINDOW_KEY))
    if not s.limit_to_car:
        return "off"
    if db.kv_get("trip"):
        return "trip"   # Reise-Knopf: 100 % bis nach der Abfahrt, danach stellt trip.py zurück
    wanted = s.charge_window(now)[1]
    if not force and applied(db) == wanted:
        return "unchanged"
    target = entity(db)
    if not target:
        return "no_entity"
    if _car_limit(db) != wanted:
        if not await ha.call_service("number", "set_value", {"entity_id": target, "value": wanted},
                                     timeout=CALL_TIMEOUT):
            log.warning("Could not set the charge limit of the car to %s %% via Home Assistant", wanted)
            return "failed"
        log.info("Charge limit of the car set to %s %% via Home Assistant (%s)", wanted, target)
        result = "set"
    else:
        result = "unchanged"
    db.kv_set(APPLIED_KEY, json.dumps({"target": wanted, "at": now.isoformat(timespec="seconds")}))
    return result


def due(tried: datetime | None, db: DB, now: datetime) -> bool:
    """Darf der Watcher es (wieder) versuchen? Ohne Fehlschlag immer; danach erst, wenn das Auto wach ist
    (es hat wieder Empfang), sonst nur alle zwölf Stunden."""
    if tried is None:
        return True
    awake = carstate.load(db.kv_get("vehicle_state")).get("awake") is True
    return now - tried >= (RETRY_AWAKE if awake else RETRY_ASLEEP)
