"""Ladungen aus der Rechnung eines anderen Anbieters (Electra, EnBW mobility+): lesen, speichern, anzeigen, weitergeben."""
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
Altdorf - Ladepark Altdorf
Bezahlt
Paid
05.12.2026 16:43
···· ···· ···· 8427
SAS Electra - 104 rue de Richelieu 75002 Paris
https://www.go-electra.com/
"""

# Aufbau einer EnBW-mobility+-Rechnung, wie pypdf ihn liest; Kunde, Nummern, Ort und Werte sind erfunden.
ENBW = """EnBW Energie Baden-Württemberg AG · Durlacher Allee 93 · 76131 Karlsruhe
Erika Mustermann
Musterweg 1
12345 Musterstadt
Ihre EnBW mobility+ Rechnung
für Deutschland im Dezember 2026
10. Dezember 2026
Nettobetrag Umsatzsteuer Bruttobetrag
Ladeenergie 10,00 € 1,90 € (19%) 11,90 €
Summe 1 10,00 € 1,90 € 11,90 €
Rechnungsendbetrag 11,90 €
Der Rechnungsendbetrag in Höhe von 11,90 € wird automatisch von dem Konto
IBAN XXXXXXXXXXXXXXXXXX0000 frühestens zum Fälligkeitstag 10.12.2026
1 ggf. gerundet
Rechnungs-Nr. 
100 200 300 400
Abrechnungskonto 
700000000000
EnBW
Energie Baden-Württemberg AG

Ihre Einzelladevorgänge im Detail
Nr Datum Adresse Ladeart Kostenart Menge Einheit Nettobetrag Bruttobetrag
1 10.12.2026 Am Musterpark 2
12345 Musterstadt
DC Energie
Gesamt
23,80 kWh 10,00 €
10,00 €
11,90 €
11,90 €
Ladestart: 10.12.2026 18:20:03 Ladepunkt-ID: DE*EBW*E000000*1
Ladeende: 10.12.2026 18:41:05 Transaktions-ID: DEEBW0000000000000000000000000
Ladedauer: 00:21:02 Ladevorgang über: Ladekarte (XXXX-XXXX-XXXX-0000)
Details: Ladekosten für 23,804 kWh zu 50 ct/kWh = 1190 ct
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
    assert s["site"] == "Altdorf - Ladepark Altdorf"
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


def test_reads_an_enbw_invoice():
    s = providers.parse(ENBW, BERLIN)
    assert s["session_id"] == "enbw-100200300400" and s["provider"] == "enbw"
    assert s["site"] == "Am Musterpark 2, Musterstadt" and s["country"] == "DE"
    assert s["start_ts"] == "2026-12-10T17:20:03+00:00"
    assert s["stop_ts"] == "2026-12-10T17:41:05+00:00"
    assert (s["kwh"], s["price"], s["charge_cost"], s["total"], s["currency"]) == (23.804, 0.5, 11.9, 11.9, "EUR")
    assert s["idle_fee"] == 0.0 and s["other_fee"] == 0.0
    assert s["raw"]["net"] == 10.0 and s["raw"]["evseId"] == "DE*EBW*E000000*1"


def test_enbw_fees_are_kept_apart():
    text = ENBW.replace("Summe 1 10,00 €", "Blockiergebühr 1,01 € 0,19 € (19%) 1,20 €\nSumme 1 11,01 €").replace(
        "Rechnungsendbetrag 11,90 €", "Rechnungsendbetrag 13,10 €")
    s = providers.parse(text, BERLIN)
    assert (s["charge_cost"], s["idle_fee"], s["other_fee"], s["total"]) == (11.9, 1.2, 0.0, 13.1)
    assert s["raw"]["net"] == 11.01


def test_enbw_invoices_it_cannot_read_safely_are_refused():
    detail = ENBW[ENBW.index("Ladestart:"):]
    for text, reason in ((ENBW + detail, "more than one"), (ENBW.replace(detail, ""), "without a charging session"),
                         (ENBW.replace("Ladeenergie", "Grundpreis"), "without amounts")):
        with pytest.raises(providers.InvoiceError, match=reason):
            providers.parse(text, BERLIN)


def test_enbw_pdf_is_stored_once(tmp_path):
    db = DB(tmp_path / "t.db")
    session, new = providers.import_pdf(db, tmp_path, _pdf(ENBW), BERLIN, None)
    _, again = providers.import_pdf(db, tmp_path, _pdf(ENBW), BERLIN, None)
    assert new and not again and len(db.sessions()) == 1
    saved = db.session(session["session_id"])
    assert saved["network"] == networks.DIRECT and saved["net_total"] == 10.0 and saved["list_price"] == 0.5
    sessions = db.sessions()
    stations.describe(sessions)
    assert sessions[0]["_operator"] == "EnBW mobility+"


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
    # Die Beispielrechnung ist vom 05.12.2026: Ohne lange Frist wäre sie ab dem 08.12. zu alt zum Melden.
    settings = dataclasses.replace(load(), data_dir=tmp_path, lang="de", locale="de-DE", tz=BERLIN,
                                   push_max_age_h=24 * 365 * 100)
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
        assert "electra-2026-12-05-Altdorf" in pdf.headers["content-disposition"]
        assert client.post("/api/import/invoice", content=_pdf(ELECTRA),
                           headers={"Content-Type": "application/pdf"}).json()["new"] is False
    assert datetime.fromisoformat(db.sessions()[0]["start_ts"]) == datetime(2026, 12, 5, 15, 40, tzinfo=UTC)


# --- Postfach ----------------------------------------------------------------------------------
def _mail(pdf: bytes | None, sender: str = "no-reply@go-electra.com") -> bytes:
    from email.message import EmailMessage
    msg = EmailMessage()
    msg["From"], msg["To"], msg["Subject"] = sender, "me@example.org", "Ihre Electra-Rechnung"
    msg.set_content("Hallo, Ihre Rechnung finden Sie im Anhang.")
    if pdf:
        msg.add_attachment(pdf, maintype="application", subtype="pdf", filename="UN20261205-016816.pdf")
    return msg.as_bytes()


class _FakeImap:
    """Ein Postfach mit Mails je UID; merkt sich, ob etwas verändert würde."""

    def __init__(self, mails: dict[int, tuple[str, bytes]], validity: str = "7"):
        self.mails = mails
        self.untagged_responses = {"UIDVALIDITY": [validity.encode()]}
        self.readonly = None
        self.searches = []
        self.fetched = []

    def select(self, folder, readonly=False):
        self.readonly = readonly
        return "OK", [b"3"]

    def uid(self, command, *args):
        if command == "SEARCH":
            criteria = list(args[1:])
            self.searches.append(criteria)
            uids = sorted(self.mails)
            if "FROM" in criteria:
                sender = criteria[criteria.index("FROM") + 1].strip('"')
                uids = [u for u in uids if sender in self.mails[u][0]]
            if "UID" in criteria:
                lo = int(criteria[criteria.index("UID") + 1].split(":")[0])
                uids = [u for u in uids if u >= lo] or uids[-1:]  # wie IMAP: „n:*“ liefert mindestens die letzte
            return "OK", [" ".join(map(str, uids)).encode()]
        if command == "FETCH":
            assert args[1] == "(BODY.PEEK[])"  # nie als gelesen markieren
            self.fetched.append(int(args[0]))
            return "OK", [(b"1 (UID x BODY[] {n}", self.mails[int(args[0])][1]), b")"]
        raise AssertionError(command)

    def logout(self):
        pass


def test_mailbox_imports_invoice_mails_once(tmp_path):
    from app import mailbox
    db = DB(tmp_path / "t.db")
    settings = dataclasses.replace(load(), data_dir=tmp_path, tz=BERLIN, imap_host="imap.example.org",
                                   imap_user="me", imap_password="pw")
    imap = _FakeImap({3: ("news@shop.example", _mail(None, "news@shop.example")),
                      5: ("no-reply@go-electra.com", _mail(None)),          # Bestellbestätigung ohne PDF
                      8: ("no-reply@go-electra.com", _mail(_pdf(ELECTRA)))})
    box = mailbox.Mailbox(settings, db, connect=lambda: imap)
    assert box.configured
    new = box.check(datetime(2026, 12, 5, 16, tzinfo=UTC))
    assert [s["session_id"] for s in new] == ["electra-UN20261205-016816"]
    assert imap.readonly is True and imap.fetched == [5, 8]
    assert imap.searches[0][:2] == ["SINCE", "07-Aug-2026"]
    assert db.session("electra-UN20261205-016816")["provider"] == "electra"
    assert box.status()["imported"] == 1 and box.status()["last_check"]

    # Nächster Blick: nur Mails nach der zuletzt gelesenen, die letzte nicht noch einmal.
    assert box.check() == [] and imap.fetched == [5, 8]
    assert imap.searches[-1][:2] == ["UID", "9:*"]
    later = ELECTRA.replace("UN20261205-016816", "UN20261206-000002")
    imap.mails[11] = ("no-reply@go-electra.com", _mail(_pdf(later)))
    assert [s["session_id"] for s in box.check()] == ["electra-UN20261206-000002"]

    # Neue UIDVALIDITY (Postfach neu aufgebaut): wieder nach Datum suchen, nichts doppelt anlegen.
    imap.untagged_responses["UIDVALIDITY"] = [b"99"]
    assert box.check() == [] and imap.searches[-1][0] == "SINCE"
    assert len(db.sessions()) == 2


def test_mailbox_without_invoice_mails_starts_at_the_newest(tmp_path):
    from app import mailbox
    db = DB(tmp_path / "t.db")
    settings = dataclasses.replace(load(), data_dir=tmp_path, tz=BERLIN, imap_host="h", imap_user="u", imap_password="p")
    imap = _FakeImap({41: ("news@shop.example", _mail(None, "news@shop.example"))})
    box = mailbox.Mailbox(settings, db, connect=lambda: imap)
    assert box.check() == []
    assert db.kv_get("mailbox_uid_electra") == "7:41"


def test_mailbox_errors_hide_the_password(tmp_path):
    from app import mailbox
    db = DB(tmp_path / "t.db")
    settings = dataclasses.replace(load(), data_dir=tmp_path, imap_host="h", imap_user="u",
                                   imap_password="geheim123", mailbox_interval_min=5)

    def broken():
        raise OSError("login geheim123 refused")

    box = mailbox.Mailbox(settings, db, connect=broken)

    async def once():
        task = asyncio.create_task(box.run_forever(lambda new: None))
        await asyncio.sleep(0.05)
        task.cancel()

    asyncio.run(once())
    assert box.last_error == "login *** refused"


def test_imported_charge_ends_the_tesla_burst():
    from app import mailbox
    now = datetime(2026, 12, 5, 17, tzinfo=UTC)
    assert mailbox.ended_recently([{"stop_ts": "2026-12-05T15:42:13+00:00"}], now)
    assert not mailbox.ended_recently([{"stop_ts": "2026-11-05T15:42:13+00:00"}], now)
