"""Rechtzeitig abstecken: ab wie viel Prozent sich das Weiterladen am Schnelllader nicht mehr lohnt.

Aus den eigenen Ladungen am Schnelllader (Rechnungen mit im Schnitt mindestens ``DC_MIN_KW``) und den
Akku-Messwerten, die Ladecockpit dabei ohnehin speichert, ergibt sich, wie viele Minuten jedes Prozent in
jedem Bereich des Akkus dauert (in 5-%-Schritten). Daraus folgt
* der Knick: ab wie viel Prozent ein Prozent mindestens doppelt so lange dauert wie im schnellsten Bereich,
* ein Rückblick: wie lange du in den letzten 90 Tagen oberhalb des Knicks geladen hast und wie viel
  schneller dieselben Prozent im schnellen Bereich gegangen wären,
* beim Laden live: wann der Knick erreicht ist, wie lange 10 % danach dauern und – mit Navigationsziel –
  ab wann der Akku bis zum Ziel mit deiner Untergrenze reicht.
Erreicht das Auto beim Schnellladen diesen Punkt, gibt es einmal je Ladung das Event ``ladecockpit_notice``
(``kind: unplug``) und eine Benachrichtigung in Home Assistant. ``UNPLUG_NOTIFY=0`` schaltet das ab.

Ladecockpit steuert dabei nichts, es rechnet nur aus deinen eigenen Daten.
"""
from __future__ import annotations

import asyncio
import logging
from bisect import bisect_left, bisect_right
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime, timedelta
from itertools import pairwise
from statistics import median

from . import i18n, notices
from .config import Settings
from .db import DB
from .homeassistant import HAClient

log = logging.getLogger("ladecockpit.unplug")

BIN = 5                              # Prozent je Bereich
DC_MIN_KW = 25.0                     # Ø-Leistung einer Ladung am Schnelllader
MIN_SESSIONS = 3                     # so viele Ladungen braucht ein Bereich
MIN_BINS = 4
MAX_GAP = timedelta(minutes=20)      # längere Lücken zwischen zwei Akkuwerten sagen nichts über das Tempo
MAX_STEP = 20                        # Prozent zwischen zwei Akkuwerten
KNEE_FACTOR = 2.0                    # ab hier dauert ein Prozent doppelt so lange wie im schnellsten Bereich
KNEE_FROM = 30                       # darunter gibt es keinen Knick, nur einen kalten Akku
REVIEW_DAYS = 90
MARGIN_PCT = 3                       # Reserve zur Untergrenze, wenn das Navigationsziel zählt
LIVE_MIN_KW = 25.0                   # beim Laden: nur am Schnelllader

EVENT = "ladecockpit_notice"
KV_KEY = "unplug_notified"
NOTIFY_ID = "ladecockpit_unplug"
COOLDOWN = timedelta(hours=3)        # einmal je Ladung
CHECK_EVERY_S = 30


def _dc(x: dict) -> bool:
    try:
        start, stop = datetime.fromisoformat(x["start_ts"]), datetime.fromisoformat(x["stop_ts"])
    except (KeyError, TypeError, ValueError):
        return False
    hours = (stop - start).total_seconds() / 3600
    return bool(x.get("kwh")) and hours > 0 and x["kwh"] / hours >= DC_MIN_KW


def _steps(x: dict, soc: list[tuple[datetime, float]], times: list[datetime]) -> list[tuple[float, float, float]]:
    """(von %, bis %, Minuten) für jeden Anstieg des Akkus während einer Ladung."""
    start, stop = datetime.fromisoformat(x["start_ts"]), datetime.fromisoformat(x["stop_ts"])
    pts = soc[bisect_left(times, start):bisect_right(times, stop)]
    out = []
    for (t0, a), (t1, b) in pairwise(pts):
        if b <= a or b - a > MAX_STEP or t1 - t0 > MAX_GAP:
            continue
        out.append((a, b, (t1 - t0).total_seconds() / 60))
    return out


def _spread(steps: list[tuple[float, float, float]]) -> dict[int, float]:
    """Minuten je Prozent für jeden Bereich, den die Anstiege einer Ladung berühren."""
    per: dict[int, list[float]] = {}
    for a, b, minutes in steps:
        pace = minutes / (b - a)
        lo = int(a)
        while lo < b:
            per.setdefault(min(100 - BIN, lo // BIN * BIN), []).append(pace)
            lo += 1
    return {k: median(v) for k, v in per.items()}


def profile(priced: list[dict], soc: list[tuple[datetime, float]]) -> dict | None:
    """{"bins": [{"from", "to", "min_per_pct", "sessions"}], "fast", "knee", "sessions"} oder None.

    Bereiche ohne genug Ladungen fehlen. ``knee`` ist None, wenn der Akku bis zum höchsten bekannten Bereich
    gleichmäßig schnell lädt."""
    if not soc:
        return None
    times = [p[0] for p in soc]
    by_bin: dict[int, list[float]] = {}
    used = 0
    for x in priced:
        if not _dc(x):
            continue
        per = _spread(_steps(x, soc, times))
        if not per:
            continue
        used += 1
        for k, v in per.items():
            by_bin.setdefault(k, []).append(v)
    bins = [{"from": k, "to": k + BIN, "min_per_pct": round(median(v), 2), "sessions": len(v)}
            for k, v in sorted(by_bin.items()) if len(v) >= MIN_SESSIONS]
    if len(bins) < MIN_BINS:
        return None
    fast = min(b["min_per_pct"] for b in bins)
    knee = next((b["from"] for b in bins if b["from"] >= KNEE_FROM and b["min_per_pct"] >= KNEE_FACTOR * fast), None)
    return {"bins": bins, "fast": fast, "knee": knee, "sessions": used}


def pace_at(prof: dict, pct: float) -> float | None:
    """Minuten je Prozent bei diesem Akkustand: aus dem Bereich, sonst dem nächsten bekannten darunter/darüber."""
    bins = prof["bins"]
    if pct >= bins[-1]["to"]:
        return None                 # über dem höchsten bekannten Bereich wird nicht geraten
    known = [b for b in bins if b["from"] <= pct]
    return (known[-1] if known else bins[0])["min_per_pct"]


def minutes(prof: dict, a: float, b: float) -> float | None:
    """Wie lange das Laden von a auf b % dauert, nach deinem Profil; None, wenn das Profil nicht so weit reicht."""
    if b <= a:
        return 0.0
    total, p = 0.0, a
    while p < b:
        step = min(b, int(p) + 1) - p
        pace = pace_at(prof, p)
        if pace is None:
            return None
        total += pace * step
        p += step
    return round(total, 1)


def minutes_to(prof: dict | None, soc: float | None, target: float, power: float | None) -> float | None:
    """Minuten bis ``target`` am Schnelllader nach deiner Ladekurve; None ohne Kurve oder beim langsamen Laden."""
    if not prof or soc is None or not power or power < LIVE_MIN_KW:
        return None
    return minutes(prof, soc, target)


def review(priced: list[dict], soc: list[tuple[datetime, float]], prof: dict, now: datetime) -> dict | None:
    """Wie lange du in den letzten 90 Tagen über dem Knick geladen hast.

    {"sessions", "over", "over_min", "over_pct", "fast_min", "extra_min", "knee"}: ``over`` Ladungen von
    ``sessions`` gingen über den Knick, im Schnitt ``over_min`` Minuten für ``over_pct`` %; im schnellsten
    Bereich hätten dieselben Prozent ``fast_min`` Minuten gedauert."""
    knee = prof.get("knee")
    if knee is None or not soc:
        return None
    times = [p[0] for p in soc]
    since = now - timedelta(days=REVIEW_DAYS)
    seen, over = 0, []
    for x in priced:
        if not _dc(x) or datetime.fromisoformat(x["start_ts"]) < since:
            continue
        steps = _steps(x, soc, times)
        if not steps:
            continue
        seen += 1
        above = [(max(a, knee), b, m * (b - max(a, knee)) / (b - a)) for a, b, m in steps if b > knee]
        if not above:
            continue
        pct = sum(b - a for a, b, _ in above)
        mins = sum(m for _, _, m in above)
        if pct >= 2:
            over.append((pct, mins))
    if not seen:
        return None
    out = {"sessions": seen, "over": len(over), "knee": knee, "over_min": None, "over_pct": None,
           "fast_min": None, "extra_min": None}
    if over:
        pct = sum(p for p, _ in over) / len(over)
        mins = sum(m for _, m in over) / len(over)
        fast = pct * prof["fast"]
        out.update(over_pct=round(pct), over_min=round(mins), fast_min=round(fast), extra_min=round(max(0.0, mins - fast)))
    return out


def live(prof: dict | None, *, soc: float | None, charging: bool | None, power: float | None, target: int,
         floor: int, route: dict | None, now: datetime) -> dict | None:
    """Beim Schnellladen: {"knee", "knee_at", "to_knee_min", "per_10_after", "need", "need_at", "enough",
    "destination", "notify"}. ``notify`` ist True, sobald der Akku den Knick bzw. – mit Navigationsziel – genug
    für das Ziel hat, solange das Ladelimit noch mindestens 3 % entfernt ist."""
    if not prof or not charging or soc is None or not power or power < LIVE_MIN_KW:
        return None
    knee = prof.get("knee")
    out: dict = {"knee": knee, "knee_at": None, "to_knee_min": None, "per_10_after": None,
                 "need": None, "need_at": None, "enough": False, "destination": None, "notify": False}
    if knee is not None:
        after = pace_at(prof, knee)
        out["per_10_after"] = round(after * 10) if after else None
        if soc < knee:
            m = minutes(prof, soc, knee)
            if m is not None:
                out["to_knee_min"] = round(m)
                out["knee_at"] = (now + timedelta(minutes=m)).isoformat(timespec="seconds")
    arrival = (route or {}).get("arrival_soc")
    if route and route.get("destination") and arrival is not None:
        need = min(100, max(0, round(soc - arrival + floor + MARGIN_PCT)))
        out.update(need=need, destination=route["destination"], enough=soc >= need)
        if not out["enough"]:
            m = minutes(prof, soc, need)
            if m is not None:
                out["need_at"] = (now + timedelta(minutes=m)).isoformat(timespec="seconds")
    point = out["need"] if out["need"] is not None else knee
    out["notify"] = point is not None and soc >= point and soc <= target - 3
    return out


def notice(lv: dict, soc: float, target: int, prof: dict, lang: str) -> dict:
    """Titel und Text der Benachrichtigung zum Abstecken."""
    rest = minutes(prof, soc, target)
    if lv.get("need") is not None:
        text = i18n.t(lang, "unplug_notice_route", dest=lv["destination"], soc=round(soc))
    else:
        text = i18n.t(lang, "unplug_notice_knee", knee=lv["knee"], per10=lv.get("per_10_after") or "?")
    if rest:
        text += " " + i18n.t(lang, "unplug_notice_rest", target=target, min=round(rest))
    return {"kind": "unplug", "title": i18n.t(lang, "unplug_notice_title"), "text": text, "soc": round(soc),
            "knee": lv.get("knee"), "need": lv.get("need"), "destination": lv.get("destination")}


class UnplugNotifier:
    """Meldet beim Schnellladen einmal je Ladung, dass sich Weiterladen kaum noch lohnt."""

    def __init__(self, settings: Settings, db: DB, ha: HAClient, build: Callable[[], Awaitable[dict]],
                 charging: Callable[[], bool]):
        self.s = settings
        self.db = db
        self.ha = ha
        self.build = build
        self.charging = charging

    async def run_forever(self) -> None:
        await asyncio.sleep(60)
        while True:
            try:
                if self.charging():
                    await self.check()
            except Exception:  # beim nächsten Mal
                log.exception("Unplug check failed")
            await asyncio.sleep(CHECK_EVERY_S)

    async def check(self, now: datetime | None = None) -> dict | None:
        now = now or datetime.now(UTC)
        if not self.s.unplug_notify or not getattr(self.ha, "configured", False):
            return None
        last = self.db.kv_get(KV_KEY)
        if last and now - datetime.fromisoformat(last) < COOLDOWN:
            return None
        d = await self.build()
        u = d.get("unplug") or {}
        lv, prof = u.get("live"), u.get("profile")
        status = d.get("status") or {}
        if not lv or not lv.get("notify") or not prof or status.get("soc") is None:
            return None
        msg = notice(lv, status["soc"], status.get("target") or 80, prof, self.s.lang)
        if not await self.ha.fire_event(EVENT, msg):
            return None                         # Home Assistant nicht erreichbar: beim nächsten Mal
        await notices.announce(self.db, self.ha, NOTIFY_ID, msg["title"], msg["text"], hours=0.75)
        self.db.kv_set(KV_KEY, now.isoformat(timespec="seconds"))
        log.info("Unplug notice at %s %%", msg["soc"])
        return msg


def demo_profile() -> dict:
    """Ein typisches Profil für die Demo: schnell bis gut 50 %, dann deutlich langsamer."""
    paces = [0.45, 0.3, 0.26, 0.25, 0.25, 0.26, 0.28, 0.3, 0.34, 0.4, 0.46, 0.53, 0.62, 0.74, 0.9, 1.1, 1.4]
    bins = [{"from": 10 + i * BIN, "to": 15 + i * BIN, "min_per_pct": p, "sessions": 6} for i, p in enumerate(paces)]
    fast = min(paces)
    knee = next(b["from"] for b in bins if b["from"] >= KNEE_FROM and b["min_per_pct"] >= KNEE_FACTOR * fast)
    return {"bins": bins, "fast": fast, "knee": knee, "sessions": 14}
