"""Ladungen, die nicht über Tesla laufen: aus der Rechnung eines anderen Anbieters.

Wer mit der Ladekarte oder App eines Ladenetzes lädt (z. B. Electra), bekommt die Rechnung von
diesem Anbieter, nicht von Tesla, und die Ladung steht nicht in der Tesla-Ladehistorie. Lädt man
das Rechnungs-PDF hoch, wird daraus eine eigene Ladung mit dem Netz DIRECT: Ort, Beginn, Dauer,
kWh, Preis und Betrag kommen aus der Rechnung, das PDF bleibt wie eine Tesla-Rechnung gespeichert.

Jeder Anbieter hat einen eigenen kleinen Leser für den Text seiner Rechnung. Erkennt keiner die
Rechnung, wird nichts angelegt.
"""
from __future__ import annotations

import json
import re
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta, tzinfo
from pathlib import Path

from . import invoices, networks
from .db import DB

MAX_UPLOAD = 10 * 1024 * 1024  # ein Rechnungs-PDF hat meist unter 100 KB

NAMES = networks.PROVIDERS

_CURRENCIES = {"€": "EUR", "EUR": "EUR", "£": "GBP", "GBP": "GBP", "CHF": "CHF"}
_MONEY = r"(-?[\d.,]+)\s?(€|£|CHF|EUR|GBP)"


class InvoiceError(ValueError):
    """Die Datei ist kein Rechnungs-PDF, das Ladecockpit lesen kann."""


@dataclass
class Line:
    text: str
    quantity: float
    unit: str
    unit_price: float
    net: float
    gross: float


name = networks.provider_name


def _num(text: str) -> float:
    """Zahl aus einer Rechnung: „1,382“ und „1.382“ sind 1,382; „1.234,56“ ist 1234,56."""
    text = text.strip()
    if "," in text:
        text = text.replace(".", "").replace(",", ".")
    return float(text)


def _lines(text: str) -> list[Line]:
    """Rechnungszeilen der Form „Gesamtenergie 19 % 1,382 kWh 0,54 €/kWh 0,63 € 0,12 € 0,75 €“
    (Beschreibung, MwSt.-Satz, Menge mit Einheit, Stückpreis, netto, MwSt., brutto)."""
    cur = r"\s?(?:€|£|CHF|EUR|GBP)"
    pattern = re.compile(
        r"^(?P<text>\S.*?)\s+\d+(?:[.,]\d+)?\s?%\s+(?P<qty>[\d.,]+)\s?(?P<unit>[^\s\d]+)\s+"
        rf"(?P<each>[\d.,]+){cur}\s?/\s?\S+\s+(?P<net>-?[\d.,]+){cur}\s+-?[\d.,]+{cur}\s+(?P<gross>-?[\d.,]+){cur}\s*$",
        re.M)
    out = []
    for m in pattern.finditer(text):
        try:
            out.append(Line(m.group("text").strip(), _num(m.group("qty")), m.group("unit"),
                            _num(m.group("each")), _num(m.group("net")), _num(m.group("gross"))))
        except ValueError:
            continue
    return out


def _after(label: str, text: str) -> re.Match | None:
    """Der erste Betrag nach einer Überschrift (die englische Zeile darunter darf dazwischen stehen)."""
    return re.search("(?:" + label + r")[^\n]*\n(?:[^\n\d]*\n){0,2}?\s*" + _MONEY, text, re.I)


_IDLE = re.compile(r"park|blockier|standgeb|idle|occupation|overstay|minute", re.I)


def parse_electra(text: str, tz: tzinfo) -> dict | None:
    """Eine Ladung aus dem Text einer Electra-Rechnung, oder None, wenn es keine ist."""
    if not re.search(r"Electra SAS|go-electra\.com", text, re.I):
        return None
    number = re.search(r"(?:Rechnungsnummer|Invoice\s*(?:number|no\.?))\s*:?\s*([A-Z]{1,4}\d{6,}[-/]?\d*)", text, re.I)
    if not number:
        raise InvoiceError("Electra invoice without an invoice number.")
    when = re.search(
        r"(\d{2})[./](\d{2})[./](\d{4})\s+(\d{1,2}):(\d{2})\s*-\s*"
        r"(?:(\d+)\s*(?:Std|h)\.?\s*)?(?:(\d+)\s*Min\.?\s*)?(?:(\d+)\s*(?:Sek|s)\.?)?[^\n]*\n\s*([^\n]+)",
        text, re.I)
    if not when:
        raise InvoiceError("Electra invoice without start time and place.")
    day, month, year, hour, minute = (int(when.group(i)) for i in range(1, 6))
    start = datetime(year, month, day, hour, minute, tzinfo=tz).astimezone(UTC)
    seconds = int(when.group(6) or 0) * 3600 + int(when.group(7) or 0) * 60 + int(when.group(8) or 0)
    site = when.group(9).strip()

    lines = _lines(text)
    energy = [x for x in lines if x.unit.lower() == "kwh"]
    if not energy:
        raise InvoiceError("Electra invoice without energy in kWh.")
    kwh = sum(x.quantity for x in energy)
    charge_cost = sum(x.gross for x in energy)
    idle_fee = sum((x.gross for x in lines if x not in energy and _IDLE.search(x.text)), 0.0)
    other_fee = sum((x.gross for x in lines if x not in energy and not _IDLE.search(x.text)), 0.0)
    # Der Preis pro kWh steht auf der Rechnung; aus dem gerundeten Betrag geteilt käme 0,5427 statt 0,54 heraus.
    price = sum(x.quantity * x.unit_price for x in energy) / kwh if kwh else None

    total = _after(r"Gesamtbetrag \(inkl\.|Total \(incl\.", text)
    net = _after(r"Gesamtbetrag \(exkl\.|Total \(excl\.", text)
    currency = _CURRENCIES.get((total or net).group(2), "EUR") if (total or net) else "EUR"
    total_value = _num(total.group(1)) if total else round(charge_cost + idle_fee + other_fee, 2)
    net_value = _num(net.group(1)) if net else sum(x.net for x in lines)

    sid = "electra-" + re.sub(r"[^A-Za-z0-9-]", "", number.group(1))
    return {
        "session_id": sid,
        "provider": "electra",
        "vin": None,
        "site": site,
        "country": None,
        "start_ts": start.isoformat(timespec="seconds"),
        "stop_ts": (start + timedelta(seconds=seconds)).isoformat(timespec="seconds") if seconds else None,
        "unlatch_ts": None,
        "kwh": round(kwh, 3),
        "charge_cost": round(charge_cost, 2),
        "idle_fee": round(idle_fee, 2),
        "other_fee": round(other_fee, 2),
        "total": round(total_value, 2),
        "currency": currency,
        "price": round(price, 4) if price is not None else None,
        # Wie eine Tesla-Rechnung beschrieben, damit Listenpreis und Nettobetrag gleich berechnet werden.
        "raw": {"provider": "electra", "invoiceNumber": number.group(1), "net": round(net_value, 2),
                "fees": [{"feeType": "CHARGING", "uom": "kwh", "usageBase": x.quantity,
                          "rateBase": x.unit_price,
                          "totalDue": x.gross, "netDue": x.net, "currencyCode": currency} for x in energy]
                + [{"feeType": "IDLE" if _IDLE.search(x.text) else "OTHER", "description": x.text,
                    "totalDue": x.gross, "netDue": x.net, "currencyCode": currency}
                   for x in lines if x not in energy]},
        "invoice_name": f"{number.group(1)}.pdf",
    }


PARSERS = (parse_electra,)


def parse(text: str, tz: tzinfo) -> dict:
    """Die Ladung aus dem Text einer Anbieter-Rechnung. InvoiceError, wenn kein Leser sie erkennt."""
    for parser in PARSERS:
        session = parser(text, tz)
        if session:
            return session
    raise InvoiceError("Ladecockpit cannot read this invoice. Supported: " + ", ".join(NAMES.values()) + ".")


def import_pdf(db: DB, data_dir: Path, data: bytes, tz: tzinfo, push_since: str | None) -> tuple[dict, bool]:
    """Ein Rechnungs-PDF lesen, die Ladung speichern und das PDF ablegen. Gibt (Ladung, neu?) zurück.

    Dieselbe Rechnung zweimal hochgeladen ersetzt die Ladung, statt sie doppelt anzulegen. Ladungen
    vor dem ersten Abgleich mit Tesla gehen wie dort nicht an Home Assistant."""
    if not invoices.is_pdf(data):
        raise InvoiceError("This is not a PDF file.")
    session = parse(invoices.pdf_text(data), tz)
    record = {**session, "raw": json.dumps(session["raw"], ensure_ascii=False),
              "invoices": json.dumps([{"id": None, "name": session["invoice_name"], "type": session["provider"]}])}
    backfill = bool(push_since and session["start_ts"] < push_since)
    path = invoices.cache_path(data_dir, session["session_id"])
    tmp = path.with_suffix(".tmp")
    tmp.write_bytes(data)
    tmp.replace(path)
    for old in path.parent.glob(f"{path.stem}.p*.png"):  # Seitenbilder einer älteren Fassung
        old.unlink(missing_ok=True)
    new = db.upsert_session(record, "backfill" if backfill else "new")
    db.set_invoice_network(session["session_id"], networks.DIRECT)
    db.set_station(session["session_id"], {})
    return session, new
