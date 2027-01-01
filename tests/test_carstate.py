import asyncio
import dataclasses
import json
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from test_drain import REGISTRY, StateHA

from app import carstate, drain, stats
from app.analytics import build_dashboard
from app.watcher import Watcher

utc = lambda *a: datetime(*a, tzinfo=UTC)  # noqa: E731
T0 = utc(2026, 12, 3, 18)
CAR = [
    *REGISTRY,
    {"entity_id": "sensor.leistung", "platform": "tesla_fleet", "device_id": "car", "translation_key": "drive_state_power"},
    {"entity_id": "sensor.fahrmodus", "platform": "tesla_fleet", "device_id": "car", "translation_key": "drive_state_shift_state"},
    {"entity_id": "number.ladelimit", "platform": "tesla_fleet", "device_id": "car", "translation_key": "charge_state_charge_limit_soc"},
    {"entity_id": "sensor.ziel", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "drive_state_active_route_destination"},
    {"entity_id": "binary_sensor.rdk_hl", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "vehicle_state_tpms_soft_warning_rl"},
    {"entity_id": "sensor.druck_hl", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "vehicle_state_tpms_pressure_rl"},
    {"entity_id": "sensor.schnelllader", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "charge_state_fast_charger_type", "disabled_by": "integration"},
]


def test_values_and_shift():
    assert carstate.value("charge_limit", "80") == 80.0
    assert carstate.value("phases", "on") is True
    assert carstate.value("destination", "Hamburg") == "Hamburg"
    assert carstate.value("destination", "unknown") is None
    assert carstate.shift_value("p") == 1.0 and carstate.shift_value("D") == 0.0
    assert carstate.shift_value(None) is None


def test_view_hides_old_route_but_keeps_the_charge_limit():
    state = {"ts": T0.isoformat(), "charge_limit": 90.0, "destination": "Hamburg", "arrival_soc": 23.0,
             "arrival_min": 42.0, "charge_current": 16.0, "charger_current": 11.0, "phases": True,
             "tpms_rl": 2.5, "tpms_warn_rl": True}
    v = carstate.view(state, T0 + timedelta(minutes=5))
    assert v["route"] == {"destination": "Hamburg", "arrival_soc": 23.0, "minutes": 42.0}
    assert v["charging"] == {"current_request": 16.0, "current": 11.0, "phases": 3}
    assert v["tires"] == {"pressure": {"rl": 2.5}, "warn": ["rl"], "unit": "bar"}
    late = carstate.view(state, T0 + timedelta(hours=1))
    assert "route" not in late and "charging" not in late and late["charge_limit"] == 90.0


def test_view_drops_zero_amps_and_shows_trip_charging_while_fresh():
    state = {"ts": T0.isoformat(), "charge_current": 16.0, "charger_current": 0.0, "phases": False, "trip_charging": True}
    v = carstate.view(state, T0 + timedelta(minutes=5))
    assert "charging" not in v and v["trip_charging"] is True
    assert "trip_charging" not in carstate.view(state, T0 + timedelta(hours=1))
    assert "trip_charging" not in carstate.view({**state, "trip_charging": False}, T0)
    assert carstate.value("trip_charging", "on") is True and carstate.value("trip_charging", "unknown") is None
    assert carstate.DOMAINS["trip_charging"] == ("binary_sensor",)


def test_merge_keeps_the_limit_when_the_car_is_offline():
    old = carstate.merge({}, {"charge_limit": 80.0, "destination": "Köln"}, T0)
    new = carstate.merge(old, {"charge_limit": None, "destination": None}, T0 + timedelta(hours=2))
    assert new == {"charge_limit": 80.0, "ts": T0.isoformat(timespec="seconds")}


def test_watcher_reads_the_car_values(settings, db):
    s = dataclasses.replace(settings, ent_soc="sensor.akku")
    ha = StateHA(CAR, {"sensor.leistung": "3", "sensor.fahrmodus": "p", "number.ladelimit": "90",
                       "sensor.ziel": "Hamburg", "binary_sensor.rdk_hl": "on", "sensor.druck_hl": "2.5"})
    w = Watcher(s, db, ha, sync=None)
    asyncio.run(w.discover_drain(T0))
    car = json.loads(db.kv_get("car_entities"))
    assert "fast_charger" not in car and car["power"]["entity"] == "sensor.leistung"
    asyncio.run(w._track_car(T0))
    state = json.loads(db.kv_get("vehicle_state"))
    assert state["charge_limit"] == 90.0 and state["destination"] == "Hamburg" and state["tpms_warn_rl"] is True
    assert db.readings_since("st_power", T0) == [(T0, 3.0)]
    assert db.readings_since("st_shift", T0) == [(T0, 1.0)]
    ha.states["sensor.leistung"] = "-132"                       # Supercharger: Laden ist kein Verbrauch
    asyncio.run(w._track_car(T0 + timedelta(seconds=30)))
    assert len(db.readings_since("st_power", T0)) == 1
    ha.states["sensor.fahrmodus"] = "D"
    ha.states["sensor.leistung"] = "25"
    asyncio.run(w._track_car(T0 + timedelta(minutes=1)))
    assert len(db.readings_since("st_power", T0)) == 1          # beim Fahren keine Leistung speichern
    assert [v for _, v in db.readings_since("st_shift", T0)] == [1.0, 0.0]


def test_parked_edges_from_the_shift_state():
    shift = [(T0 - timedelta(minutes=50), 0.0), (T0 - timedelta(minutes=40), 1.0),
             (T0 + timedelta(hours=10, minutes=20), 0.0)]
    start, end = stats.parked_edges(shift, T0, T0 + timedelta(hours=11))
    assert start == T0 - timedelta(minutes=40) and end == T0 + timedelta(hours=10, minutes=20)
    # zu weit weg: bleibt beim Kilometerstand
    assert stats.parked_edges([(T0 - timedelta(hours=5), 1.0)], T0, T0 + timedelta(hours=3)) == \
        (T0, T0 + timedelta(hours=3))


def test_measured_power_replaces_the_typical_value():
    states = {"awake": [(T0, 1.0)], "heater": [(T0, 1.0), (T0 + timedelta(hours=1), 0.0)]}
    power = [(T0 + timedelta(minutes=m), 6.0) for m in (5, 20, 40)] + [(T0 + timedelta(hours=2), 0.0)]
    prior, measured = drain.measured_kw(states, power)
    assert measured == {"heater": 6.0}
    assert prior["heater"] == 6.0 - drain.DEFAULT_KW["awake"]
    assert prior["climate"] == drain.DEFAULT_KW["climate"]
    assert drain.measured_kw(states, power[:2])[1] == {}
    charging = [(T0 + timedelta(minutes=m), -132.0) for m in (6, 10, 21, 45)]      # Supercharger: kein Verbrauch
    assert drain.measured_kw(states, sorted(power + charging))[1] == {"heater": 6.0}
    assert drain.measured_kw(states, charging)[1] == {}


def test_dashboard_takes_the_charge_limit_from_the_car_and_warns_about_tyres(settings):
    settings = dataclasses.replace(settings, lang="de", tz=ZoneInfo("Europe/Berlin"), soc_target=80)
    vehicle = {"charge_limit": 90.0, "tires": {"pressure": {"rl": 2.5}, "warn": ["rl"], "unit": "bar"}}
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}},
                        readings={"soc": [], "soc_last": (T0, 50.0), "range_last": None, "vehicle": vehicle},
                        settings=settings, meta={}, now=T0)
    assert d["status"]["target"] == 90 and d["status"]["target_source"] == "car"
    tip = d["insights"][0]
    assert tip["kind"] == "tires" and "hinten links (2,5 bar)" in tip["text"]
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}},
                        readings={"soc": [], "soc_last": (T0, 50.0), "range_last": None},
                        settings=settings, meta={}, now=T0)
    assert d["status"]["target"] == 80 and d["status"]["target_source"] == "setting"
    assert d["vehicle"] is None


COND = [
    *CAR,
    {"entity_id": "binary_sensor.vorkonditionierung", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "climate_state_is_preconditioning"},
    {"entity_id": "binary_sensor.vorkonditionierung_aktiviert", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "charge_state_preconditioning_enabled"},
    {"entity_id": "climate.kabinenschutz", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "climate_state_cabin_overheat_protection"},
    {"entity_id": "sensor.innen", "platform": "tesla_fleet", "device_id": "car",
     "translation_key": "climate_state_inside_temp"},
]


def test_watcher_shows_preconditioning(settings, db):
    s = dataclasses.replace(settings, ent_soc="sensor.akku")
    ha = StateHA(COND, {"binary_sensor.tesla_status": "on", "binary_sensor.vorkonditionierung": "on",
                        "binary_sensor.vorkonditionierung_aktiviert": "on", "binary_sensor.heizung": "on",
                        "climate.klima": "heat_cool", "climate.kabinenschutz": "cool", "sensor.innen": "14.8",
                        "sensor.fahrmodus": "p"})
    ha.attrs = {"climate.klima": {"temperature": 21}}
    w = Watcher(s, db, ha, sync=None)
    asyncio.run(w.discover_drain(T0))
    car = json.loads(db.kv_get("car_entities"))
    assert car["climate"]["entity"] == "climate.klima" and car["precondition"]["entity"] == "binary_sensor.vorkonditionierung"
    asyncio.run(w._track_car(T0))
    v = carstate.view(carstate.load(db.kv_get("vehicle_state")), T0 + timedelta(minutes=2))
    assert v["conditioning"] == {"battery": True, "cabin": True, "inside_temp": 14.8, "target_temp": 21.0}
    # Auto schläft: HA zeigt noch „an“, aber es läuft nichts mehr
    ha.states["binary_sensor.tesla_status"] = "off"
    asyncio.run(w._track_car(T0 + timedelta(minutes=5)))
    assert "conditioning" not in carstate.view(carstate.load(db.kv_get("vehicle_state")), T0 + timedelta(minutes=6))


def test_conditioning_only_when_parked_and_something_runs():
    base = {"awake": True, "shift": "P", "heater": False, "precondition": False, "climate": False}
    assert carstate.conditioning(base) is None
    assert carstate.conditioning({**base, "heater": True, "climate_target": 21.0}) == {
        "battery": True, "cabin": False, "inside_temp": None, "target_temp": None}
    # Klima per App eingeschaltet: Tesla meldet kein „preconditioning“, trotzdem Vorklimatisieren
    app = carstate.conditioning({**base, "climate": True, "inside_temp": 21.0, "climate_target": 21.0})
    assert app == {"battery": False, "cabin": True, "inside_temp": 21.0, "target_temp": None}   # Ziel erreicht
    assert carstate.conditioning({**base, "climate": True, "present": True}) is None   # jemand sitzt drin
    assert carstate.conditioning({**base, "climate": True, "shift": "D"}) is None     # beim Fahren normal
    assert carstate.conditioning({**base, "precondition": True, "awake": False}) is None
    assert carstate.value("climate", "heat_cool") is True and carstate.value("climate", "off") is False
    assert carstate.value("awake", "asleep") is False and carstate.value("awake", "on") is True
