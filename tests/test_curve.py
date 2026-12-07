"""0.34.0: Ladekurve je Ladung."""
from datetime import UTC, datetime, timedelta

from fastapi.testclient import TestClient

from app import curve
from app.main import app
from app.watcher import Watcher

T0 = datetime(2026, 12, 4, 18, 0, tzinfo=UTC)
SESSION = {"session_id": "s1", "start_ts": T0.isoformat(), "stop_ts": (T0 + timedelta(minutes=20)).isoformat(), "kwh": 30.0}


def test_curve_from_readings():
    kw = [(T0 - timedelta(hours=2), 50.0)] + [(T0 + timedelta(minutes=m), v) for m, v in
                                             ((0.5, 60.0), (2, 150.0), (8, 140.0), (15, 80.0), (20, 0.0))]
    soc = [(T0 - timedelta(minutes=5), 20.0), (T0 + timedelta(minutes=8), 45.0), (T0 + timedelta(minutes=19), 70.0)]
    c = curve.build(SESSION, kw, soc)
    assert [p["min"] for p in c["points"]] == [0.5, 2.0, 8.0, 15.0, 20.0]          # nur in der Ladung
    assert c["peak_kw"] == 150 and c["avg_kw"] == 108                             # 0 kW zählt nicht
    assert c["start_soc"] == 20 and c["end_soc"] == 70 and c["source"] == "own"


def test_too_few_values_give_no_curve():
    c = curve.build(SESSION, [(T0 + timedelta(minutes=1), 100.0)], [])
    assert c["points"] == [] and c["source"] is None
    assert curve.build({"session_id": "x", "start_ts": T0.isoformat()}, [], [])["points"] == []


def test_watts_and_history_without_unit():
    assert curve.to_kw(11000, "W") == 11.0 and curve.to_kw(11, "kW") == 11
    assert curve.guess_kw([(T0, 120000.0)]) == [(T0, 120.0)]
    assert curve.guess_kw([(T0, 120.0)]) == [(T0, 120.0)]


def test_demo_curve_endpoint():
    client = TestClient(app)
    sid = client.get("/api/dashboard").json()["last_charge"]["id"]
    c = client.get(f"/api/session/{sid}/curve").json()
    assert len(c["points"]) > 10 and c["peak_kw"] >= c["avg_kw"] > 0 and c["source"] == "demo"
    assert client.get("/api/session/nope/curve").status_code == 404


class _Live:
    def __init__(self):
        self.charging = "Charging"
        self.power = 120.0

    def live(self):
        return {"values": {"charge_power": self.power}, "raw": {"charging": self.charging}, "units": {"charge_power": "kW"}}


def test_watcher_stores_the_power_while_charging(settings, db):
    w = Watcher(settings, db, ha=None, sync=None)
    car = _Live()
    w._track_charge_power(car.live(), T0)
    w._track_charge_power(car.live(), T0 + timedelta(seconds=10))          # gleich: nicht nochmal
    car.power = 118.0
    w._track_charge_power(car.live(), T0 + timedelta(seconds=20))
    car.power = 117.5
    w._track_charge_power(car.live(), T0 + timedelta(seconds=80))          # eine Minute um
    car.charging, car.power = "Complete", 0
    w._track_charge_power(car.live(), T0 + timedelta(seconds=90))
    w._track_charge_power(car.live(), T0 + timedelta(seconds=100))         # 0 kW nur einmal
    assert [v for _, v in db.readings_since(curve.KEY, T0)] == [120.0, 118.0, 117.5, 0.0]


def test_demo_curve_for_any_session_id():
    start = datetime(2026, 11, 3, 18, tzinfo=UTC)
    for sid in ("12345", "abzz", "x-"):
        s = {"session_id": sid, "start_ts": start.isoformat(), "stop_ts": (start + timedelta(minutes=30)).isoformat(),
             "kwh": 30.0}
        assert curve.demo(s)["points"]
