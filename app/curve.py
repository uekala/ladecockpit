"""Ladekurve einer Ladung: Leistung (kW) und Akkustand über die Zeit.

Während das Auto lädt, speichert der Watcher die Ladeleistung aus Home Assistant (``HA_ENT_CHARGE_POWER``)
etwa alle 10 Sekunden als Messwert ``chg_kw``; der Akkustand liegt ohnehin als ``soc`` vor. Für ältere
Ladungen ohne eigene Werte fragt Ladecockpit den Verlauf von Home Assistant (hält meist etwa 10 Tage).
Die Kurve zeigt, wo die Leistung eingebrochen ist: ein kalter Akku (flacher Anfang), eine geteilte oder
gedrosselte Säule (Deckel) oder das normale Abflachen ab etwa 50–60 %.
"""
from __future__ import annotations

import math
from datetime import datetime, timedelta

KEY = "chg_kw"
# Ein neuer Messwert, wenn sich die Leistung um mindestens 1 kW bewegt hat oder eine Minute vergangen ist.
MIN_DELTA_KW = 1.0
MAX_AGE = timedelta(minutes=1)
# Vor und nach der Ladung etwas mitnehmen: Rechnungszeiten und Werte aus HA liegen nicht auf die Sekunde gleich.
MARGIN = timedelta(minutes=3)
MIN_POINTS = 3
MAX_POINTS = 240


def to_kw(value: float, unit: str | None) -> float:
    """Ladeleistung in kW; manche Integrationen liefern Watt."""
    return value / 1000 if (unit or "").strip() == "W" else value


def guess_kw(values: list[tuple[datetime, float]]) -> list[tuple[datetime, float]]:
    """Werte aus dem Verlauf von HA ohne Einheit: über 1000 kann nur Watt sein."""
    if values and max(v for _, v in values) > 1000:
        return [(ts, v / 1000) for ts, v in values]
    return values


def window(session: dict) -> tuple[datetime, datetime] | None:
    try:
        start = datetime.fromisoformat(session["start_ts"])
        end = datetime.fromisoformat(session.get("stop_ts") or session.get("unlatch_ts") or "")
    except (KeyError, TypeError, ValueError):
        return None
    if end <= start:
        return None
    return start - MARGIN, end + MARGIN


def _thin(points: list[dict]) -> list[dict]:
    if len(points) <= MAX_POINTS:
        return points
    step = len(points) / MAX_POINTS
    return [points[int(i * step)] for i in range(MAX_POINTS - 1)] + [points[-1]]


def build(session: dict, kw: list[tuple[datetime, float]], soc: list[tuple[datetime, float]],
          source: str = "own") -> dict:
    """{"points": [{"min", "kw", "soc"}], "peak_kw", "avg_kw", "start_soc", "end_soc", "source"}.

    ``min`` sind Minuten ab Ladebeginn. Ohne genug Werte ist ``points`` leer und ``source`` None."""
    empty = {"points": [], "peak_kw": None, "avg_kw": None, "start_soc": None, "end_soc": None, "source": None}
    span = window(session)
    if span is None:
        return empty
    lo, hi = span
    start = datetime.fromisoformat(session["start_ts"])
    inside = [(ts, v) for ts, v in kw if lo <= ts <= hi]
    if sum(1 for _, v in inside if v > 0) < MIN_POINTS:
        return empty
    socs = [(ts, v) for ts, v in soc if lo - timedelta(minutes=20) <= ts <= hi]

    def soc_at(ts: datetime) -> float | None:
        before = [v for t, v in socs if t <= ts]
        return before[-1] if before else None

    points = [{"min": round((ts - start).total_seconds() / 60, 1), "kw": round(v, 1),
               "soc": soc_at(ts)} for ts, v in inside]
    charging = [p["kw"] for p in points if p["kw"] > 0]
    levels = [p["soc"] for p in points if p["soc"] is not None]
    return {
        "points": _thin(points),
        "peak_kw": round(max(charging)),
        "avg_kw": round(sum(charging) / len(charging)),
        "start_soc": round(levels[0]) if levels else None,
        "end_soc": round(levels[-1]) if levels else None,
        "source": source,
    }


def demo(session: dict) -> dict:
    """Eine glaubwürdige Kurve für die Demo: schneller Anstieg, Plateau, Abflachen mit steigendem Akku."""
    span = window(session)
    if span is None or not session.get("kwh"):
        return build(session, [], [])
    start = datetime.fromisoformat(session["start_ts"])
    end = datetime.fromisoformat(session["stop_ts"])
    minutes = max(4, int((end - start).total_seconds() / 60))
    avg = session["kwh"] / (minutes / 60)
    peak = min(250.0, avg * 1.35)
    soc0 = 15 + sum(map(ord, session["session_id"][-2:])) % 25   # je Ladung etwas anders, für jede Kennung
    kw, soc = [], []
    level = float(soc0)
    for i in range(0, minutes * 2 + 1):          # alle 30 Sekunden
        t = start + timedelta(seconds=30 * i)
        ramp = min(1.0, i / 4)
        taper = 1.0 if level < 45 else max(0.25, 1 - (level - 45) / 55)
        value = round(peak * ramp * taper * (0.97 + 0.03 * math.sin(i / 3)), 1)
        kw.append((t, value))
        soc.append((t, round(level)))
        level = min(100.0, level + value / 2 / 60 / 0.75)
    return build(session, kw, soc, source="demo")
