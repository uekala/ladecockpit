"""Ladungen aus der Rechnung eines anderen Anbieters (Electra): lesen, speichern, anzeigen, weitergeben."""
import asyncio
import dataclasses
import json
from datetime import UTC, datetime
from zoneinfo import ZoneInfo

import pytest
from fastapi.testclient import TestClient
from fpdf import FPDF

from app import main, networks, providers, stations
from app.config import load
from app.db import DB
from app.export import sessions_csv
from app.sync import SyncService

BERLIN = ZoneInfo("Europe/Berlin")

# Text einer echten Electra-Rechnung, wie pypdf ihn liest (Name und Anschrift ersetzt).
ELECTRA = """Rechnungsnummer
UN20261205-016816
Invoice
Rechnungsdatum 05.12.2026
Invoicing date
Fälligkeitsdatum 05.12.2026
Due date
Anbieter
Provided by
Electra SAS
104 Rue de Richelieu
75002 Paris
Frankreich
DE455989834
help@go-electra.com
Abrechnungsadresse
Billed to
Erika Mustermann
Musterweg 1
12345 Musterstadt
Deutschland
Beschreibung
Description
Gesamtenergie 19 % 1,382 kWh 0,54 €/kWh 0,63 € 0,12 € 0,75 €
Gesamtbetrag (exkl. Steuern)
Total (excl. tax)
0,63 €
MwSt. 19 %
VAT
0,12 €
Gesamtbetrag (inkl. Steuern)
Total (incl. tax)
0,75 €
Gebühr
Charge
05.12.2026 16:40 - 2 Min. 13 Sek.
Willich - Ladepark Willich
Bezahlt
Paid
05.12.2026 16:43
···· ···· ···· 8427
SAS Electra - 104 rue de Richelieu 75002 Paris
https://www.go-electra.com/
"""


def _pdf(text: str) -> bytes:
    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", size=10)
    for line in text.replace("€", "EUR").replace("·", ".").splitlines():
        pdf.cell(0, 5, line.strip() or " ", new_x="LMARGIN", new_y="NEXT")
    return bytes(pdf.output())


def test_reads_an_electra_invoice():
    s = providers.parse(ELECTRA, BERLIN)
    assert s["session_id"] == "electra-UN20261205-016816" and s["provider"] == "electra"
    assert s["site"] == "Willich - Ladepark Willich"
    assert s["start_ts"] == "2026-12-05T15:40:00+00:00"   # 16:40 Ortszeit
    assert s["stop_ts"] == "2026-12-05T15:42:13+00:00"    # 2 Min. 13 Sek.
    assert (s["kwh"], s["price"], s["charge_cost"], s["total"], s["currency"]) == (1.382, 0.54, 0.75, 0.75, "EUR")
    assert s["idle_fee"] == 0.0 and s["other_fee"] == 0.0
    assert s["raw"]["net"] == 0.63


def test_fees_besides_energy_are_kept_apart():
    text = ELECTRA.replace(
        "Gesamtenergie 19 % 1,382 kWh 0,54 €/kWh 0,63 € 0,12 € 0,75 €",
        "Gesamtenergie 19 % 31,5 kWh 0,54 €/kWh 14,29 € 2,72 € 17,01 €\n"
        "Blockiergebühr 19 % 12 min 0,10 €/min 1,01 € 0,19 € 1,20 €\n"
        "Sitzungsgebühr 19 % 1 Stk. 0,50 €/Stk. 0,42 € 0,08 € 0,50 €",
    ).replace("0,75 €\nGebühr", "18,71 €\nGebühr").replace("2 Min. 13 Sek.", "1 Std. 5 Min.")
    s = providers.parse(text, BERLIN)
    assert (s["kwh"], s["charge_cost"], s["idle_fee"], s["other_fee"], s["total"]) == (31.5, 17.01, 1.2, 0.5, 18.71)
    assert s["stop_ts"] == "2026-12-05T16:45:00+00:00"


def test_other_invoices_are_refused():
    with pytest.raises(providers.InvoiceError):
        providers.parse("Tesla Germany GmbH\nRechnungsnummer 4020P0019025690\n", BERLIN)
    with pytest.raises(providers.InvoiceError):
        providers.parse(ELECTRA.replace("Gesamtenergie", "").replace(" kWh", ""), BERLIN)


def test_import_stores_session_and_pdf(tmp_path):
    db = DB(tmp_path / "t.db")
    tesla = {"session_id": "t1", "vin": "VIN", "site": "Bergstadt, Germany", "country": "DE",
             "start_ts": "2026-12-01T10:00:00+00:00", "kwh": 30.0, "charge_cost": 12.0, "total": 12.0,
             "currency": "EUR", "price": 0.4, "invoices": json.dumps([{"id": "inv-1", "name": "4020P1.pdf"}]),
             "raw": "{}"}
    db.upsert_session(tesla, "pushed")
    session, new = providers.import_pdf(db, tmp_path, _pdf(ELECTRA), BERLIN, "2026-11-01T00:00:00+00:00")
    assert new and session["session_id"] == "electra-UN20261205-016816"
    saved = db.session(session["session_id"])
    assert saved["network"] == networks.DIRECT and saved["provider"] == "electra"
    assert saved["push_state"] == "new" and saved["net_total"] == 0.63
    assert saved["list_price"] == 0.54
    assert (tmp_path / "invoices" / "electra-UN20261205-016816.pdf").read_bytes().startswith(b"%PDF")
    # Der Tesla-Abgleich richtet sich weiter nach der neuesten Tesla-Ladung und fragt Tesla nie nach dieser Rechnung.
    assert db.latest_start() == "2026-12-01T10:00:00+00:00"
    assert all(x["provider"] is None for x in db.sessions_to_check("2026-01-01", 10))
    assert all(x["session_id"] != saved["session_id"] for x in db.sessions_without_station("2026-01-01", 10))
    # Dieselbe Rechnung noch einmal: keine zweite Ladung.
    _, again = providers.import_pdf(db, tmp_path, _pdf(ELECTRA), BERLIN, None)
    assert not again and len(db.sessions()) == 2
    # Vor dem ersten Tesla-Abgleich hochgeladen: geht wie dort nicht an Home Assistant.
    later = ELECTRA.replace("UN20261205-016816", "UN20261101-000001").replace("05.12.2026 16:40", "01.11.2026 09:00")
    s2, _ = providers.import_pdf(db, tmp_path, _pdf(later), BERLIN, "2026-11-15T00:00:00+00:00")
    assert db.session(s2["session_id"])["push_state"] == "backfill"

    with pytest.raises(providers.InvoiceError):
        providers.import_pdf(db, tmp_path, b"not a pdf", BERLIN, None)


def test_labels_in_export_and_home_assistant(tmp_path):
    db = DB(tmp_path / "t.db")
    providers.import_pdf(db, tmp_path, _pdf(ELECTRA), BERLIN, None)
    sessions = db.sessions()
    stations.describe(sessions)
    assert sessions[0]["_operator"] == "Electra"
    settings = dataclasses.replace(load(), data_dir=tmp_path, lang="de", locale="de-DE", tz=BERLIN)
    assert ";Electra;" in sessions_csv(db.sessions(), settings)

    class _HA:
        configured = True

        def __init__(self):
            self.events = []

        async def fire_event(self, name, data):
            self.events.append(data)
            return True

    ha = _HA()
    sync = SyncService(settings, db, tesla=None, ha=ha)
    assert asyncio.run(sync.push_pending()) == 1
    event = ha.events[0]
    assert event["network"] == "direct" and event["operator"] == "Electra"
    assert event["text"].startswith("Electra · 1,4 kWh · 0,75")
    assert db.session("electra-UN20261205-016816")["push_state"] == "pushed"


class _IdleSync:
    last_sync = None
    next_sync = None
    last_error = None
    bursting = False

    async def run_forever(self):
        await asyncio.Event().wait()

    async def push_pending(self):
        return 0


def test_upload_endpoint(monkeypatch, tmp_path):
    db = DB(tmp_path / "t.db")
    settings = dataclasses.replace(load(), data_dir=tmp_path, tesla_client_id="id", tesla_client_secret="secret",
                                   app_password="pw", ha_url="", ha_token="", force_demo=False, tz=BERLIN)
    monkeypatch.setattr(main, "settings", settings)
    monkeypatch.setattr(main, "db", db)
    monkeypatch.setattr(main, "sync", _IdleSync())
    with TestClient(main.app) as client:
        client.auth = ("ladecockpit", "pw")
        assert client.post("/api/import/invoice", content=_pdf(ELECTRA)).status_code == 415
        bad = client.post("/api/import/invoice", content=b"junk", headers={"Content-Type": "application/pdf"})
        assert bad.status_code == 400
        r = client.post("/api/import/invoice", content=_pdf(ELECTRA), headers={"Content-Type": "application/pdf"})
        assert r.status_code == 200
        body = r.json()
        assert body["new"] and body["provider"] == "Electra" and body["kwh"] == 1.382 and body["total"] == 0.75
        pdf = client.get(f"/api/invoice/{body['session_id']}")
        assert pdf.status_code == 200 and pdf.content.startswith(b"%PDF")
        assert "electra-2026-12-05-Willich" in pdf.headers["content-disposition"]
        assert client.post("/api/import/invoice", content=_pdf(ELECTRA),
                           headers={"Content-Type": "application/pdf"}).json()["new"] is False
    assert datetime.fromisoformat(db.sessions()[0]["start_ts"]) == datetime(2026, 12, 5, 15, 40, tzinfo=UTC)
