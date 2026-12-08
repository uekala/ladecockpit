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


def test_gear_gives_exact_departure_and_arrival():
    """Der Kilometerstand kommt nur alle paar Minuten; die Fahrstufe zeigt Abfahrt und Ankunft genau."""
    odo = [(T(6, 7), 3000.0), (T(6, 7, 20), 3010.0), (T(6, 7, 40), 3020.0)]
    shift = [(T(6, 6), 1.0), (T(6, 7, 3), 0.0), (T(6, 7, 15), 1.0), (T(6, 7, 16), 0.0), (T(6, 7, 36), 1.0)]
    rows = logbook.entries(odo, *logbook.bounds("2026-11", TZ), shift)
    assert len(rows) == 1
    assert rows[0]["start"] == T(6, 7, 3) and rows[0]["end"] == T(6, 7, 36)   # kurzer Halt gehört dazu
    line = logbook.csv_text(rows, "de", TZ).lstrip("﻿").splitlines()[1]
    assert line.startswith("06.11.2026;08:03;08:36;3000,0;3020,0;20,0")


def test_single_reading_trip_gets_its_departure_from_the_gear():
    odo = [(T(5, 6), 2000.0), (T(5, 20), 2100.0)]
    shift = [(T(5, 5), 1.0), (T(5, 18, 30), 0.0), (T(5, 19, 58), 1.0)]
    rows = logbook.entries(odo, *logbook.bounds("2026-11", TZ), shift)
    line = logbook.csv_text(rows, "de", TZ).lstrip("﻿").splitlines()[1]
    assert line.startswith("05.11.2026;19:30;20:58;2000,0;2100,0")
