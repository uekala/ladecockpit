"""Turns invoices + readings + Home Assistant values into the dashboard JSON."""
from __future__ import annotations

import itertools
from collections import Counter
from datetime import UTC, datetime, timedelta
from urllib.parse import quote

from . import (
    alerts,
    budget,
    calendarplan,
    config,
    drift,
    i18n,
    nearby,
    networks,
    preheat,
    route,
    stations,
    stats,
    tomorrow,
    unplug,
    vehicle,
    yearreview,
)
from .config import Settings
from .networks import MULTIPASS, SUPERCHARGER

DRAIN_TIP_SHARE = 0.25   # ab diesem Anteil am Standverlust nennt der Tipp den Verbraucher

MIN_SLOT_SESSIONS = 3
MIN_DISTANCE_FOR_CONSUMPTION = 100  # unter 100 km verzerren kurze Monatsstrecken Verbrauch und Kosten pro 100 km
SITE_RADAR_MIN = 3     # Ladungen an einem Standort, bevor er ein eigenes Radar bekommt
SITE_RADAR_MAX = 8
SLOT_HOURS = [("night", 0, 6), ("morning", 6, 11), ("midday", 11, 16), ("afternoon", 16, 20), ("evening", 20, 24)]
USD_PER_DATA_CALL = 0.002
MONTHLY_CREDIT_USD = 10.0
SLOW_RECENT = timedelta(days=45)  # ältere langsame Ladungen bekommen keinen Tipp mehr
TOMORROW_TIP_HOUR = 16            # ab dieser Uhrzeit steht „reicht es bis morgen?“ als Tipp im Cockpit
PREHEAT_TIP_MIN = 2               # so viele Minuten je Ladung muss das Vorheizen sparen, damit es sich „lohnt“
REVIEW_TIP_MIN = 5                # Minuten je Ladung über dem Knick, ab denen der Rückblick ein Tipp ist


def _iso(dt: datetime | None) -> str | None:
    return dt.isoformat(timespec="seconds") if dt else None


def _month_key(dt: datetime) -> str:
    return f"{dt.year}-{dt.month:02d}"


def _stats(items: list[dict]) -> dict:
    """Summen der Ladungen. avg_price ist, was du pro kWh bezahlt hast; list_price ist der eigene
    Preis des Superchargers vor Gutschriften – immer diesen nehmen, wenn Preise verglichen werden."""
    kwh = sum(i["kwh"] for i in items)
    charge = sum(i["charge_cost"] or 0.0 for i in items)
    total = sum(i["total"] for i in items)
    idle = sum(i["idle_fee"] or 0.0 for i in items)
    listed = sum(i["list_cost"] if i.get("list_cost") is not None else (i["charge_cost"] or 0.0) for i in items)
    credit = sum(i.get("credit") or 0.0 for i in items)
    return {
        "sessions": len(items),
        "kwh": round(kwh, 1),
        "cost": round(total, 2),
        "charge_cost": round(charge, 2),
        "idle": round(idle, 2),
        "credit": round(credit, 2),
        "avg_price": round(charge / kwh, 4) if kwh else None,
        "list_price": round(listed / kwh, 4) if kwh else None,
    }


def _hours(x: dict) -> float | None:
    """Ladedauer in Stunden (Start bis Ende), nur für Ladungen von mindestens 3 Minuten."""
    if not (x.get("start_ts") and x.get("stop_ts")):
        return None
    h = (datetime.fromisoformat(x["stop_ts"]) - datetime.fromisoformat(x["start_ts"])).total_seconds() / 3600
    return h if h >= 0.05 else None


def _avg_kw(items: list[dict]) -> float | None:
    timed = [(x["kwh"], _hours(x)) for x in items if x.get("kwh")]
    timed = [(k, h) for k, h in timed if h]
    hours = sum(h for _, h in timed)
    return round(sum(k for k, _ in timed) / hours) if hours else None


def _home_sum(home: list, start: datetime | None = None, end: datetime | None = None) -> dict:
    """Laden zu Hause in einem Zeitraum: kWh, Kosten (der Schritte mit Preis) und Durchschnittspreis."""
    steps = [h for h in home if (start is None or h[0] >= start) and (end is None or h[0] < end)]
    kwh = sum(h[1] for h in steps)
    priced = [h for h in steps if h[2] is not None]
    cost = sum(h[2] for h in priced)
    priced_kwh = sum(h[1] for h in priced)
    return {"kwh": round(kwh, 1), "cost": round(cost, 2) if priced else None,
            "avg_price": round(cost / priced_kwh, 4) if priced_kwh else None}


def _distance(odo: list[tuple[datetime, float]], items: list[dict], home: list | None = None,
              ref_kwh_per_100: float | None = None) -> dict:
    """Strecke aus den Kilometerständen und Kosten/Energie allen Ladens im selben Zeitraum
    (Rechnungen plus Laden zu Hause).

    Mit ref_kwh_per_100 kosten 100 km diesen Verbrauch zum Durchschnittspreis der Ladungen im Zeitraum.
    In kurzen Zeiträumen passt geladene Energie nicht zur gefahrenen Strecke: Eine Ladung am Monatsanfang
    reicht für Fahrten danach, und gefahren wird mit Strom aus dem Vormonat."""
    out = {"distance": None, "distance_since": None, "per_100": None, "kwh_per_100": None, "distance_cost": None}
    if len(odo) < 2:
        return out
    dist = odo[-1][1] - odo[0][1]
    since = odo[0][0]
    out["distance"] = round(dist)
    out["distance_since"] = since
    covered = [x for x in items if x["_local"] >= since]
    at_home = _home_sum(home or [], since, odo[-1][0] + timedelta(seconds=1))
    if dist >= MIN_DISTANCE_FOR_CONSUMPTION and (covered or at_home["kwh"]):
        # Laufende Energiekosten: Blockiergebühren sind keine Kosten für die gefahrene Strecke.
        cost = sum(x["charge_cost"] if x.get("charge_cost") is not None else x["total"] for x in covered) + (at_home["cost"] or 0.0)
        kwh = sum(x["kwh"] for x in covered) + at_home["kwh"]
        kwh_100 = kwh / dist * 100
        if ref_kwh_per_100 and kwh:
            kwh_100 = ref_kwh_per_100
            cost = kwh_100 * dist / 100 * (cost / kwh)
        out["per_100"] = round(cost / dist * 100, 2)
        out["distance_cost"] = round(cost, 2)    # what the distance cost, unrounded per 100 km
        out["kwh_per_100"] = round(kwh_100, 1)
    return out


CONSUMPTION_DAYS = 365          # Verbrauch aus bis zu einem Jahr Laden und Fahren
CONSUMPTION_MIN_DISTANCE = 500  # darunter gleichen sich Ladungen und Fahrten nicht genug aus


def _consumption(odo: list[tuple[datetime, float]], items: list[dict], home: list | None,
                 end: datetime) -> float | None:
    """Verbrauch in kWh/100 km aus allem Laden und Fahren in den CONSUMPTION_DAYS Tagen vor end."""
    window = [p for p in odo if end - timedelta(days=CONSUMPTION_DAYS) <= p[0] < end]
    if len(window) < 2 or window[-1][1] - window[0][1] < CONSUMPTION_MIN_DISTANCE:
        return None
    covered = [x for x in items if x["_local"] < end]
    return _distance(window, covered, [h for h in (home or []) if h[0] < end])["kwh_per_100"]


OFFLINE_ESTIMATE_DAYS = 0.5   # ab einem halben Tag ohne Empfang den Akkustand aus dem Standverlust schätzen
SEASON_DAYS = 365          # Sommer- und Winterzeit aus den letzten zwölf Monaten
SEASON_MIN_DISTANCE = 300  # weniger Strecke ergibt keinen belastbaren Verbrauch
SEASON_MAX_STEP = 3000     # größere Sprünge im Kilometerstand sind Messfehler
SEASON_MIN_GAP = 5         # ab so viel Prozent Unterschied gibt es einen Tipp


def _is_summer(ts: datetime, tz) -> bool:
    """Sommerzeit nach der Zeitzone der Einstellungen; ohne Zeitumstellung April bis September."""
    local = ts.astimezone(tz)
    jan = datetime(local.year, 1, 15, 12, tzinfo=tz).utcoffset()
    jul = datetime(local.year, 7, 15, 12, tzinfo=tz).utcoffset()
    if jan != jul:
        return bool(local.dst())
    return 4 <= local.month <= 9


QUARTERS = ("winter", "spring", "summer", "autumn")


def _southern(year: int, tz) -> bool:
    """Südhalbkugel: Die Zeitzone hat im Januar Sommerzeit, im Juli nicht."""
    jan = datetime(year, 1, 15, 12, tzinfo=tz)
    jul = datetime(year, 7, 15, 12, tzinfo=tz)
    return bool(jan.dst()) and not jul.dst()


def _quarter(ts: datetime, tz) -> str:
    """Meteorologische Jahreszeit: Dezember–Februar Winter, März–Mai Frühling, Juni–August Sommer,
    September–November Herbst; auf der Südhalbkugel um ein halbes Jahr versetzt."""
    local = ts.astimezone(tz)
    month = local.month
    if _southern(local.year, tz):
        month = (month + 5) % 12 + 1
    return QUARTERS[(month % 12) // 3]


def _season_row(sid: str, s: dict, battery: float | None = None) -> dict:
    """battery: kWh, die im Zeitraum netto aus dem Akku kamen (None: unbekannt, dann zählt nur das Laden)."""
    solid = s["distance"] >= SEASON_MIN_DISTANCE and s["kwh"] > 0
    used = s["kwh"] + (battery or 0.0)
    return {"id": sid, "distance": round(s["distance"]), "kwh": round(s["kwh"], 1),
            "cost": round(s["cost"], 2), "sessions": s["sessions"],
            "kwh_per_100": round(used / s["distance"] * 100, 1) if solid else None,
            "per_100": round(used * s["cost"] / s["kwh"] / s["distance"] * 100, 2) if solid else None,
            "avg_price": round(s["cost"] / s["kwh"], 4) if s["kwh"] else None}


def _spans(start: datetime, end: datetime, key) -> list[tuple[str, datetime, datetime]]:
    """[start, end] an den Stellen geteilt, an denen key(ts) wechselt (auf die Minute genau)."""
    out, begin, t = [], start, start
    while t < end:
        nxt = min(t + timedelta(days=1), end)
        if key(nxt) != key(t):
            lo, hi = t, nxt
            while hi - lo > timedelta(minutes=1):
                mid = lo + (hi - lo) / 2
                lo, hi = (mid, hi) if key(mid) == key(t) else (lo, mid)
            out.append((key(t), begin, hi))
            begin = hi
        t = nxt
    out.append((key(end), begin, end))
    return out


def _season_battery(groups: list[tuple[dict, object]], soc: list | None, kwh_pct: float | None,
                    start: datetime, end: datetime) -> dict[tuple[int, str], float] | None:
    """kWh aus dem Akku je Zeitraum, über alle seine Abschnitte. None, wenn an einer Grenze der Akkustand
    fehlt oder ein Zeitraum damit keinen Verbrauch mehr hätte: Dann zählt überall nur das Laden."""
    out = {}
    for n, (sums, key) in enumerate(groups):
        for sid, a, b in _spans(start, end, key):
            kwh = stats.from_battery(soc, kwh_pct, a, b)
            if kwh is None:
                return None
            out[n, sid] = out.get((n, sid), 0.0) + kwh
        if any(s["kwh"] > 0 and s["kwh"] + out.get((n, sid), 0.0) <= 0 for sid, s in sums.items()):
            return None
    return out


def _seasons(odo: list[tuple[datetime, float]], priced: list[dict], home: list, tz,
             now_utc: datetime, soc: list[tuple[datetime, float]] | None = None,
             kwh_pct: float | None = None) -> dict | None:
    """Verbrauch und Kosten pro 100 km der letzten zwölf Monate, einmal geteilt in Winter- und Sommerzeit
    und einmal in die vier meteorologischen Jahreszeiten: Strecke aus dem Kilometerstand, Energie und
    Kosten aus den Rechnungen plus Laden zu Hause. Verbrauch und Kosten pro 100 km rechnen den Akkustand an
    den Grenzen mit, sonst zahlt der Winter für Kilometer, die im Sommer den Akku geleert haben."""
    since = now_utc - timedelta(days=SEASON_DAYS)
    empty = lambda: {"distance": 0.0, "kwh": 0.0, "cost": 0.0, "sessions": 0}  # noqa: E731
    halves = {sid: empty() for sid in ("winter", "summer")}
    quarters = {sid: empty() for sid in QUARTERS}

    def half(ts: datetime) -> str:
        return "summer" if _is_summer(ts, tz) else "winter"

    def quarter(ts: datetime) -> str:
        return _quarter(ts, tz)

    def buckets(ts: datetime) -> tuple[dict, dict]:
        return halves[half(ts)], quarters[quarter(ts)]

    points = [p for p in odo if p[0] >= since]
    if len(points) < 2:
        return None
    # Energie zählt nur, wo es auch Strecke gibt: ab dem ersten Kilometerstand und nicht in
    # Lücken, deren Sprung als Messfehler verworfen wurde. Sonst teilt sich das Laden vor dem
    # Beginn der Aufzeichnung auf zu wenig Kilometer auf.
    start = points[0][0]
    skipped = []
    for (t1, a), (t2, b) in itertools.pairwise(points):
        if 0 < b - a < SEASON_MAX_STEP:
            for s in buckets(t2):
                s["distance"] += b - a
        elif b - a >= SEASON_MAX_STEP:
            skipped.append((t1, t2))

    def covered(ts: datetime) -> bool:
        return ts >= start and not any(t1 < ts <= t2 for t1, t2 in skipped)

    for x in priced:
        if covered(x["_local"]):
            for s in buckets(x["_local"]):
                s["kwh"] += x["kwh"]
                s["cost"] += x["total"]
                s["sessions"] += 1
    for ts, kwh, cost in home:
        if covered(ts):
            for s in buckets(ts):
                s["kwh"] += kwh
                s["cost"] += cost or 0.0

    battery = None if skipped else _season_battery([(halves, half), (quarters, quarter)], soc, kwh_pct, start, now_utc)
    battery = battery or {}
    out = [_season_row(sid, s, battery.get((0, sid))) for sid, s in halves.items()]
    by_quarter = [_season_row(sid, s, battery.get((1, sid))) for sid, s in quarters.items()]
    if not any(s["kwh_per_100"] for s in out + by_quarter):
        return None
    winter, summer = out
    result = {"seasons": out, "current": "summer" if _is_summer(now_utc, tz) else "winter",
              "kwh_diff_pct": None, "cost_diff_pct": None,
              "quarters": by_quarter, "current_quarter": _quarter(now_utc, tz)}
    if winter["kwh_per_100"] and summer["kwh_per_100"]:
        result["kwh_diff_pct"] = round((winter["kwh_per_100"] / summer["kwh_per_100"] - 1) * 100)
        if summer["per_100"]:
            result["cost_diff_pct"] = round((winter["per_100"] / summer["per_100"] - 1) * 100)
    return result


def distance_unit(units: dict) -> str:
    """km oder mi, je nachdem, was die Entitäten von Kilometerstand bzw. Reichweite melden."""
    unit = units.get("odometer") or units.get("range") or "km"
    return "mi" if unit.lower().startswith("mi") else "km"


def _month_bounds(key: str, tz) -> tuple[datetime, datetime]:
    y, m = (int(v) for v in key.split("-"))
    start = datetime(y, m, 1, tzinfo=tz)
    end = datetime(y + (m == 12), m % 12 + 1, 1, tzinfo=tz)
    return start, end


def _per_day(points: list[tuple[datetime, float]], now: datetime) -> float | None:
    if len(points) < 2:
        return None
    span = (now - points[0][0]).total_seconds() / 86400
    if span < 1:
        return None
    return (points[-1][1] - points[0][1]) / span


def _forecast(lang, history, soc, floor, now_utc, tz, odometer_14d) -> dict:
    out = {"rate_pct_day": None, "days_to_floor": None, "calendar_days": None, "date_floor": None,
           "date_label": None, "basis_days": 0.0, "dist_day": None, "text": ""}
    dist = _per_day(odometer_14d, now_utc)
    if dist is not None:
        out["dist_day"] = round(dist, 1)
    if soc is None:
        out["text"] = i18n.t(lang, "fc_no_soc")
        return out
    if len(history) < 2:
        out["text"] = i18n.t(lang, "fc_too_little")
        return out

    span_days = (now_utc - history[0][0]).total_seconds() / 86400
    drops = sum(prev - cur for (_, prev), (_, cur) in itertools.pairwise(history) if 0 < prev - cur < 40)
    out["basis_days"] = round(span_days, 1)
    if span_days < 1:
        out["text"] = i18n.t(lang, "fc_too_little")
        return out
    rate = drops / span_days
    out["rate_pct_day"] = round(rate, 1)
    if rate < 0.2:
        out["text"] = i18n.t(lang, "fc_flat")
        return out

    days = max(0.0, (soc - floor) / rate)
    when = (now_utc + timedelta(days=days)).astimezone(tz)
    cal = (when.date() - now_utc.astimezone(tz).date()).days
    out["days_to_floor"] = round(days, 1)
    out["calendar_days"] = cal
    out["date_floor"] = when.date().isoformat()
    out["date_label"] = i18n.date_label(lang, when)
    if cal <= 0:
        out["text"] = i18n.t(lang, "fc_today", floor=floor)
    elif cal == 1:
        out["text"] = i18n.t(lang, "fc_tomorrow")
    else:
        out["text"] = i18n.t(lang, "fc_latest", date=out["date_label"], days=cal)
    return out


MIN_PRICE_GAP = 0.03       # €/kWh: kleinere Unterschiede sind keinen Tipp wert
MIN_REFERENCE_SAVING = 0.5  # €: so viel muss Laden in der Nebenzeit im Monat gespart haben, um angezeigt zu werden
TARIFF_GAP = 0.06          # €/kWh: zwei Preise an einem Standort mit diesem Abstand sind zwei Tarife
OFF_PEAK_HOURS = (10, 20)  # eine Ladung mit Start in [10, 20) Ortszeit ist bei Tesla in Europa nie Nebenzeit


def _rate(x: dict) -> float | None:
    """Der Listenpreis pro kWh einer Ladung (vor Gutschriften)."""
    if not x.get("kwh"):
        return None
    listed = x["list_cost"] if x.get("list_cost") is not None else x.get("charge_cost")
    return listed / x["kwh"] if listed else None


def _tariff_groups(items: list[dict]) -> tuple[list[dict], list[dict]] | None:
    """Die Ladungen eines Standorts in Neben- und Hauptzeit – oder None.

    Tesla verlangt an vielen Superchargern nachts und am frühen Morgen weniger. Ein Standort bekommt
    zwei Tarife, wenn seine Preise in zwei Gruppen mit mindestens TARIFF_GAP Abstand fallen, jede
    günstige Ladung außerhalb des Tages begann (vor 10 oder ab 20 Uhr) und mindestens eine teure am
    Tag. Sonst ist der Unterschied eher eine Preisänderung als ein Tarif, und es kommt None zurück.
    """
    rated = sorted(((r, x) for x in items if x.get("kwh", 0) >= 3 and (r := _rate(x))), key=lambda p: p[0])
    if len(rated) < 2:
        return None
    gap, cut = max((rated[i + 1][0] - rated[i][0], i) for i in range(len(rated) - 1))
    if gap < TARIFF_GAP:
        return None
    low, high = [x for _, x in rated[:cut + 1]], [x for _, x in rated[cut + 1:]]
    day = range(*OFF_PEAK_HOURS)
    if any(x["_local"].hour in day for x in low) or not any(x["_local"].hour in day for x in high):
        return None
    return low, high


def _group_price(group: list[dict]) -> float:
    """Der Listenpreis pro kWh einer Gruppe von Ladungen, nach kWh gewichtet."""
    kwh = sum(x["kwh"] for x in group)
    return round(sum(_rate(x) * x["kwh"] for x in group) / kwh, 4)


def _tariff(items: list[dict]) -> dict | None:
    """Preis in Neben- und Hauptzeit eines Standorts aus den Ladungen dort – oder None (siehe _tariff_groups)."""
    groups = _tariff_groups(items)
    if not groups:
        return None
    low, high = groups
    off, peak = _group_price(low), _group_price(high)
    peak_kwh = sum(x["kwh"] for x in high)
    return {"offpeak": off, "peak": peak, "off_sessions": len(low), "peak_sessions": len(high),
            "off_kwh": round(sum(x["kwh"] for x in low), 1), "peak_kwh": round(peak_kwh, 1),
            # Wann der günstige Preis vorkam, als Hinweis (Teslas App zeigt die genauen Zeiten).
            "off_times": sorted({f"{x['_local']:%H:%M}" for x in low})[:3],
            "saving": round(peak_kwh * (peak - off), 2)}


CHEAPER_DAYS = 90                       # nur Ladungen aus dieser Zeit sagen etwas über den heutigen Tarif
CHEAPER_MIN = 2                         # so viele günstige Ladungen am Abend belegen die Uhrzeit
CHEAPER_WITHIN = timedelta(hours=3)     # länger wartet niemand


def _cheaper_from(items: list[dict], at: datetime) -> dict | None:
    """Wird es an diesem Standort am Abend günstiger? {"time", "price", "peak"} für eine Ankunft um ``at`` (Ortszeit).

    Wann genau Tesla umschaltet, steht in keiner Rechnung. ``time`` ist deshalb die früheste Uhrzeit am Abend, zu
    der eine Ladung schon günstig war („spätestens ab“). None, wenn später am Abend auch eine teure begann,
    ``at`` schon in der günstigen Zeit liegt oder bis dahin mehr als CHEAPER_WITHIN vergeht."""
    groups = _tariff_groups([x for x in items if x["_local"] >= at - timedelta(days=CHEAPER_DAYS)])
    if not groups:
        return None
    low, high = groups
    evening = [x for x in low if x["_local"].hour >= OFF_PEAK_HOURS[1]]
    if len(evening) < CHEAPER_MIN:
        return None

    def clock(x: dict) -> tuple[int, int]:
        return x["_local"].hour, x["_local"].minute

    first = min(clock(x) for x in evening)
    if any(clock(x) >= first for x in high):
        return None
    start = at.replace(hour=first[0], minute=first[1], second=0, microsecond=0)
    if not timedelta(0) < start - at <= CHEAPER_WITHIN:
        return None
    return {"time": f"{start:%H:%M}", "price": _group_price(evening), "peak": _group_price(high)}


def _day_price_reference(month_items: list[dict], site_items: dict[tuple[str, str], list[dict]]) -> dict | None:
    """Der Referenzpreis aus den Rechnungen selbst: der Tagespreis der Standorte, an denen du geladen hast.

    Eine Ladung in der Nebenzeit-Gruppe eines Standorts mit zwei Tarifen (siehe _tariff_groups) zählt
    zum Hauptzeit-Preis dieses Standorts, jede andere Ladung zu ihrem eigenen Listenpreis. Der Abstand
    zu den Rechnungen ist also genau das, was Laden in der Nebenzeit gespart hat – eine Preisänderung
    oder ein teurer Standort allein erscheint nie als Ersparnis. Auf beiden Seiten zählen Listenpreise,
    Gutschriften bleiben also außen vor.
    """
    kwh = sum(x["kwh"] for x in month_items)
    if not kwh:
        return None
    listed = sum(x["list_cost"] if x.get("list_cost") is not None else (x.get("charge_cost") or 0.0)
                 for x in month_items)
    peak_of: dict[str, float] = {}   # Ladungs-ID → Hauptzeit-Preis ihres Standorts, für Ladungen in der Nebenzeit
    for items in site_items.values():
        groups = _tariff_groups(items)
        if groups:
            low, high = groups
            peak = _group_price(high)
            peak_of.update((x["session_id"], peak) for x in low)
    saving = sum(x["kwh"] * (peak_of[x["session_id"]] - _rate(x))
                 for x in month_items if x["session_id"] in peak_of)
    off_kwh = sum(x["kwh"] for x in month_items if x["session_id"] in peak_of)
    cost = listed + saving
    return {"reference_price": round(cost / kwh, 4), "reference_cost": round(cost, 2),
            "actual_cost": round(listed, 2), "reference_saving": round(saving, 2),
            "reference_off_kwh": round(off_kwh, 1)}


PRICE_LEVEL_TOL = 0.015   # €/kWh: so nah beieinander liegende Preise eines Standorts sind derselbe Preis
PRICE_CHANGE_MIN = 0.02    # €/kWh: zwei Preise mit diesem Abstand sind eine Änderung
PRICE_CHANGE_RECENT = timedelta(days=60)  # older changes no longer get a tip


def _price_change(items: list[dict]) -> dict | None:
    """Die letzte Änderung des Listenpreises eines Standorts aus den Ladungen dort – oder None.

    Die Ladungen enden der Reihe nach in einer Folge zu einem Preis („jetzt“), die auf eine Folge zu
    einem anderen Preis („vorher“) folgt, mit mindestens PRICE_CHANGE_MIN Abstand und drei oder mehr
    Ladungen dazwischen. Mindestens eine Ladung jeder Folge begann im selben Zeitfenster des Tages
    (SLOT_HOURS), ein Preis nach Tageszeit gilt also nie als Änderung; ein Standort mit zwei Tarifen
    (siehe _tariff_groups) bekommt keine.
    """
    if _tariff_groups(items):
        return None
    rated = sorted(((x, r) for x in items if x.get("kwh", 0) >= 1 and (r := _rate(x))), key=lambda p: p[0]["_local"])

    def run_before(end: int) -> int:
        """Startindex der Folge zu einem Preis, die direkt vor `end` endet."""
        start = end - 1
        while start > 0:
            prices = [r for _, r in rated[start - 1:end]]
            if max(prices) - min(prices) > PRICE_LEVEL_TOL:
                break
            start -= 1
        return start

    if len(rated) < 3:
        return None
    now_start = run_before(len(rated))
    if now_start == 0:
        return None
    before_start = run_before(now_start)
    before, now = rated[before_start:now_start], rated[now_start:]
    if len(before) + len(now) < 3:
        return None
    price_before = _group_price([x for x, _ in before])
    price_now = _group_price([x for x, _ in now])
    if abs(price_now - price_before) < PRICE_CHANGE_MIN:
        return None

    def slot(x: dict) -> int:
        return next(i for i, (_, a, b) in enumerate(SLOT_HOURS) if a <= x["_local"].hour < b)
    if not {slot(x) for x, _ in before} & {slot(x) for x, _ in now}:
        return None
    since = now[0][0]["_local"]
    return {"before": price_before, "now": price_now, "since": _iso(since),
            "sessions_before": len(before), "sessions_now": len(now), "_since": since}


PROJECTION_DAYS = 90       # Rückblick für die Jahreshochrechnung
PROJECTION_MIN_DAYS = 7
PROJECTION_MIN_DIST = 200


def _projection(odo: list[tuple[datetime, float]], priced: list[dict], now_utc: datetime,
                fuel: dict | None, home: list | None = None) -> dict | None:
    """Kosten und Strecke pro Jahr aus den letzten PROJECTION_DAYS Tagen."""
    window = [p for p in odo if p[0] >= now_utc - timedelta(days=PROJECTION_DAYS)]
    if len(window) < 2:
        return None
    days = (window[-1][0] - window[0][0]).total_seconds() / 86400
    dist = window[-1][1] - window[0][1]
    covered = [x for x in priced if x["_local"] >= window[0][0]]
    at_home = _home_sum(home or [], window[0][0])
    if days < PROJECTION_MIN_DAYS or dist < PROJECTION_MIN_DIST or not (covered or at_home["kwh"]):
        return None
    per_100 = (sum(x["total"] for x in covered) + (at_home["cost"] or 0.0)) / dist * 100
    per_year = dist / days * 365
    out = {"basis_days": round(days), "distance": int(round(per_year, -2)),
           "cost": int(round(per_100 * per_year / 100, -1)), "per_100": round(per_100, 2),
           "fuel_cost": None, "savings": None}
    if fuel:
        out["fuel_cost"] = int(round(fuel["per_100"] * per_year / 100, -1))
        out["savings"] = int(round((fuel["per_100"] - per_100) * per_year / 100, -1))
    return out


def _place(site: str) -> str:
    """"Mainz, Germany" → "Mainz" for running text."""
    return site.rsplit(", ", 1)[0] if site and site.count(", ") == 1 else site


def _plan(lang: str, forecast: dict, priced: list[dict], overall_price: float | None,
          now_utc: datetime, tz, money) -> dict | None:
    """Wann und wo laden, bevor der Akku die Untergrenze erreicht: die günstigste Kombination
    aus Supercharger und Zeitfenster aus deinen eigenen Rechnungen."""
    days = forecast.get("days_to_floor")
    if days is None or not overall_price or len(priced) < 4:
        return None
    pairs: dict[tuple[str, int], list[dict]] = {}
    for x in priced:
        slot = next(i for i, (_, a, b) in enumerate(SLOT_HOURS) if a <= x["_local"].hour < b)
        pairs.setdefault((x.get("site") or "", slot), []).append(x)
    stats = [(k, _stats(v)) for k, v in pairs.items() if k[0]]
    stats = [(k, s) for k, s in stats if s["list_price"]]
    if not stats:
        return None
    (site, slot), best = min(stats, key=lambda kv: kv[1]["list_price"])
    if overall_price - best["list_price"] < MIN_PRICE_GAP:
        return None
    _, a, b = SLOT_HOURS[slot]
    now_local = now_utc.astimezone(tz)
    floor_at = (now_utc + timedelta(days=days)).astimezone(tz)
    chosen = None
    for offset in range(int(days) + 2):
        day = (now_local + timedelta(days=offset)).date()
        start = datetime(day.year, day.month, day.day, a, tzinfo=tz)
        end = start + timedelta(hours=b - a)
        if end > now_local and start < floor_at:
            chosen = max(start, now_local)
    if chosen is None:
        return None
    recent = [x["kwh"] for x in priced[:5]]
    kwh = sorted(recent)[len(recent) // 2]
    saving = (overall_price - best["list_price"]) * kwh
    label, rng = (i18n.SLOTS.get(lang) or i18n.SLOTS["en"])[slot]
    offset = (chosen.date() - now_local.date()).days
    day = i18n.t(lang, "today") if offset == 0 else i18n.t(lang, "tomorrow") if offset == 1 else i18n.date_label(lang, chosen)
    when = f"{day}, {rng}"
    place = _place(site)
    return {
        "date": chosen.date().isoformat(), "when": when, "slot": label, "range": rng, "site": site,
        "price": best["list_price"], "average": overall_price, "kwh": round(kwh), "saving": round(saving, 2),
        "sessions": best["sessions"],
        "text": i18n.t(lang, "plan", when=when, site=place, best=money(best["list_price"]),
                       avg=money(overall_price), saving=money(saving), kwh=round(kwh)),
    }


def _session_view(x: dict, tz, lang: str, home: str | None = None) -> dict:
    start = datetime.fromisoformat(x["start_ts"]).astimezone(tz) if x.get("start_ts") else None
    stop = datetime.fromisoformat(x["stop_ts"]).astimezone(tz) if x.get("stop_ts") else None
    return {
        "id": x["session_id"],
        "site": x.get("site") or i18n.t(lang, "unknown_site"),
        "place": networks.place(x.get("site"), x.get("country"), home) or i18n.t(lang, "unknown_site"),
        "start": _iso(start),
        "end": _iso(stop),
        "kwh": x.get("kwh"),
        "cost": x.get("total"),
        "charge_cost": x.get("charge_cost"),
        "idle": x.get("idle_fee") or 0.0,
        "price": x.get("price"),
        "list_price": x.get("list_price") if x.get("list_price") is not None else x.get("price"),
        "credit": x.get("credit") or 0.0,
        "net": x.get("net_total"),
        "duration_min": round((stop - start).total_seconds() / 60) if (start and stop) else None,
        "avg_kw": round(x["kwh"] / _hours(x)) if x.get("kwh") and _hours(x) else None,
        "typical_kw": (x.get("_speed") or {}).get("typical_kw"),
        "slow": bool((x.get("_speed") or {}).get("slow")),
        "start_soc": (x.get("_speed") or {}).get("start_soc"),
        "has_invoice": bool(x.get("invoices")),
        "push_state": x.get("push_state"),
        "currency": x.get("currency") or "EUR",
        "network": x.get("network") or SUPERCHARGER,
        "provider": x.get("provider"),
        "operator": x.get("_operator"),
        "address": x.get("_address"),
    }


def _label(site: str, operator: str | None, address: str | None) -> str:
    """Wie ein Standort im Fließtext heißt: „SEW (Brunnenhausstraße 46, Neustadt)“ für eine
    MultiPass-Station mit bekanntem Betreiber, sonst der Ort aus dem Standortnamen."""
    if operator:
        where = address or (None if operator.casefold() in (site or "").casefold() else site)
        return f"{operator} ({where})" if where else operator
    return _place(site)


def _site_group_key(session: dict) -> tuple[str, str]:
    """Gleiche Tesla-Standortnamen getrennt halten, wenn ihre Rechnungsadressen sich unterscheiden.

    Tesla kann dieselbe allgemeine Bezeichnung für mehrere echte Ladestandorte verwenden. Die
    Adresse der Station aus der Rechnung gehört deshalb zum Gruppierungsschlüssel, wann immer sie
    vorliegt; Ladungen ohne Adresse werden weiter nach dem Standortnamen gruppiert.
    """
    site = session.get("site") or ""
    address = stations.full_address(session.get("station")) or ""
    normalized_address = " ".join(address.casefold().split())
    return site, normalized_address


MAP_SEARCH = "https://www.google.com/maps/search/?api=1&query="


def map_url(site: str) -> str:
    """Eine Kartensuche nach einem Standortnamen. Nur ein Link: Ladecockpit fragt nichts ab und sendet nichts."""
    return MAP_SEARCH + quote(site)


def _multipass(sessions: list[dict], tz, lang: str) -> dict | None:
    """Fremdstationen, an denen das Bezahlen mit Tesla MultiPass funktioniert hat, aus deinen Rechnungen:
    je Station Ladungen, Energie, Durchschnittspreis, erste und letzte Nutzung, dazu die Betreiber.
    Dafür wird nichts abgerufen – es ordnet nur die Ladehistorie neu."""
    used = [x for x in sessions if (x.get("network") or SUPERCHARGER) == MULTIPASS and x.get("start_ts")]
    if not used:
        return None
    groups: dict[tuple[str, str], list[dict]] = {}
    for x in used:
        groups.setdefault(_site_group_key(x), []).append(x)
    found = []
    for (site_name, _address_key), items in groups.items():
        site = site_name or i18n.t(lang, "unknown_station")
        items = sorted(items, key=lambda x: x["start_ts"], reverse=True)
        when = sorted(datetime.fromisoformat(x["start_ts"]).astimezone(tz) for x in items)
        priced = [x for x in items if x.get("kwh") and x.get("total") is not None]
        st = _stats(priced)
        station = next((x["station"] for x in items if x.get("station")), None)
        operator = next((x["_operator"] for x in items if x.get("_operator")), None)
        found.append({
            "site": site, "operator": operator, "address": stations.address(station), "sessions": len(items),
            "kwh": st["kwh"], "cost": st["cost"], "avg_price": st["list_price"], "avg_kw": _avg_kw(priced),
            "first": when[0].date().isoformat(), "last": _iso(when[-1]),
            "last_label": i18n.day_label(lang, when[-1]), "map_url": map_url(stations.full_address(station) or site),
            "operator_source": "register" if (station or {}).get("operator") else ("site" if operator else None),
        })
    found.sort(key=lambda s: s["last"], reverse=True)
    stations_ = found
    ops: dict[str, dict] = {}
    for s in stations_:
        if not s["operator"]:
            continue
        o = ops.setdefault(s["operator"], {"name": s["operator"], "stations": 0, "sessions": 0, "last": s["last"]})
        o["stations"] += 1
        o["sessions"] += s["sessions"]
        o["last"] = max(o["last"], s["last"])
    operators = sorted(ops.values(), key=lambda o: (-o["sessions"], o["name"].lower()))
    total = _stats([x for x in used if x.get("kwh") and x.get("total") is not None])
    names = ", ".join(o["name"] for o in operators)
    key = "mp_summary_one" if len(stations_) == 1 else "mp_summary_many"
    text = i18n.t(lang, key, n=len(stations_), ops=i18n.t(lang, "mp_operators", names=names) if names else "")
    return {"stations": stations_, "operators": operators, "sessions": len(used), "kwh": total["kwh"],
            "cost": total["cost"], "avg_price": total["list_price"], "text": text}


def _by_network(items: list[dict]) -> dict:
    groups: dict[str, list[dict]] = {}
    for x in items:
        groups.setdefault(x.get("network") or SUPERCHARGER, []).append(x)
    return {k: _stats(v) for k, v in groups.items()}


def _unplug_insights(lang: str, u: dict, tz) -> list[dict]:
    """Tipps zum Abstecken: beim Schnellladen live, sonst der Rückblick, wenn du oft lange über dem Knick lädst."""
    lv, rv = u.get("live"), u.get("review")
    out = []
    if lv:
        hm = lambda iso: f"{datetime.fromisoformat(iso).astimezone(tz):%H:%M}"  # noqa: E731
        if lv.get("need") is not None:
            text = i18n.t(lang, "in_unplug_enough", dest=lv["destination"]) if lv["enough"] else \
                i18n.t(lang, "in_unplug_need", dest=lv["destination"], need=lv["need"],
                       at=hm(lv["need_at"]) if lv.get("need_at") else "–")
        elif lv.get("knee") is None:
            text = None
        elif lv.get("knee_at"):
            text = i18n.t(lang, "in_unplug_before", knee=lv["knee"], min=lv["to_knee_min"], at=hm(lv["knee_at"]),
                          per10=lv.get("per_10_after") or "?")
        else:
            text = i18n.t(lang, "in_unplug_past", knee=lv["knee"], per10=lv.get("per_10_after") or "?")
        if text:
            out.append({"kind": "unplug_live", "text": text, "action": {"go": "unplug"}})
    elif rv and rv.get("extra_min") is not None and rv["extra_min"] >= REVIEW_TIP_MIN and rv["over"] >= 2:
        out.append({"kind": "unplug", "text": i18n.t(
            lang, "in_unplug_review", over=rv["over"], n=rv["sessions"], knee=rv["knee"], min=rv["over_min"],
            pct=rv["over_pct"], fast=rv["fast_min"]), "action": {"go": "unplug"}})
    return out


def build_dashboard(*, sessions: list[dict], live: dict, readings: dict, settings: Settings,
                    meta: dict, now: datetime | None = None) -> dict:
    tz, lang = settings.tz, settings.lang
    now_utc = now or datetime.now(UTC)
    now_local = now_utc.astimezone(tz)
    values = live.get("values", {})
    units = live.get("units", {})
    car_now = readings.get("vehicle") or {}
    # Ladefenster der Jahreszeit (SOC_FLOOR/SOC_TARGET, im Winter SOC_FLOOR_WINTER/SOC_TARGET_WINTER).
    floor, season_target, season = settings.charge_window(now_utc)
    # Das Ladelimit aus dem Auto, wenn Home Assistant es kennt – sonst das eingestellte.
    car_limit = round(car_now["charge_limit"]) if car_now.get("charge_limit") else None
    target = car_limit or season_target

    home_country = networks.home_country(sessions)
    priced = [x for x in sessions if x.get("kwh") and x.get("total") is not None and x.get("start_ts")]
    for x in priced:
        x["_local"] = datetime.fromisoformat(x["start_ts"]).astimezone(tz)
    priced.sort(key=lambda x: x["_local"], reverse=True)
    speed = vehicle.charging_speed(priced, readings.get("soc_long") or [])
    for x in priced:
        x["_speed"] = speed.get(x["session_id"])
    # Wer eine MultiPass-Station betreibt und wo sie steht: aus dem Register und der Rechnung, wenn bekannt,
    # sonst aus dem Standortnamen.
    stations.describe(sessions)
    currency = Counter(x.get("currency") or "EUR" for x in priced).most_common(1)[0][0] if priced else "EUR"
    money = lambda v: i18n.money(lang, v, currency)  # noqa: E731
    unit = distance_unit(units)

    # --- battery / status ------------------------------------------------------
    soc = range_dist = as_of = source = None
    if values.get("soc") is not None:
        soc, source, as_of = values["soc"], "live", now_utc
        range_dist = values.get("range")
    elif readings.get("soc_last"):
        as_of, soc = readings["soc_last"]
        source = "last"
        last_range = readings.get("range_last")
        range_dist = last_range[1] if last_range else None
    status = {"soc": soc, "soc_source": source, "as_of": _iso(as_of), "range": range_dist,
              "floor": floor, "target": target,
              "target_source": "car" if car_limit else "setting",
              "season": season, "season_target": season_target if season else None,
              "window": config.window_values(settings),
              # Das Auto lädt auf ein anderes Limit, als für die Jahreszeit eingestellt ist.
              "limit_hint": None,
              # Reise-Knopf: 100 % bis nach der Abfahrt (trip.view)
              "trip": readings.get("trip")}
    if status["trip"]:
        pass  # die 100 % sind gewollt; der Tipp zur Reise steht unten
    elif car_limit and car_limit != season_target:
        if settings.limit_to_car:
            # Ladecockpit setzt das Limit selbst: nur melden, solange das noch aussteht. Danach ist ein
            # anderes Limit im Auto von Hand gewählt (z. B. 100 % für eine Reise).
            if readings.get("limit_applied") != season_target:
                status["limit_hint"] = {"car": car_limit, "season": season_target, "season_name": season,
                                        "pending": True}
        elif season:
            status["limit_hint"] = {"car": car_limit, "season": season_target, "season_name": season}

    soc_hist = readings.get("soc") or []
    if len(soc_hist) < 3:
        soc_hist = readings.get("soc_ha") or soc_hist
    odo_all = readings.get("odometer") or []
    odo_14d = [p for p in odo_all if p[0] >= now_utc - timedelta(days=14)]
    # Während das Auto lädt, zählt der nächste Stopp ab dem Ladelimit, auf das es zusteuert.
    charging_now = ((live.get("raw") or {}).get("charging") or "").strip().lower() == settings.charging_value.strip().lower()
    soc_from = max(soc, target) if charging_now and soc is not None else soc
    forecast = _forecast(lang, soc_hist, soc_from, floor, now_utc, tz, odo_14d)

    # --- comparison with a combustion car ------------------------------------------------------
    consumption = values.get("fuel_consumption") or settings.fuel_consumption
    paid = vehicle.paid_fuel_price(readings.get("fuel_cost") or [], readings.get("fuel_litres") or [],
                                   values.get("fuel_cost_total"), values.get("fuel_litres_total"), now_utc)
    if paid:
        fuel_price, source = paid["price"], "paid"
    elif values.get("fuel_price"):
        fuel_price, source = values["fuel_price"], "entity"
    else:
        fuel_price, source = settings.fuel_price, "fixed"
    # Optional die Kilometer jedes Tages zum Tagesdurchschnitt der Spritpreis-Entität.
    daily = {}
    if settings.fuel_price_daily and settings.ent_fuel_price:
        daily = vehicle.daily_fuel_prices(readings.get("fuel_price") or [], tz, now_utc)

    def daily_price(start: datetime, end: datetime) -> dict | None:
        return vehicle.distance_fuel_price([p for p in odo_all if start <= p[0] < end], daily, tz) if daily else None

    fuel = None
    base_per_100 = consumption * fuel_price if consumption and fuel_price else None   # without a daily price
    if consumption and (fuel_price or daily):
        fuel = {"consumption": round(consumption, 1), "price": round(fuel_price, 3) if fuel_price else None,
                "per_100": round(consumption * fuel_price, 2) if fuel_price else None, "source": source,
                "paid_days": paid["days"] if paid else None, "paid_litres": paid["litres"] if paid else None}
        if daily:
            # Der angezeigte Preis: der dieses Monats, sonst der der letzten 30 Tage.
            month_start = now_local.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
            d = daily_price(month_start, now_utc + timedelta(seconds=1)) \
                or daily_price(now_utc - timedelta(days=30), now_utc + timedelta(seconds=1))
            if d:
                fuel.update(price=d["price"], per_100=round(consumption * d["price"], 2), source="daily",
                            daily_days=d["days"])
        if fuel["per_100"] is None:
            fuel = None

    def with_fuel(entry: dict, key: str | None = None) -> dict:
        entry["fuel_comparison_min_distance"] = MIN_DISTANCE_FOR_CONSUMPTION
        entry["fuel_equivalent"] = entry["savings"] = None
        per_100 = (base_per_100 if daily and key else fuel["per_100"]) if fuel else None
        if fuel and daily and key:
            d = daily_price(*_month_bounds(key, tz))
            if d:
                per_100 = consumption * d["price"]
                entry["fuel_price"] = d["price"]
        if per_100 is not None and entry.get("distance") and entry.get("per_100") is not None:
            entry["fuel_per_100"] = round(per_100, 2)
            entry["fuel_equivalent"] = round(per_100 * entry["distance"] / 100, 2)
            # Gegen das, was die Strecke wirklich gekostet hat, damit „Tesla“ centgenau zu den Rechnungen passt.
            cost = entry.get("distance_cost")
            if cost is None:
                cost = entry["per_100"] * entry["distance"] / 100
            entry["savings"] = round(entry["fuel_equivalent"] - cost, 2)
        return entry

    # --- this month ------------------------------------------------------------------
    cur_key = _month_key(now_local)
    prev_key = _month_key(now_local.replace(day=1) - timedelta(days=1))
    by_month: dict[str, list[dict]] = {}
    for x in priced:
        by_month.setdefault(_month_key(x["_local"]), []).append(x)

    month = _stats(by_month.get(cur_key, []))
    month.update(key=cur_key, label=i18n.month_label(lang, cur_key))
    home = readings.get("home") or []

    def month_distance(key: str) -> dict:
        start, end = _month_bounds(key, tz)
        odo = [p for p in odo_all if start <= p[0] < end]
        ref = _consumption(odo_all, priced, home, min(end, now_utc + timedelta(seconds=1)))
        return _distance(odo, by_month.get(key, []), home, ref)

    def month_home(key: str) -> dict | None:
        if not home:
            return None
        start, end = _month_bounds(key, tz)
        return _home_sum(home, start, end)

    # Gleitende 30 Tage: Am Monatsanfang hat der Monat kaum Strecke, und eine Ladung kurz vor dem
    # Monatswechsel zählt sonst nur für die Fahrten danach.
    since_30 = now_utc - timedelta(days=30)
    last_30 = _distance([p for p in odo_all if p[0] >= since_30], [x for x in priced if x["_local"] >= since_30], home,
                        _consumption(odo_all, priced, home, now_utc + timedelta(seconds=1)))
    dist = month_distance(cur_key)
    month.update(dist, distance_since=_iso(dist["distance_since"].astimezone(tz)) if dist["distance_since"] else None)
    month["avg_kw"] = _avg_kw(by_month.get(cur_key, []))
    month["last_30"] = {k: last_30[k] for k in ("distance", "per_100", "kwh_per_100")}
    month["by_network"] = _by_network(by_month.get(cur_key, []))
    month["home"] = month_home(cur_key)
    month["total_cost"] = round(month["cost"] + ((month["home"] or {}).get("cost") or 0.0), 2)
    # Monatsbudget (budget.py): hochgerechnet mit dem Laden der letzten 30 Tage
    last30_cost = sum(x["total"] for x in priced if x["_local"] >= now_local - timedelta(days=30)) \
        + (_home_sum(home, now_utc - timedelta(days=30)).get("cost") or 0.0)
    month_budget = budget.status(readings.get("budget"), spent=month["total_cost"], last30_cost=last30_cost,
                                 now_local=now_local)
    budget_text = budget.text(lang, month_budget, i18n.month_label(lang, cur_key, with_year=False), money) \
        if month_budget else None
    with_fuel(month, cur_key)
    prev = _stats(by_month.get(prev_key, []))
    month["prev"] = {"label": i18n.month_label(lang, prev_key, with_year=False),
                     "cost": prev["cost"], "avg_price": prev["avg_price"], "list_price": prev["list_price"],
                     "sessions": prev["sessions"]}

    monthly = []
    cursor = now_local.replace(day=1)
    for _ in range(6):
        key = _month_key(cursor)
        st = _stats(by_month.get(key, []))
        md = month_distance(key)
        nets = _by_network(by_month.get(key, []))
        monthly.append(with_fuel({
            "key": key, "label": i18n.month_label(lang, key, with_year=False)[:3],
            "cost": st["cost"], "kwh": st["kwh"], "avg_price": st["avg_price"], "idle": st["idle"],
            "sessions": st["sessions"], "distance": md["distance"],
            "per_100": md["per_100"], "kwh_per_100": md["kwh_per_100"], "distance_cost": md["distance_cost"],
            "multipass_cost": nets.get(MULTIPASS, {}).get("cost"),
            "multipass_sessions": nets.get(MULTIPASS, {}).get("sessions"),
            "home_kwh": (month_home(key) or {}).get("kwh"), "home_cost": (month_home(key) or {}).get("cost")}, key))
        cursor = (cursor - timedelta(days=1)).replace(day=1)
    monthly.reverse()
    first = next((i for i, m in enumerate(monthly) if m["sessions"] or m.get("home_kwh")), len(monthly) - 1)
    monthly = monthly[first:]

    # --- Dein Tesla-Jahr (yearreview.py) ----------------------------------------------------
    review_year = yearreview.which_year(now_local)
    last_month = 12 if review_year < now_local.year else now_local.month
    year_months = []
    for m in range(1, last_month + 1):
        key = f"{review_year}-{m:02d}"
        md = month_distance(key)
        hm = month_home(key) or {}
        year_months.append(with_fuel({"key": key, "distance": md["distance"], "per_100": md["per_100"],
                                      "distance_cost": md["distance_cost"], "home_kwh": hm.get("kwh"),
                                      "home_cost": hm.get("cost")}, key))
    prev_start = datetime(review_year - 1, 1, 1, tzinfo=tz)
    prev_end = datetime(review_year - 1, 12, 31, 23, 59, 59, tzinfo=tz)
    if review_year == now_local.year:      # das laufende Jahr gegen denselben Zeitraum im Vorjahr
        prev_end = stats._year_back(now_local)
    year_review = yearreview.review(
        review_year, sessions=[x for x in priced if x["_local"].year == review_year], months=year_months,
        odo=odo_all, tz=tz, fuel_consumption=(fuel or {}).get("consumption"), now_local=now_local,
        prev=stats._window(priced, odo_all, home, prev_start, prev_end))
    year_review_text = yearreview.summary(lang, year_review, unit, money) if year_review else None

    # --- price radar ----------------------------------------------------------------------
    overall = _stats(priced)
    slots = []
    for (sid, a, b), (label, rng) in zip(SLOT_HOURS, i18n.SLOTS.get(lang, i18n.SLOTS["en"]), strict=False):
        st = _stats([x for x in priced if a <= x["_local"].hour < b])
        slots.append({"id": sid, "label": label, "range": rng,
                      "avg_price": st["list_price"], "sessions": st["sessions"], "kwh": st["kwh"],
                      "solid": st["sessions"] >= MIN_SLOT_SESSIONS})

    groups: dict[tuple[str, str], list[dict]] = {}
    for x in priced:
        groups.setdefault(_site_group_key(x), []).append(x)
    changes = {k: c for k, v in groups.items() if (c := _price_change(v))}   # see _price_change

    def _site_row(k: tuple[str, str], v: list[dict]) -> dict:
        site = k[0] or i18n.t(lang, "unknown_site")
        operator = next((x["_operator"] for x in v if x.get("_operator")), None)
        addr = next((x["_address"] for x in v if x.get("_address")), None)
        return {"site": site, **{f: _stats(v)[f] for f in ("sessions", "kwh", "cost", "credit")},
                "avg_price": _stats(v)["list_price"], "avg_kw": _avg_kw(v),
                "network": Counter(x.get("network") or SUPERCHARGER for x in v).most_common(1)[0][0],
                "operator": operator, "address": addr, "label": _label(site, operator, addr),
                # Der Name, dem ein Betreiber zugeordnet wird, und ob in der App einer zugeordnet wurde.
                "site_name": k[0] or None, "operator_assigned": bool(k[0]) and networks.assigned_operator(k[0]) is not None,
                # Der Preis seit der letzten Änderung, wenn sich der Preis des Standorts geändert hat.
                "price_now": changes[k]["now"] if k in changes else None,
                "price_since": changes[k]["since"] if k in changes else None}

    sites = sorted((_site_row(k, v) for k, v in groups.items()), key=lambda r: (-r["sessions"], r["avg_price"] or 9))

    # Das Radar je Standort: die Zeitfenster eines einzelnen Standorts, für Standorte mit einigen Ladungen.
    def _slots(items: list[dict]) -> list[dict]:
        out = []
        for (sid, a, b), (label, rng) in zip(SLOT_HOURS, i18n.SLOTS.get(lang, i18n.SLOTS["en"]), strict=False):
            st = _stats([x for x in items if a <= x["_local"].hour < b])
            out.append({"id": sid, "label": label, "range": rng, "avg_price": st["list_price"],
                        "sessions": st["sessions"], "kwh": st["kwh"], "solid": st["sessions"] >= MIN_SLOT_SESSIONS})
        return out

    site_radar = []
    for k, v in sorted(groups.items(), key=lambda kv: -len(kv[1])):
        if len(v) < SITE_RADAR_MIN or len(site_radar) >= SITE_RADAR_MAX:
            continue
        row = _site_row(k, v)
        site_radar.append({"site": row["label"], "site_name": row["site_name"], "sessions": row["sessions"],
                           "avg_price": row["avg_price"], "slots": _slots(v)})

    # Off-peak and peak price per site, where both were seen (see _tariff).
    tariff_sites = []
    for k, v in groups.items():
        t = _tariff(v)
        if t:
            row = _site_row(k, v)
            tariff_sites.append({"site": row["label"], "site_name": row["site_name"], **t})
    tariff_sites.sort(key=lambda t: -t["saving"])
    tariffs = {"sites": tariff_sites}

    price_changes = []
    for k, c in changes.items():
        row = _site_row(k, groups[k])
        price_changes.append({"site": row["label"], "site_name": row["site_name"],
                              **{f: v for f, v in c.items() if not f.startswith("_")}, "_since": c["_since"]})
    price_changes.sort(key=lambda c: c["_since"], reverse=True)
    if tariff_sites:
        off_kwh = sum(t["off_kwh"] for t in tariff_sites)
        peak_kwh = sum(t["peak_kwh"] for t in tariff_sites)
        tariffs.update(saving=round(sum(t["saving"] for t in tariff_sites), 2),
                       off_share=round(off_kwh / (off_kwh + peak_kwh), 3) if off_kwh + peak_kwh else None,
                       peak_kwh=round(peak_kwh, 1))

    insights: list[dict] = []
    used = [s for s in slots if s["sessions"]]
    if len(priced) >= 4 and len(used) >= 2 and overall["list_price"]:
        # Der niedrigste Preis gewinnt; stehen nur ein oder zwei Ladungen dahinter, sagt der Tipp das.
        best = min(used, key=lambda s: s["avg_price"])
        diff = overall["list_price"] - best["avg_price"]
        if diff >= MIN_PRICE_GAP:
            insights.append({"kind": "slot", "text": i18n.t(
                lang, "in_slot_best" if best["solid"] else "in_slot_best_few",
                label=best["label"], range=best["range"],
                price=money(best["avg_price"]), diff=money(diff), n=best["sessions"])})
        else:
            insights.append({"kind": "slot", "text": i18n.t(lang, "in_slot_flat")})
    else:
        insights.append({"kind": "slot", "text": i18n.t(lang, "in_slot_wait")})

    if tariff_sites:
        t = tariff_sites[0]
        insights.append({"kind": "tariff", "text": i18n.t(
            lang, "in_tariff", site=t["site"], off=money(t["offpeak"]), peak=money(t["peak"]),
            saving=money(tariffs["saving"]), kwh=f"{tariffs['peak_kwh']:.0f}"),
            "action": {"go": "radar", "site": t["site_name"]}})

    priced_sites = [r for r in sites if r["avg_price"]]
    if len(priced_sites) >= 2 and len(priced) >= 4:
        lo = min(priced_sites, key=lambda r: r["avg_price"])
        hi = max(priced_sites, key=lambda r: r["avg_price"])
        if hi["avg_price"] - lo["avg_price"] >= 0.01:
            insights.append({"kind": "site", "text": i18n.t(
                lang, "in_site", lo=lo["label"], lo_price=money(lo["avg_price"]),
                hi=hi["label"], hi_price=money(hi["avg_price"])),
                "action": {"go": "radar", "site": lo["site_name"]}})

    for c in [c for c in price_changes if c["_since"] >= now_local - PRICE_CHANGE_RECENT][:2]:
        diff = c["now"] - c["before"]
        since = c["_since"]
        insights.append({"kind": "price", "text": i18n.t(
            lang, "in_price_change", site=c["site"], now=money(c["now"]), before=money(c["before"]),
            since=f"{since:%d.%m.}" if lang == "de" else f"{since:%b} {since.day}",
            sign="+" if diff > 0 else "−", diff=money(abs(diff))),
            "action": {"go": "radar", "site": c["site_name"]}})
    for c in price_changes:
        del c["_since"]

    nets = _by_network(priced)
    mp, sc = nets.get(MULTIPASS), nets.get(SUPERCHARGER)
    if mp and sc and mp["list_price"] and sc["list_price"]:
        insights.append({"kind": "network", "text": i18n.t(
            lang, "in_network", mp=money(mp["list_price"]), sc=money(sc["list_price"]),
            n=mp["sessions"])})

    if overall["credit"] > 0:
        insights.append({"kind": "credit", "text": i18n.t(
            lang, "in_credit", amount=money(overall["credit"]),
            paid=money(overall["avg_price"]), listed=money(overall["list_price"]))})

    if overall["idle"] > 0:
        n_idle = sum(1 for x in priced if (x.get("idle_fee") or 0) > 0)
        key = "in_idle_one" if n_idle == 1 else "in_idle_many"
        insights.append({"kind": "idle", "text": i18n.t(lang, key, amount=money(overall["idle"]), n=n_idle)})

    slow = [x for x in priced if (x.get("_speed") or {}).get("slow") and x["_local"] >= now_local - SLOW_RECENT]
    if slow:
        x, sp = slow[0], slow[0]["_speed"]
        day = f"{x['_local']:%d.%m.}" if lang == "de" else f"{x['_local']:%b} {x['_local'].day}"
        insights.append({"kind": "speed", "text": i18n.t(
            lang, "in_slow_one" if len(slow) == 1 else "in_slow_many", n=len(slow), day=day,
            site=_place(x.get("site") or i18n.t(lang, "unknown_site")), kw=sp["kw"], typical=sp["typical_kw"]),
            "action": {"go": "sessions", "query": _place(x.get("site") or "")}})

    # --- Vergleiche ---------------------------------------------------------------------------
    # Ein eigener Referenzpreis (Entität oder feste Zahl; 0 schaltet den Vergleich ab) –
    # sonst der Tagespreis deiner Standorte aus den Rechnungen.
    own_reference = bool(settings.ent_reference_price) or settings.reference_price is not None
    reference = values.get("reference_price")
    if reference is None:
        reference = settings.reference_price
    compare = {"fuel": fuel, "reference_price": reference, "reference_cost": None,
               "reference_source": ("entity" if settings.ent_reference_price else "fixed") if own_reference else None,
               "actual_cost": month["charge_cost"] if month["sessions"] else None,
               "fuel_month": values.get("fuel_month"),
               "fuel_label": settings.fuel_label or i18n.t(lang, "fuel_default")}
    if own_reference:
        if reference and month["kwh"]:
            compare["reference_cost"] = round(month["kwh"] * reference, 2)
            delta = compare["reference_cost"] - month["charge_cost"]
            if abs(delta) >= 0.5:
                insights.append({"kind": "reference", "text": i18n.t(
                    lang, "in_reference", ref=money(reference), ref_cost=money(compare["reference_cost"]),
                    actual=money(month["charge_cost"]), sign="+" if delta < 0 else "−", delta=money(abs(delta)))})
    else:
        derived = _day_price_reference(by_month.get(cur_key, []), groups)
        if derived:
            compare.update(derived, reference_source="invoices")
            if derived["reference_saving"] >= MIN_REFERENCE_SAVING:
                insights.append({"kind": "reference", "text": i18n.t(
                    lang, "in_reference_day", saving=money(derived["reference_saving"]),
                    kwh=i18n.num(lang, derived["reference_off_kwh"], 0),
                    ref=money(derived["reference_price"]), ref_cost=money(derived["reference_cost"]),
                    actual=money(derived["actual_cost"]))})

    if month.get("savings") is not None and month["savings"] >= 1:
        insights.append({"kind": "fuel", "text": i18n.t(
            lang, "in_fuel_daily" if month.get("fuel_price") else "in_fuel", dist=i18n.num(lang, month["distance"], 0), fuel=money(month["fuel_equivalent"]),
            saved=money(month["savings"]),
            consumption=i18n.num(lang, fuel["consumption"], 1), price=money(month.get("fuel_price") or fuel["price"]),
            unit=unit)})

    health = vehicle.battery_health(readings.get("soc_long") or [], readings.get("range_long") or [], tz)
    kwh_pct = vehicle.kwh_per_percent(priced, readings.get("soc_long") or [])
    # Gerade jetzt: lädt oder nicht, und beim Laden die Leistung und wann das Limit erreicht ist.
    plug_profile = unplug.profile(priced, readings.get("soc_long") or [])
    live_soc = soc if status["soc_source"] == "live" else None
    status.update(vehicle.live_charge(
        raw=live.get("raw") or {}, values=values, units=units, charging_value=settings.charging_value,
        soc=live_soc, target=target, soc_readings=readings.get("soc") or [], kwh_pct=kwh_pct, now=now_utc,
        trip_charging=car_now.get("trip_charging") is True,
        curve_minutes=lambda kw: unplug.minutes_to(plug_profile, live_soc, target, kw)))
    status["refresh"] = vehicle.refresh_seconds(status.get("charging"))
    # Mit der Zeit vor dem ersten eigenen Messwert, stundenweise aus der Langzeitstatistik von HA.
    soc_all = (readings.get("soc_stat") or []) + (readings.get("soc_long") or [])
    climate = vehicle.consumption_by_temperature(soc_all, odo_all,
                                                 (readings.get("temp_stat") or []) + (readings.get("temp") or []),
                                                 tz, kwh_pct)
    if climate and len(climate["bands"]) >= 2:
        cold, warm = climate["bands"][0], climate["bands"][-1]
        more = (cold["pct_per_100"] / warm["pct_per_100"] - 1) * 100 if warm["pct_per_100"] else 0
        if more >= 5:
            insights.append({"kind": "climate", "text": i18n.t(
                lang, "in_climate", cold=i18n.temp_band(lang, cold["from"], cold["to"]),
                warm=i18n.temp_band(lang, warm["from"], warm["to"]), more=round(more), unit=unit)})

    # Mehrverbrauch, den die Temperatur nicht erklärt (drift.py)
    excess = drift.check(readings.get("soc_long") or [], odo_all, readings.get("temp") or [], tz, now_utc,
                         kwh_pct, overall["avg_price"])
    if excess and excess["flag"]:
        insights.append({"kind": "drift", "text": i18n.t(
            lang, "in_drift_cost" if excess.get("extra_cost_100") else "in_drift", more=excess["more_pct"],
            days=excess["days"], temp=i18n.num(lang, excess["temp"], 0), unit=unit,
            cost=money(excess["extra_cost_100"]) if excess.get("extra_cost_100") else ""),
            "action": {"go": "climate"}})

    seasons = _seasons(odo_all, priced, home, tz, now_utc, soc_all, kwh_pct)
    if seasons and seasons["kwh_diff_pct"] is not None and abs(seasons["kwh_diff_pct"]) >= SEASON_MIN_GAP:
        w, s = seasons["seasons"]
        insights.append({"kind": "season", "text": i18n.t(
            lang, "in_season_more" if seasons["kwh_diff_pct"] > 0 else "in_season_less",
            w_kwh=i18n.num(lang, w["kwh_per_100"], 1), s_kwh=i18n.num(lang, s["kwh_per_100"], 1),
            w_cost=money(w["per_100"]), s_cost=money(s["per_100"]),
            pct=abs(seasons["kwh_diff_pct"]), unit=unit)})

    # --- Statistiken, die die Tesla-App nicht zeigt ---------------------------------------------------
    year_kwh_100 = _distance([p for p in odo_all if p[0] >= now_utc - timedelta(days=365)], priced, home)["kwh_per_100"]
    standby = stats.standby(odo=odo_all, soc=readings.get("soc_long") or [], priced=priced, home=home,
                            kwh_pct=kwh_pct, drive_pct_km=stats.pct_per_km(climate, year_kwh_100, kwh_pct),
                            price=overall["avg_price"], now=now_utc, states=readings.get("states"),
                            sources=readings.get("drain_sources"), power=readings.get("power"),
                            shift=readings.get("shift"))
    if standby and standby["pct_day"] >= stats.STANDBY_TIP_PCT_DAY:
        insights.append({"kind": "standby", "text": i18n.t(
            lang, "in_standby_cost" if standby["cost_month"] else "in_standby",
            pct=i18n.num(lang, standby["pct_day"], 1), kwh=i18n.num(lang, standby["kwh_month"] or 0, 0),
            cost=money(standby["cost_month"]) if standby["cost_month"] else "")})
        top = next((x for x in (standby.get("drain") or {}).get("parts") or []
                    if x["key"] not in ("sleep", "unknown")), None)
        if top and top["share"] >= DRAIN_TIP_SHARE:
            insights[-1]["text"] = i18n.t(
                lang, f"in_drain_{top['key']}", pct=i18n.num(lang, standby["pct_day"], 1),
                share=round(top["share"] * 100), h=i18n.num(lang, top["hours_day"], 1),
                wakes=i18n.num(lang, standby["drain"].get("wakes_day") or 0, 1))
    alert = alerts.insight(alerts.standby_alert(standby, settings.standby_alert_pct, lang, now_utc))
    if alert:
        insights.insert(0, alert)
    stale = (meta.get("sync") or {}).get("car_stale_since")
    if stale:
        t = datetime.fromisoformat(stale).astimezone(tz)
        since = f"{t:%d.%m. %H:%M}" if lang == "de" else f"{t:%b} {t.day}, {t:%H:%M}"
        sync_meta = meta.get("sync") or {}
        parts = [i18n.t(lang, "in_car_stale" if sync_meta.get("car_stale_alert") else "in_car_offline", since=since)]
        # Ohne Empfang verliert das Auto weiter Akku: aus dem üblichen Standverlust schätzen, wo es jetzt steht.
        offline_days = (now_utc - datetime.fromisoformat(stale)).total_seconds() / 86400
        if status["soc_source"] == "last" and soc is not None and standby and standby.get("pct_day") \
                and offline_days >= OFFLINE_ESTIMATE_DAYS:
            estimate = max(0, round(soc - standby["pct_day"] * offline_days))
            status["soc_estimate"] = estimate
            if estimate < round(soc):
                parts.append(i18n.t(lang, "in_car_offline_estimate", soc=round(soc), est=estimate,
                                    pct=i18n.num(lang, standby["pct_day"], 1)))
            if estimate <= floor:
                parts.append(i18n.t(lang, "in_car_offline_low", floor=floor))
        status["offline_since"] = stale
        insights.insert(0, {"kind": "car_stale", "text": " ".join(parts),
                            "calm": not sync_meta.get("car_stale_alert")})
    trip = status.get("trip")
    if trip:
        until = datetime.fromisoformat(trip["until"]).astimezone(tz)
        insights.append({"kind": "trip", "text": i18n.t(
            lang, f"in_trip_{trip['phase']}", target=trip["target"], back=trip["back"],
            until=i18n.date_label(lang, until))})
    hint = status.get("limit_hint")
    if hint:
        insights.append({"kind": "limit_season", "text": i18n.t(
            lang, "in_limit_pending" if hint.get("pending") else f"in_limit_{hint['season_name']}",
            car=hint["car"], season=hint["season"])})
    near = readings.get("nearby")
    near_sites = (near or {}).get("sites") or []
    free_now = nearby.tip(near_sites)
    if free_now:
        listed = ", ".join(i18n.t(lang, "nearby_entry", site=x["name"], free=x["free"], total=x["total"] or "?",
                                  km=i18n.num(lang, x["km"] or 0, 0)) for x in free_now)
        insights.insert(0, {"kind": "nearby", "text": i18n.t(lang, "in_nearby", sites=listed),
                            "action": {"go": "nearby"}})
    route_charge = route.suggest(car_now.get("route"), sites, site_radar, floor)
    if route_charge:
        r = route_charge
        stalls = nearby.match(near_sites, r["site_name"]) or nearby.match(near_sites, r["site"])
        r["stalls"] = stalls
        parts = []
        if r["low_arrival"]:
            parts.append(i18n.t(lang, "in_route_low", dest=r["destination"], soc=r["arrival_soc"], floor=floor))
        if r["site"]:
            key = "in_route_site_slot" if r["slot"] else "in_route_site"
            parts.append(i18n.t(lang, key, dest=r["destination"], site=_place(r["site"]), price=money(r["avg_price"]),
                                n=r["sessions"], slot=(r["slot"] or {}).get("label", "").lower(),
                                range=(r["slot"] or {}).get("range", ""), slot_price=money((r["slot"] or {}).get("avg_price") or 0)))
        # Günstiger ab …: nur, wenn genau ein bekannter Standort passt und die Fahrzeit bekannt ist
        r["cheaper_from"] = None
        eta = (car_now.get("route") or {}).get("minutes")
        if r["matches"] == 1 and eta is not None:
            try:
                seen = datetime.fromisoformat(car_now["as_of"])
            except (KeyError, TypeError, ValueError):
                seen = now_utc
            arrival = max(now_utc, seen + timedelta(minutes=eta)).astimezone(tz)
            here = [x for x in priced if x.get("site") == r["site_name"] and (x.get("network") or SUPERCHARGER) == SUPERCHARGER]
            cheaper = _cheaper_from(here, arrival)
            if cheaper:
                r["cheaper_from"] = {**cheaper, "arrival": _iso(arrival)}
                there = arrival - now_utc <= timedelta(minutes=2)
                parts.append(i18n.t(lang, "in_route_cheaper_now" if there else "in_route_cheaper", at=f"{arrival:%H:%M}",
                                    time=cheaper["time"], price=money(cheaper["price"]), peak=money(cheaper["peak"])))
        if stalls and stalls["free"] is not None:
            parts.append(i18n.t(lang, "in_route_stalls", free=stalls["free"], total=stalls["total"] or "?"))
        insights.insert(0, {"kind": "route", "text": " ".join(parts),
                            "action": {"go": "radar", "site": r["site_name"]} if r["site"] else {"go": "none"}})
    tires = car_now.get("tires") or {}
    if tires.get("warn"):
        unit_p = tires.get("unit") or "bar"
        wheels = ", ".join(
            i18n.t(lang, f"wheel_{w}") + (f" ({i18n.num(lang, tires['pressure'][w], 1)} {unit_p})"
                                         if (tires.get("pressure") or {}).get(w) is not None else "")
            for w in tires["warn"])
        insights.insert(0, {"kind": "tires", "text": i18n.t(lang, "in_tires", wheels=wheels), "action": {"go": "none"}})
    yoy = stats.year_over_year(priced, odo_all, home, now_local, soc_all, kwh_pct)
    records = stats.records(priced, odo_all, home, tz, now_local, soc_all, kwh_pct)
    if records and records.get("new"):
        rid = records["new"][0]
        r = records[rid]
        value = money(r["value"]) if rid == "cheapest" else i18n.num(lang, r["value"], 0)
        insights.append({"kind": "record", "text": i18n.t(lang, f"in_record_{rid}", value=value,
                                                         site=_place(r.get("site") or i18n.t(lang, "unknown_site")))})
    if year_review and yearreview.tip_time(now_local):
        insights.append({"kind": "year", "text": year_review_text, "action": {"go": "year"}})
    if budget_text:
        insights.insert(0, {"kind": "budget", "text": budget_text, "action": {"go": "month"}})
    drive = stats.driving(odo_all, tz, now_utc, SLOT_HOURS)

    # Reicht es bis morgen? Strecke des Wochentags, Temperatur der Vorhersage, Verbrauch dabei (tomorrow.py)
    temp_next, temp_source = readings.get("forecast_temp"), "forecast"
    if temp_next is None:
        day_temps = [v for t, v in readings.get("temp") or [] if t >= now_utc - timedelta(hours=24)]
        temp_next, temp_source = (sum(day_temps) / len(day_temps), "recent") if day_temps else (None, None)
    next_day = tomorrow.check(odo=odo_all, soc=soc, floor=floor, climate=climate,
                              fallback_pct_km=stats.pct_per_km(climate, year_kwh_100, kwh_pct),
                              standby_pct_day=(standby or {}).get("pct_day"), temp=temp_next,
                              temp_source=temp_source, tz=tz, now=now_utc)
    if next_day and next_day["low"] and not status.get("charging") and now_local.hour >= TOMORROW_TIP_HOUR:
        insights.insert(0, {"kind": "tomorrow", "text": i18n.t(
            lang, "in_tomorrow_temp" if next_day["temp"] is not None else "in_tomorrow",
            km=next_day["km"], temp=i18n.num(lang, next_day["temp"] or 0, 0), pct=round(next_day["pct"]),
            end=max(0, next_day["end_soc"]), floor=floor, unit=unit), "action": {"go": "none"}})

    # Ladeplan aus dem Kalender: reicht der Akku für die Termine der nächsten Tage? (calendarplan.py)
    # lädt das Auto gerade, zählt das Ladelimit als Start
    cal_soc = max(soc, target) if soc is not None and target and status.get("charging") else soc
    trips = calendarplan.plan(readings.get("calendar"), soc=cal_soc, rate_pct_day=forecast.get("rate_pct_day"),
                              pct_km=tomorrow.pct_per_km(climate, temp_next, stats.pct_per_km(climate, year_kwh_100, kwh_pct)),
                              floor=floor, now=now_utc, tz=tz, unit=unit)
    if trips and trips["next_low"] and not status.get("charging"):
        insights.insert(0, {"kind": "calendar", "text": calendarplan.text(lang, trips["next_low"], now_utc, tz, unit),
                            "action": {"go": "none"}})

    # Hat sich das Vorheizen gelohnt? Schnellladungen bei Kälte mit und ohne vorgeheizten Akku (preheat.py).
    heater_kw = next((p.get("kw") for p in ((standby or {}).get("drain") or {}).get("parts") or []
                      if p.get("key") == "heater"), None)
    heat = preheat.compare(priced, readings.get("soc_long") or [], readings.get("heater_long") or [],
                           readings.get("temp") or [], heater_kw=heater_kw, price=overall["avg_price"], now=now_utc)
    if heat and heat.get("saved_min") is not None:
        key = "in_preheat_worth" if heat["saved_min"] >= PREHEAT_TIP_MIN else "in_preheat_none"
        insights.append({"kind": "preheat", "text": i18n.t(
            lang, key, min=heat["saved_min"], w=i18n.num(lang, heat["with"]["min_per_10"], 1),
            n=i18n.num(lang, heat["without"]["min_per_10"], 1), kwh=i18n.num(lang, heat["heat_kwh"] or 0, 1),
            cost=money(heat["heat_cost"]) if heat.get("heat_cost") else "–"), "action": {"go": "preheat"}})

    # Rechtzeitig abstecken: ab wie viel Prozent das Weiterladen am Schnelllader kaum noch lohnt (unplug.py).
    unplug_info = None
    if plug_profile:
        unplug_info = {"profile": plug_profile,
                       "review": unplug.review(priced, readings.get("soc_long") or [], plug_profile, now_utc),
                       "live": unplug.live(plug_profile, soc=live_soc,
                                           charging=status.get("charging"), power=status.get("power"),
                                           target=target, floor=floor, route=car_now.get("route"), now=now_utc)}
        for tip in _unplug_insights(lang, unplug_info, tz):
            if tip["kind"] == "unplug_live":
                insights.insert(0, tip)      # beim Laden zuerst
            else:
                insights.append(tip)

    # Wohin jeder Tipp in den Apps führt: ein Bereich oder die Ladungen mit einer Suche.
    goes = {"slot": "radar", "tariff": "radar", "site": "radar", "network": "sessions", "credit": "sessions",
            "idle": "sessions", "speed": "sessions", "reference": "month", "fuel": "month", "climate": "climate",
            "season": "season", "standby": "standby", "record": "records"}
    for i in insights:
        i.setdefault("action", {"go": goes.get(i["kind"], "month")})

    forecast["plan"] = _plan(lang, forecast, priced, overall["list_price"], now_utc, tz, money)
    projection = _projection(odo_all, priced, now_utc, fuel, home)
    if health and home:
        year_start = now_utc - timedelta(days=365)
        dc = sum(x["kwh"] for x in priced if x["_local"] >= year_start and (x.get("network") or SUPERCHARGER) == SUPERCHARGER)
        home_kwh = _home_sum(home, year_start)["kwh"]
        all_kwh = sum(x["kwh"] for x in priced if x["_local"] >= year_start) + home_kwh
        health["dc_share"] = round(dc / all_kwh * 100) if all_kwh else None

    reconcile = None
    if settings.ent_cost_total or settings.ent_kwh_total:
        ha_cost = values.get("cost_total")
        reconcile = {
            "ha_cost": ha_cost, "ha_kwh": values.get("kwh_total"),
            "inv_cost": overall["cost"], "inv_kwh": overall["kwh"], "inv_sessions": overall["sessions"],
            "diff": round(ha_cost - overall["cost"], 2) if ha_cost is not None and priced else None,
        }

    # --- API usage -------------------------------------------------------------------------------
    by_cat = meta.get("api_calls") or {}
    calls = sum(by_cat.values())
    api = {"calls": calls, "by_category": by_cat, "cost_usd": round(calls * USD_PER_DATA_CALL, 2),
           "budget": settings.api_budget, "credit_usd": MONTHLY_CREDIT_USD}

    totals = dict(overall)
    totals["by_network"] = nets
    totals["since"] = _iso(priced[-1]["_local"]) if priced else None
    # Gefahrene Strecke seit der ersten Ladung und was 100 km gekostet haben (alles Laden, auch zu Hause).
    # Fehlen Kilometerstände aus der Anfangszeit, steht in distance_since, ab wann gemessen wurde.
    totals.update(distance=None, distance_since=None, per_100=None, kwh_per_100=None)
    if priced:
        first = priced[-1]["_local"]
        # Mit dem letzten Stand vor der ersten Ladung beginnen, damit sie bei den Kosten pro 100 km mitzählt.
        before = [p for p in odo_all if p[0] < first][-1:]
        d = _distance(before + [p for p in odo_all if p[0] >= first], priced, home)
        if d["distance"] and d["distance"] > 0:
            totals.update(distance=d["distance"], per_100=d["per_100"], kwh_per_100=d["kwh_per_100"])
            if d["distance_since"] - first > timedelta(days=1):
                totals["distance_since"] = _iso(d["distance_since"].astimezone(tz))

    return {
        "mode": meta.get("mode", "live"),
        "lang": lang,
        "locale": settings.locale,
        "tz": str(tz),
        "currency": currency,
        "distance_unit": unit,
        "generated_at": _iso(now_local),
        "setup": meta.get("setup", {}),
        "sync": meta.get("sync", {}),
        "mailbox": meta.get("mailbox", {}),
        "status": status,
        "forecast": forecast,
        "last_charge": _session_view(priced[0], tz, lang, home_country) if priced else None,
        "month": month,
        "monthly": monthly,
        "slots": slots,
        "tariffs": tariffs,
        "price_changes": price_changes,
        "sites": sites,
        "site_radar": site_radar,
        "multipass": _multipass(sessions, tz, lang),
        "insights": insights,
        "compare": compare,
        "projection": projection,
        "battery_health": health,
        "climate": climate,
        "seasons": seasons,
        "standby": standby,
        "vehicle": car_now or None,
        "route_charge": route_charge,
        "nearby": near,
        "yoy": yoy,
        "records": records,
        "year_review": year_review,
        "year_review_text": year_review_text,
        "budget": month_budget,
        "budget_text": budget_text,
        "driving": drive,
        "unplug": unplug_info,
        "preheat": heat,
        "drift": excess,
        "tomorrow": next_day,
        "calendar": trips,
        "reconcile": reconcile,
        "totals": totals,
        "sessions": [_session_view(x, tz, lang, home_country) for x in sessions[:400]],
        "api": api,
    }
