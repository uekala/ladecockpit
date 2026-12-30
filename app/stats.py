"""Statistiken, die die Tesla-App nicht zeigt: Standverlust, Vorjahresvergleich, Bestwerte und Fahrten.

Alles kommt aus Daten, die Ladecockpit ohnehin speichert – Rechnungen, Akkustand und Kilometerstand –,
es gibt also keine zusätzlichen Tesla-Abfragen.
"""
from __future__ import annotations

import itertools
from bisect import bisect_left, bisect_right
from datetime import date, datetime, timedelta
from statistics import median

from . import drain
from .vehicle import session_kw

# --- Standverlust ------------------------------------------------------------------------------
STANDBY_DAYS = 90                      # ausgewertet werden die Standzeiten der letzten 90 Tage
STANDBY_MIN_HOURS = 6                  # kürzere Standzeiten sind zu ungenau (1 % Akku-Auflösung)
STANDBY_MAX_DAYS = 21
STANDBY_EDGE = timedelta(hours=2)      # so nah muss ein Akku-Messwert am Abstellen bzw. Losfahren liegen
STANDBY_MAX_DRIVEN = 30.0              # mehr Strecke zwischen den beiden Messwerten: zu ungenau
STANDBY_NO_RATE_DRIVEN = 2.0           # ohne bekannten Fahrverbrauch nur fast ohne Strecke
STANDBY_MAX_PCT_DAY = 25.0             # mehr ist ein Messfehler, kein Standverlust
STANDBY_MIN_PERIODS = 3
STANDBY_MIN_HOURS_TOTAL = 48
STANDBY_TIP_PCT_DAY = 1.0              # ab so viel Prozent am Tag gibt es einen Tipp
SHIFT_EDGE = timedelta(hours=2)        # so weit darf die Fahrstufe vom Kilometerstand abweichen
PARK_DELTA = 0.5                       # so viel Bewegung im Kilometerstand heißt: das Auto ist gefahren

# --- Fahrten -----------------------------------------------------------------------------------
DRIVE_DAYS = 365
DRIVE_MIN_STEP = 0.3
DRIVE_MAX_STEP = 3000.0                # größere Sprünge im Kilometerstand sind Messfehler
DRIVE_MAX_SPAN = timedelta(hours=26)   # längere Schritte lassen sich keinem Tag und keiner Uhrzeit zuordnen
TRIP_PAUSE = timedelta(minutes=30)     # so lange stand das Auto mit eigenem Messwert: neue Fahrt
TRIP_SLOW_STEP = timedelta(minutes=20) # ein langer, langsamer Schritt enthält einen Halt
TRIP_SLOW_KMH = 15.0
TRIP_MIN_KM = 1.0
DRIVE_MIN_DISTANCE = 100
DRIVE_MIN_SPAN_DAYS = 7
TRIP_BUCKETS = (("short", 0, 10), ("city", 10, 50), ("regional", 50, 150), ("long", 150, None))

# --- Vorjahr und Bestwerte -----------------------------------------------------------------------
YOY_COVER = timedelta(days=3)          # so dicht muss der Kilometerstand am Anfang und Ende liegen
YOY_MIN_DISTANCE = 100
RECORD_MIN_KWH = 5.0
RECORD_SPEED_MIN_KWH = 10.0
RECORD_MIN_SESSIONS = 5
RECORD_MONTH_MIN_DISTANCE = 300
RECORD_RECENT = timedelta(days=7)


def _iso(dt: datetime | None) -> str | None:
    return dt.isoformat(timespec="seconds") if dt else None


def _before(points: list[tuple[datetime, float]], times: list[datetime], ts: datetime):
    i = bisect_right(times, ts) - 1
    return points[i] if i >= 0 else None


def _after(points: list[tuple[datetime, float]], times: list[datetime], ts: datetime):
    i = bisect_left(times, ts)
    return points[i] if i < len(points) else None


# --- Standverlust ------------------------------------------------------------------------------

def parking_periods(odo: list[tuple[datetime, float]]) -> list[tuple[datetime, datetime, float]]:
    """Abgeschlossene Standzeiten aus dem Kilometerstand: (angekommen, wieder gefahren, Kilometerstand).
    Angekommen ist der erste Messwert mit dem neuen Stand, wieder gefahren der erste mit mehr Kilometern."""
    out = []
    run: tuple[datetime, float] | None = None
    for ts, value in odo:
        if run is None:
            run = (ts, value)
        elif abs(value - run[1]) >= PARK_DELTA:
            out.append((run[0], ts, run[1]))
            run = (ts, value)
    return out


def parked_edges(shift: list[tuple[datetime, float]], t0: datetime, t1: datetime) -> tuple[datetime, datetime]:
    """Standzeit auf die Minute: Kilometerstände kommen nur alle paar Minuten bis Stunden, die Fahrstufe P
    zeigt, wann das Auto wirklich abgestellt wurde und wann es wieder losfuhr."""
    start, end = t0, t1
    prev = None
    for ts, v in shift:
        if ts > t1:
            break
        if prev == 0.0 and v == 1.0 and t0 - SHIFT_EDGE <= ts <= t0 + SHIFT_EDGE / 4:
            start = ts
        if prev == 1.0 and v == 0.0 and t1 - SHIFT_EDGE <= ts <= t1 and ts > start:
            end = ts
        prev = v
    return start, end


def pct_per_km(climate: dict | None, kwh_per_100: float | None, kwh_pct: float | None) -> float | None:
    """Akku in Prozent pro km/mi beim Fahren – aus dem Verbrauch nach Temperatur, sonst aus den kWh."""
    bands = (climate or {}).get("bands") or []
    dist = sum(b["distance"] for b in bands)
    if dist:
        return sum(b["pct_per_100"] * b["distance"] for b in bands) / dist / 100
    if kwh_per_100 and kwh_pct:
        return kwh_per_100 / kwh_pct / 100
    return None


def standby(*, odo: list[tuple[datetime, float]], soc: list[tuple[datetime, float]], priced: list[dict],
            home: list, kwh_pct: float | None, drive_pct_km: float | None, price: float | None,
            now: datetime, states: dict | None = None, sources: dict | None = None,
            power: list | None = None, shift: list | None = None) -> dict | None:
    """Wie viel Akku das Auto im Stand verliert (Wächter-Modus, Kabinenschutz, Vorklimatisieren, Schlaf).

    Der Akkustand beim Abstellen wird mit dem ersten Akkustand nach dem Losfahren verglichen – das
    funktioniert auch ohne Empfang, z. B. in einer Tiefgarage. Die paar km bis zu diesem Messwert werden
    mit dem eigenen Fahrverbrauch herausgerechnet. Standzeiten mit Laden zählen nicht."""
    since = now - timedelta(days=STANDBY_DAYS)
    if len(soc) < 2 or len(odo) < 2:
        return None
    soc_t = [p[0] for p in soc]
    odo_t = [p[0] for p in odo]
    charges = sorted(datetime.fromisoformat(x["start_ts"]) for x in priced if x.get("start_ts"))
    home_t = sorted(h[0] for h in home)

    def charged(a: datetime, b: datetime) -> bool:
        for times in (charges, home_t):
            i = bisect_left(times, a - timedelta(minutes=10))
            if i < len(times) and times[i] <= b:
                return True
        return False

    periods = []
    for t0, t1, _ in parking_periods([p for p in odo if p[0] >= since - timedelta(days=STANDBY_MAX_DAYS)]):
        hours = (t1 - t0).total_seconds() / 3600
        if t0 < since or hours < STANDBY_MIN_HOURS or hours > STANDBY_MAX_DAYS * 24 or charged(t0, t1):
            continue
        s0 = _before(soc, soc_t, t0)
        if s0 is None or t0 - s0[0] > STANDBY_EDGE:
            s0 = _after(soc, soc_t, t0)
            if s0 is None or s0[0] - t0 > STANDBY_EDGE / 2 or s0[0] >= t1:
                continue
        s1 = _after(soc, soc_t, t1)
        if s1 is None or s1[0] - t1 > STANDBY_EDGE:
            continue
        o0, o1 = _before(odo, odo_t, s0[0]), _before(odo, odo_t, s1[0])
        driven = max(0.0, o1[1] - o0[1]) if o0 and o1 else None
        if driven is None or driven > STANDBY_MAX_DRIVEN:
            continue
        if drive_pct_km:
            driving = driven * drive_pct_km
        elif driven <= STANDBY_NO_RATE_DRIVEN:
            driving = 0.0
        else:
            continue
        drop = s0[1] - s1[1] - driving
        if drop < -1:
            continue   # unbemerkt geladen
        drop = max(drop, 0.0)
        if drop / hours * 24 > STANDBY_MAX_PCT_DAY:
            continue
        if shift:
            t0, t1 = parked_edges(shift, t0, t1)
            hours = (t1 - t0).total_seconds() / 3600
        periods.append({"start": t0, "end": t1, "hours": hours, "drop": drop})

    hours = sum(p["hours"] for p in periods)
    if len(periods) < STANDBY_MIN_PERIODS or hours < STANDBY_MIN_HOURS_TOTAL:
        return None
    pct_day = sum(p["drop"] for p in periods) / hours * 24
    kwh_day = pct_day * kwh_pct if kwh_pct else None
    cost_day = kwh_day * price if kwh_day is not None and price else None

    def view(p: dict | None) -> dict | None:
        if not p:
            return None
        return {"start": _iso(p["start"]), "end": _iso(p["end"]), "hours": round(p["hours"], 1),
                "pct": round(p["drop"], 1), "pct_day": round(p["drop"] / p["hours"] * 24, 1),
                "kwh": round(p["drop"] * kwh_pct, 1) if kwh_pct else None}

    long_ones = [p for p in periods if p["hours"] >= 12] or periods
    return {"days": STANDBY_DAYS, "periods": len(periods), "hours": round(hours),
            "pct_day": round(pct_day, 2), "kwh_day": round(kwh_day, 2) if kwh_day is not None else None,
            "cost_day": round(cost_day, 2) if cost_day is not None else None,
            "cost_month": round(cost_day * 30, 2) if cost_day is not None else None,
            "kwh_month": round(kwh_day * 30, 1) if kwh_day is not None else None,
            "corrected": drive_pct_km is not None,
            "worst": view(max(long_ones, key=lambda p: p["drop"] / p["hours"])),
            "longest": view(max(periods, key=lambda p: p["hours"])),
            "last": view(max(periods, key=lambda p: p["end"])),
            "drain": drain.breakdown(periods, states or {}, kwh_pct, price, sources, power,
                                     total_pct_day=pct_day),
            "exact": bool(shift)}


# --- Vorjahresvergleich --------------------------------------------------------------------------

def _year_back(dt: datetime) -> datetime:
    try:
        return dt.replace(year=dt.year - 1)
    except ValueError:      # 29. Februar
        return dt.replace(year=dt.year - 1, day=28)


def _pct(now: float | None, before: float | None) -> int | None:
    if now is None or not before:
        return None
    return round((now / before - 1) * 100)


SOC_BEFORE = timedelta(days=7)    # so alt darf der letzte Akkustand vor einer Grenze sein (Auto schläft, kein Empfang)
SOC_AFTER = timedelta(hours=12)   # gibt es davor keinen, zählt der erste danach


def soc_at(soc: list[tuple[datetime, float]], ts: datetime) -> float | None:
    """Akkustand zu einem Zeitpunkt: der letzte davor, sonst der erste kurz danach."""
    i = bisect_right(soc, ts, key=lambda p: p[0])
    if i and ts - soc[i - 1][0] <= SOC_BEFORE:
        return soc[i - 1][1]
    if i < len(soc) and soc[i][0] - ts <= SOC_AFTER:
        return soc[i][1]
    return None


def from_battery(soc: list[tuple[datetime, float]] | None, kwh_pct: float | None,
                 start: datetime, end: datetime) -> float | None:
    """kWh, die zwischen zwei Zeitpunkten netto aus dem Akku kamen (negativ: er ist am Ende voller).

    Geladene kWh allein sind nicht der Verbrauch: Was am Anfang im Akku war, wurde vorher geladen."""
    if not soc or not kwh_pct:
        return None
    a, b = soc_at(soc, start), soc_at(soc, end)
    return None if a is None or b is None else (a - b) * kwh_pct


def _use_battery(windows: list[dict]) -> None:
    """Verbrauch und Kosten pro 100 km um den Akkustand bereinigen, für alle Zeiträume oder für keinen."""
    rows = [w for w in windows if w["kwh_per_100"]]
    used = [w["_kwh"] + w["_battery"] if w["_battery"] is not None else 0.0 for w in rows]
    if not rows or min(used) <= 0:
        return
    for w, kwh in zip(rows, used, strict=True):
        w["kwh_per_100"] = round(kwh / w["_dist"] * 100, 1)
        w["per_100"] = round(kwh * w["_cost"] / w["_kwh"] / w["_dist"] * 100, 2)


def _public(w: dict) -> dict:
    return {k: v for k, v in w.items() if not k.startswith("_")}


def _window(priced: list[dict], odo: list[tuple[datetime, float]], home: list,
            start: datetime, end: datetime, soc: list[tuple[datetime, float]] | None = None,
            kwh_pct: float | None = None) -> dict:
    items = [x for x in priced if start <= x["_local"] < end]
    steps = [h for h in home if start <= h[0] < end]
    kwh = sum(x["kwh"] for x in items) + sum(h[1] for h in steps)
    cost = sum(x["total"] for x in items) + sum(h[2] or 0.0 for h in steps)
    out = {"sessions": len(items), "kwh": round(kwh, 1), "cost": round(cost, 2),
           "avg_price": round(cost / kwh, 4) if kwh else None,
           "distance": None, "kwh_per_100": None, "per_100": None}
    pts = [p for p in odo if start <= p[0] < end]
    if len(pts) >= 2 and pts[0][0] - start <= YOY_COVER and end - pts[-1][0] <= YOY_COVER:
        dist = pts[-1][1] - pts[0][1]
        if dist > 0:
            out["distance"] = round(dist)
            if dist >= YOY_MIN_DISTANCE and kwh:
                out["kwh_per_100"] = round(kwh / dist * 100, 1)
                out["per_100"] = round(cost / dist * 100, 2)
                if soc is not None:
                    out.update(_kwh=kwh, _cost=cost, _dist=dist, _battery=from_battery(soc, kwh_pct, start, end))
    return out


def year_over_year(priced: list[dict], odo: list[tuple[datetime, float]], home: list,
                   now_local: datetime, soc: list[tuple[datetime, float]] | None = None,
                   kwh_pct: float | None = None) -> dict | None:
    """Dieser Monat und dieses Jahr bis heute gegen denselben Zeitraum im Vorjahr."""
    month_start = now_local.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    year_start = month_start.replace(month=1)
    end = now_local + timedelta(seconds=1)
    out = {}
    for key, start in (("month", month_start), ("year", year_start)):
        before = _window(priced, odo, home, _year_back(start), _year_back(end), soc or [], kwh_pct)
        if not before["sessions"] and not before["distance"]:
            continue
        cur = _window(priced, odo, home, start, end, soc or [], kwh_pct)
        _use_battery([cur, before])
        cur, before = _public(cur), _public(before)
        out[key] = {"now": cur, "before": before, "year": now_local.year, "prev_year": now_local.year - 1,
                    "change": {f: _pct(cur[f], before[f])
                               for f in ("cost", "kwh", "sessions", "avg_price", "distance", "kwh_per_100", "per_100")}}
    return out or None


# --- Bestwerte -----------------------------------------------------------------------------------

def _month_key(dt: datetime) -> str:
    return f"{dt.year:04d}-{dt.month:02d}"


def _paid_rate(x: dict) -> float | None:
    cost = x.get("charge_cost") if x.get("charge_cost") is not None else x.get("total")
    return cost / x["kwh"] if x.get("kwh") and cost is not None else None


def daily_distance(odo: list[tuple[datetime, float]], tz) -> dict[date, float]:
    days: dict[date, float] = {}
    for (t1, a), (t2, b) in itertools.pairwise(odo):
        if DRIVE_MIN_STEP < b - a < DRIVE_MAX_STEP and t2 - t1 <= DRIVE_MAX_SPAN:
            d = t2.astimezone(tz).date()
            days[d] = days.get(d, 0.0) + b - a
    return days


def records(priced: list[dict], odo: list[tuple[datetime, float]], home: list, tz, now_local: datetime,
            soc: list[tuple[datetime, float]] | None = None, kwh_pct: float | None = None) -> dict | None:
    """Bestwerte: günstigste, teuerste, schnellste und größte Ladung, sparsamster und günstigster Monat,
    längste Tagesstrecke und meiste Kilometer in einem Monat."""
    out: dict = {}
    items = [x for x in priced if x["kwh"] >= RECORD_MIN_KWH and _paid_rate(x) is not None]

    def session(x: dict, value: float) -> dict:
        return {"value": round(value, 4 if value < 10 else 1), "date": _iso(x["_local"]),
                "site": x.get("site"), "session_id": x.get("session_id"), "kwh": round(x["kwh"], 1)}

    if len(items) >= RECORD_MIN_SESSIONS:
        lo = min(items, key=_paid_rate)
        hi = max(items, key=_paid_rate)
        out["cheapest"] = session(lo, _paid_rate(lo))
        out["priciest"] = session(hi, _paid_rate(hi))
        big = max(items, key=lambda x: x["kwh"])
        out["biggest"] = session(big, big["kwh"])
        fast = [(x, kw) for x in items if x["kwh"] >= RECORD_SPEED_MIN_KWH and (kw := session_kw(x))]
        if fast:
            x, kw = max(fast, key=lambda p: p[1])
            out["fastest"] = session(x, kw)

    days = daily_distance(odo, tz)
    if days:
        d, km = max(days.items(), key=lambda kv: kv[1])
        out["longest_day"] = {"value": round(km), "date": d.isoformat()}

    # Monate mit ganzem Kilometerstand (außer dem laufenden)
    months: dict[str, list[tuple[datetime, float]]] = {}
    for p in odo:
        months.setdefault(_month_key(p[0].astimezone(tz)), []).append(p)
    rows = []
    cur_key = _month_key(now_local)
    for key, pts in months.items():
        if key == cur_key or len(pts) < 2:
            continue
        y, m = (int(v) for v in key.split("-"))
        start = datetime(y, m, 1, tzinfo=tz)
        end = datetime(y + (m == 12), m % 12 + 1, 1, tzinfo=tz)
        w = _window(priced, odo, home, start, end, soc or [], kwh_pct)
        if (w["distance"] or 0) >= RECORD_MONTH_MIN_DISTANCE:
            rows.append((key, w))
    if rows:
        k, w = max(rows, key=lambda r: r[1]["distance"])
        out["most_km_month"] = {"value": w["distance"], "month": k}
        solid = [r for r in rows if r[1]["kwh_per_100"]]
        _use_battery([w for _, w in solid])
        if len(solid) >= 2:
            k, w = min(solid, key=lambda r: r[1]["kwh_per_100"])
            out["efficient_month"] = {"value": w["kwh_per_100"], "month": k}
            k, w = min(solid, key=lambda r: r[1]["per_100"])
            out["cheapest_month"] = {"value": w["per_100"], "month": k}

    if "cheapest" in out:
        latest = max(items, key=lambda x: x["_local"])
        out["new"] = [rid for rid in ("cheapest", "fastest", "biggest")
                      if rid in out and out[rid]["session_id"] == latest.get("session_id")
                      and latest["_local"] >= now_local - RECORD_RECENT]
    return out or None


# --- Fahrten -------------------------------------------------------------------------------------

def trips(odo: list[tuple[datetime, float]]) -> list[dict]:
    """Fahrten zwischen zwei Halten aus dem Kilometerstand. Ein Halt ist ein eigener Messwert ohne Bewegung
    über eine halbe Stunde, oder ein langer, langsamer Schritt (das Auto stand oder hatte keinen Empfang)."""
    out: list[dict] = []
    cur: dict | None = None
    last_end: datetime | None = None
    for (t1, a), (t2, b) in itertools.pairwise(odo):
        d = b - a
        if not DRIVE_MIN_STEP < d < DRIVE_MAX_STEP:
            continue
        span = t2 - t1
        halted = span > TRIP_SLOW_STEP and d / (span.total_seconds() / 3600) < TRIP_SLOW_KMH
        if cur and not halted and last_end is not None and t1 - last_end <= TRIP_PAUSE:
            cur["km"] += d
            cur["end"] = t2
        else:
            if cur:
                out.append(cur)
            cur = {"start": t2 if halted else t1, "end": t2, "km": d}
        last_end = t2
    if cur:
        out.append(cur)
    return [t for t in out if t["km"] >= TRIP_MIN_KM]


def driving(odo: list[tuple[datetime, float]], tz, now: datetime, slot_hours) -> dict | None:
    """Wann und wie du fährst: Fahrten, Strecke je Wochentag und Tageszeit, kurze gegen lange Fahrten."""
    since = now - timedelta(days=DRIVE_DAYS)
    pts = [p for p in odo if p[0] >= since]
    if len(pts) < 2:
        return None
    first_day = pts[0][0].astimezone(tz).date()
    today = now.astimezone(tz).date()
    span = (today - first_day).days + 1
    days = daily_distance(pts, tz)
    total = sum(days.values())
    if total < DRIVE_MIN_DISTANCE or span < DRIVE_MIN_SPAN_DAYS:
        return None

    slot_km = {sid: 0.0 for sid, _, _ in slot_hours}
    for (t1, a), (t2, b) in itertools.pairwise(pts):
        if DRIVE_MIN_STEP < b - a < DRIVE_MAX_STEP and t2 - t1 <= DRIVE_MAX_SPAN:
            h = t2.astimezone(tz).hour
            sid = next(s for s, lo, hi in slot_hours if lo <= h < hi)
            slot_km[sid] += b - a

    count = [0] * 7
    for i in range(span):
        count[(first_day + timedelta(days=i)).weekday()] += 1
    wk = [0.0] * 7
    for d, km in days.items():
        wk[d.weekday()] += km
    by_weekday = [{"day": i, "km": round(wk[i] / count[i], 1) if count[i] else None,
                   "share": round(wk[i] / total, 3)} for i in range(7)]

    tr = trips(pts)
    lengths = [t["km"] for t in tr]
    buckets = []
    for bid, lo, hi in TRIP_BUCKETS:
        sel = [k for k in lengths if k >= lo and (hi is None or k < hi)]
        buckets.append({"id": bid, "from": lo, "to": hi, "trips": len(sel), "km": round(sum(sel)),
                        "share_km": round(sum(sel) / sum(lengths), 3) if lengths else None})
    driving_days = [km for km in days.values() if km >= 1]
    longest = max(tr, key=lambda t: t["km"]) if tr else None
    return {"days": span, "distance": round(total),
            "per_day": round(total / span, 1),
            "per_driving_day": round(sum(driving_days) / len(driving_days), 1) if driving_days else None,
            "driving_days_share": round(len(driving_days) / span, 3),
            "trips": len(tr), "trips_per_week": round(len(tr) / span * 7, 1),
            "trip_avg": round(sum(lengths) / len(lengths), 1) if lengths else None,
            "trip_median": round(median(lengths), 1) if lengths else None,
            "longest_trip": {"km": round(longest["km"]), "date": _iso(longest["start"].astimezone(tz))} if longest else None,
            "by_weekday": by_weekday,
            "by_slot": [{"id": sid, "km": round(km), "share": round(km / total, 3)} for sid, km in slot_km.items()],
            "buckets": buckets}
