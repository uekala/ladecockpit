import io
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from fastapi.testclient import TestClient
from pypdf import PdfReader

from app import yearpdf
from app.main import app

TZ = ZoneInfo("Europe/Berlin")
SESSIONS = [
    {"session_id": "1", "vin": "TESTVIN0000000001", "start_ts": "2026-01-10T10:00:00+00:00",
     "kwh": 40.0, "total": 20.0, "net_total": 16.81, "credit": 0.0},
    {"session_id": "2", "vin": "TESTVIN0000000001", "start_ts": "2026-01-20T10:00:00+00:00",
     "kwh": 10.5, "total": 5.25, "net_total": 4.41, "credit": 2.0},
    {"session_id": "3", "vin": "TESTVIN0000000001", "start_ts": "2026-03-05T10:00:00+00:00", "network": "multipass",
     "kwh": 20.0, "total": 11.8, "net_total": 9.92, "credit": 0.0},
    # Silvester 23:30 UTC ist in Berlin schon Januar: Es gehört zu 2027.
    {"session_id": "4", "vin": "TESTVIN0000000001", "start_ts": "2026-12-31T23:30:00+00:00",
     "kwh": 30.0, "total": 15.0, "net_total": 12.61, "credit": 0.0},
    {"session_id": "5", "vin": "TESTVIN0000000001", "start_ts": "2025-06-01T10:00:00+00:00",
     "kwh": 99.0, "total": 50.0, "net_total": 42.02, "credit": 0.0},
    # Noch nicht abgerechnet: keine Summe, also in keinem Bericht.
    {"session_id": "6", "vin": "TESTVIN0000000001", "start_ts": "2026-04-01T10:00:00+00:00", "kwh": 5.0, "total": None},
]


def test_years_and_month_rows():
    assert yearpdf.years(SESSIONS, TZ) == [2027, 2026, 2025]
    rows = yearpdf.month_rows(2026, SESSIONS, TZ)
    assert [r["key"] for r in rows] == ["2026-01", "2026-03"]
    january = rows[0]
    assert january["sessions"] == 2 and january["kwh"] == 50.5
    assert january["gross"] == 25.25 and january["net"] == 21.22 and january["vat"] == 4.03
    assert january["credit"] == 2.0
    assert rows[1]["multipass_sessions"] == 1 and rows[1]["multipass_cost"] == 11.8


def test_month_without_net_leaves_net_and_vat_open():
    sessions = [*SESSIONS, {"session_id": "7", "start_ts": "2026-03-06T10:00:00+00:00",
                            "kwh": 1.0, "total": 1.0, "net_total": None}]
    march = yearpdf.month_rows(2026, sessions, TZ)[1]
    assert march["net"] is None and march["vat"] is None and march["gross"] == 12.8
    text = PdfReader(io.BytesIO(yearpdf.cover(2026, sessions, lang="de", tz=TZ, currency="EUR"))).pages[0].extract_text()
    assert "noch keine Abrechnung" in text


def test_cover_de():
    data = yearpdf.cover(2026, SESSIONS, lang="de", tz=TZ, currency="EUR", home={"kwh": 420.0, "cost": 130.2},
                         now=datetime(2027, 1, 2, tzinfo=UTC))
    pages = PdfReader(io.BytesIO(data)).pages
    assert len(pages) == 1
    text = pages[0].extract_text()
    for needle in ("Ladekosten 2026", "02.01.2027", "TESTVIN0000000001", "Januar", "März", "Summe",
                   "70,5", "37,05 EUR", "31,14 EUR", "5,91 EUR", "2,00 EUR",
                   "Davon MultiPass (fremde Ladenetze): 1 Ladung, 11,80 EUR",
                   "Laden zu Hause (Wallbox-Zähler, kein Beleg): 420,0 kWh, 130,20 EUR", "Monatsberichten"):
        assert needle in text, needle
    assert "Dezember" not in text and "99,0" not in text


def test_cover_en():
    text = PdfReader(io.BytesIO(yearpdf.cover(2026, SESSIONS, lang="en", tz=TZ, currency="EUR"))).pages[0].extract_text()
    for needle in ("Charging costs 2026", "January", "March", "Total", "Gross", "month reports"):
        assert needle in text, needle


def test_year_endpoints_in_demo():
    with TestClient(app) as client:
        d = client.get("/api/dashboard").json()
        assert d["years"] and d["years"] == sorted(d["years"], reverse=True)
        year = d["years"][0]
        pdf = client.get(f"/api/year/{year}.pdf")
        assert pdf.status_code == 200 and pdf.content.startswith(b"%PDF-")
        assert f"-{year}.pdf" in pdf.headers["content-disposition"]
        assert client.get(f"/api/year/{year}/pages").json()["pages"] == 1
        assert client.get(f"/api/year/{year}/page/1.png").headers["content-type"] == "image/png"
        assert client.get(f"/api/year/{year}/page/2.png").status_code == 404
        assert client.get("/api/year/1999.pdf").status_code == 400
        assert client.get("/api/year/2001.pdf").status_code == 404
        assert client.get("/api/year/abc.pdf").status_code == 422


def _odometer(first: datetime, last: datetime, km_per_day: float, start_km: float = 20000.0):
    """Ein Kilometerstand je Stunde, gefahren wird um 8 Uhr UTC."""
    out, km, t = [], start_km, first
    while t <= last:
        if t.hour == 8:
            km += km_per_day
        out.append((t, km))
        t += timedelta(hours=1)
    return out


# Das ganze Jahr 2026 lang Kilometerstände, schon ab Dezember 2025: 50 km am Tag bis Ende April.
ODO = _odometer(datetime(2025, 12, 1, tzinfo=UTC), datetime(2026, 4, 30, 23, tzinfo=UTC), 50.0)
HOME = [(datetime(2026, 2, 7, 10, tzinfo=UTC), 20.0, 6.0), (datetime(2026, 2, 14, 10, tzinfo=UTC), 20.0, 6.0)]


def test_month_rows_with_distance():
    rows = {r["key"]: r for r in yearpdf.month_rows(2026, SESSIONS, TZ, ODO, HOME)}
    # Gefahren wurde auch im Februar und April, ohne Rechnung: diese Monate stehen jetzt mit drin.
    assert list(rows) == ["2026-01", "2026-02", "2026-03", "2026-04"]
    # Januar: erster Stand 1.1. 00:00 Berlin, letzter 31.1. 22:00 UTC – 31 Fahrten zu 50 km.
    assert rows["2026-01"]["distance"] == 1550
    assert rows["2026-01"]["per_100"] == round(25.25 / 1550 * 100, 2)
    assert rows["2026-01"]["kwh_per_100"] == round(50.5 / 1550 * 100, 1)
    feb = rows["2026-02"]
    assert feb["sessions"] == 0 and feb["gross"] == 0.0 and feb["distance"] == 1400
    assert feb["per_100"] == round(12.0 / 1400 * 100, 2)          # nur Laden zu Hause
    assert yearpdf.month_rows(2026, SESSIONS, TZ) == [r for r in yearpdf.month_rows(2026, SESSIONS, TZ)
                                                     if r["sessions"]]   # ohne Kilometerstand wie bisher


def test_distance_summary_whole_year():
    rows = yearpdf.month_rows(2026, SESSIONS, TZ, ODO, HOME)
    summary = yearpdf.distance_summary(2026, rows, SESSIONS, TZ, ODO, HOME)
    assert summary["distance"] == sum(r["distance"] for r in rows) == 1550 + 1400 + 1550 + 1500
    assert summary["since"] is None
    # Alles Laden des Jahres: die Bruttosumme der Rechnungen plus das Laden zu Hause.
    assert summary["cost"] == 37.05 + 12.0 and summary["kwh"] == 70.5 + 40.0 and summary["home"] == "priced"
    assert summary["per_100"] == round(49.05 / 6000 * 100, 2) and summary["kwh_per_100"] == round(110.5 / 6000 * 100, 1)


# Ladecockpit hat erst ab dem 15.3. Kilometerstände (neu eingerichtet oder ältere gelöscht).
ODO_LATE = [p for p in ODO if p[0] >= datetime(2026, 3, 15, tzinfo=UTC)]
APRIL = {"session_id": "8", "vin": "TESTVIN0000000001", "start_ts": "2026-04-10T10:00:00+00:00",
         "kwh": 30.0, "total": 12.0, "net_total": 10.08, "credit": 0.0}


def test_distance_summary_starts_later():
    sessions = [*SESSIONS, APRIL]
    rows = yearpdf.month_rows(2026, sessions, TZ, ODO_LATE)
    assert [r["key"] for r in rows] == ["2026-01", "2026-03", "2026-04"]
    assert rows[0]["distance"] is None
    summary = yearpdf.distance_summary(2026, rows, sessions, TZ, ODO_LATE)
    assert summary["since"] == datetime(2026, 3, 15, tzinfo=UTC)
    assert summary["distance"] == 850 + 1500
    # Die Ladungen vom Januar und vom 5.3. zählen nicht, sie liegen vor dem ersten Stand.
    assert summary["cost"] == 12.0 and summary["per_100"] == round(12.0 / 2350 * 100, 2)
    assert summary["home"] is None
    # Ohne Ladung nach dem ersten Stand gibt es nur die Strecke.
    only = yearpdf.distance_summary(2026, rows, SESSIONS, TZ, ODO_LATE)
    assert only["distance"] == 2350 and only["per_100"] is None


def test_cover_with_distance_de():
    data = yearpdf.cover(2026, SESSIONS, lang="de", tz=TZ, currency="EUR", home={"kwh": 40.0, "cost": 12.0},
                         odometer=ODO, home_steps=HOME, unit="km", now=datetime(2027, 1, 2, tzinfo=UTC))
    text = PdfReader(io.BytesIO(data)).pages[0].extract_text()
    for needle in ("/100 km", "Februar", "1.550", "6.000", "Gefahrene Strecke: 6.000 km", "0,82 EUR pro 100 km",
                   "1,8 kWh pro 100 km", "Laut Kilometerstand. Pro 100 km zählt alles Laden in dieser Zeit: "
                   "49,05 EUR für 110,5 kWh (Rechnungen und Laden zu Hause)."):
        assert needle in text, needle


def test_cover_with_distance_since_en():
    text = PdfReader(io.BytesIO(yearpdf.cover(2026, [*SESSIONS, APRIL], lang="en", tz=TZ, currency="EUR",
                                              odometer=ODO_LATE, unit="mi"))).pages[0].extract_text()
    for needle in ("/100 mi", "Distance driven since 2026-03-15:", "per 100 mi", "no older odometer readings",
                   "counts all charging from that day", "(invoices)."):
        assert needle in text, needle


def test_cover_without_odometer_keeps_the_old_table():
    text = PdfReader(io.BytesIO(yearpdf.cover(2026, SESSIONS, lang="de", tz=TZ, currency="EUR",
                                              odometer=[]))).pages[0].extract_text()
    assert "/100 km" not in text and "Gefahrene Strecke" not in text


def test_year_pdf_in_demo_shows_distance():
    with TestClient(app) as client:
        year = client.get("/api/dashboard").json()["years"][0]
        text = PdfReader(io.BytesIO(client.get(f"/api/year/{year}.pdf").content)).pages[0].extract_text()
        assert "Distance driven since" in text and "per 100 km" in text


def test_cover_distance_without_charging_after_first_reading():
    text = PdfReader(io.BytesIO(yearpdf.cover(2026, SESSIONS, lang="de", tz=TZ, currency="EUR",
                                              odometer=ODO_LATE))).pages[0].extract_text()
    assert "Gefahrene Strecke seit 15.03.2026: 2.350 km" in text
    assert "Laut Kilometerstand; ältere Kilometerstände hat Ladecockpit nicht." in text
    assert "pro 100 km" not in text
