"""Laden am Navigationsziel: Kennt Ladecockpit am Ziel einen Supercharger aus deinen Rechnungen?

Die Tesla-Integration nennt das Ziel nur als Text (Ort, Adresse oder Name eines Superchargers), keine
Koordinaten der Supercharger, an denen du schon warst. Verglichen werden deshalb die Wörter: Steht der Ort
eines deiner Standorte im Ziel („Hamburg“ in „Elbchaussee 1, 22763 Hamburg“), schlägt Ladecockpit den
günstigsten davor mit seiner günstigsten Tageszeit vor. Passt genau einer, sagt der Tipp auch, ab wann es dort
am Abend günstiger wird (siehe analytics._cheaper_from). Kommt das Auto unter deiner Untergrenze an, sagt
es das dazu.
"""
from __future__ import annotations

import re

# Wörter, die in vielen Standort- und Zielnamen stehen und nichts über den Ort sagen.
GENERIC = {"supercharger", "tesla", "germany", "deutschland", "netherlands", "nederland", "austria", "österreich",
           "france", "schweiz", "switzerland", "strasse", "straße", "platz", "center", "centre", "zentrum",
           "parkplatz", "parkhaus", "autohof", "raststätte", "rasthof", "station", "nord", "süd", "ost", "west"}
MIN_WORD = 4


def words(text: str | None) -> set[str]:
    return {w for w in re.findall(r"[^\W\d_]+", (text or "").lower()) if len(w) >= MIN_WORD and w not in GENERIC}


def _best_slot(slots: list[dict]) -> dict | None:
    solid = [s for s in slots or [] if s.get("solid") and s.get("avg_price") is not None]
    return min(solid, key=lambda s: s["avg_price"]) if solid else None


def _count(matches: list[dict]) -> int:
    """Wie viele verschiedene Standorte? Ladungen ohne Adresse gehören zum gleichnamigen Standort mit Adresse."""
    known = {(s.get("site_name"), s["address"]) for s in matches if s.get("address")}
    named = {name for name, _ in known}
    return len(known) + len({s.get("site_name") for s in matches} - named)


def suggest(route: dict | None, sites: list[dict], site_radar: list[dict], floor: int | None) -> dict | None:
    """{"destination", "site", "site_name", "avg_price", "sessions", "slot", "arrival_soc", "low_arrival",
    "matches"} oder None. ``matches``: so viele deiner Supercharger passen zum Ziel."""
    if not route or not route.get("destination"):
        return None
    target = words(route["destination"])
    radar = {r["site_name"]: r for r in site_radar or []}
    matches = [s for s in sites or [] if s.get("network", "supercharger") == "supercharger"
               and s.get("avg_price") is not None and target & (words(s.get("site_name")) | words(s.get("label")))]
    arrival = route.get("arrival_soc")
    low = arrival is not None and floor is not None and arrival < floor
    if not matches and not low:
        return None
    best = min(matches, key=lambda s: s["avg_price"]) if matches else None
    slot = _best_slot((radar.get(best["site_name"]) or {}).get("slots")) if best else None
    return {
        "destination": route["destination"], "arrival_soc": arrival, "low_arrival": low,
        "matches": _count(matches),
        "site": best["label"] if best else None, "site_name": best["site_name"] if best else None,
        "avg_price": best["avg_price"] if best else None, "sessions": best["sessions"] if best else None,
        "slot": {"label": slot["label"], "range": slot["range"], "avg_price": slot["avg_price"]} if slot else None,
    }
