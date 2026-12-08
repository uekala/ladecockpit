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
from datetime import datetime, timedelta

from . import i18n, stats

PERIOD = re.compile(r"(\d{4})(?:-(\d{2}))?")
# Die Fahrstufe (P oder nicht) zeigt Abfahrt und Ankunft auf die Minute; der Kilometerstand kommt nur alle
# paar Minuten. So weit vor dem ersten und nach dem letzten Kilometerstand einer Fahrt wird danach gesucht.
SHIFT_BEFORE = timedelta(minutes=15)
SHIFT_AFTER = timedelta(minutes=15)
MIN_PARKED = timedelta(minutes=5)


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


def shift_edges(shift: list[tuple[datetime, float]], lower: datetime, upper: datetime,
                end: datetime) -> tuple[datetime | None, datetime | None]:
    """Abfahrt (P → Fahrstufe) und Ankunft (→ P) einer Fahrt aus der Fahrstufe (1 = P, 0 = fährt).

    Die Abfahrt liegt zwischen dem letzten Kilometerstand vor der Fahrt (lower) und dem ersten mit Bewegung
    (upper): genommen wird der letzte Wechsel aus P davor. Die Ankunft ist der letzte Wechsel nach P bis kurz
    nach dem letzten Kilometerstand (end); kurze Halte unterwegs gehören zur Fahrt."""
    departure = arrival = None
    prev = parked_since = None
    for ts, v in shift:
        if ts > end + SHIFT_AFTER:
            break
        # Der letzte Wechsel aus P nach einem echten Halt; ein Halt von einer Minute (Ampel, Tor) zählt nicht.
        if prev == 1.0 and v == 0.0 and lower <= ts <= upper and (
                departure is None or parked_since is None or ts - parked_since >= MIN_PARKED):
            departure = ts
        if v == 1.0 and prev != 1.0:
            parked_since = ts
        if prev == 0.0 and v == 1.0 and ts >= lower and (departure is None or ts > departure):
            arrival = ts
        prev = v
    if arrival is not None and (arrival < end - SHIFT_BEFORE or (departure is not None and arrival <= departure)):
        arrival = None              # ein Halt mitten in der Fahrt, nicht ihr Ende
    return departure, arrival


def entries(odo: list[tuple[datetime, float]], start: datetime, end: datetime,
            shift: list[tuple[datetime, float]] | None = None) -> list[dict]:
    """Fahrten, die im Zeitraum beginnen, mit Kilometerstand bei Abfahrt und Ankunft."""
    times = [t for t, _ in odo]
    out = []
    for trip in stats.trips(odo):
        if not start <= trip["start"] < end:
            continue
        i = bisect_left(times, trip["end"])
        odo_end = odo[i][1] if i < len(odo) and odo[i][0] == trip["end"] else None
        t0, t1 = trip["start"], trip["end"]
        exact = False
        if shift:
            j = bisect_left(times, t0)
            lower = times[j - 1] if 0 < j <= len(times) else t0 - SHIFT_BEFORE
            upper = min(times[j + 1], t1) if j + 1 < len(times) else t1
            departure, arrival = shift_edges(shift, lower, max(upper, t0), t1)
            if departure is not None:
                t0, exact = departure, True
            if arrival is not None:
                t1 = arrival
        out.append({"start": t0, "end": t1, "km": trip["km"], "exact_start": exact,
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
        departure = a.strftime("%H:%M") if r["start"] < r["end"] or r.get("exact_start") else ""
        writer.writerow([b.strftime("%d.%m.%Y" if lang == "de" else "%Y-%m-%d"), departure, b.strftime("%H:%M"),
                         dec(r["odo_start"], 1), dec(r["odo_end"], 1), dec(r["km"], 1), "", "", ""])
    if rows:
        writer.writerow([i18n.t(lang, "logbook_total"), "", "", "", "", dec(sum(r["km"] for r in rows), 1), "", "", ""])
    # Excel erkennt UTF-8 nur mit BOM.
    return "﻿" + out.getvalue()
