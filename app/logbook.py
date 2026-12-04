"""Fahrtenbuch als CSV: jede Fahrt mit Datum, Abfahrt, Ankunft, Kilometerstand und Strecke.

Die Fahrten kommen aus dem gespeicherten Kilometerstand (stats.trips), ohne zusätzliche Tesla-Abfragen.
Ziel, Zweck und Notiz bleiben leer zum Ausfüllen (etwa in Excel). Es ist eine Hilfe für die Abrechnung
mit dem Arbeitgeber, kein vom Finanzamt anerkanntes elektronisches Fahrtenbuch: Das verlangt, dass
Einträge nachträglich nicht unbemerkt geändert werden können.
"""
from __future__ import annotations

import csv
import io
import re
from bisect import bisect_left
from datetime import datetime

from . import i18n, stats

PERIOD = re.compile(r"(\d{4})(?:-(\d{2}))?")


def bounds(period: str, tz) -> tuple[datetime, datetime] | None:
    """JJJJ oder JJJJ-MM → [Anfang, Ende) in Ortszeit."""
    m = PERIOD.fullmatch(period)
    if not m:
        return None
    year, month = int(m[1]), int(m[2]) if m[2] else None
    if month is None:
        return datetime(year, 1, 1, tzinfo=tz), datetime(year + 1, 1, 1, tzinfo=tz)
    if not 1 <= month <= 12:
        return None
    return datetime(year, month, 1, tzinfo=tz), datetime(year + (month == 12), month % 12 + 1, 1, tzinfo=tz)


def entries(odo: list[tuple[datetime, float]], start: datetime, end: datetime) -> list[dict]:
    """Fahrten, die im Zeitraum beginnen, mit Kilometerstand bei Abfahrt und Ankunft."""
    times = [t for t, _ in odo]
    out = []
    for trip in stats.trips(odo):
        if not start <= trip["start"] < end:
            continue
        i = bisect_left(times, trip["end"])
        odo_end = odo[i][1] if i < len(odo) and odo[i][0] == trip["end"] else None
        out.append({"start": trip["start"], "end": trip["end"], "km": trip["km"],
                    "odo_start": odo_end - trip["km"] if odo_end is not None else None, "odo_end": odo_end})
    return out


def csv_text(rows: list[dict], lang: str, tz, unit: str = "km") -> str:
    sep = ";" if lang == "de" else ","

    def dec(value: float | None, digits: int) -> str:
        if value is None:
            return ""
        text = f"{value:.{digits}f}"
        return text.replace(".", ",") if lang == "de" else text

    out = io.StringIO()
    writer = csv.writer(out, delimiter=sep, lineterminator="\r\n")
    writer.writerow(i18n.t(lang, "logbook_header", unit=unit).split(sep))
    for r in rows:
        a, b = r["start"].astimezone(tz), r["end"].astimezone(tz)
        # Nur ein Messwert für die ganze Fahrt (lange Funkstille): Die Abfahrt ist nicht bekannt.
        departure = a.strftime("%H:%M") if r["start"] < r["end"] else ""
        writer.writerow([b.strftime("%d.%m.%Y" if lang == "de" else "%Y-%m-%d"), departure, b.strftime("%H:%M"),
                         dec(r["odo_start"], 1), dec(r["odo_end"], 1), dec(r["km"], 1), "", "", ""])
    if rows:
        writer.writerow([i18n.t(lang, "logbook_total"), "", "", "", "", dec(sum(r["km"] for r in rows), 1), "", "", ""])
    # Excel erkennt UTF-8 nur mit BOM.
    return "﻿" + out.getvalue()
