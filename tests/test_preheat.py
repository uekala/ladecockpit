"""0.50.0: Hat sich das Vorheizen gelohnt?"""
from datetime import UTC, datetime, timedelta

from fastapi.testclient import TestClient

from app import preheat
from app.main import app

NOW = datetime(2026, 12, 20, 12, 0, tzinfo=UTC)


def charge(start: datetime, pace10: float):
    """Eine Ladung 10 → 60 % mit `pace10` Minuten pro 10 %, Akkuwerte alle 5 %."""
    pts, t = [], start
    for soc in range(10, 65, 5):
        pts.append((t, float(soc)))
        t += timedelta(minutes=pace10 / 2)
    s = {"session_id": start.isoformat(), "start_ts": start.isoformat(), "stop_ts": pts[-1][0].isoformat(),
         "kwh": 40.0, "total": 18.0}
    return s, pts


def scenario():
    sessions, soc, heater, temp = [], [], [(NOW - timedelta(days=40), 0.0)], []
    for i in range(6):
        start = NOW - timedelta(days=30 - 4 * i)
        warm = i % 2 == 0
        s, pts = charge(start, 2.5 if warm else 4.0)
        sessions.append(s)
        soc += pts
        temp.append((start - timedelta(minutes=30), 2.0))
        if warm:          # 30 Minuten Akkuheizung vor dem Laden
            heater += [(start - timedelta(minutes=35), 1.0), (start - timedelta(minutes=5), 0.0)]
    return sessions, sorted(soc), sorted(heater), sorted(temp)


def test_heater_hours():
    t0 = NOW
    heat = [(t0 - timedelta(hours=3), 1.0), (t0 - timedelta(minutes=20), 0.0)]
    assert preheat.heater_hours(heat, [p[0] for p in heat], t0) == 40 / 60
    heat = [(t0 - timedelta(minutes=15), 1.0)]
    assert preheat.heater_hours(heat, [p[0] for p in heat], t0) == 0.25


def test_compare_with_and_without():
    sessions, soc, heater, temp = scenario()
    r = preheat.compare(sessions, soc, heater, temp, heater_kw=None, price=0.42, now=NOW)
    assert r["with"]["sessions"] == 3 and r["without"]["sessions"] == 3 and r["cold"]
    assert r["with"]["min_per_10"] == 2.5 and r["without"]["min_per_10"] == 4.0
    assert r["saved_min"] == 4                   # 1,5 min pro 10 % von 20 bis 50 %
    assert r["heat_kwh"] == 2.0 and r["heat_cost"] == 0.84


def test_warm_days_and_no_heater_entity():
    sessions, soc, heater, temp = scenario()
    warm = [(t, 15.0) for t, _ in temp]
    assert preheat.compare(sessions, soc, heater, warm, heater_kw=4, price=0.4, now=NOW) is None
    assert preheat.compare(sessions, soc, [], temp, heater_kw=4, price=0.4, now=NOW) is None


def test_demo_has_preheat_and_tip():
    d = TestClient(app).get("/api/dashboard").json()
    assert d["preheat"]["saved_min"] == 5


def test_short_fast_charge_without_power_does_not_break_the_comparison():
    """Eine Schnellladung unter 3 Minuten (Electra, 1,4 kWh in 2 Min.) hat keine mittlere Leistung."""
    sessions, soc, heater, temp = scenario()
    start = NOW - timedelta(days=2)
    sessions.append({"session_id": "electra-1", "start_ts": start.isoformat(),
                     "stop_ts": (start + timedelta(minutes=2, seconds=13)).isoformat(), "kwh": 1.382, "total": 0.75})
    temp.append((start - timedelta(minutes=10), 4.0))
    r = preheat.compare(sessions, soc, heater, sorted(temp), heater_kw=None, price=0.42, now=NOW)
    assert r["without"]["sessions"] == 4 and r["without"]["avg_kw"] is not None
    only_short = preheat.compare(sessions[-1:], soc, heater, sorted(temp), heater_kw=None, price=0.42, now=NOW)
    assert only_short["without"]["avg_kw"] is None
