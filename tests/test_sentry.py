"""Wächter-Modus je Ort über Home Assistant schalten (sentry.py)."""
import asyncio
import dataclasses
import json
from datetime import UTC, datetime, timedelta

from app import carstate, drain, sentry

NOW = datetime(2026, 12, 9, 18, tzinfo=UTC)


class _HA:
    configured = True

    def __init__(self, ok=True):
        self.ok, self.calls = ok, []

    async def call_service(self, domain, service, data, timeout=None):
        self.calls.append((domain, service, data["entity_id"]))
        return self.ok


def _entities(db, sentry_entity="switch.wachter_modus"):
    db.kv_set("car_entities", json.dumps({"sentry": {"entity": sentry_entity, "disabled": False},
                                          "location": {"entity": "device_tracker.tesla_standort", "disabled": False}}))


def _car(db, place, shift="P", on=None):
    state = {"location": place, "shift": shift}
    if on is not None:
        state["sentry"] = on
    db.kv_set("vehicle_state", json.dumps({k: v for k, v in state.items() if v is not None}))


def _on(db, zones=("Home", "Arbeit")):
    db.kv_set(sentry.SETTINGS_KEY, json.dumps({"on": True, "zones": list(zones)}))


def _run(settings, db, ha, now=NOW, **kw):
    return asyncio.run(sentry.apply(settings, db, ha, now, **kw))


def test_off_by_default_and_without_entities(settings, db):
    ha = _HA()
    _car(db, "home", on=True)
    assert _run(settings, db, ha) == "disabled"
    _on(db)
    assert _run(settings, db, ha) == "no_entity"
    _entities(db, "binary_sensor.wachter")            # nur lesbar: kein Schalter
    assert _run(settings, db, ha) == "no_entity" and not ha.calls


def test_safe_zone_off_elsewhere_on_once_per_stop(settings, db):
    ha = _HA()
    _on(db)
    _entities(db)
    _car(db, "home", on=True)
    assert _run(settings, db, ha) == "off"
    assert ha.calls == [("switch", "turn_off", "switch.wachter_modus")]
    _car(db, "home", on=True)                          # von Hand wieder eingeschaltet: bleibt so
    assert _run(settings, db, ha) == "unchanged" and len(ha.calls) == 1
    _car(db, "not_home", shift="D", on=False)          # fährt: nichts schalten
    assert _run(settings, db, ha) == "driving" and len(ha.calls) == 1
    _car(db, "not_home", on=False)                     # abgestellt in der Stadt
    assert _run(settings, db, ha) == "on" and ha.calls[-1][1] == "turn_on"
    _car(db, "Arbeit", shift=None, on=True)            # Zone mit Namen, Fahrstufe unbekannt = steht
    assert _run(settings, db, ha) == "off" and ha.calls[-1][1] == "turn_off"
    _car(db, "Arbeit", on=False)
    assert _run(settings, db, ha) == "unchanged" and len(ha.calls) == 3


def test_already_right_needs_no_call_and_unknown_place_waits(settings, db):
    ha = _HA()
    _on(db)
    _entities(db)
    _car(db, "home", on=False)
    assert _run(settings, db, ha) == "unchanged" and not ha.calls
    assert sentry.applied(db)["place"] == "home"
    db.kv_set("vehicle_state", json.dumps({"charge_limit": 80}))   # ohne Empfang: kein Ort
    assert _run(settings, db, ha) == "unknown" and not ha.calls


def test_failure_in_the_garage_is_retried_only_while_still_parked_there(settings, db):
    _on(db)
    _entities(db)
    _car(db, "Supermarkt", on=False)
    bad = _HA(ok=False)
    assert _run(settings, db, bad) == "failed" and not sentry.applied(db)
    # ohne Empfang wartet der Watcher, statt das Auto immer wieder zu wecken
    assert not sentry.due(NOW, db, NOW + timedelta(hours=1))
    _car(db, "not_home", shift="D", on=False)          # meldet sich erst wieder beim Wegfahren
    db.kv_set("vehicle_state", json.dumps({**carstate.load(db.kv_get("vehicle_state")), "awake": True}))
    assert sentry.due(NOW, db, NOW + timedelta(minutes=6))
    good = _HA()
    assert _run(settings, db, good) == "driving" and not good.calls


def test_zone_matching():
    assert sentry.is_safe("home", ["Home"]) and sentry.is_safe("home", ["zone.home"])
    assert sentry.is_safe("Arbeit", ["arbeit"]) and not sentry.is_safe("not_home", ["Home"])
    assert not sentry.is_safe("Arbeitsamt", ["Arbeit"])


def test_settings_from_env_until_saved_in_the_app(settings, db):
    s = dataclasses.replace(settings, sentry_auto=True, sentry_safe_zones="home; Arbeit, home")
    assert sentry.options(s, db) == {"on": True, "zones": ["home", "Arbeit"]}
    db.kv_set(sentry.SETTINGS_KEY, json.dumps(sentry.clean({"on": False, "zones": ["Home"]})))
    assert sentry.options(s, db) == {"on": False, "zones": ["Home"]}
    try:
        sentry.clean({"on": True, "zones": []})
        raise AssertionError("no zones must be refused")
    except ValueError:
        pass


def test_discovery_finds_tracker_and_switch():
    reg = [{"entity_id": "device_tracker.tesla_standort", "platform": "tesla_fleet", "translation_key": "location"},
           {"entity_id": "device_tracker.tesla_route", "platform": "tesla_fleet", "translation_key": "route"},
           {"entity_id": "switch.wachter_modus", "platform": "tesla_fleet",
            "translation_key": "vehicle_state_sentry_mode"}]
    found = drain.discover(reg, None, {}, carstate.KEYS, carstate.DOMAINS)
    assert found["location"]["entity"] == "device_tracker.tesla_standort"
    assert found["sentry"]["entity"] == "switch.wachter_modus"
    assert carstate.value("location", "Arbeit") == "Arbeit" and carstate.value("sentry", "on") is True


def test_api_saves_the_setting():
    from fastapi.testclient import TestClient

    from app import main
    client = TestClient(main.app)
    r = client.put("/api/sentry-auto", json={"on": True, "zones": []})
    assert r.status_code == 400
    r = client.put("/api/sentry-auto", json={"on": True, "zones": ["Home", "Arbeit"]})
    assert r.status_code == 200 and r.json()["on"] is True and r.json()["zones"] == ["Home", "Arbeit"]
    got = client.get("/api/sentry-auto").json()
    assert got["on"] is True and got["available"] is False
    client.put("/api/sentry-auto", json={"on": False, "zones": ["Home"]})
