"""Mehrverbrauch ohne Grund: braucht das Auto mehr, als die Außentemperatur erklärt?

Jeder Tag mit mindestens 15 km Strecke ergibt einen Verbrauch (Akkuverlust in % pro 100 km, aus Akkustand und
Kilometerstand wie bei *Verbrauch nach Außentemperatur*) und eine mittlere Außentemperatur. Aus den Tagen vor
den letzten ``RECENT_DAYS`` Tagen (bis zu einem Jahr) lernt Ladecockpit, wie der Verbrauch von der Temperatur
abhängt (Gerade, nach Strecke gewichtet). Damit sagt es für die letzten Tage voraus, was das Auto bei *diesen*
Temperaturen hätte brauchen sollen, und vergleicht mit dem, was es wirklich gebraucht hat.

Liegt der echte Verbrauch mindestens ``TIP_PCT`` Prozent darüber, steckt meist etwas dahinter, das die Kälte
nicht erklärt: zu wenig Reifendruck, Winterreifen, ein Dachträger, mehr Autobahn oder mehr Heizen. Die Kälte
selbst ist herausgerechnet.
"""
from __future__ import annotations

import itertools
from datetime import datetime, timedelta

RECENT_DAYS = 21
DAY_MIN_KM = 15.0
BASE_MIN_DAYS = 15
BASE_MIN_KM = 600.0
RECENT_MIN_DAYS = 5
RECENT_MIN_KM = 200.0
TIP_PCT = 8.0
MAX_DAYS = 365


def daily(soc: list[tuple[datetime, float]], odo: list[tuple[datetime, float]],
          temp: list[tuple[datetime, float]], tz) -> dict:
    """{Datum: {"drop", "dist", "temp"}} für Tage mit Strecke, Akkuverlust und Temperatur."""
    days: dict = {}

    def day(ts):
        return days.setdefault(ts.astimezone(tz).date(), {"drop": 0.0, "dist": 0.0, "temps": []})

    for (_, a), (t2, b) in itertools.pairwise(soc):
        if 0 < a - b < 40:
            day(t2)["drop"] += a - b
    for (_, a), (t2, b) in itertools.pairwise(odo):
        if 0 < b - a < 1500:
            day(t2)["dist"] += b - a
    for ts, value in temp:
        day(ts)["temps"].append(value)
    return {k: {"drop": v["drop"], "dist": v["dist"], "temp": sum(v["temps"]) / len(v["temps"])}
            for k, v in days.items() if v["dist"] >= DAY_MIN_KM and v["drop"] > 0 and v["temps"]}


def _fit(rows: list[dict]) -> tuple[float, float]:
    """Verbrauch (% pro km) = a + b · Temperatur, nach Strecke gewichtet."""
    w = sum(r["dist"] for r in rows)
    mt = sum(r["temp"] * r["dist"] for r in rows) / w
    my = sum(r["drop"] for r in rows) / w            # = Σ(y·w)/Σw mit y = drop/dist
    var = sum(r["dist"] * (r["temp"] - mt) ** 2 for r in rows)
    cov = sum(r["dist"] * (r["temp"] - mt) * (r["drop"] / r["dist"] - my) for r in rows)
    b = cov / var if var > 1e-9 else 0.0
    b = min(0.0, b)                                  # wärmer heißt nie mehr Verbrauch (Klimaanlage ausgenommen)
    return my - b * mt, b


def check(soc: list[tuple[datetime, float]], odo: list[tuple[datetime, float]], temp: list[tuple[datetime, float]],
          tz, now: datetime, kwh_pct: float | None, price: float | None) -> dict | None:
    """{"days", "distance", "temp", "actual", "expected", "more_pct", "kwh_actual", "kwh_expected",
    "extra_cost_100", "base_days", "base_since", "flag"} oder None, wenn Daten fehlen. Werte pro 100 km."""
    if len(soc) < 2 or len(odo) < 2 or len(temp) < 2:
        return None
    days = daily(soc, odo, temp, tz)
    today = now.astimezone(tz).date()
    cut = today - timedelta(days=RECENT_DAYS)
    oldest = today - timedelta(days=MAX_DAYS)
    base = [v for k, v in days.items() if oldest <= k < cut]
    recent = [v for k, v in days.items() if cut <= k < today]          # heute ist noch nicht vorbei
    if len(base) < BASE_MIN_DAYS or sum(r["dist"] for r in base) < BASE_MIN_KM:
        return None
    if len(recent) < RECENT_MIN_DAYS or sum(r["dist"] for r in recent) < RECENT_MIN_KM:
        return None
    a, b = _fit(base)
    dist = sum(r["dist"] for r in recent)
    actual = sum(r["drop"] for r in recent) / dist * 100
    expected = sum(max(0.0, a + b * r["temp"]) * r["dist"] for r in recent) / dist * 100
    if expected <= 0:
        return None
    more = (actual / expected - 1) * 100
    out = {"days": len(recent), "distance": round(dist), "temp": round(sum(r["temp"] * r["dist"] for r in recent) / dist, 1),
           "actual": round(actual, 1), "expected": round(expected, 1), "more_pct": round(more),
           "kwh_actual": round(actual * kwh_pct, 1) if kwh_pct else None,
           "kwh_expected": round(expected * kwh_pct, 1) if kwh_pct else None, "extra_cost_100": None,
           "base_days": len(base), "base_since": min(k for k, v in days.items() if oldest <= k < cut).isoformat(),
           "flag": more >= TIP_PCT}
    if kwh_pct and price and more > 0:
        out["extra_cost_100"] = round((actual - expected) * kwh_pct * price, 2)
    return out
