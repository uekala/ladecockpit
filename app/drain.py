"""Wofür der Akku im Stand Strom verbraucht.

Tesla gibt keinen Verbrauch je Verbraucher heraus – weder die Fleet API noch Home Assistant. Ladecockpit
speichert deshalb, wann das Auto wach war und was dabei lief (Wächter-Modus, Klima, Kabinenschutz,
Vorklimatisieren, Akkuheizung), und verteilt den gemessenen Standverlust danach:

* Für jede Standzeit werden die Stunden je Zustand gezählt.
* Jeder Zustand bekommt eine Leistung. Am Anfang sind das Richtwerte; mit genug Standzeiten rechnet
  Ladecockpit sie aus den eigenen Daten nach (kleinste Quadrate, die Richtwerte ziehen die Werte zurück,
  solange wenig Daten da sind).
* Die Anteile werden so skaliert, dass sie zusammen genau den gemessenen Verlust ergeben.

Das bleibt eine Schätzung: Der Akkustand kommt nur in ganzen Prozent, und Kälte lässt die Anzeige auch
ohne Verbrauch sinken.
"""
from __future__ import annotations

import itertools
import json
from bisect import bisect_right
from datetime import datetime

# Zustände, die Ladecockpit aus Home Assistant liest (Schlüssel der Messwerte: "st_<name>").
STATES = ("awake", "sentry", "climate", "cop", "precondition", "heater")
READING = {k: f"st_{k}" for k in STATES}
UNKNOWN = -1.0

# Home-Assistant-Integrationen fürs Auto und die translation_key ihrer Entitäten je Zustand.
PLATFORMS = ("tesla_fleet", "teslemetry", "tessie")
KEYS = {
    "awake": ("state",),
    "sentry": ("vehicle_state_sentry_mode", "sentry_mode"),
    "climate": ("climate_state_is_climate_on", "driver_temp", "primary"),
    "cop": ("climate_state_cabin_overheat_protection_actively_cooling",),
    "precondition": ("climate_state_is_preconditioning",),
    "heater": ("charge_state_battery_heater_on",),
}
DOMAINS = {"awake": ("binary_sensor", "sensor"), "sentry": ("switch", "binary_sensor", "sensor"),
           "climate": ("binary_sensor", "climate"), "cop": ("binary_sensor",),
           "precondition": ("binary_sensor",), "heater": ("binary_sensor",)}

# Richtwerte in kW (Model 3/Y, aus Messungen der Community). "awake" ist das wache Auto ohne
# Verbraucher; Wächter, Klima usw. kommen obendrauf.
PARTS = ("sleep", "awake", "sentry", "climate", "cop", "heater", "unknown")
DEFAULT_KW = {"sleep": 0.015, "awake": 0.20, "sentry": 0.10, "climate": 2.0, "cop": 1.0, "heater": 4.0,
              "unknown": 0.03}
BASE_OWNER = ("heater", "climate", "cop", "sentry")   # wer das wache Grundrauschen trägt, wenn mehreres läuft
LEARN_RANGE = (0.25, 4.0)  # gelernte Leistung bleibt in diesem Vielfachen der Richtwerte
PRIOR_HOURS = 48.0          # so viele Stunden eigener Daten wiegen die Richtwerte auf
LEARN_MIN_PERIODS = 10
MIN_PERIODS = 3
MEASURED = ("climate", "cop", "heater")   # Verbraucher, deren Leistung das Auto in ganzen kW meldet
MEASURED_MIN = 3
MIN_COVERAGE = 0.5          # so viel der Standzeit muss der Wach-Zustand bekannt sein
FALLBACK_KWH_PCT = 0.6      # kWh je Prozent, wenn die Akkugröße noch nicht bekannt ist
RECENT = 8


def state_value(key: str, state: str | None) -> float | None:
    """HA-Zustand → 1 (an/wach), 0 (aus/schläft), UNKNOWN (Auto nicht erreichbar) oder None (nicht speichern)."""
    s = str(state or "").strip().lower()
    if s in ("", "unknown", "unavailable", "none", "offline"):
        return UNKNOWN if key == "awake" else None
    if s in ("off", "false", "asleep", "sleeping", "0"):
        return 0.0
    return 1.0   # on, online, heat_cool, heat, cool, true …


def discover(registry: list[dict], soc_entity: str | None, overrides: dict[str, str],
             keys: dict | None = None, domains: dict | None = None) -> dict[str, dict]:
    """Die passenden Entitäten aus dem Entitätsregister von HA: {zustand: {entity, disabled}}.

    Bevorzugt das Gerät, zu dem die Akkustand-Entität gehört (bei mehreren Autos)."""
    keys = keys or KEYS
    domains = domains or DOMAINS
    device = next((e.get("device_id") for e in registry if e.get("entity_id") == soc_entity), None)
    out: dict[str, dict] = {}
    for key in keys:
        if overrides.get(key):
            out[key] = {"entity": overrides[key], "disabled": False}
            continue
        best = None
        for e in registry:
            eid = e.get("entity_id") or ""
            if e.get("platform") not in PLATFORMS or eid.split(".")[0] not in domains[key]:
                continue
            tkey = e.get("translation_key") or str(e.get("unique_id") or "").rsplit("-", 1)[-1]
            if tkey not in keys[key]:
                continue
            rank = (device is not None and e.get("device_id") == device, -keys[key].index(tkey),
                    not e.get("disabled_by"))
            if best is None or rank > best[0]:
                best = (rank, eid, bool(e.get("disabled_by")))
        if best:
            out[key] = {"entity": best[1], "disabled": best[2]}
    return out


def load_sources(raw: str | None) -> dict[str, dict]:
    try:
        data = json.loads(raw or "{}")
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


# --- Stunden je Zustand --------------------------------------------------------------------------

def _value_at(points: list[tuple[datetime, float]], times: list[datetime], ts: datetime) -> float | None:
    i = bisect_right(times, ts)
    return points[i - 1][1] if i else None


def hours(states: dict[str, list[tuple[datetime, float]]], t0: datetime, t1: datetime) -> dict:
    """Stunden je Teil zwischen t0 und t1 und wie oft das Auto aufgewacht ist.

    Wächter, Klima usw. zählen nur, solange das Auto wach ist – schläft es, laufen sie nicht (HA zeigt
    dann oft noch den letzten Wert)."""
    series = {k: v for k, v in states.items() if v}
    times = {k: [p[0] for p in v] for k, v in series.items()}
    inner = set()
    for k, v in series.items():
        inner.update(ts for ts, _ in v[bisect_right(times[k], t0):bisect_right(times[k], t1)] if ts < t1)
    cuts = sorted({t0, t1, *inner})
    out = {p: 0.0 for p in PARTS}
    out["wakes"] = 0
    last_awake = None
    for a, b in itertools.pairwise(cuts):
        h = (b - a).total_seconds() / 3600
        now = {k: _value_at(series[k], times[k], a) for k in series}
        awake = now.get("awake")
        if awake is None or awake == UNKNOWN:
            out["unknown"] += h
        elif awake == 0:
            out["sleep"] += h
        else:
            out["awake"] += h
            active = {"heater": now.get("heater") == 1,
                      "climate": now.get("climate") == 1 or now.get("precondition") == 1,
                      "cop": now.get("cop") == 1, "sentry": now.get("sentry") == 1}
            for k, on in active.items():
                if on:
                    out[k] += h
            # Das wache Grundrauschen zählt zu dem, was das Auto wach hält.
            owner = next((k for k in BASE_OWNER if active[k]), "awake")
            out["base_" + owner] = out.get("base_" + owner, 0.0) + h
            if last_awake == 0:
                out["wakes"] += 1
        if awake is not None and awake != UNKNOWN:
            last_awake = awake
    return out


# --- Leistung je Teil ----------------------------------------------------------------------------

def fit(rows: list[tuple[dict, float]], prior: dict[str, float] | None = None) -> dict[str, float]:
    """Leistung je Teil (kW) aus (Stunden je Teil, gemessene kWh) – nicht negativ, zu den Richtwerten hin
    gezogen. Koordinatenabstieg; bei sieben Unbekannten reicht das."""
    prior = prior or DEFAULT_KW
    rate = dict(prior)
    lam = PRIOR_HOURS ** 2
    for _ in range(200):
        moved = 0.0
        for j in PARTS:
            num = lam * prior[j]
            den = lam
            for h, kwh in rows:
                hj = h[j]
                if not hj:
                    continue
                rest = kwh - sum(rate[k] * h[k] for k in PARTS if k != j)
                num += hj * rest
                den += hj * hj
            new = min(max(num / den, prior[j] * LEARN_RANGE[0]), prior[j] * LEARN_RANGE[1])
            moved = max(moved, abs(new - rate[j]))
            rate[j] = new
        if moved < 1e-6:
            break
    return rate


def measured_kw(states: dict[str, list[tuple[datetime, float]]],
                power: list[tuple[datetime, float]]) -> tuple[dict[str, float], dict[str, float]]:
    """Richtwerte, ersetzt durch gemessene Leistung, wo das Auto sie im Stand gemeldet hat.

    Tesla meldet die Leistung nur in ganzen kW – für Klima, Kabinenschutz und Akkuheizung reicht das,
    für das wache Auto (≈ 0,2 kW) nicht. Gezählt wird nur, wenn genau dieser Verbraucher lief.
    Negative Werte sind Laden (z. B. −130 kW am Supercharger), kein Verbrauch, und zählen nicht."""
    prior = dict(DEFAULT_KW)
    series = {k: v for k, v in states.items() if v}
    times = {k: [p[0] for p in v] for k, v in series.items()}
    seen: dict[str, list[float]] = {k: [] for k in MEASURED}
    for ts, kw in power:
        if kw < 0:
            continue
        now = {k: _value_at(series[k], times[k], ts) for k in series}
        if now.get("awake") != 1:
            continue
        on = [k for k in MEASURED if now.get(k) == 1 or (k == "climate" and now.get("precondition") == 1)]
        if len(on) == 1:
            seen[on[0]].append(kw)
    measured = {}
    for k, values in seen.items():
        if len(values) >= MEASURED_MIN:
            measured[k] = sum(values) / len(values)
            prior[k] = max(0.0, measured[k] - prior["awake"])
    return prior, measured


def breakdown(periods: list[dict], states: dict[str, list[tuple[datetime, float]]],
              kwh_pct: float | None, price: float | None, sources: dict[str, dict] | None,
              power: list[tuple[datetime, float]] | None = None, total_pct_day: float | None = None) -> dict | None:
    """Aufteilung des Standverlusts. periods: Standzeiten aus stats.standby (start, end, hours, drop).

    total_pct_day: Verlust pro Tag über alle Standzeiten. Die Anteile kommen nur aus Standzeiten mit bekanntem
    Fahrzeugzustand; auf den Gesamtwert verteilt ergeben die Teile zusammen genau ihn."""
    sources = sources or {}
    gaps = missing(sources)
    if not states.get("awake"):
        return {"parts": [], "source": "none", "sources": sources, "missing": gaps} if sources else None
    # Nur Standzeiten, seit es Zustände gibt – davor wäre alles „ohne Daten“.
    since = states["awake"][0][0]
    periods = [p for p in periods if p["start"] >= since]
    if len(periods) < MIN_PERIODS:
        return {"parts": [], "source": "too_little", "sources": sources, "missing": gaps,
                "periods": len(periods), "need": MIN_PERIODS}
    per_kwh = kwh_pct or FALLBACK_KWH_PCT
    rows = []
    used = []
    skipped = 0
    for p in periods:
        h = hours(states, p["start"], p["end"])
        # Lieferte HA in dieser Standzeit meist keinen Zustand (etwa weil die Tesla-Integration hing),
        # sagt ihre Aufteilung nichts: Sie bliebe fast ganz „ohne Daten“ und verzerrte die übrigen.
        if p["hours"] > 0 and h["unknown"] / p["hours"] > 1 - MIN_COVERAGE:
            skipped += 1
            continue
        p["split"] = h
        rows.append((h, p["drop"] * per_kwh))
        used.append(p)
    if len(used) < MIN_PERIODS:
        return {"parts": [], "source": "too_little", "sources": sources, "missing": gaps,
                "periods": len(used), "need": MIN_PERIODS, "skipped": skipped}
    periods = used
    total_h = sum(p["hours"] for p in periods)
    unknown_h = sum(h["unknown"] for h, _ in rows)
    if total_h <= 0 or unknown_h / total_h > 1 - MIN_COVERAGE:
        return {"parts": [], "source": "too_little", "sources": sources, "missing": gaps,
                "periods": len(periods), "need": MIN_PERIODS, "coverage": round(1 - unknown_h / total_h, 2) if total_h else 0}
    prior, measured_parts = measured_kw(states, power or [])
    learned = len(rows) >= LEARN_MIN_PERIODS
    rate = fit(rows, prior) if learned else dict(prior)
    # Angezeigt wird, was ohne den Verbraucher wegfiele: seine eigene Leistung plus das wache Auto,
    # solange er es wach hält. "awake" bleibt nur, was ohne erkennbaren Grund wach war.
    model = {j: sum(rate[j] * h[j] for h, _ in rows) for j in PARTS}
    for j in BASE_OWNER:
        model[j] += sum(rate["awake"] * h.get("base_" + j, 0.0) for h, _ in rows)
    model["awake"] = sum(rate["awake"] * h.get("base_awake", 0.0) for h, _ in rows)
    measured = sum(kwh for _, kwh in rows)
    predicted = sum(model.values())
    scale = measured / predicted if predicted > 0 else 0.0
    days = total_h / 24
    parts = []
    for j in PARTS:
        kwh = model[j] * scale
        part_h = sum(h.get("base_awake", 0.0) if j == "awake" else h[j] for h, _ in rows)
        if part_h <= 0:
            continue
        share = kwh / measured if measured > 0 else 0.0
        pct_day = share * total_pct_day if total_pct_day is not None else kwh / days / per_kwh
        kwh_day = pct_day * per_kwh
        parts.append({
            "key": j,
            "share": round(share, 3),
            "kwh_day": round(kwh_day, 2) if kwh_pct else None,
            "pct_day": round(pct_day, 2),
            "cost_month": round(kwh_day * 30 * price, 2) if kwh_pct and price else None,
            "hours_day": round(part_h / days, 1),
            "kw": round(rate[j], 3),
            "measured_kw": round(measured_parts[j], 1) if j in measured_parts else None,
        })
    parts.sort(key=lambda x: -x["share"])
    recent = sorted(periods, key=lambda p: p["end"])[-RECENT:]
    return {
        "source": "learned" if learned else "estimate",
        "parts": parts,
        "wakes_day": round(sum(h["wakes"] for h, _ in rows) / days, 1),
        "awake_hours_day": round(sum(h["awake"] for h, _ in rows) / days, 1),
        "coverage": round(1 - unknown_h / total_h, 2),
        "sources": sources,
        "missing": gaps,
        "periods": len(periods),
        "skipped": skipped,
        "recent": [{
            "start": p["start"].isoformat(timespec="seconds"), "end": p["end"].isoformat(timespec="seconds"),
            "hours": round(p["hours"], 1), "pct": round(p["drop"], 1),
            "kwh": round(p["drop"] * kwh_pct, 1) if kwh_pct else None,
            **{k: round(p["split"][k], 1) for k in PARTS}, "awake_only": round(p["split"].get("base_awake", 0.0), 1),
            "wakes": p["split"]["wakes"],
        } for p in reversed(recent)],
    }


def missing(sources: dict[str, dict]) -> list[str]:
    """Zustände, für die in HA keine aktive Entität gefunden wurde (deaktiviert oder nicht vorhanden)."""
    return [k for k in STATES if not sources.get(k) or sources[k].get("disabled")]
