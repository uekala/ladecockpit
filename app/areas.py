"""Bereiche der App ein- und ausblenden.

Die App kann viel, und nicht jeder braucht alles. Drei Bereiche lassen sich in der Web-App und in der
Handy-App ausblenden; ausgeblendet verschwinden sie ganz aus der Ansicht, auch ihre Tipps:

- ``costs`` – *Kosten & Rechnungen*: Monatsüberblick, letzte Ladung mit Beleg, Preis-Radar, Ladeorte,
  Kostenverlauf, MultiPass, Abgleich mit Home Assistant, Monatsbudget und die Kostentipps.
- ``auto`` – *Auto & Automatik*: Ladefenster, Reise-Knopf, Wächter-Modus je Ort, Akku-Verlust im Stand,
  Wann abstecken, Vorheizen, Mehrverbrauch, Reicht es bis morgen und der Ladeplan aus dem Kalender.
- ``stats`` – *Statistiken*: Akku-Gesundheit, Verbrauch nach Außentemperatur, Jahreszeiten, Rekorde,
  Fahrverhalten, Jahresvergleich und Dein Tesla-Jahr.

Immer da bleiben das Auto mit dem Akku, *Nächster Ladestopp*, die Ladungen, die Exporte mit der Sicherung
und die Einrichtung. Ausblenden ändert nur die Ansicht: Automatiken (Ladelimit im Auto, Reise, Wächter)
und Benachrichtigungen laufen weiter, wie sie eingestellt sind. Die Wahl speichert der Server, sie gilt also
für alle Geräte. Standard ist alles an.
"""
from __future__ import annotations

import json

from .db import DB

KEY = "ui_areas"                          # {"costs": true, "auto": true, "stats": true}
AREAS = ("costs", "auto", "stats")

# Felder im Dashboard-JSON, die nur zu einem Bereich gehören; ausgeblendet fehlen sie.
FIELDS = {
    "costs": ("budget", "budget_text"),
    "auto": ("unplug", "preheat", "drift", "tomorrow", "calendar", "standby", "sentry_auto"),
    "stats": ("battery_health", "climate", "seasons", "records", "driving", "yoy", "year_review", "year_review_text"),
}
# Welche Tipps (insights[].kind) zu welchem Bereich gehören. Tipps ohne Eintrag bleiben immer
# (Auto nicht erreichbar, Navigation, Reifendruck, langsame Ladung).
TIPS = {
    "costs": ("slot", "tariff", "site", "price", "network", "credit", "idle", "reference", "fuel", "budget"),
    "auto": ("unplug", "unplug_live", "preheat", "drift", "tomorrow", "calendar", "standby", "trip",
             "limit_season"),
    "stats": ("climate", "season", "record", "year"),
}


def load(db: DB) -> dict[str, bool]:
    """Die gespeicherte Wahl; was fehlt oder kaputt ist, gilt als an."""
    try:
        raw = json.loads(db.kv_get(KEY) or "{}")
    except ValueError:
        raw = {}
    if not isinstance(raw, dict):
        raw = {}
    return {a: raw.get(a) is not False for a in AREAS}


def clean(body: dict) -> dict[str, bool]:
    """Nur bekannte Bereiche, nur Ja/Nein; fehlende bleiben an."""
    unknown = sorted(set(body) - set(AREAS))
    if unknown:
        raise ValueError(f"Unknown area: {', '.join(unknown)}. Use {', '.join(AREAS)}.")
    out = {}
    for a in AREAS:
        v = body.get(a, True)
        if not isinstance(v, bool):
            raise ValueError(f"{a} must be true or false.")
        out[a] = v
    return out


def apply(d: dict, areas: dict[str, bool]) -> dict:
    """Das Dashboard-JSON für die Apps: ausgeblendete Bereiche raus, ``areas`` dazu (ändert ``d``)."""
    d["areas"] = dict(areas)
    hidden = [a for a in AREAS if not areas.get(a, True)]
    for a in hidden:
        for field in FIELDS.get(a, ()):
            d.pop(field, None)
    kinds = {k for a in hidden for k in TIPS[a]}
    if kinds and isinstance(d.get("insights"), list):
        d["insights"] = [i for i in d["insights"] if i.get("kind") not in kinds]
    status = d.get("status")
    if not areas.get("auto", True) and isinstance(status, dict):
        status["trip_available"] = False   # der Knopf erscheint nicht; eine laufende Reise läuft weiter
    return d
