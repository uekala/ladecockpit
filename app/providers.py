"""Ladungen, die nicht über Tesla laufen: aus der Rechnung eines anderen Anbieters.

Wer mit der Ladekarte oder App eines Ladenetzes lädt (z. B. Electra oder EnBW mobility+), bekommt die Rechnung von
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


_ENBW_IDLE = re.compile(r"blockier|standgeb", re.I)


def _enbw_totals(text: str) -> list[tuple[str, float, float]]:
    """Die Summenzeilen der ersten Seite („Ladeenergie 0,53 € 0,10 € (19%) 0,63 €“) als (Name, netto, brutto)."""
    head = re.search(r"Nettobetrag\s+Umsatzsteuer\s+Bruttobetrag(.*?)Rechnungsendbetrag", text, re.S)
    if not head:
        return []
    cur = r"\s?(?:€|EUR)"
    row = re.compile(rf"^(?P<name>\S.*?)\s+(?P<net>-?[\d.,]+){cur}\s+-?[\d.,]+{cur}\s+\([^)]*%\)\s+(?P<gross>-?[\d.,]+){cur}\s*$",
                     re.M)
    return [(m["name"], _num(m["net"]), _num(m["gross"])) for m in row.finditer(head.group(1))]


def parse_enbw(text: str, tz: tzinfo) -> dict | None:
    """Eine Ladung aus dem Text einer Rechnung von EnBW mobility+, oder None, wenn es keine ist."""
    if not re.search(r"EnBW mobility\+ Rechnung", text, re.I):
        return None
    number = re.search(r"Rechnungs-Nr\.\s*(\d[\d ]*\d)", text)
    if not number:
        raise InvoiceError("EnBW invoice without an invoice number.")
    starts = re.findall(r"Ladestart:\s*(\d{2}\.\d{2}\.\d{4} \d{2}:\d{2}:\d{2})", text)
    if not starts:
        raise InvoiceError("EnBW invoice without a charging session.")
    if len(starts) > 1:
        # Lieber gar nicht als halb: Es würde nur eine Ladung mit dem Betrag aller Ladungen entstehen.
        raise InvoiceError("EnBW invoices with more than one charging session are not supported yet.")
    start = datetime.strptime(starts[0], "%d.%m.%Y %H:%M:%S").replace(tzinfo=tz).astimezone(UTC)
    length = re.search(r"Ladedauer:\s*(\d+):(\d{2}):(\d{2})", text)
    stop = start + timedelta(hours=int(length[1]), minutes=int(length[2]), seconds=int(length[3])) if length else None

    place = re.search(r"^1 \d{2}\.\d{2}\.\d{4} ([^\n]+)\n\s*\d{4,5} ([^\n]+)", text, re.M)
    if not place:
        raise InvoiceError("EnBW invoice without the address of the station.")
    # „1,179 kWh zu 54 ct/kWh“ ist genauer als die gerundete Menge in der Tabelle.
    energy = re.search(r"([\d.,]+)\s?kWh zu ([\d.,]+)\s?(ct|€|EUR)\s?/\s?kWh", text)
    if not energy:
        raise InvoiceError("EnBW invoice without energy in kWh.")
    kwh = _num(energy[1])
    price = _num(energy[2]) / (100 if energy[3] == "ct" else 1)

    rows = [r for r in _enbw_totals(text) if not r[0].startswith("Summe")]
    charging = [r for r in rows if r[0].startswith("Ladeenergie")]
    total = re.search(r"^Rechnungsendbetrag\s+(-?[\d.,]+)\s?(?:€|EUR)\s*$", text, re.M)
    if not charging or not total:
        raise InvoiceError("EnBW invoice without amounts.")
    fees = [r for r in rows if r not in charging]
    evse = re.search(r"Ladepunkt-ID:\s*([A-Z]{2})(\S+)", text)
    ident = number.group(1).replace(" ", "")
    return {
        "session_id": f"enbw-{ident}",
        "provider": "enbw",
        "vin": None,
        "site": f"{place[1].strip()}, {place[2].strip()}",
        "country": evse[1] if evse else None,
        "start_ts": start.isoformat(timespec="seconds"),
        "stop_ts": stop.isoformat(timespec="seconds") if stop else None,
        "unlatch_ts": None,
        "kwh": round(kwh, 3),
        "charge_cost": round(sum(r[2] for r in charging), 2),
        "idle_fee": round(sum((r[2] for r in fees if _ENBW_IDLE.search(r[0])), 0.0), 2),
        "other_fee": round(sum((r[2] for r in fees if not _ENBW_IDLE.search(r[0])), 0.0), 2),
        "total": round(_num(total[1]), 2),
        "currency": "EUR",
        "price": round(price, 4),
        "raw": {"provider": "enbw", "invoiceNumber": ident, "net": round(sum(r[1] for r in rows), 2),
                "evseId": evse[1] + evse[2] if evse else None,
                "fees": [{"feeType": "CHARGING", "uom": "kwh", "usageBase": kwh, "rateBase": price,
                          "totalDue": gross, "netDue": net, "currencyCode": "EUR"} for _, net, gross in charging]
                + [{"feeType": "IDLE" if _ENBW_IDLE.search(label) else "OTHER", "description": label,
                    "totalDue": gross, "netDue": net, "currencyCode": "EUR"} for label, net, gross in fees]},
        "invoice_name": f"{ident}.pdf",
    }


PARSERS = (parse_electra, parse_enbw)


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
