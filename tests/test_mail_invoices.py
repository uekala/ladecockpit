import pytest
from fpdf import FPDF

from app.mail_invoices import parse_electra_pdf


def pdf(*lines):
    doc = FPDF()
    doc.add_page()
    doc.set_font("Helvetica", size=10)
    for line in lines:
        doc.cell(0, 6, line, new_x="LMARGIN", new_y="NEXT")
    return bytes(doc.output())


def test_parse_electra_invoice_fields():
    sample = pdf(
        "Rechnungsnummer UN20261205-016816",
        "Rechnungsdatum 05.12.2026",
        "Gesamtenergie 19 % 1,382 kWh 0,54 EUR/kWh 0,63 EUR 0,12 EUR 0,75 EUR",
        "Gesamtbetrag (exkl. Steuern)",
        "Total (excl. tax)",
        "0,63 EUR",
        "MwSt. 19 %",
        "VAT",
        "0,12 EUR",
        "Gesamtbetrag (inkl. Steuern)",
        "Total (incl. tax)",
        "0,75 EUR",
        "05.12.2026 16:40 - 2 Min. 13 Sek.",
        "Willich - Ladepark Willich",
    )
    result = parse_electra_pdf(sample)
    assert result["invoice_number"] == "UN20261205-016816"
    assert result["invoice_date"] == "2026-12-05"
    assert result["quantity_kwh"] == 1.382
    assert result["unit_price_gross"] == 0.54
    assert result["net_eur"] == 0.63
    assert result["vat_eur"] == 0.12
    assert result["gross_eur"] == 0.75
    assert result["location"] == "Willich - Ladepark Willich"


def test_reject_non_electra_pdf():
    with pytest.raises(ValueError):
        parse_electra_pdf(b"not a pdf")
