"""0.49.0: Rechtzeitig abstecken – Ladeprofil, Knick, Rückblick, live und Benachrichtigung."""
import asyncio
import dataclasses
from datetime import UTC, datetime, timedelta

from fastapi.testclient import TestClient

from app import unplug
from app.main import app

NOW = datetime(2026, 12, 9, 12, 0, tzinfo=UTC)


def pace(p: float) -> float:
    return next(v for top, v in [(20, 0.5), (55, 0.25), (65, 0.3), (75, 0.6), (85, 0.9), (101, 1.4)] if p < top)


def charge(start: datetime, a: int, b: int, step: int = 2) -> tuple[dict, list[tuple[datetime, float]]]:
    """Eine Ladung von a auf b % mit Akkuwerten alle `step` Prozent nach dem Profil oben."""
    t, soc, pts = start, a, [(start, float(a))]
    while soc < b:
        nxt = min(b, soc + step)
        t += timedelta(minutes=sum(pace(p) for p in range(soc, nxt)))
        soc = nxt
        pts.append((t, float(soc)))
    hours = (t - start).total_seconds() / 3600
    s = {"session_id": start.isoformat(), "start_ts": start.isoformat(), "stop_ts": t.isoformat(),
         "kwh": 0.75 * (b - a), "total": 10.0}
    assert s["kwh"] / hours >= unplug.DC_MIN_KW
    return s, pts


def history(n: int = 5, top: int = 90):
    sessions, soc = [], []
    for i in range(n):
        s, pts = charge(NOW - timedelta(days=3 * (i + 1)), 12, top)
        sessions.append(s)
        soc += pts
    soc.sort()
    return sessions, soc


def test_profile_finds_the_knee():
    sessions, soc = history()
    p = unplug.profile(sessions, soc)
    assert p["sessions"] == 5 and p["fast"] == 0.25
    assert p["knee"] == 65                      # 0.6 ≥ 2 × 0.25, 0.3 bei 55–65 noch nicht
    assert unplug.minutes(p, 20, 30) == 2.5
    assert unplug.minutes(p, 60, 60) == 0.0
    assert unplug.minutes(p, 50, 99) is None     # über dem höchsten bekannten Bereich wird nicht geraten


def test_slow_ac_sessions_and_too_few_sessions_give_no_profile():
    sessions, soc = history(n=2)
    assert unplug.profile(sessions, soc) is None
    ac = [{**s, "kwh": 5.0} for s in history()[0]]          # Ø weit unter 25 kW: Wallbox, kein Schnelllader
    assert unplug.profile(ac, history()[1]) is None


def test_review_counts_time_above_the_knee():
    sessions, soc = history()
    p = unplug.profile(sessions, soc)
    r = unplug.review(sessions, soc, p, NOW)
    assert r["sessions"] == 5 and r["over"] == 5 and r["over_pct"] == 25
    # 65–75 mit 0.6, 75–85 mit 0.9, 85–90 mit 1.4 min je % = 22 min; schnell wären es 25 × 0.25 ≈ 6
    assert r["over_min"] == 22 and r["fast_min"] == 6 and r["extra_min"] == 16
    old = unplug.review(sessions, soc, p, NOW + timedelta(days=200))
    assert old is None


def test_live_before_and_after_the_knee():
    p = unplug.profile(*history())
    lv = unplug.live(p, soc=40, charging=True, power=120.0, target=80, floor=10, route=None, now=NOW)
    assert lv["knee"] == 65 and lv["to_knee_min"] == 7 and not lv["notify"]   # 15 × 0.25 + 10 × 0.3
    assert lv["per_10_after"] == 6
    lv = unplug.live(p, soc=70, charging=True, power=60.0, target=80, floor=10, route=None, now=NOW)
    assert lv["knee_at"] is None and lv["notify"]
    # kurz vor dem Ladelimit lohnt keine Meldung mehr
    assert not unplug.live(p, soc=78, charging=True, power=40.0, target=80, floor=10, route=None, now=NOW)["notify"]
    # an der Wallbox oder ohne Laden nichts
    assert unplug.live(p, soc=40, charging=True, power=11.0, target=80, floor=10, route=None, now=NOW) is None
    assert unplug.live(p, soc=40, charging=False, power=None, target=80, floor=10, route=None, now=NOW) is None


def test_minutes_to_the_limit_only_at_a_fast_charger():
    p = {"bins": [{"from": 20, "to": 25, "min_per_pct": 0.5}, {"from": 25, "to": 80, "min_per_pct": 1.0}]}
    assert unplug.minutes_to(p, 20, 75, 150.0) == 52.5
    assert unplug.minutes_to(p, 20, 90, 150.0) is None        # über dem höchsten bekannten Bereich
    assert unplug.minutes_to(p, 20, 75, 11.0) is None
    assert unplug.minutes_to(None, 20, 75, 150.0) is None


def test_live_with_navigation_destination():
    p = unplug.profile(*history())
    route = {"destination": "Hamburg", "arrival_soc": 5}
    lv = unplug.live(p, soc=40, charging=True, power=120.0, target=80, floor=10, route=route, now=NOW)
    assert lv["need"] == 48 and not lv["enough"] and lv["need_at"] and not lv["notify"]
    lv = unplug.live(p, soc=50, charging=True, power=120.0, target=80, floor=10,
                     route={"destination": "Hamburg", "arrival_soc": 20}, now=NOW)
    assert lv["need"] == 43 and lv["enough"] and lv["notify"]
    msg = unplug.notice(lv, 50, 80, p, "de")
    assert msg["kind"] == "unplug" and "Hamburg" in msg["text"] and "80 %" in msg["text"]


class FakeHA:
    configured = True

    def __init__(self):
        self.events, self.calls = [], []

    async def fire_event(self, event, data):
        self.events.append((event, data))
        return True

    async def call_service(self, domain, service, data):
        self.calls.append((domain, service, data))
        return True


def test_notifier_sends_once_per_charge(settings, db):
    p = unplug.profile(*history())
    lv = unplug.live(p, soc=70, charging=True, power=60.0, target=80, floor=10, route=None, now=NOW)

    async def build():
        return {"unplug": {"profile": p, "live": lv}, "status": {"soc": 70, "target": 80}}

    ha = FakeHA()
    n = unplug.UnplugNotifier(dataclasses.replace(settings, unplug_notify=True), db, ha, build, lambda: True)
    first = asyncio.run(n.check(NOW))
    again = asyncio.run(n.check(NOW + timedelta(minutes=5)))
    later = asyncio.run(n.check(NOW + timedelta(hours=4)))
    assert first and first["knee"] == 65 and again is None and later
    assert [e for e, _ in ha.events] == [unplug.EVENT, unplug.EVENT]
    assert ha.calls[0][2]["notification_id"] == unplug.NOTIFY_ID
    off = unplug.UnplugNotifier(dataclasses.replace(settings, unplug_notify=False), db, FakeHA(), build, lambda: True)
    assert asyncio.run(off.check(NOW + timedelta(hours=9))) is None


def test_dashboard_has_unplug_in_demo():
    d = TestClient(app).get("/api/dashboard").json()
    u = d["unplug"]
    assert u["profile"]["knee"] and u["review"]["over"] and u["live"]["knee"]
    assert d["insights"][0]["kind"] == "unplug_live"
