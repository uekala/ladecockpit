import dataclasses
from datetime import UTC, datetime, timedelta

from fastapi.testclient import TestClient

from app import unplug
from app.analytics import build_dashboard
from app.demo import build_demo
from app.vehicle import _until, live_charge, soc_rate
from app.watcher import FAST_POLL_SECONDS, Watcher

NOW = datetime(2026, 10, 27, 14, tzinfo=UTC)


def test_time_to_full_as_timestamp_or_duration():
    at = NOW + timedelta(minutes=25)
    assert _until(at.isoformat(), None, None, NOW) == at
    assert _until("2026-10-27T13:00:00+00:00", None, None, NOW) is None        # already passed
    assert _until("2026-10-27T15:00:00", None, None, NOW) is None              # no time zone: unclear
    assert _until("0.5", 0.5, "h", NOW) == NOW + timedelta(minutes=30)
    assert _until("45", 45.0, "min", NOW) == NOW + timedelta(minutes=45)
    assert _until("1.5", 1.5, None, NOW) == NOW + timedelta(hours=1.5)        # bare number: hours
    assert _until("0", 0.0, "h", NOW) is None
    assert _until("90", 90.0, "h", NOW) is None                                # more than two days: stale
    assert _until("unavailable", None, None, NOW) is None


def test_rate_from_the_rising_battery_level():
    soc = [(NOW - timedelta(minutes=50), 60.0), (NOW - timedelta(minutes=30), 31.0),
           (NOW - timedelta(minutes=20), 40.0), (NOW - timedelta(minutes=10), 49.0)]
    # die Folge beginnt nach dem Abfall: 31 → 58 % in 30 Minuten
    assert soc_rate(soc, 58.0, NOW) == 54.0
    assert soc_rate(soc[-1:], 49.0, NOW) is None                               # nur ein Messwert
    assert soc_rate([(NOW - timedelta(minutes=5), 48.0)], 50.0, NOW) is None   # too short


def charge(**kw):
    base = dict(raw={"charging": "Charging"}, values={}, units={}, charging_value="charging", soc=50.0,
                target=80, soc_readings=[], kwh_pct=None, now=NOW)
    return live_charge(**{**base, **kw})


def test_live_charge():
    assert charge(raw={}) == {"charging": None}
    assert charge(raw={"charging": "unavailable"}) == {"charging": None}
    assert charge(raw={"charging": "complete"}) == {"charging": False}
    c = charge(values={"charge_power": 11000.0}, units={"charge_power": "W"}, kwh_pct=0.75)
    # 30 % × 0.75 kWh at 11 kW ≈ 2 h 03 min
    assert c["charging"] is True and c["power"] == 11.0
    assert c["finish"] == (NOW + timedelta(hours=30 * 0.75 / 11)).isoformat(timespec="seconds")
    at = NOW + timedelta(minutes=40)
    c = charge(raw={"charging": "charging", "time_to_full": at.isoformat()}, values={"charge_power": 104.0}, kwh_pct=0.75)
    assert c["finish"] == at.isoformat(timespec="seconds")                     # the car's own value wins
    c = charge(soc_readings=[(NOW - timedelta(minutes=30), 35.0)])
    assert c["rate"] == 30.0 and c["finish"] == (NOW + timedelta(hours=1)).isoformat(timespec="seconds")
    assert charge(soc=85.0)["finish"] is None                                   # schon über dem Limit


def test_trip_charging_ignores_the_time_from_the_car():
    early = {"charging": "charging", "time_to_full": (NOW + timedelta(minutes=1)).isoformat()}
    kw = dict(raw=early, values={"charge_power": 176.0}, soc=23.0, target=75, kwh_pct=0.75)
    assert charge(**kw)["finish"] == early["time_to_full"]
    c = charge(**kw, trip_charging=True, curve_minutes=lambda power: 24.0 if power == 176.0 else None)
    assert c["finish"] == (NOW + timedelta(minutes=24)).isoformat(timespec="seconds")
    # Kurve reicht nicht bis zum Limit: Leistung und kWh je Prozent
    c = charge(**kw, trip_charging=True, curve_minutes=lambda power: None)
    assert c["finish"] == (NOW + timedelta(hours=52 * 0.75 / 176)).isoformat(timespec="seconds")
    assert charge(**{**kw, "soc": 76.0}, trip_charging=True, curve_minutes=lambda power: 0.0)["finish"] is None


def test_dashboard_uses_the_own_curve_while_trip_charging(settings, monkeypatch):
    bins = [{"from": 20, "to": 80, "min_per_pct": 0.5, "sessions": 3}]
    monkeypatch.setattr(unplug, "profile", lambda *_: {"bins": bins, "fast": 0.5, "knee": None, "sessions": 3})
    early = (NOW + timedelta(minutes=1)).isoformat()
    live = {"available": True, "raw": {"charging": settings.charging_value, "time_to_full": early},
            "values": {"soc": 25.0, "charge_power": 176.0}, "units": {"charge_power": "kW"}}

    def finish(vehicle_state):
        readings = {"soc": [(NOW, 25.0)], "soc_last": (NOW, 25.0), "vehicle": {"charge_limit": 75.0, **vehicle_state}}
        return build_dashboard(sessions=[], live=live, readings=readings, settings=settings, meta={}, now=NOW)["status"]["finish"]

    assert finish({"trip_charging": True}) == (NOW + timedelta(minutes=25)).isoformat(timespec="seconds")
    assert finish({}) == early


def test_demo_charges_and_counts_the_next_stop_from_the_limit(settings):
    d = build_demo(dataclasses.replace(settings, soc_target=80))
    st = d["status"]
    assert st["charging"] is True and st["soc_source"] == "live" and st["power"] == 104.0
    assert st["finish"] and st["rate"]
    assert d["forecast"]["date_label"]


class FakeSync:
    def __init__(self):
        self.bursts = 0

    def trigger_burst(self):
        self.bursts += 1


class FakeHA:
    def __init__(self, state):
        self.state = state

    async def live(self):
        return {"available": True, "values": {}, "raw": {"charging": self.state}, "units": {}}


def test_watcher_polls_faster_while_charging(settings, db):
    import asyncio
    sync = FakeSync()
    w = Watcher(dataclasses.replace(settings, ha_poll_seconds=60, charging_value="charging"), db, FakeHA("charging"), sync)
    assert w.interval() == 60
    asyncio.run(w.poll_once(now=NOW))
    assert w.interval() == FAST_POLL_SECONDS
    w.ha = FakeHA("complete")
    asyncio.run(w.poll_once(now=NOW + timedelta(minutes=1)))
    assert w.interval() == 60 and sync.bursts == 1                              # und nach der Rechnung wird gesucht


def test_old_look_name_still_works():
    from app.main import app
    from app.main import db as app_db
    with TestClient(app) as client:
        app_db.kv_set("ui_look", "modern")                                       # von 0.9 oder 0.10 gespeichert
        assert client.get("/api/dashboard").json()["look"] == "dynamic"
        app_db.kv_set("ui_look", "classic")


def test_refresh_follows_charging():
    from app.vehicle import REFRESH_CHARGING_S, REFRESH_IDLE_S, refresh_seconds
    assert refresh_seconds(True) == REFRESH_CHARGING_S == 10
    assert refresh_seconds(False) == refresh_seconds(None) == REFRESH_IDLE_S == 30
    assert FAST_POLL_SECONDS <= REFRESH_CHARGING_S    # der Server ist beim Laden mindestens so schnell wie die Apps
