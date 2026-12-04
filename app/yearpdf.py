"""Eine Seite je Jahr für das Finanzamt oder einen Arbeitgeber: eine Zeile je Monat mit Ladungen, kWh,
netto, MwSt., brutto und Gutschriften, dazu die Summen des Jahres. Mit Kilometerstand auch die gefahrene
Strecke und was 100 km gekostet haben. Die Rechnungen selbst stehen in den Monatsberichten."""
from __future__ import annotations

from datetime import datetime, timedelta

from fpdf import FPDF

from . import analytics, i18n
from .monthpdf import _latin

TEXT = {
    "de": {
        "title": "Ladekosten {year}", "created": "Erstellt am {date} mit Ladecockpit aus den Tesla-Rechnungen.",
        "vehicle": "Fahrzeug (VIN): {vin}", "month": "Monat", "sessions": "Ladungen", "kwh": "kWh",
        "net": "Netto", "vat": "MwSt.", "gross": "Brutto", "credit": "Gutschrift", "total": "Summe",
        "multipass": "Davon MultiPass (fremde Ladenetze): {n} Ladungen, {cost}",
        "multipass_one": "Davon MultiPass (fremde Ladenetze): 1 Ladung, {cost}",
        "home": "Laden zu Hause (Wallbox-Zähler, kein Beleg): {kwh} kWh, {cost}",
        "home_kwh": "Laden zu Hause (Wallbox-Zähler, kein Beleg): {kwh} kWh",
        "notes": "Beträge laut Teslas Rechnungen. Tesla-Gutschriften sind im Bruttobetrag bereits abgezogen. "
        "Netto und MwSt. stammen aus Teslas Abrechnung. Die Rechnungen selbst hängen an den Monatsberichten.",
        "no_net": "Für mindestens eine Ladung liegt noch keine Abrechnung mit Netto und MwSt. vor; "
        "diese Spalten bleiben für den Monat und die Summe leer.",
        "per_100_head": "/100 {unit}",
        "distance": "Gefahrene Strecke: {dist} {unit}", "distance_since": "Gefahrene Strecke seit {date}: {dist} {unit}",
        "per_100": " · {cost} pro 100 {unit} · {kwh} kWh pro 100 {unit}",
        "basis": "Laut Kilometerstand. Pro 100 {unit} zählt alles Laden in dieser Zeit: {cost} für {kwh} kWh",
        "basis_since": "Laut Kilometerstand; ältere Kilometerstände hat Ladecockpit nicht. "
        "Pro 100 {unit} zählt alles Laden ab diesem Tag: {cost} für {kwh} kWh",
        "basis_plain": "Laut Kilometerstand.",
        "basis_plain_since": "Laut Kilometerstand; ältere Kilometerstände hat Ladecockpit nicht.",
        "with_invoices": " (Rechnungen).", "with_home": " (Rechnungen und Laden zu Hause).",
        "with_home_kwh": " (Rechnungen und Laden zu Hause; für das Laden zu Hause fehlt der Strompreis).",
    },
    "en": {
        "title": "Charging costs {year}", "created": "Created on {date} with Ladecockpit from the Tesla invoices.",
        "vehicle": "Vehicle (VIN): {vin}", "month": "Month", "sessions": "Sessions", "kwh": "kWh",
        "net": "Net", "vat": "VAT", "gross": "Gross", "credit": "Credit", "total": "Total",
        "multipass": "Of which MultiPass (third-party networks): {n} sessions, {cost}",
        "multipass_one": "Of which MultiPass (third-party networks): 1 session, {cost}",
        "home": "Charging at home (wallbox meter, no receipt): {kwh} kWh, {cost}",
        "home_kwh": "Charging at home (wallbox meter, no receipt): {kwh} kWh",
        "notes": "Amounts as in Tesla's invoices. Tesla credits are already deducted from the gross amount. "
        "Net and VAT come from Tesla's billing. The invoices themselves are attached to the month reports.",
        "no_net": "At least one session has no billing with net and VAT yet; "
        "those columns stay empty for that month and the total.",
        "per_100_head": "/100 {unit}",
        "distance": "Distance driven: {dist} {unit}", "distance_since": "Distance driven since {date}: {dist} {unit}",
        "per_100": " · {cost} per 100 {unit} · {kwh} kWh per 100 {unit}",
        "basis": "Per odometer. Per 100 {unit} counts all charging in this period: {cost} for {kwh} kWh",
        "basis_since": "Per odometer; Ladecockpit has no older odometer readings. "
        "Per 100 {unit} counts all charging from that day: {cost} for {kwh} kWh",
        "basis_plain": "Per odometer.",
        "basis_plain_since": "Per odometer; Ladecockpit has no older odometer readings.",
        "with_invoices": " (invoices).", "with_home": " (invoices and charging at home).",
        "with_home_kwh": " (invoices and charging at home; there is no electricity price for charging at home).",
    },
}


def _t(lang: str, key: str, **kw) -> str:
    return (TEXT.get(lang) or TEXT["en"])[key].format(**kw)


def in_year(session: dict, year: int, tz) -> bool:
    """Whether a billed session started in this year (local time)."""
    if not session.get("start_ts") or session.get("total") is None:
        return False
    return datetime.fromisoformat(session["start_ts"]).astimezone(tz).year == year


def years(sessions: list[dict], tz) -> list[int]:
    """Years with billed sessions, newest first."""
    found = {datetime.fromisoformat(s["start_ts"]).astimezone(tz).year
             for s in sessions if s.get("start_ts") and s.get("total") is not None}
    return sorted(found, reverse=True)


def _local(session: dict, tz) -> datetime:
    return datetime.fromisoformat(session["start_ts"]).astimezone(tz)


def _year_bounds(year: int, tz) -> tuple[datetime, datetime]:
    return datetime(year, 1, 1, tzinfo=tz), datetime(year + 1, 1, 1, tzinfo=tz)


def month_rows(year: int, sessions: list[dict], tz, odometer: list[tuple[datetime, float]] | None = None,
               home: list | None = None) -> list[dict]:
    """Summen je Monat des Jahres, nur Monate mit Ladungen oder gefahrener Strecke. net und vat sind None für
    einen Monat, in dem eine Ladung noch keinen Nettobetrag hat. Mit Kilometerständen (odometer) kommen
    distance, per_100 und kwh_per_100 dazu, gerechnet wie im Dashboard (Rechnungen plus Laden zu Hause)."""
    rows: dict[int, dict] = {}

    def row_for(month: int) -> dict:
        return rows.setdefault(month, {"key": f"{year}-{month:02d}", "sessions": 0, "kwh": 0.0, "net": 0.0,
                                       "vat": 0.0, "gross": 0.0, "credit": 0.0, "complete": True,
                                       "multipass_sessions": 0, "multipass_cost": 0.0,
                                       "distance": None, "per_100": None, "kwh_per_100": None})

    billed = [s for s in sessions if in_year(s, year, tz)]
    for s in billed:
        row = row_for(_local(s, tz).month)
        gross, net = s["total"], s.get("net_total")
        row["sessions"] += 1
        row["kwh"] += s.get("kwh") or 0.0
        row["gross"] += gross
        row["credit"] += s.get("credit") or 0.0
        if net is None:
            row["complete"] = False
        else:
            row["net"] += net
            row["vat"] += round(gross - net, 2)
        if s.get("network") == "multipass":
            row["multipass_sessions"] += 1
            row["multipass_cost"] += gross
    if odometer:
        items = [{"_local": _local(s, tz), "total": s["total"], "kwh": s.get("kwh") or 0.0} for s in billed]
        for month in range(1, 13):
            start, end = analytics._month_bounds(f"{year}-{month:02d}", tz)
            d = analytics._distance([p for p in odometer if start <= p[0] < end],
                                    [x for x in items if start <= x["_local"] < end], home)
            if d["distance"] and d["distance"] > 0:
                row_for(month).update(distance=d["distance"], per_100=d["per_100"], kwh_per_100=d["kwh_per_100"])
    out = []
    for month in sorted(rows):
        row = rows[month]
        complete = row.pop("complete")
        for field in ("kwh", "net", "vat", "gross", "credit", "multipass_cost"):
            row[field] = round(row[field], 2)
        if not complete:
            row["net"] = row["vat"] = None
        out.append(row)
    return out


def distance_summary(year: int, rows: list[dict], sessions: list[dict], tz,
                     odometer: list[tuple[datetime, float]], home: list | None = None) -> dict | None:
    """Strecke des Jahres (Summe der Monate) und was 100 km gekostet haben: alles Laden des Jahres, geteilt
    durch die Strecke. Beginnen die Kilometerstände erst im Laufe des Jahres (Ladecockpit neu eingerichtet
    oder ältere Stände nach gut einem Jahr gelöscht), zählt das Laden erst ab dem ersten Stand (since)."""
    dist = sum(r.get("distance") or 0 for r in rows)
    start, end = _year_bounds(year, tz)
    odo = [p for p in odometer if start <= p[0] < end]
    if not dist or not odo:
        return None
    partial = not any(p[0] < start for p in odometer) and odo[0][0] - start > timedelta(days=1)
    since = odo[0][0] if partial else start
    billed = [s for s in sessions if in_year(s, year, tz) and _local(s, tz) >= since]
    at_home = analytics._home_sum(home or [], since, end)
    cost = sum(s["total"] for s in billed) + (at_home["cost"] or 0.0)
    kwh = sum(s.get("kwh") or 0.0 for s in billed) + at_home["kwh"]
    out = {"distance": dist, "since": since if partial else None, "cost": round(cost, 2), "kwh": round(kwh, 1),
           "home": "priced" if at_home["cost"] is not None else ("kwh" if at_home["kwh"] else None),
           "per_100": None, "kwh_per_100": None}
    if dist >= 50 and (billed or at_home["kwh"]):
        out["per_100"] = round(cost / dist * 100, 2)
        out["kwh_per_100"] = round(kwh / dist * 100, 1)
    return out


def cover(year: int, sessions: list[dict], *, lang: str, tz, currency: str,
          home: dict | None = None, odometer: list[tuple[datetime, float]] | None = None,
          home_steps: list | None = None, unit: str = "km", now: datetime | None = None) -> bytes:
    """home: Summe des Ladens zu Hause im Jahr (kWh, Kosten); home_steps: die einzelnen Schritte dazu,
    damit die Kosten pro 100 km das Laden zu Hause enthalten."""
    money = lambda v: "" if v is None else i18n.money(lang, v, currency)  # noqa: E731
    num = lambda v, d=1: "" if v is None else i18n.num(lang, v, d)  # noqa: E731
    rows = month_rows(year, sessions, tz, odometer, home_steps)
    summary = distance_summary(year, rows, sessions, tz, odometer, home_steps) if odometer else None
    pdf = FPDF(orientation="P", unit="mm", format="A4")
    pdf.set_auto_page_break(auto=True, margin=15)
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 18)
    pdf.cell(0, 10, _latin(_t(lang, "title", year=year)), new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", "", 9)
    created = (now or datetime.now(tz)).astimezone(tz)
    pdf.cell(0, 5, _latin(_t(lang, "created", date=created.strftime("%d.%m.%Y" if lang == "de" else "%Y-%m-%d"))),
             new_x="LMARGIN", new_y="NEXT")
    vins = sorted({s.get("vin") for s in sessions if in_year(s, year, tz) and s.get("vin") and s.get("vin") != "DEMO"})
    if vins:
        pdf.cell(0, 5, _latin(_t(lang, "vehicle", vin=", ".join(vins))), new_x="LMARGIN", new_y="NEXT")
    pdf.ln(4)

    keys = ["month", "sessions", "kwh", "net", "vat", "gross", "credit"]
    widths = [34, 22, 24, 28, 26, 28, 26]
    heads = [_t(lang, k) for k in keys]
    if summary:   # mit Kilometerstand: Strecke und Kosten pro 100 km je Monat
        keys[3:3] = ["distance", "per_100"]
        widths = [25, 17, 19, 18, 20, 23, 21, 25, 20]
        heads[3:3] = [unit, _t(lang, "per_100_head", unit=unit)]
    pdf.set_font("Helvetica", "B", 8.5)
    pdf.set_fill_color(235, 238, 240)
    for i, (w, h) in enumerate(zip(widths, heads, strict=False)):
        pdf.cell(w, 7, _latin(h), border="B", align="L" if i == 0 else "R", fill=True)
    pdf.ln()
    pdf.set_font("Helvetica", "", 8.5)
    complete = all(r["net"] is not None for r in rows)
    for r in rows:
        charged = r["sessions"] > 0
        cells = {"month": i18n.month_label(lang, r["key"], with_year=False), "sessions": str(r["sessions"]),
                 "kwh": num(r["kwh"]) if charged else "", "net": money(r["net"]) if charged else "",
                 "vat": money(r["vat"]) if charged else "", "gross": money(r["gross"]) if charged else "",
                 "credit": money(r["credit"]) if r["credit"] else "",
                 "distance": num(r["distance"], 0), "per_100": money(r["per_100"])}
        for i, (w, k) in enumerate(zip(widths, keys, strict=False)):
            pdf.cell(w, 6, _latin(cells[k]), border="B", align="L" if i == 0 else "R")
        pdf.ln()
    pdf.set_font("Helvetica", "B", 8.5)
    credit = sum(r["credit"] for r in rows)
    total = {"month": _t(lang, "total"), "sessions": str(sum(r["sessions"] for r in rows)),
             "kwh": num(sum(r["kwh"] for r in rows)),
             "net": money(sum(r["net"] for r in rows)) if complete else "",
             "vat": money(sum(r["vat"] for r in rows)) if complete else "",
             "gross": money(sum(r["gross"] for r in rows)), "credit": money(credit) if credit else "",
             "distance": num(summary["distance"], 0) if summary else "",
             "per_100": money(summary["per_100"]) if summary else ""}
    for i, (w, k) in enumerate(zip(widths, keys, strict=False)):
        pdf.cell(w, 7, _latin(total[k]), align="L" if i == 0 else "R")
    pdf.ln(10)

    if summary:
        date = summary["since"] and summary["since"].astimezone(tz).strftime("%d.%m.%Y" if lang == "de" else "%Y-%m-%d")
        head = _t(lang, "distance_since" if date else "distance", date=date, dist=num(summary["distance"], 0), unit=unit)
        if summary["per_100"] is not None:
            head += _t(lang, "per_100", cost=money(summary["per_100"]), kwh=num(summary["kwh_per_100"]), unit=unit)
            basis = _t(lang, "basis_since" if date else "basis", unit=unit, cost=money(summary["cost"]),
                       kwh=num(summary["kwh"]))
            basis += _t(lang, {"priced": "with_home", "kwh": "with_home_kwh"}.get(summary["home"], "with_invoices"))
        else:
            basis = _t(lang, "basis_plain_since" if date else "basis_plain")
        pdf.set_font("Helvetica", "B", 10)
        pdf.multi_cell(0, 6, _latin(head), new_x="LMARGIN", new_y="NEXT")
        pdf.set_font("Helvetica", "", 9)
        pdf.multi_cell(0, 5, _latin(basis), new_x="LMARGIN", new_y="NEXT")
        pdf.ln(3)

    pdf.set_font("Helvetica", "", 9)
    multipass = sum(r["multipass_sessions"] for r in rows)
    if multipass:
        pdf.multi_cell(0, 5, _latin(_t(lang, "multipass_one" if multipass == 1 else "multipass", n=multipass,
                                       cost=money(sum(r["multipass_cost"] for r in rows)))),
                       new_x="LMARGIN", new_y="NEXT")
    if home and home.get("kwh"):
        key = "home" if home.get("cost") is not None else "home_kwh"
        pdf.multi_cell(0, 5, _latin(_t(lang, key, kwh=num(home["kwh"]), cost=money(home.get("cost")))),
                       new_x="LMARGIN", new_y="NEXT")
    pdf.ln(2)
    pdf.set_font("Helvetica", "I", 8)
    pdf.set_text_color(90, 90, 90)
    pdf.multi_cell(0, 4.5, _latin(_t(lang, "notes")), new_x="LMARGIN", new_y="NEXT")
    if not complete:
        pdf.multi_cell(0, 4.5, _latin(_t(lang, "no_net")), new_x="LMARGIN", new_y="NEXT")
    return bytes(pdf.output())
