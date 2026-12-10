"""Hat sich das Vorheizen gelohnt? Schnellladungen mit und ohne vorgeheizten Akku im Vergleich.

Ob der Akku vorgeheizt war, sagt die Akkuheizung der Tesla-Integration (``st_heater``, die Ladecockpit seit
0.30.0 für den Standverlust mitschreibt): lief sie in der Stunde vor dem Laden, zählt die Ladung als
vorgeheizt. Verglichen werden nur Ladungen am Schnelllader (Ø ab 25 kW) bei Kälte (Außentemperatur beim
Laden unter ``COLD_C``; ohne Temperatur alle), und zwar
* wie schnell der Akku zwischen 10 und 50 % stieg (Minuten pro 10 %, aus den Akkuwerten der Ladung) –
  dort bremst ein kalter Akku, darüber bremst er ohnehin,
* die mittlere Ladeleistung laut Rechnung,
* was das Heizen gekostet hat: Stunden mit laufender Akkuheizung in der Stunde davor mal ihre Leistung
  (aus dem Standverlust gelernt, sonst 4 kW), zum Ø-Preis deiner Ladungen.
Daraus: wie viele Minuten eine typische Ladung von 20 auf 70 % mit Vorheizen schneller war.
"""
from __future__ import annotations

from bisect import bisect_left, bisect_right
from datetime import datetime, timedelta
from statistics import median

from . import unplug, vehicle

BEFORE = timedelta(hours=1)
COLD_C = 10.0
BAND = (10, 50)                 # hier bremst ein kalter Akku
TYPICAL = (20, 70)              # eine typische Ladung für die gesparten Minuten
MIN_SESSIONS = 2
DEFAULT_HEATER_KW = 4.0


def _value_at(points: list[tuple[datetime, float]], times: list[datetime], ts: datetime,
              max_age: timedelta) -> float | None:
    i = bisect_right(times, ts) - 1
    return points[i][1] if i >= 0 and ts - points[i][0] <= max_age else None


def heater_hours(heater: list[tuple[datetime, float]], times: list[datetime], start: datetime) -> float:
    """Stunden, in denen die Akkuheizung in der Stunde vor ``start`` lief (aus den Zustandswechseln)."""
    t0 = start - BEFORE
    i = max(0, bisect_right(times, t0) - 1)
    total, on_since = 0.0, None
    for ts, v in heater[i:bisect_left(times, start)]:
        ts = max(ts, t0)
        if v == 1.0 and on_since is None:
            on_since = ts
        elif v != 1.0 and on_since is not None:
            total += (ts - on_since).total_seconds()
            on_since = None
    if on_since is not None:
        total += (start - on_since).total_seconds()
    return total / 3600


def _pace(x: dict, soc, times) -> float | None:
    """Minuten pro 10 % im Bereich BAND, aus den Akkuwerten der Ladung."""
    per = unplug._spread(unplug._steps(x, soc, times))
    vals = [v for k, v in per.items() if BAND[0] <= k < BAND[1]]
    return median(vals) * 10 if vals else None


def _group(items: list[dict]) -> dict | None:
    if not items:
        return None
    paces = [i["pace"] for i in items if i["pace"] is not None]
    temps = [i["temp"] for i in items if i["temp"] is not None]
    # Kurze Ladungen (unter 3 Minuten, z. B. ein kurzer Stopp an einer Fremdsäule) haben keine Leistung.
    kws = [i["kw"] for i in items if i["kw"] is not None]
    return {"sessions": len(items),
            "min_per_10": round(median(paces), 1) if paces else None,
            "avg_kw": round(median(kws)) if kws else None,
            "temp": round(median(temps)) if temps else None}


def compare(priced: list[dict], soc: list[tuple[datetime, float]], heater: list[tuple[datetime, float]],
            temp: list[tuple[datetime, float]], *, heater_kw: float | None, price: float | None,
            now: datetime) -> dict | None:
    """{"with", "without", "saved_min", "heat_kwh", "heat_cost", "cold", "since"} oder None ohne Akkuheizung.

    ``with``/``without`` haben sessions, min_per_10, avg_kw, temp; eine Gruppe ohne Ladungen ist None.
    ``saved_min`` (20→70 %) braucht in beiden Gruppen mindestens MIN_SESSIONS Ladungen mit Akkuwerten."""
    if not heater:
        return None
    since = heater[0][0]
    soc_t, heat_t, temp_t = [p[0] for p in soc], [p[0] for p in heater], [p[0] for p in temp]
    rows = []
    for x in priced:
        if not unplug._dc(x):
            continue
        start = datetime.fromisoformat(x["start_ts"])
        if start < since + BEFORE:
            continue            # davor wusste Ladecockpit nichts über die Akkuheizung
        t = _value_at(temp, temp_t, start, timedelta(hours=3)) if temp else None
        rows.append({"hours": heater_hours(heater, heat_t, start), "temp": t,
                     "kw": vehicle.session_kw(x), "pace": _pace(x, soc, soc_t)})
    cold = any(r["temp"] is not None for r in rows)
    if cold:
        rows = [r for r in rows if r["temp"] is not None and r["temp"] < COLD_C]
    warm = [r for r in rows if r["hours"] >= 5 / 60]          # ab 5 Minuten Heizen
    plain = [r for r in rows if r["hours"] < 5 / 60]
    if not rows:
        return None
    out = {"with": _group(warm), "without": _group(plain), "saved_min": None, "heat_kwh": None,
           "heat_cost": None, "cold": cold, "cold_c": COLD_C, "since": since.isoformat(timespec="seconds")}
    w_p = [r["pace"] for r in warm if r["pace"] is not None]
    n_p = [r["pace"] for r in plain if r["pace"] is not None]
    if len(w_p) >= MIN_SESSIONS and len(n_p) >= MIN_SESSIONS:
        # Unter 50 % bremst die Kälte, darüber nicht: nur dieser Teil der typischen Ladung zählt.
        span = (min(TYPICAL[1], BAND[1]) - TYPICAL[0]) / 10
        out["saved_min"] = round((median(n_p) - median(w_p)) * span)
    if warm:
        kwh = median(r["hours"] for r in warm) * (heater_kw or DEFAULT_HEATER_KW)
        out["heat_kwh"] = round(kwh, 1)
        out["heat_cost"] = round(kwh * price, 2) if price else None
    return out


def demo() -> dict:
    return {"with": {"sessions": 5, "min_per_10": 2.4, "avg_kw": 98, "temp": 3},
            "without": {"sessions": 4, "min_per_10": 3.9, "avg_kw": 61, "temp": 4},
            "saved_min": 5, "heat_kwh": 2.1, "heat_cost": 0.88, "cold": True, "cold_c": COLD_C,
            "since": "2026-11-01T00:00:00+00:00"}
