"""0.51.0: Mehrverbrauch, den die Außentemperatur nicht erklärt."""
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from app import drift

TZ = ZoneInfo("Europe/Berlin")
NOW = datetime(2026, 12, 20, 20, 0, tzinfo=UTC)


def history(extra: float = 0.0):
    """60 Tage je 50 km: Verbrauch 0,18 % pro km bei 20 °C, 0,005 mehr je Grad kälter; die letzten 21 Tage
    `extra` mehr."""
    soc, odo, temp = [], [], []
    level, km = 90.0, 10000.0
    for i in range(60, 0, -1):
        day = (NOW - timedelta(days=i)).replace(hour=8)
        t = 15 - (i % 10)
        per_km = 0.18 + 0.005 * (20 - t) + (extra if i <= 20 else 0.0)
        soc.append((day, level))
        odo.append((day, km))
        temp.append((day + timedelta(hours=2), float(t)))
        km += 50
        level -= per_km * 50
        soc.append((day + timedelta(hours=9), level))
        odo.append((day + timedelta(hours=9), km))
        if level < 40:
            level = 90.0
            soc.append((day + timedelta(hours=10), level))
    return soc, odo, temp


def test_nothing_unusual():
    r = drift.check(*history(), TZ, NOW, kwh_pct=0.75, price=0.40)
    assert r and abs(r["more_pct"]) <= 2 and not r["flag"] and r["days"] == 21


def test_more_than_the_cold_explains():
    r = drift.check(*history(extra=0.03), TZ, NOW, kwh_pct=0.75, price=0.40)
    assert r["flag"] and 10 <= r["more_pct"] <= 16
    assert r["kwh_actual"] > r["kwh_expected"] and r["extra_cost_100"] > 0


def test_too_little_data():
    soc, odo, temp = history()
    assert drift.check(soc[-20:], odo[-20:], temp[-10:], TZ, NOW, 0.75, 0.4) is None
    assert drift.check([], odo, temp, TZ, NOW, 0.75, 0.4) is None
