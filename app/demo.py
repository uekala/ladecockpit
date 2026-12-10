"""Demodaten: erfundene, aber realistische Ladungen, damit die App ohne Zugangsdaten läuft."""
from __future__ import annotations

import dataclasses
import math
from datetime import UTC, datetime, timedelta

from . import carimage, checks, drain, preheat, unplug
from .analytics import _unplug_insights, build_dashboard
from .config import Settings

# Preis je Zeitfenster und Aufschlag je Standort (Annahmen der Demo, keine echten Tesla-Preise)
_SLOT_PRICE = [(0, 6, 0.34), (6, 11, 0.45), (11, 16, 0.49), (16, 20, 0.53), (20, 24, 0.37)]
_SITE_ADJ = {"Weiterstadt": 0.0, "Mainz": -0.02, "Frankfurt Flughafen": 0.03, "Wiesbaden": -0.01,
             "Bad Homburg": 0.02, "IONITY Weiskirchen": 0.10, "EnBW Ladepark Darmstadt": 0.12}
# Standorte für eine Fremdsäule, bezahlt mit Tesla MultiPass (Betreiber im Namen,
# wie in Teslas Historie)
_MULTIPASS = {"IONITY Weiskirchen", "EnBW Ladepark Darmstadt"}

# (days ago, hour, minute, site, kWh, duration in min, idle fee)
_PLAN = [
    (26, 19, 40, "Weiterstadt", 41.8, 31, 0.0),
    (24, 19, 5, "Mainz", 33.0, 52, 0.0),        # nach langer Fahrt, Akku nicht vorkonditioniert: langsam
    (21, 12, 5, "Frankfurt Flughafen", 38.2, 28, 0.0),
    (19, 10, 30, "EnBW Ladepark Darmstadt", 27.3, 25, 0.0),
    (16, 21, 15, "Mainz", 44.6, 33, 0.0),
    (13, 17, 30, "Weiterstadt", 22.4, 17, 2.40),
    (11, 14, 20, "Bad Homburg", 29.7, 22, 0.0),
    (9, 7, 50, "Wiesbaden", 35.9, 27, 0.0),
    (6, 22, 10, "Mainz", 46.1, 34, 0.0),
    (4, 13, 5, "IONITY Weiskirchen", 31.5, 26, 0.0),
    (2, 18, 18, "Weiterstadt", 18.0, 14, 0.0),
]
PACK_KWH = 75.0
LONG_TRIPS = {24: 190.0}  # vor Tagen: gefahrene km in den Stunden vor der Ladung dieses Tages
HOME_PRICE = 0.31
KM_PER_DAY = 62.0


def _price(hour: int, site: str) -> float:
    base = next(p for a, b, p in _SLOT_PRICE if a <= hour < b)
    return round(base + _SITE_ADJ.get(site, 0.0), 2)


def demo_sessions(settings: Settings, now: datetime) -> list[dict]:
    today = now.astimezone(settings.tz).replace(second=0, microsecond=0)
    push_since = now - timedelta(days=5)
    out = []
    for i, (days, hh, mm, site, kwh, dur, idle) in enumerate(_PLAN):
        start = (today - timedelta(days=days)).replace(hour=hh, minute=mm)
        stop = start + timedelta(minutes=dur)
        price = _price(hh, site)
        listed = round(kwh * price, 2)
        credit = 10.0 if i == 0 else 0.0              # die erste Ladung wurde teils mit Tesla-Guthaben bezahlt
        charge = round(listed - credit, 2)
        start_utc = start.astimezone(UTC)
        out.append({
            "session_id": f"demo-{1000 + i}",
            "vin": "DEMO",
            "site": site,
            "country": "DE",
            "start_ts": start_utc.isoformat(timespec="seconds"),
            "stop_ts": stop.astimezone(UTC).isoformat(timespec="seconds"),
            "unlatch_ts": (stop + timedelta(minutes=12 if idle else 3)).astimezone(UTC).isoformat(timespec="seconds"),
            "kwh": kwh,
            "charge_cost": charge,
            "idle_fee": idle,
            "other_fee": 0.0,
            "total": round(charge + idle, 2),
            "currency": "EUR",
            "price": round(charge / kwh, 4),
            "list_cost": listed,
            "list_price": price,
            "credit": credit,
            "net_total": round((charge + idle) / 1.19, 2),
            "invoices": [{"id": f"demo-inv-{i}", "name": f"invoice-{i}.pdf", "type": "IMMEDIATE"}],
            "push_state": "pushed" if start_utc >= push_since else "backfill",
            "network": "multipass" if site in _MULTIPASS else "supercharger",
        })
    out.sort(key=lambda s: s["start_ts"], reverse=True)
    return out


def _demo_temp(t: datetime, now: datetime) -> float:
    """Herbst: von etwa 16 °C vor fünf Wochen bis auf etwa 3 °C, nachmittags wärmer."""
    days_ago = (now - t).total_seconds() / 86400
    daily = 3.0 + 13.0 * min(days_ago, 35) / 35 + 2.5 * math.sin(days_ago * 1.7)
    return round(daily + 3.0 * math.sin((t.hour - 9) / 24 * 2 * math.pi), 1)


def demo_readings(settings: Settings, sessions: list[dict], now: datetime) -> dict:
    """Simuliert 35 Tage Akku, Reichweite, Kilometerstand und Außentemperatur: fährt morgens und
    abends (mehr Energie bei Kälte), lädt am Supercharger bis 70 % und samstags zu Hause."""
    tz = settings.tz
    start = (now - timedelta(days=35)).astimezone(tz).replace(hour=6, minute=0, second=0, microsecond=0)
    charges = sorted((datetime.fromisoformat(s["start_ts"]), s["kwh"]) for s in sessions)
    trip_days = {(now.astimezone(tz) - timedelta(days=d)).date(): km for d, km in LONG_TRIPS.items()}
    trips = [(w, trip_days[w.astimezone(tz).date()]) for w, _ in charges if w.astimezone(tz).date() in trip_days]
    soc, odo = 55.0, 4180.0
    soc_pts, odo_pts, range_pts, temp_pts, home = [], [], [], [], []
    t = start
    end = now - timedelta(hours=15)  # danach ist das Auto offline (geparkt ohne Empfang)
    while t < end:
        t += timedelta(hours=1)
        temp = _demo_temp(t, now)
        utc = t.astimezone(UTC)
        if t.hour % 3 == 0:
            temp_pts.append((utc, temp))
        drove = 0.0
        if t.hour == 8:
            drove = KM_PER_DAY * (0.55 if t.weekday() < 5 else 0.3)
        elif t.hour == 18:
            drove = KM_PER_DAY * (0.45 if t.weekday() < 5 else 0.6)
        drove += sum(km for w, km in trips if w - timedelta(hours=2) < t <= w - timedelta(hours=1))
        per_km = 0.150 * (1 + max(0.0, 15.0 - temp) * 0.015)
        soc -= drove * per_km / PACK_KWH * 100 + 0.03
        odo += drove
        charged = False
        for when, kwh in charges:
            if t - timedelta(hours=1) < when <= t:
                soc = min(70.0, soc + kwh * 0.92 / PACK_KWH * 100)
                charged = True
        if t.weekday() == 5 and t.hour == 10:      # at home: 11 kW for two hours
            home.append((utc, 22.0, round(22.0 * HOME_PRICE, 2)))
            soc = min(80.0, soc + 22.0 * 0.9 / PACK_KWH * 100)
            charged = True
        soc = max(soc, 4.0)
        about_to_charge = any(t < w <= t + timedelta(hours=1) for w, _ in charges)
        if drove or charged or about_to_charge:
            soc_pts.append((utc, round(soc)))
            odo_pts.append((utc, round(odo, 1)))
            age = (now - t).days
            range_pts.append((utc, round(soc * (5.74 - 0.0012 * (35 - age)))))
    since_14 = now - timedelta(days=14)
    return {
        "soc": [p for p in soc_pts if p[0] >= since_14],
        "soc_last": soc_pts[-1],
        "range_last": range_pts[-1],
        "odometer": odo_pts,
        "soc_long": soc_pts,
        "range_long": range_pts,
        "temp": temp_pts,
        "home": home,
        "states": _demo_states(start, end, tz),
        "drain_sources": {k: {"entity": f"demo.{k}", "disabled": False} for k in drain.STATES},
        # Werte der Tesla-Integration: Ladelimit aus dem Auto, Navigation mit Ladestopp, ein Reifen zu weich
        "vehicle": {"as_of": now.isoformat(timespec="seconds"), "charge_limit": 80,
                    "route": {"destination": "Hamburg", "arrival_soc": 23, "minutes": 214},
                    "conditioning": {"battery": True, "cabin": True, "inside_temp": 12.5, "target_temp": 21.0},
                    "tires": {"pressure": {"fl": 2.9, "fr": 2.9, "rl": 2.5, "rr": 2.9}, "warn": ["rl"], "unit": "bar"}},
    }


def _demo_states(start: datetime, end: datetime, tz) -> dict:
    """Wach/schlafend und was dabei lief: werktags 9–17 Uhr Wächter an der Arbeit, abends weckt eine App
    das Auto kurz, bei Kälte heizt der Akku vor der Fahrt am Morgen."""
    out: dict[str, list] = {k: [] for k in drain.STATES}

    def put(key: str, t: datetime, value: float) -> None:
        if not out[key] or out[key][-1][1] != value:
            out[key].append((t.astimezone(UTC), value))

    day = start.replace(hour=0)
    while day < end:
        work = day.weekday() < 5
        steps = [(0, "awake", 0.0), (7.5, "awake", 1.0), (7.5, "heater", 1.0), (7.5, "climate", 1.0),
                 (8, "heater", 0.0), (8, "climate", 0.0), (9, "awake", 0.0 if not work else 1.0),
                 (9, "sentry", 1.0 if work else 0.0), (17, "sentry", 0.0), (17.5, "awake", 1.0),
                 (19, "awake", 0.0), (22, "awake", 1.0), (22.35, "awake", 0.0)]
        if day.toordinal() % 7 == 3:      # ab und zu kein Empfang (Tiefgarage)
            steps.append((19, "awake", drain.UNKNOWN))
            steps.append((22, "awake", drain.UNKNOWN))
            steps.append((22.35, "awake", drain.UNKNOWN))
        for hour, key, value in sorted(steps, key=lambda x: x[0]):
            t = day + timedelta(hours=hour)
            if t < end:
                put(key, t, value)
        day += timedelta(days=1)
    return out


def build_demo(settings: Settings) -> dict:
    now = datetime.now(UTC)
    sessions = demo_sessions(settings, now)
    readings = demo_readings(settings, sessions, now)
    inv_total = sum(s["total"] for s in sessions)
    inv_kwh = sum(s["kwh"] for s in sessions)
    demo_settings = dataclasses.replace(settings, ent_cost_total="demo", ent_kwh_total="demo")
    # Gerade lädt das Auto an einem Supercharger: Es kam mit etwa 30 % weniger als beim letzten
    # Messwert an (seitdem gefahren), steckt seit 12 Minuten und gewinnt etwa 2 % pro Minute.
    plugged = max(12, readings["soc_last"][1] - 30)
    rising = [(now - timedelta(minutes=12 - m), round(plugged + m * 1.9)) for m in range(0, 12, 2)]
    soc_now = round(plugged + 12 * 1.9)
    readings["soc"] = readings["soc"] + rising
    readings["soc_long"] = readings["soc_long"] + rising
    readings["budget"] = 120.0          # Monatsbudget (budget.py)
    # Freie Plätze an den Superchargern rund ums Auto (nearby.py)
    readings["nearby"] = {"as_of": (now - timedelta(minutes=3)).isoformat(), "sites": [
        {"name": "Weiterstadt", "km": 4.2, "free": 9, "total": 20, "closed": False},
        {"name": "Darmstadt", "km": 11.8, "free": 1, "total": 8, "closed": False},
        {"name": "Mörfelden", "km": 17.5, "free": 0, "total": 12, "closed": False}]}
    # Zwei Termine mit Ort für den Ladeplan aus dem Kalender (calendarplan.py)
    day = now.astimezone(settings.tz).replace(hour=9, minute=30, second=0, microsecond=0)
    readings["calendar"] = [
        {"start": (day + timedelta(days=2)).astimezone(UTC).isoformat(), "all_day": False,
         "title": "Kundentermin", "place": "Hamburg", "km": 118.0, "approx": False},
        {"start": (day + timedelta(days=4, hours=5)).astimezone(UTC).isoformat(), "all_day": False,
         "title": "Sport", "place": "Köln", "km": 42.0, "approx": False},
    ]
    live = {
        "available": True,
        "raw": {"charging": "charging",
                "time_to_full": (now + timedelta(minutes=max(4, settings.soc_target - plugged - 23) / 1.6)).isoformat(timespec="seconds")},
        "values": {
            "soc": soc_now,
            "range": round(soc_now * 5.7),
            "charge_power": 104.0,
            "cost_total": round(inv_total * 1.07, 2),     # e.g. estimated prices booked by hand
            "kwh_total": round(inv_kwh * 0.93, 2),        # car-reported kWh < billed kWh
            "fuel_month": 41.30,
            "fuel_consumption": 7.2,                       # comparison car, L/100 km
            "fuel_price": 1.79,                            # per litre
        },
        "units": {"odometer": "km", "range": "km", "charge_power": "kW"},
    }
    meta = {
        "mode": "demo",
        "setup": {
            "tesla_configured": True, "tesla_connected": True, "tesla_auth_error": None,
            "ha_configured": True, "ha_ok": True, "ha_error": None,
            "redirect_uri": settings.tesla_redirect_uri,
            "push_since": (now - timedelta(days=5)).isoformat(timespec="seconds"),
            "entities": ["soc", "range", "odometer", "charging"],
            "addon": False,
            "checks": _demo_checks(settings, soc_now, now),
        },
        "sync": {
            "last": (now - timedelta(hours=2)).isoformat(timespec="seconds"),
            "next": (now + timedelta(hours=4)).isoformat(timespec="seconds"),
            "error": None, "burst": False,
        },
        "api_calls": {"data": 38},
    }
    d = build_dashboard(sessions=sessions, live=live, readings=readings,
                        settings=demo_settings, meta=meta, now=now)
    if not d.get("unplug"):
        # Die Demo hat zu wenige Akkuwerte beim Laden für ein eigenes Profil: ein typisches nehmen.
        prof = unplug.demo_profile()
        st = d["status"]
        d["unplug"] = {"profile": prof,
                       "review": {"sessions": 11, "over": 6, "knee": prof["knee"], "over_min": 14, "over_pct": 17,
                                  "fast_min": 4, "extra_min": 10},
                       "live": unplug.live(prof, soc=soc_now, charging=True, power=104.0, target=st["target"],
                                           floor=st["floor"], route=None, now=now)}
        d["insights"] = _unplug_insights(settings.lang, d["unplug"], settings.tz) + d["insights"]
    if not d.get("drift"):
        d["drift"] = {"days": 21, "distance": 812, "temp": 3.0, "actual": 26.8, "expected": 24.1, "more_pct": 11,
                      "kwh_actual": 20.1, "kwh_expected": 18.1, "extra_cost_100": 0.84, "base_days": 96,
                      "base_since": "2026-06-01", "flag": True}
    if not d.get("preheat"):
        d["preheat"] = preheat.demo()
    d["car"] = carimage.describe(carimage.normalize(None), settings.lang, auto=True)
    return d


def _demo_checks(settings: Settings, soc_now: float, now: datetime) -> dict:
    """Die Einrichtungsprüfung der Demo: jeder Schritt erledigt, ein Tipp, die Entitäten des Beispielautos."""
    lang = settings.lang if settings.lang in checks.TEXTS else "en"
    ents = checks.entity_report(
        {"soc": "sensor.my_tesla_battery_level", "range": "sensor.my_tesla_battery_range",
         "charging": "sensor.my_tesla_charging", "charge_power": "sensor.my_tesla_charger_power",
         "fuel_price": "sensor.fuel_price_e10"},
        {"available": True, "raw": {"soc": str(soc_now), "range": str(round(soc_now * 5.7)),
                                    "charging": "charging", "charge_power": "104", "fuel_price": "1.79"},
         "values": {"soc": soc_now, "range": round(soc_now * 5.7), "charge_power": 104.0, "fuel_price": 1.79},
         "units": {"soc": "%", "range": "km", "charge_power": "kW", "fuel_price": "€"}},
        lang)
    hint_list = [{"id": "no_home", "level": "tip",
                  "text": checks.TEXTS[lang]["no_home"].format(option=checks.OPTION[lang]["entity_home_energy"])}]
    live_like = dataclasses.replace(settings, tesla_client_id="demo", ha_url="http://homeassistant", ha_token="demo")
    when = (now - timedelta(hours=2)).astimezone(settings.tz)
    state = {"tesla_connected": True, "last_sync": when.isoformat(), "sessions": 12, "ha_ok": True,
             "when": f"{when:%d.%m. %H:%M}" if lang == "de" else f"{when:%b} {when.day}, {when:%H:%M}"}
    return {"hints": hint_list, "hidden_note": None, "entities": ents,
            "steps": checks.steps(live_like, state, ents, hint_list, lang)}
