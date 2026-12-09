import asyncio
import dataclasses
from datetime import UTC, datetime, timedelta

from app.watcher import Watcher


class SequenceHA:
    def __init__(self, states):
        self.states = list(states)

    async def live(self):
        soc, charging = self.states.pop(0)
        return {"available": True, "values": {"soc": soc}, "raw": {"charging": charging}, "units": {}}


class FakeSync:
    def __init__(self):
        self.bursts = 0

    def trigger_burst(self):
        self.bursts += 1


def run(settings, db, states):
    sync = FakeSync()
    watcher = Watcher(dataclasses.replace(settings, charging_value="charging"), db, SequenceHA(states), sync)
    start = datetime(2026, 10, 1, 8, tzinfo=UTC)

    async def go():
        for i in range(len(states)):
            await watcher.poll_once(now=start + timedelta(minutes=i))

    asyncio.run(go())
    return sync


def test_end_of_charging_triggers_one_burst(settings, db):
    sync = run(settings, db, [(40, "charging"), (55, "charging"), (70, "complete"), (70, "complete")])
    assert sync.bursts == 1


def test_offline_in_between_still_detected(settings, db):
    sync = run(settings, db, [(40, "charging"), (None, "unavailable"), (70, "stopped")])
    assert sync.bursts == 1


def test_no_burst_without_charging(settings, db):
    sync = run(settings, db, [(60, "disconnected"), (58, "disconnected")])
    assert sync.bursts == 0


def test_readings_only_on_change(settings, db):
    run(settings, db, [(40, "disconnected"), (40, "disconnected"), (39.5, "disconnected"), (38, "disconnected")])
    values = [v for _, v in db.readings_since("soc", datetime(2026, 1, 1, tzinfo=UTC))]
    assert values == [40, 38]


class NotifyHA:
    def __init__(self):
        self.calls = []

    async def call_service(self, domain, service, data):
        self.calls.append((service, data["notification_id"]))
        return True


def test_stuck_tesla_integration_is_reported_once_and_cleared(settings, db):
    from app import watcher as w

    ha = NotifyHA()
    watcher = Watcher(dataclasses.replace(settings, notify_problems=True, car_offline_alert_h=2), db, ha, FakeSync())
    t0 = datetime(2026, 12, 3, 20, tzinfo=UTC)
    stuck = {"soc": "unknown", "range": "unavailable", "odometer": "unknown", "charging": "unknown"}

    async def go():
        await watcher._track_stale(stuck, t0)
        assert w.car_stale_since(db, t0 + timedelta(hours=1)) is None
        await watcher._track_stale(stuck, t0 + timedelta(hours=1))
        assert ha.calls == []                                   # noch keine zwei Stunden
        await watcher._track_stale(stuck, t0 + timedelta(hours=2, minutes=1))
        await watcher._track_stale(stuck, t0 + timedelta(hours=3))
        assert ha.calls == [("create", w.STALE_NOTIFICATION_ID)]  # nur einmal
        assert w.car_stale_since(db, t0 + timedelta(hours=3)) == t0
        await watcher._track_stale({"soc": "48", "range": "unknown"}, t0 + timedelta(hours=4))
        assert ha.calls[-1] == ("dismiss", w.STALE_NOTIFICATION_ID)
        assert w.car_stale_since(db, t0 + timedelta(hours=5)) is None

    asyncio.run(go())


def test_a_sleeping_car_keeps_its_values_and_is_not_stuck(settings, db):
    from app import watcher as w

    watcher = Watcher(settings, db, NotifyHA(), FakeSync())
    t0 = datetime(2026, 12, 3, 20, tzinfo=UTC)
    asyncio.run(watcher._track_stale({"soc": "48", "charging": "unknown"}, t0))
    asyncio.run(watcher._track_stale({"soc": "48", "charging": "unknown"}, t0 + timedelta(hours=5)))
    assert w.car_stale_since(db, t0 + timedelta(hours=5)) is None


class RefreshHA:
    configured = True

    def __init__(self):
        self.calls = []

    async def call_service(self, domain, service, data):
        self.calls.append((domain, service, data["entity_id"]))
        return True


def _live(state, kw=None):
    values = {} if kw is None else {"charge_power": kw}
    return {"available": True, "values": values, "raw": {"charging": state}, "units": {"charge_power": "kW"}}


def test_fast_charging_asks_home_assistant_to_refresh(settings, db):
    s = dataclasses.replace(settings, charging_value="charging", ent_charging="sensor.tesla_ladestatus",
                            charge_refresh_seconds=120)
    ha = RefreshHA()
    watcher = Watcher(s, db, ha, FakeSync())
    t0 = datetime(2026, 12, 5, 15, 54, tzinfo=UTC)

    async def go():
        for i in range(0, 6 * 60, 10):  # sechs Minuten, alle 10 Sekunden
            await watcher._refresh_while_charging(_live("charging", 81), t0 + timedelta(seconds=i))

    asyncio.run(go())
    assert ha.calls == [("homeassistant", "update_entity", "sensor.tesla_ladestatus")] * 3


def test_no_refresh_at_the_wallbox_when_off_or_not_charging(settings, db):
    base = dataclasses.replace(settings, charging_value="charging", ent_charging="sensor.tesla_ladestatus",
                               charge_refresh_seconds=120)
    t0 = datetime(2026, 12, 5, 15, 54, tzinfo=UTC)
    for s, live in ((base, _live("charging", 11)), (base, _live("disconnected", 0)),
                    (dataclasses.replace(base, charge_refresh_seconds=0), _live("charging", 81))):
        ha = RefreshHA()
        assert asyncio.run(Watcher(s, db, ha, FakeSync())._refresh_while_charging(live, t0)) is False
        assert ha.calls == []


def test_refresh_stops_after_two_hours_and_restarts_with_the_next_charge(settings, db):
    s = dataclasses.replace(settings, charging_value="charging", ent_charging="sensor.tesla_ladestatus",
                            charge_refresh_seconds=120)
    ha = RefreshHA()
    watcher = Watcher(s, db, ha, FakeSync())
    t0 = datetime(2026, 12, 5, 12, tzinfo=UTC)

    async def go():
        for minute in range(0, 150, 2):
            await watcher._refresh_while_charging(_live("charging", 0), t0 + timedelta(minutes=minute))
        await watcher._refresh_while_charging(_live("complete", 0), t0 + timedelta(minutes=151))
        await watcher._refresh_while_charging(_live("charging"), t0 + timedelta(minutes=200))

    asyncio.run(go())
    assert len(ha.calls) == 61  # 0..118 min alle 2 Minuten, dann die nächste Ladung


def test_charge_refresh_setting(monkeypatch):
    from app.config import load as load_settings

    for value, expected in (("0", 0), ("30", 60), ("180", 180)):
        monkeypatch.setenv("CHARGE_REFRESH_SECONDS", value)
        assert load_settings().charge_refresh_seconds == expected
    monkeypatch.delenv("CHARGE_REFRESH_SECONDS")
    assert load_settings().charge_refresh_seconds == 120


def test_old_api_calls_are_pruned(db):
    db.log_call("/charging/history", "data", 200)
    db._conn.execute("UPDATE api_calls SET ts='2025-01-01T00:00:00+00:00'")
    db.log_call("/charging/history", "data", 200)
    db.prune_readings(datetime(2025, 6, 1, tzinfo=UTC))
    assert db._conn.execute("SELECT COUNT(*) FROM api_calls").fetchone()[0] == 1


def test_a_car_without_reception_is_shown_calmly_and_reported_only_after_a_day(settings, db):
    from app import watcher as w

    ha = NotifyHA()
    s = dataclasses.replace(settings, notify_problems=True)          # Standard: 24 Stunden
    watcher = Watcher(s, db, ha, FakeSync())
    t0 = datetime(2026, 12, 3, 20, tzinfo=UTC)
    garage = {"soc": "unknown", "range": "unknown", "odometer": "unknown"}

    async def go():
        for hours in (0, 3, 12, 23):
            await watcher._track_stale(garage, t0 + timedelta(hours=hours))
        assert ha.calls == []
        assert w.car_stale_since(db, t0 + timedelta(hours=23)) == t0   # ruhig angezeigt
        assert not w.car_stale_alert(db, s, t0 + timedelta(hours=23))
        await watcher._track_stale(garage, t0 + timedelta(hours=25))
        assert ha.calls == [("create", w.STALE_NOTIFICATION_ID)]
        assert w.car_stale_alert(db, s, t0 + timedelta(hours=25))
        never = dataclasses.replace(s, car_offline_alert_h=0)
        assert not w.car_stale_alert(db, never, t0 + timedelta(days=30))

    asyncio.run(go())
