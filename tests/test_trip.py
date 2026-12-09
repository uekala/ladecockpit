"""Reise-Knopf: Ladelimit 100 % bis nach der Abfahrt (app/trip.py)."""
import asyncio
import dataclasses
import json
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from app import carlimit, config, trip
from app.analytics import build_dashboard

T0 = datetime(2026, 12, 9, 18, tzinfo=UTC)


class _HA:
    configured = True

    def __init__(self, ok=True):
        self.ok, self.calls = ok, []

    async def call_service(self, domain, service, data, timeout=None):
        self.calls.append(data["value"])
        return self.ok


def _settings(settings):
    return dataclasses.replace(settings, lang="de", tz=ZoneInfo("Europe/Berlin"), soc_target=80)


def _car(db, limit, awake=None):
    db.kv_set("car_entities", json.dumps({"charge_limit": {"entity": "number.ladelimit"}}))
    db.kv_set("vehicle_state", json.dumps({"charge_limit": limit, "awake": awake}))


def _read(db, ts, soc=None, odo=None):
    if soc is not None:
        db.add_reading("soc", soc, ts)
    if odo is not None:
        db.add_reading("odometer", odo, ts)


def test_trip_charges_then_departs_and_goes_back(settings, db):
    s = _settings(settings)
    ha = _HA()
    _car(db, 80.0)
    _read(db, T0 - timedelta(hours=1), soc=55, odo=12000)
    assert asyncio.run(trip.start(s, db, ha, T0)) == "set" and ha.calls == [100]
    assert trip.view(s, db, T0)["phase"] == "charging" and trip.view(s, db, T0)["back"] == 80
    _car(db, 100.0)
    # Kurz zum Bäcker, ohne geladen zu haben: die Reise läuft weiter.
    _read(db, T0 + timedelta(hours=1), soc=54, odo=12008)
    assert asyncio.run(trip.tick(s, db, ha, T0 + timedelta(hours=1))) is None and trip.active(db)
    # Über Nacht auf 100 % geladen …
    _read(db, T0 + timedelta(hours=10), soc=100)
    asyncio.run(trip.tick(s, db, ha, T0 + timedelta(hours=10)))
    assert trip.view(s, db, T0)["phase"] == "ready"
    _read(db, T0 + timedelta(hours=12), odo=12010)
    assert asyncio.run(trip.tick(s, db, ha, T0 + timedelta(hours=12))) is None
    # … und losgefahren: zurück auf 80 %.
    _read(db, T0 + timedelta(hours=13), soc=96, odo=12040)
    assert asyncio.run(trip.tick(s, db, ha, T0 + timedelta(hours=13))) == "set"
    assert ha.calls == [100, 80] and not trip.active(db)
    assert json.loads(db.kv_get(trip.LAST_KEY))["reason"] == "departed"
    assert carlimit.applied(db) == 80


def test_trip_without_departure_ends_after_three_days(settings, db):
    s = _settings(settings)
    ha = _HA()
    _car(db, 100.0)                        # stand schon auf 100 %: kein Aufruf
    _read(db, T0 - timedelta(hours=1), soc=99, odo=500)
    assert asyncio.run(trip.start(s, db, ha, T0)) == "unchanged" and ha.calls == []
    assert trip.view(s, db, T0)["phase"] == "ready"
    assert asyncio.run(trip.tick(s, db, ha, T0 + timedelta(days=2))) is None
    assert asyncio.run(trip.tick(s, db, ha, T0 + timedelta(days=3))) == "set" and ha.calls == [80]
    assert json.loads(db.kv_get(trip.LAST_KEY))["reason"] == "expired"


def test_back_to_the_limit_from_before_unless_the_window_goes_to_the_car(settings, db):
    s = _settings(settings)
    ha = _HA()
    _car(db, 70.0)
    asyncio.run(trip.start(s, db, ha, T0))
    _car(db, 100.0)
    assert asyncio.run(trip.stop(s, db, ha, T0)) == "set" and ha.calls == [100, 70]
    db.kv_set(config.WINDOW_KEY, json.dumps({"floor": 15, "target": 75, "floor_winter": 20, "target_winter": 80,
                                             "winter_months": "11-3", "to_car": True}))
    _car(db, 70.0)
    asyncio.run(trip.start(s, db, ha, T0))
    assert trip.view(s, db, T0)["back"] == 80          # Winterlimit
    # Solange die Reise läuft, stellt die Jahreszeit nichts um.
    assert asyncio.run(carlimit.apply(s, db, ha, T0, force=True)) == "trip"


def test_car_out_of_reach_is_caught_up_later(settings, db):
    s = _settings(settings)
    bad, good = _HA(ok=False), _HA()
    _car(db, 80.0)
    assert asyncio.run(trip.start(s, db, bad, T0)) == "failed"
    assert trip.view(s, db, T0)["phase"] == "pending"
    assert asyncio.run(trip.tick(s, db, bad, T0 + timedelta(hours=1))) == "failed"
    assert asyncio.run(trip.tick(s, db, good, T0 + timedelta(hours=2))) is None and good.calls == [100]
    assert trip.view(s, db, T0)["phase"] == "charging"
    _car(db, 100.0)
    assert asyncio.run(trip.stop(s, db, bad, T0 + timedelta(hours=3))) == "failed"
    assert trip.view(s, db, T0)["phase"] == "ending"
    assert asyncio.run(trip.tick(s, db, good, T0 + timedelta(hours=4))) == "set" and good.calls == [100, 80]
    assert not trip.active(db)


def test_never_reached_and_expired_needs_nothing_back(settings, db):
    s = _settings(settings)
    bad = _HA(ok=False)
    _car(db, 80.0)
    asyncio.run(trip.start(s, db, bad, T0))
    assert asyncio.run(trip.tick(s, db, bad, T0 + timedelta(days=3))) == "unchanged"
    assert not trip.active(db) and bad.calls == [100, 100]


def test_no_entity(settings, db):
    assert asyncio.run(trip.start(_settings(settings), db, _HA(), T0)) == "no_entity"
    assert not trip.active(db)


def test_dashboard_shows_the_trip_instead_of_the_limit_tip(settings, db):
    s = dataclasses.replace(_settings(settings), soc_floor=15, soc_target=75, soc_floor_winter=20,
                            soc_target_winter=80)
    view = {"active": True, "target": 100, "back": 80, "since": T0.isoformat(),
            "until": (T0 + timedelta(days=3)).isoformat(), "phase": "ready"}
    readings = {"soc": [], "soc_last": (T0, 100.0), "range_last": None, "vehicle": {"charge_limit": 100.0},
                "trip": view}
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings=readings, settings=s, meta={}, now=T0)
    assert d["status"]["trip"] == view and d["status"]["limit_hint"] is None
    tip = next(i["text"] for i in d["insights"] if i["kind"] == "trip")
    assert "wieder auf 80 %" in tip and "12.12." in tip
    assert not [i for i in d["insights"] if i["kind"] == "limit_season"]
