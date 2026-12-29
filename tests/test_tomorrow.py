"""0.52.0: Reicht es bis morgen?"""
import asyncio
import dataclasses
from datetime import UTC, date, datetime, timedelta
from zoneinfo import ZoneInfo

from app import tomorrow

TZ = ZoneInfo("Europe/Berlin")
NOW = datetime(2026, 12, 9, 19, 30, tzinfo=UTC)          # Mittwoch, 20:30 Ortszeit → morgen Donnerstag


def odometer(weeks: int = 8, thursday_km: float = 80.0):
    pts, km = [], 1000.0
    for i in range(weeks * 7, 0, -1):
        day = (NOW - timedelta(days=i)).astimezone(TZ).replace(hour=8)
        pts.append((day.astimezone(UTC), km))
        km += thursday_km if day.weekday() == 3 else 10.0
        pts.append(((day + timedelta(hours=1)).astimezone(UTC), km))
    return pts


CLIMATE = {"bands": [{"from": 0.0, "to": 10.0, "pct_per_100": 22.0}, {"from": 10.0, "to": 20.0, "pct_per_100": 16.0}]}


def test_weekday_distance_and_low_battery():
    t = tomorrow.check(odo=odometer(), soc=30, floor=20, climate=CLIMATE, fallback_pct_km=0.18,
                       standby_pct_day=1.0, temp=4.0, temp_source="forecast", tz=TZ, now=NOW)
    assert t["date"] == "2026-12-10" and t["km"] == 80 and t["days"] == 8
    assert t["pct"] == 18.6 and t["end_soc"] == 11 and t["low"]          # 80 × 0,22 + 1
    ok = tomorrow.check(odo=odometer(), soc=60, floor=20, climate=CLIMATE, fallback_pct_km=0.18,
                        standby_pct_day=1.0, temp=15.0, temp_source="recent", tz=TZ, now=NOW)
    assert ok["pct"] == 13.8 and not ok["low"]


def _days(km: dict[date, float], start: date, end: date, tz=TZ):
    """Kilometerstand mit ``km`` je Tag, sonst 10 km."""
    pts, odo, d = [], 1000.0, start
    while d < end:
        at = datetime(d.year, d.month, d.day, 8, tzinfo=tz)
        pts.append((at.astimezone(UTC), odo))
        odo += km.get(d, 10.0)
        pts.append(((at + timedelta(hours=1)).astimezone(UTC), odo))
        d += timedelta(days=1)
    return pts


def test_one_long_trip_does_not_count():
    day = date(2026, 12, 10)
    odo = _days({day - timedelta(weeks=2): 700.0}, day - timedelta(weeks=8), day)
    assert tomorrow.weekday_km(odo, TZ, day) == (10.0, 8)


def test_german_holidays_count_like_a_sunday():
    assert [tomorrow.easter(y) for y in (2024, 2025, 2026, 2027, 2038)] == [
        date(2024, 3, 31), date(2025, 4, 20), date(2026, 4, 5), date(2027, 3, 28), date(2038, 4, 25)]
    found = [d for n in range(365) if tomorrow.is_holiday(d := date(2026, 1, 1) + timedelta(days=n))]
    assert found == [date(2026, 1, 1), date(2026, 4, 3), date(2026, 4, 6), date(2026, 5, 1), date(2026, 5, 14),
                     date(2026, 5, 25), date(2026, 10, 3), date(2026, 12, 25), date(2026, 12, 26)]
    day = date(2026, 12, 25)                                  # Freitag: sonst 80 km, sonntags 5 km
    km = {day - timedelta(days=n): {4: 80.0, 6: 5.0}.get((day - timedelta(days=n)).weekday(), 10.0) for n in range(1, 57)}
    odo = _days(km, day - timedelta(days=56), day)
    assert tomorrow.weekday_km(odo, TZ, day) == (5.0, 8)
    vienna = ZoneInfo("Europe/Vienna")
    assert tomorrow.weekday_km(odo, vienna, day) == (80.0, 8)
    # am Freitag darauf ist Neujahr; am 8. Januar fehlen beide Feiertage bei den Freitagen
    later = date(2027, 1, 8)
    odo = _days({d: 80.0 for n in range(1, 57) if (d := later - timedelta(days=n)).weekday() == 4},
                later - timedelta(days=56), later)
    assert tomorrow.weekday_km(odo, TZ, later) == (80.0, 6)


def test_too_little_history():
    assert tomorrow.check(odo=odometer(weeks=2), soc=30, floor=20, climate=None, fallback_pct_km=0.2,
                          standby_pct_day=None, temp=None, temp_source=None, tz=TZ, now=NOW) is None


def test_forecast_temp_for_tomorrow():
    resp = {"weather.home": {"forecast": [
        {"datetime": "2026-12-09T11:00:00+00:00", "temperature": 5, "templow": 1},
        {"datetime": "2026-12-10T11:00:00+00:00", "temperature": 3, "templow": -3}]}}
    assert tomorrow.forecast_temp(resp, "weather.home", TZ, NOW) == 0.0
    assert tomorrow.forecast_temp({}, "weather.home", TZ, NOW) is None


class FakeHA:
    configured = True

    def __init__(self):
        self.events = []

    async def fire_event(self, event, data):
        self.events.append(data)
        return True

    async def call_service(self, *a, **k):
        return True


def test_notifier_once_in_the_evening(settings, db):
    t = tomorrow.check(odo=odometer(), soc=30, floor=20, climate=CLIMATE, fallback_pct_km=0.18,
                       standby_pct_day=1.0, temp=4.0, temp_source="forecast", tz=TZ, now=NOW)

    async def build():
        return {"tomorrow": t, "status": {"charging": False}, "forecast": {"plan": {"text": "Lade morgen nachts in Mainz."}}}

    ha = FakeHA()
    s = dataclasses.replace(settings, tz=TZ, lang="de", tomorrow_notify=True, tomorrow_hour=20)
    n = tomorrow.TomorrowNotifier(s, db, ha, build)
    assert asyncio.run(n.check(NOW - timedelta(hours=2))) is None          # 18:30: noch zu früh
    msg = asyncio.run(n.check(NOW))
    assert msg["kind"] == "tomorrow" and "Do." in msg["text"] and "Mainz" in msg["text"]
    assert asyncio.run(n.check(NOW + timedelta(minutes=20))) is None       # einmal am Tag
    assert len(ha.events) == 1
