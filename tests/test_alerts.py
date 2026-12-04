"""0.34.0: Standverlust-Alarm."""
import asyncio
import dataclasses
from datetime import UTC, datetime, timedelta

from app import alerts

NOW = datetime(2026, 12, 4, 8, 0, tzinfo=UTC)


def _standby(pct_day=4.0, hours=14.0, sentry=10.0, sleep=3.0, wakes=2, end=NOW - timedelta(hours=1)):
    start = end - timedelta(hours=hours)
    last = {"start": start.isoformat(), "end": end.isoformat(), "hours": hours,
            "pct": round(pct_day * hours / 24, 1), "pct_day": pct_day, "kwh": 2.0}
    recent = {"start": start.isoformat(timespec="seconds"), "end": end.isoformat(timespec="seconds"), "hours": hours,
              "sleep": sleep, "awake": hours - sleep, "sentry": sentry, "climate": 0.0, "cop": 0.0, "heater": 0.0,
              "unknown": 0.0, "awake_only": hours - sleep - sentry, "wakes": wakes}
    parts = [{"key": "sentry", "kw": 0.3}, {"key": "awake", "kw": 0.2}, {"key": "sleep", "kw": 0.015}]
    return {"pct_day": 1.5, "last": last, "drain": {"parts": parts, "recent": [recent]}}


def test_heavy_loss_names_the_main_cause():
    a = alerts.standby_alert(_standby(), 3.0, "de", NOW)
    assert a["cause"] == "sentry" and a["cause_share"] > 0.8
    assert a["text"].startswith("Beim letzten Parken hat dein Tesla 2,3 % Akku in 14 Stunden verloren – 4,0 % am Tag.")
    assert "Wächter-Modus" in a["text"]
    assert alerts.insight(a) == {"kind": "standby_alert", "text": a["text"], "action": {"go": "standby"}}


def test_normal_loss_or_switched_off_gives_nothing():
    assert alerts.standby_alert(_standby(pct_day=1.2), 3.0, "de", NOW) is None
    assert alerts.standby_alert(_standby(), 0, "de", NOW) is None
    assert alerts.standby_alert(None, 3.0, "de", NOW) is None


def test_many_wakes_alert_even_below_the_threshold():
    a = alerts.standby_alert(_standby(pct_day=1.5, sentry=0.0, wakes=11), 3.0, "en", NOW)
    assert "It woke up 11 times." in a["text"] and a["cause"] == "awake"


def test_the_tip_goes_after_three_days():
    old = alerts.standby_alert(_standby(end=NOW - timedelta(days=4)), 3.0, "de", NOW)
    assert old is not None and alerts.insight(old) is None


class FakeHA:
    configured = True

    def __init__(self):
        self.events, self.calls = [], []

    async def fire_event(self, event, data):
        self.events.append((event, data))
        return True

    async def call_service(self, domain, service, data):
        self.calls.append((domain, service, data))


def test_each_stop_is_reported_once(settings, db):
    s = dataclasses.replace(settings, standby_alert_pct=3.0)
    ha = FakeHA()
    data = {"standby": _standby()}

    async def build():
        return data
    alerter = alerts.StandbyAlerter(s, db, ha, build)
    assert asyncio.run(alerter.check(NOW)) is not None
    assert asyncio.run(alerter.check(NOW + timedelta(minutes=15))) is None
    assert [e for e, _ in ha.events] == ["ladecockpit_standby_alert"]
    assert ha.calls[0][2]["notification_id"] == "ladecockpit_standby_alert"
    data["standby"] = _standby(end=NOW - timedelta(days=3))          # alte Standzeit: still merken
    assert asyncio.run(alerter.check(NOW)) is None and len(ha.events) == 1
