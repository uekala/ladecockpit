"""Import external charging invoices from an IMAP mailbox.

The first supported layout is Electra SAS' German/English PDF invoice.
Credentials are read only from environment / Home Assistant add-on options.
"""
from __future__ import annotations

import asyncio
import hashlib
import imaplib
import io
import logging
import re
import sqlite3
from contextlib import suppress
from datetime import datetime
from email import policy
from email.parser import BytesParser
from pathlib import Path

from pypdf import PdfReader

log = logging.getLogger("ladecockpit.mail_invoices")


def _number(value: str) -> float | None:
    value = value.strip().replace(" ", "").replace(".", "").replace(",", ".")
    try:
        return round(float(value), 4)
    except ValueError:
        return None


def parse_electra_pdf(data: bytes) -> dict:
    """Extract the stable accounting fields from an Electra invoice PDF."""
    try:
        text = "\n".join(p.extract_text() or "" for p in PdfReader(io.BytesIO(data)).pages[:3])
    except Exception as exc:
        raise ValueError("PDF could not be read") from exc
    if not text.strip():
        raise ValueError("PDF contains no extractable text")

    def first(pattern: str, flags: int = re.I) -> str | None:
        match = re.search(pattern, text, flags)
        return match.group(1).strip() if match else None

    invoice_no = first(r"\b(UN\d{8}-\d{6})\b")
    if not invoice_no:
        raise ValueError("No Electra invoice number found")
    invoice_date = first(r"(?:Rechnungsdatum|Invoicing date)\s*[:\n]?\s*(\d{2}\.\d{2}\.\d{4})")
    quantity = first(r"(\d+(?:[,.]\d+)?)\s*kWh\b")
    unit_price = first(r"(\d+[,.]\d{2,4})\s*(?:€|EUR)/\s*kWh")
    net = first(r"(?:Gesamtbetrag\s*\(exkl\.\s*Steuern\)|Total\s*\(excl\.\s*tax\))[\s\S]{0,80}?([\d,.]+)\s*(?:€|EUR)")
    gross = first(r"(?:Gesamtbetrag\s*\(inkl\.\s*Steuern\)|Total\s*\(incl\.\s*tax\))[\s\S]{0,80}?([\d,.]+)\s*(?:€|EUR)")
    vat = first(r"(?:MwSt\.?\s*19\s*%|VAT\s*19\s*%)[\s\S]{0,40}?([\d,.]+)\s*(?:€|EUR)")
    date_time = first(r"(\d{2}\.\d{2}\.\d{4}\s+\d{2}:\d{2})\s*-")
    location = None
    if date_time:
        lines = [line.strip() for line in text.splitlines() if line.strip()]
        for i, line in enumerate(lines):
            if date_time in line and i + 1 < len(lines):
                location = lines[i + 1].lstrip("·• ").strip()
                break
    if not all((invoice_date, quantity, unit_price, net, gross)):
        raise ValueError("Electra invoice is missing required amount/date fields")
    return {
        "provider": "Electra",
        "invoice_number": invoice_no,
        "invoice_date": datetime.strptime(invoice_date, "%d.%m.%Y").date().isoformat(),
        "quantity_kwh": _number(quantity),
        "unit_price_gross": _number(unit_price),
        "net_eur": _number(net),
        "vat_eur": _number(vat) if vat else None,
        "gross_eur": _number(gross),
        "charge_started": datetime.strptime(date_time, "%d.%m.%Y %H:%M").isoformat() if date_time else None,
        "location": location,
        "currency": "EUR",
    }


class MailInvoiceImporter:
    def __init__(self, settings, data_dir: Path):
        self.settings = settings
        self.data_dir = data_dir
        self.db_path = data_dir / "ladecockpit.db"
        self.invoice_dir = data_dir / "invoices" / "mail"
        self.invoice_dir.mkdir(parents=True, exist_ok=True)
        with sqlite3.connect(self.db_path) as con:
            con.execute("""CREATE TABLE IF NOT EXISTS mail_invoices (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                provider TEXT NOT NULL, invoice_number TEXT NOT NULL UNIQUE,
                invoice_date TEXT, quantity_kwh REAL, unit_price_gross REAL,
                net_eur REAL, vat_eur REAL, gross_eur REAL, charge_started TEXT,
                location TEXT, currency TEXT NOT NULL DEFAULT 'EUR',
                sha256 TEXT NOT NULL UNIQUE, pdf_path TEXT NOT NULL,
                imported_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            )""")
            con.commit()

    @property
    def configured(self) -> bool:
        return bool(self.settings.mail_imap_host and self.settings.mail_imap_user
                    and self.settings.mail_imap_password)

    async def run_forever(self) -> None:
        while True:
            try:
                if self.configured:
                    count = await asyncio.to_thread(self._poll)
                    if count:
                        log.info("Imported %s external charging invoice(s)", count)
            except asyncio.CancelledError:
                raise
            except Exception:
                log.exception("Mail invoice import failed")
            await asyncio.sleep(self.settings.mail_poll_minutes * 60)

    def _poll(self) -> int:
        count = 0
        client = imaplib.IMAP4_SSL(self.settings.mail_imap_host, self.settings.mail_imap_port, timeout=30)
        try:
            client.login(self.settings.mail_imap_user, self.settings.mail_imap_password)
            status, _ = client.select(self.settings.mail_imap_folder)
            if status != "OK":
                raise RuntimeError("Could not select configured IMAP folder")
            criteria = ["UNSEEN"]
            if self.settings.mail_imap_from:
                criteria.extend(["FROM", self.settings.mail_imap_from])
            status, data = client.search(None, *criteria)
            if status != "OK":
                raise RuntimeError("IMAP search failed")
            for msg_id in (data[0] or b"").split():
                status, fetched = client.fetch(msg_id, "(RFC822)")
                if status != "OK":
                    continue
                raw = next((part[1] for part in fetched if isinstance(part, tuple)), None)
                if not raw:
                    continue
                message = BytesParser(policy=policy.default).parsebytes(raw)
                imported = False
                for part in message.walk():
                    if part.get_content_disposition() != "attachment":
                        continue
                    filename = (part.get_filename() or "").lower()
                    if not filename.endswith(".pdf"):
                        continue
                    payload = part.get_payload(decode=True)
                    if not payload:
                        continue
                    try:
                        parsed = parse_electra_pdf(payload)
                    except ValueError:
                        continue
                    digest = hashlib.sha256(payload).hexdigest()
                    path = self.invoice_dir / f"{digest}.pdf"
                    if not path.exists():
                        path.write_bytes(payload)
                    with sqlite3.connect(self.db_path) as con:
                        con.execute("""INSERT OR IGNORE INTO mail_invoices
                            (provider, invoice_number, invoice_date, quantity_kwh, unit_price_gross,
                             net_eur, vat_eur, gross_eur, charge_started, location, currency,
                             sha256, pdf_path)
                            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                            (parsed["provider"], parsed["invoice_number"], parsed["invoice_date"],
                             parsed["quantity_kwh"], parsed["unit_price_gross"], parsed["net_eur"],
                             parsed["vat_eur"], parsed["gross_eur"], parsed["charge_started"],
                             parsed["location"], parsed["currency"], digest, str(path)))
                        imported = con.total_changes > 0
                        con.commit()
                    if imported:
                        count += 1
                    imported = True
                if imported:
                    client.store(msg_id, "+FLAGS", "\\Seen")
            return count
        finally:
            with suppress(Exception):
                client.logout()


def list_mail_invoices(db_path: Path) -> list[dict]:
    with sqlite3.connect(db_path) as con:
        con.row_factory = sqlite3.Row
        return [dict(row) for row in con.execute(
            "SELECT id, provider, invoice_number, invoice_date, quantity_kwh, unit_price_gross, "
            "net_eur, vat_eur, gross_eur, charge_started, location, currency, imported_at "
            "FROM mail_invoices ORDER BY invoice_date DESC, id DESC"
        )]
