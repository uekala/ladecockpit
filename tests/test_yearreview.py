"""0.56.0: Dein Tesla-Jahr."""
import asyncio
import dataclasses
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from app import yearreview

TZ = ZoneInfo("Europe/Berlin")


def session(day: datetime, site: str, kwh: float, total: float, hour: int = 12):
    local = day.replace(hour=hour, tzinfo=TZ)
    return {"_local": local, "site": site, "kwh": kwh, "total": total, "charge_cost": total,
            "start_ts": local.isoformat(), "stop_ts": (local + timedelta(minutes=30)).isoformat()}


def test_which_year_and_tip_time():
    assert yearreview.which_year(datetime(2027, 1, 5, tzinfo=TZ)) == 2026
    assert yearreview.which_year(datetime(2026, 12, 10, tzinfo=TZ)) == 2026
    assert yearreview.tip_time(datetime(2026, 12, 20, tzinfo=TZ))
    assert yearreview.tip_time(datetime(2027, 1, 15, tzinfo=TZ))
    assert not yearreview.tip_time(datetime(2026, 12, 19, tzinfo=TZ))
    assert not yearreview.tip_time(datetime(2027, 1, 16, tzinfo=TZ))


def test_review_numbers():
    sessions = [session(datetime(2026, 3, 2), "Weiterstadt", 40, 16.0),
                session(datetime(2026, 3, 9), "Weiterstadt", 30, 9.0, hour=22),
                session(datetime(2026, 6, 1), "Mainz", 50, 25.0),
                session(datetime(2025, 12, 30), "Alt", 50, 25.0)]           # anderes Jahr
    odo = [(datetime(2026, 3, 1, 8, tzinfo=TZ).astimezone(UTC), 1000.0),
           (datetime(2026, 3, 1, 18, tzinfo=TZ).astimezone(UTC), 1310.0),
           (datetime(2026, 6, 1, 18, tzinfo=TZ).astimezone(UTC), 1500.0)]
    months = [{"key": "2026-03", "distance": 600, "savings": 30.0, "home_kwh": 10, "home_cost": 3.0},
              {"key": "2026-06", "distance": 400, "savings": 20.0}]
    y = yearreview.review(2026, sessions=sessions, months=months, odo=odo, tz=TZ, fuel_consumption=7.0,
                          now_local=datetime(2026, 12, 10, tzinfo=TZ), prev={"cost": 50.0, "distance": 1000})
    assert y["sessions"] == 3 and y["kwh"] == 130 and y["cost"] == 53.0 and y["distance"] == 1000
    assert y["saved"] == 50.0 and y["litres"] == 70 and y["per_100"] == 5.3 and y["per_100_change"] == 6
    assert y["favorite"] == {"site": "Weiterstadt", "sessions": 2} and y["sites"] == 2
    assert y["cheapest"]["site"] == "Weiterstadt" and y["cheapest"]["price"] == 0.3
    assert y["longest_day"] == {"km": 310, "date": "2026-03-01"}
    assert y["top_month"] == {"key": "2026-03", "km": 600}
    assert y["weekday"] == 0 and y["night_pct"] == 33 and not y["complete"]
    text = yearreview.summary("de", y, "km", lambda v: f"{v:.2f} €")
    assert "Dein Tesla-Jahr 2026" in text and "50.00 €" in text and "Weiterstadt (2-mal)" in text
    assert yearreview.review(2026, sessions=sessions[:2], months=months, odo=odo, tz=TZ, fuel_consumption=None,
                             now_local=datetime(2026, 12, 10, tzinfo=TZ)) is None


class FakeHA:
    configured = True

    def __init__(self):
        self.events, self.calls = [], []

    async def fire_event(self, event_type, data):
        self.events.append((event_type, data))
        return True

    async def call_service(self, domain, service, data, timeout=None):
        self.calls.append((domain, service, data))
        return True


def test_notifier_once_on_new_years_eve(settings, db):
    y = {"year": 2026, "sessions": 40, "distance": 12000, "cost": 900.0, "saved": 600.0}

    async def build():
        return {"year_review": y, "year_review_text": "Dein Tesla-Jahr 2026: …"}

    ha = FakeHA()
    s = dataclasses.replace(settings, tz=TZ, lang="de", year_notify=True)
    n = yearreview.YearNotifier(s, db, ha, build)
    assert asyncio.run(n.check(datetime(2026, 12, 30, 18, tzinfo=TZ).astimezone(UTC))) is None
    assert asyncio.run(n.check(datetime(2026, 12, 31, 17, tzinfo=TZ).astimezone(UTC))) is None
    msg = asyncio.run(n.check(datetime(2026, 12, 31, 18, 5, tzinfo=TZ).astimezone(UTC)))
    assert msg["kind"] == "year" and "2026" in msg["title"]
    assert asyncio.run(n.check(datetime(2026, 12, 31, 19, tzinfo=TZ).astimezone(UTC))) is None
    assert len(ha.events) == 1
