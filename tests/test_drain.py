import asyncio
import dataclasses
import json
from datetime import UTC, datetime, timedelta

from test_backfill import FakeWS, _client

from app import drain
from app.watcher import Watcher

utc = lambda *a: datetime(*a, tzinfo=UTC)  # noqa: E731
T0 = utc(2026, 12, 1, 18)

REGISTRY = [
    {"entity_id": "sensor.akku", "platform": "tesla_fleet", "device_id": "car", "translation_key": "charge_state_battery_level"},
    {"entity_id": "binary_sensor.tesla_status", "platform": "tesla_fleet", "device_id": "car", "translation_key": "state"},
    {"entity_id": "switch.wachter_modus", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "vehicle_state_sentry_mode", "disabled_by": "user"},
    {"entity_id": "climate.klima", "platform": "tesla_fleet", "device_id": "car", "translation_key": "driver_temp"},
    {"entity_id": "binary_sensor.heizung", "platform": "tesla_fleet", "device_id": "car",
     "unique_id": "VIN-charge_state_battery_heater_on"},
    # ein zweites Auto und eine fremde Integration
    {"entity_id": "binary_sensor.other_status", "platform": "tesla_fleet", "device_id": "other", "translation_key": "state"},
    {"entity_id": "binary_sensor.state", "platform": "mqtt", "device_id": "car", "translation_key": "state"},
]


def test_state_values():
    assert drain.state_value("awake", "on") == 1.0
    assert drain.state_value("awake", "off") == 0.0
    assert drain.state_value("awake", "unavailable") == drain.UNKNOWN
    assert drain.state_value("sentry", "unavailable") is None
    assert drain.state_value("climate", "heat_cool") == 1.0
    assert drain.state_value("climate", "off") == 0.0


def test_discover_finds_the_car_of_the_battery_entity_and_disabled_ones():
    found = drain.discover(REGISTRY, "sensor.akku", {})
    assert found["awake"] == {"entity": "binary_sensor.tesla_status", "disabled": False}
    assert found["sentry"] == {"entity": "switch.wachter_modus", "disabled": True}
    assert found["climate"]["entity"] == "climate.klima"
    assert found["heater"]["entity"] == "binary_sensor.heizung"
    assert "cop" not in found
    assert drain.missing(found) == ["sentry", "cop", "precondition"]
    assert drain.discover(REGISTRY, "sensor.akku", {"sentry": "binary_sensor.mine"})["sentry"] == \
        {"entity": "binary_sensor.mine", "disabled": False}


def test_hours_count_consumers_only_while_awake_and_wakes():
    states = {
        "awake": [(T0, 1.0), (T0 + timedelta(hours=1), 0.0), (T0 + timedelta(hours=5), 1.0),
                  (T0 + timedelta(hours=6), 0.0), (T0 + timedelta(hours=8), drain.UNKNOWN)],
        "sentry": [(T0, 1.0), (T0 + timedelta(minutes=30), 0.0)],
        "climate": [(T0 + timedelta(hours=5), 1.0), (T0 + timedelta(hours=5, minutes=30), 0.0)],
        # HA zeigt im Schlaf noch "an": zählt nicht
        "heater": [(T0 + timedelta(hours=2), 1.0)],
    }
    h = drain.hours(states, T0, T0 + timedelta(hours=10))
    assert h["awake"] == 2.0 and h["sleep"] == 6.0 and h["unknown"] == 2.0
    assert h["sentry"] == 0.5 and h["climate"] == 0.5
    assert h["heater"] == 1.0          # nur die wache Stunde ab 5 Uhr
    assert h["wakes"] == 1
    assert h["base_awake"] == 0.5 and h["base_sentry"] == 0.5 and h["base_heater"] == 1.0


def _nights(n, sentry_hours, loss_pct):
    """n Nächte à 12 h: anfangs wach mit Wächter, dann Schlaf."""
    periods, states = [], {"awake": [], "sentry": []}
    for i in range(n):
        start = T0 + timedelta(days=i)
        periods.append({"start": start, "end": start + timedelta(hours=12), "hours": 12.0, "drop": loss_pct})
        states["awake"] += [(start, 1.0), (start + timedelta(hours=sentry_hours), 0.0)]
        states["sentry"] += [(start, 1.0), (start + timedelta(hours=sentry_hours), 0.0)]
    return periods, states


def test_breakdown_adds_up_to_the_measured_loss():
    periods, states = _nights(4, 6, 2.0)
    dr = drain.breakdown(periods, states, 0.75, 0.40, {"awake": {"entity": "x", "disabled": False}})
    assert dr["source"] == "estimate"
    shares = {p["key"]: p for p in dr["parts"]}
    assert abs(sum(p["share"] for p in dr["parts"]) - 1) < 0.01
    assert dr["parts"][0]["key"] == "sentry"     # Wächter hält das Auto wach: trägt das Grundrauschen
    assert shares["sentry"]["hours_day"] == 12.0
    assert abs(sum(p["kwh_day"] for p in dr["parts"]) - 2.0 * 2 * 0.75) < 0.05
    assert dr["missing"] == ["sentry", "climate", "cop", "precondition", "heater"]
    assert len(dr["recent"]) == 4 and dr["recent"][0]["sentry"] == 6.0


def test_breakdown_learns_from_own_data_within_limits():
    a, sa = _nights(6, 10, 3.0)
    b, sb = _nights(6, 1, 0.6)
    b = [dict(p, start=p["start"] + timedelta(days=10), end=p["end"] + timedelta(days=10)) for p in b]
    sb = {k: [(t + timedelta(days=10), v) for t, v in pts] for k, pts in sb.items()}
    states = {k: sa[k] + sb[k] for k in sa}
    dr = drain.breakdown(a + b, states, 0.75, None, {})
    assert dr["source"] == "learned"
    kw = {p["key"]: p["kw"] for p in dr["parts"]}
    lo, hi = drain.LEARN_RANGE
    for key, value in kw.items():
        assert drain.DEFAULT_KW[key] * lo - 1e-9 <= value <= drain.DEFAULT_KW[key] * hi + 1e-9


def test_breakdown_waits_for_periods_with_states():
    periods, states = _nights(4, 6, 2.0)
    late = {k: [(t + timedelta(days=3), v) for t, v in pts] for k, pts in states.items()}
    dr = drain.breakdown(periods, late, 0.75, None, {"awake": {"entity": "x", "disabled": False}})
    assert dr["source"] == "too_little" and dr["periods"] == 1 and dr["parts"] == []
    assert drain.breakdown(periods, {}, 0.75, None, {}) is None


class StateHA:
    configured = True

    def __init__(self, registry, states, history=None):
        self.registry, self.states, self.hist = registry, states, history or {}

    def entities(self):
        return {}

    async def entity_registry(self):
        return self.registry

    async def state(self, entity_id):
        value = self.states.get(entity_id)
        attrs = getattr(self, "attrs", {}).get(entity_id) or {}
        return {"state": value, "attributes": attrs} if value is not None else None

    async def history_states(self, entity_id, start):
        return self.hist.get(entity_id, [])


def test_watcher_discovers_and_stores_state_changes(settings, db):
    s = dataclasses.replace(settings, ent_soc="sensor.akku")
    ha = StateHA(REGISTRY, {"binary_sensor.tesla_status": "on", "climate.klima": "off",
                            "binary_sensor.heizung": "unavailable"})
    w = Watcher(s, db, ha, sync=None)
    asyncio.run(w.discover_drain(T0))
    assert json.loads(db.kv_get("drain_entities"))["sentry"]["disabled"] is True
    asyncio.run(w._track_states(T0))
    asyncio.run(w._track_states(T0 + timedelta(minutes=1)))        # unverändert: nichts Neues
    ha.states["binary_sensor.tesla_status"] = "off"
    asyncio.run(w._track_states(T0 + timedelta(minutes=2)))
    assert [v for _, v in db.readings_since("st_awake", T0)] == [1.0, 0.0]
    assert [v for _, v in db.readings_since("st_climate", T0)] == [0.0]
    assert db.readings_since("st_heater", T0) == []
    asyncio.run(w._track_states(T0 + timedelta(hours=2)))          # stündlich ein Lebenszeichen
    assert len(db.readings_since("st_awake", T0)) == 3


def test_watcher_takes_the_history_once(settings, db):
    s = dataclasses.replace(settings, ent_soc="sensor.akku")
    hist = {"binary_sensor.tesla_status": [(T0, "on"), (T0 + timedelta(hours=1), "on"),
                                           (T0 + timedelta(hours=2), "off"), (T0 + timedelta(hours=3), "unavailable")]}
    w = Watcher(s, db, StateHA(REGISTRY, {}, hist), sync=None)
    asyncio.run(w.discover_drain(T0))
    assert asyncio.run(w.seed_states(T0 + timedelta(days=1))) == 3
    assert asyncio.run(w.seed_states(T0 + timedelta(days=1))) == 0
    assert [v for _, v in db.readings_since("st_awake", T0)] == [1.0, 0.0, drain.UNKNOWN]


def test_entity_registry_over_websocket(settings):
    ha, _ = _client(settings, FakeWS(REGISTRY))
    assert asyncio.run(ha.entity_registry()) == REGISTRY


def test_entity_registry_none_when_login_fails(settings):
    ha, _ = _client(settings, FakeWS([], auth="auth_invalid"))
    assert asyncio.run(ha.entity_registry()) is None


def test_overrides_from_the_environment(settings):
    s = dataclasses.replace(settings, drain_entities="sentry=switch.a; awake = binary_sensor.b,bad")
    assert s.drain_overrides == {"sentry": "switch.a", "awake": "binary_sensor.b"}


def test_breakdown_leaves_out_stops_without_states():
    """Hing die Tesla-Integration, ist eine Standzeit fast ganz „ohne Daten“: Sie zählt nicht mit."""
    periods, states = _nights(4, 6, 2.0)
    stuck = {"start": T0 + timedelta(days=5), "end": T0 + timedelta(days=6), "hours": 24.0, "drop": 3.0}
    states["awake"] += [(stuck["start"], drain.UNKNOWN)]
    dr = drain.breakdown([*periods, stuck], states, 0.75, None, {"awake": {"entity": "x", "disabled": False}})
    assert dr["periods"] == 4 and dr["skipped"] == 1
    assert "unknown" not in {p["key"] for p in dr["parts"]}
    assert dr["coverage"] == 1.0


def test_parts_add_up_to_the_loss_over_all_parking_periods():
    periods, states = _nights(4, 6, 2.0)
    own = drain.breakdown(periods, states, 0.75, 0.40, {})
    dr = drain.breakdown(periods, states, 0.75, 0.40, {}, total_pct_day=3.0)     # ältere Standzeiten verloren weniger
    assert abs(sum(p["pct_day"] for p in dr["parts"]) - 3.0) < 0.03
    assert abs(sum(p["kwh_day"] for p in dr["parts"]) - 3.0 * 0.75) < 0.03
    assert abs(sum(p["cost_month"] for p in dr["parts"]) - 3.0 * 0.75 * 30 * 0.40) < 0.05
    assert [(p["key"], p["share"], p["kw"]) for p in dr["parts"]] == [(p["key"], p["share"], p["kw"]) for p in own["parts"]]
