"""0.35.0: Fahrtenbuch als CSV."""
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from fastapi.testclient import TestClient

from app import logbook
from app.main import app

TZ = ZoneInfo("Europe/Berlin")
T = lambda d, h, m=0: datetime(2026, 11, d, h, m, tzinfo=UTC)  # noqa: E731


def _odo():
    pts, km = [], 1000.0
    for day in (3, 4):
        for h, dist in ((7, 30.0), (16, 32.0)):
            pts.append((T(day, h), km))
            for i in range(1, 5):                     # während der Fahrt alle 10 Minuten ein Wert
                pts.append((T(day, h, i * 10), km + dist * i / 4))
            km += dist
    return pts


def test_trips_with_odometer_and_times():
    rows = logbook.entries(_odo(), *logbook.bounds("2026-11", TZ))
    assert len(rows) == 4
    assert rows[0]["odo_start"] == 1000.0 and rows[0]["odo_end"] == 1030.0 and rows[0]["km"] == 30.0
    text = logbook.csv_text(rows, "de", TZ)
    lines = text.lstrip("﻿").splitlines()
    assert lines[0] == "Datum;Abfahrt;Ankunft;Kilometerstand Abfahrt (km);Kilometerstand Ankunft (km);Strecke (km);Ziel;Zweck;Notiz"
    assert lines[1] == "03.11.2026;08:00;08:40;1000,0;1030,0;30,0;;;"
    assert lines[-1] == "Summe;;;;;124,0;;;"


def test_periods():
    assert logbook.bounds("2026", TZ) == (datetime(2026, 1, 1, tzinfo=TZ), datetime(2027, 1, 1, tzinfo=TZ))
    assert logbook.bounds("2026-12", TZ)[1] == datetime(2027, 1, 1, tzinfo=TZ)
    assert logbook.bounds("2026-13", TZ) is None and logbook.bounds("26", TZ) is None
    assert logbook.entries(_odo(), *logbook.bounds("2026-10", TZ)) == []


def test_single_reading_trip_has_no_departure():
    odo = [(T(5, 6), 2000.0), (T(5, 20), 2100.0)]           # 14 h Funkstille, 100 km
    rows = logbook.entries(odo, *logbook.bounds("2026-11", TZ))
    assert logbook.csv_text(rows, "en", TZ).lstrip("﻿").splitlines()[1].startswith("2026-11-05,,21:00,2000.0,2100.0")


def test_endpoint():
    client = TestClient(app)
    month = (datetime.now(UTC) - timedelta(days=5)).strftime("%Y-%m")
    r = client.get(f"/api/logbook/{month}.csv")
    assert r.status_code == 200 and "attachment" in r.headers["content-disposition"]
    assert client.get("/api/logbook/abc.csv").status_code in (400, 404)
