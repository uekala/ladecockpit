import dataclasses
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from app import stats
from app.analytics import SLOT_HOURS, build_dashboard
from app.entities import build_states

TZ = ZoneInfo("Europe/Berlin")
utc = lambda *a: datetime(*a, tzinfo=UTC)  # noqa: E731


def _session(sid, start, kwh, total, stop=None):
    return {"session_id": sid, "site": "Talheim, Germany", "start_ts": start.isoformat(timespec="seconds"),
            "stop_ts": stop.isoformat(timespec="seconds") if stop else None, "kwh": kwh, "charge_cost": total,
            "idle_fee": 0.0, "total": total, "currency": "EUR", "price": total / kwh, "invoices": [],
            "push_state": "pushed"}


def _priced(sessions):
    for x in sessions:
        x["_local"] = datetime.fromisoformat(x["start_ts"]).astimezone(TZ)
    return sessions


def _garage_week(start: datetime, days: int = 5, loss_pct: float = 2.0):
    """Zur Arbeit (7 Uhr) und zurück (17:30), je 20 km; nachts in der Tiefgarage ohne Empfang. Der erste
    Wert nach dem Losfahren kommt erst nach 3 km. Fahren kostet 0,2 % pro km, Stehen loss_pct am Tag."""
    odo, soc = [], []
    km, pct, t = 10000.0, 90.0, start + timedelta(hours=7)
    for d in range(days):
        for leave in (start + timedelta(days=d, hours=7), start + timedelta(days=d, hours=17, minutes=30)):
            pct -= loss_pct * (leave - t).total_seconds() / 86400
            km += 3
            pct -= 3 * 0.2
            odo.append((leave, km))
            soc.append((leave, round(pct, 1)))
            km += 17
            pct -= 17 * 0.2
            t = leave + timedelta(minutes=30)
            odo.append((t, km))
            soc.append((t, round(pct, 1)))
    return odo, soc


def test_parking_periods_from_the_odometer():
    odo = [(utc(2026, 11, 1, 8), 100.0), (utc(2026, 11, 1, 9), 100.2), (utc(2026, 11, 1, 18), 130.0),
           (utc(2026, 11, 2, 7), 133.0)]
    assert stats.parking_periods(odo) == [(utc(2026, 11, 1, 8), utc(2026, 11, 1, 18), 100.0),
                                          (utc(2026, 11, 1, 18), utc(2026, 11, 2, 7), 130.0)]


def test_standby_loss_in_an_underground_car_park_takes_out_the_first_kilometres():
    odo, soc = _garage_week(utc(2026, 11, 10))
    s = stats.standby(odo=odo, soc=soc, priced=[], home=[], kwh_pct=0.75, drive_pct_km=0.2,
                      price=0.40, now=utc(2026, 11, 16))
    assert s["periods"] == 9
    assert abs(s["pct_day"] - 2.0) < 0.15
    assert abs(s["kwh_day"] - 1.5) < 0.12
    assert abs(s["cost_month"] - 18.0) < 1.5
    assert s["corrected"] is True
    assert s["last"]["end"].startswith("2026-11-14")


def test_standby_skips_parking_with_charging_and_needs_enough_periods():
    odo, soc = _garage_week(utc(2026, 11, 10), days=4)
    charges = [_session("c", utc(2026, 11, 11, 20), 30, 12.0)]
    s = stats.standby(odo=odo, soc=soc, priced=charges, home=[], kwh_pct=0.75, drive_pct_km=0.2,
                      price=0.40, now=utc(2026, 11, 16))
    assert s["periods"] == 6
    home = [(utc(2026, 11, 12, 20), 10.0, 3.0)]
    assert stats.standby(odo=odo, soc=soc, priced=charges, home=home, kwh_pct=0.75, drive_pct_km=0.2,
                         price=0.40, now=utc(2026, 11, 16))["periods"] == 5
    assert stats.standby(odo=odo[:6], soc=soc[:6], priced=[], home=[], kwh_pct=0.75, drive_pct_km=0.2,
                         price=0.40, now=utc(2026, 11, 16)) is None


def test_standby_without_a_known_driving_consumption_only_counts_stops_without_distance():
    odo, soc = _garage_week(utc(2026, 11, 10))
    assert stats.standby(odo=odo, soc=soc, priced=[], home=[], kwh_pct=None, drive_pct_km=None,
                         price=None, now=utc(2026, 11, 16)) is None


def test_pct_per_km_prefers_the_battery_based_consumption():
    climate = {"bands": [{"distance": 100, "pct_per_100": 20.0}, {"distance": 300, "pct_per_100": 16.0}]}
    assert stats.pct_per_km(climate, 18.0, 0.75) == 0.17
    assert stats.pct_per_km(None, 18.0, 0.75) == 0.24
    assert stats.pct_per_km(None, None, 0.75) is None


def test_year_over_year_compares_the_same_days():
    now = datetime(2026, 11, 20, 12, tzinfo=TZ)
    sessions = _priced([
        _session("a", utc(2025, 11, 5, 18), 50, 25.0),
        _session("b", utc(2025, 11, 25, 18), 50, 25.0),   # nach dem 20. – zählt nicht
        _session("c", utc(2026, 11, 5, 18), 50, 20.0),
        _session("d", utc(2026, 11, 15, 18), 30, 12.0),
    ])
    odo = [(utc(2025, 11, 1, 0), 1000.0), (utc(2025, 11, 20, 10), 1800.0),
           (utc(2026, 10, 31, 23), 9000.0), (utc(2026, 11, 20, 10), 10000.0)]
    y = stats.year_over_year(sessions, odo, [], now)
    m = y["month"]
    assert (m["before"]["sessions"], m["before"]["cost"], m["now"]["cost"]) == (1, 25.0, 32.0)
    assert m["before"]["distance"] == 800 and m["now"]["distance"] == 1000
    assert m["change"]["cost"] == 28 and m["change"]["distance"] == 25
    assert m["before"]["kwh_per_100"] == 6.2 and m["now"]["kwh_per_100"] == 8.0
    assert y["year"]["now"]["distance"] is None     # Kilometerstand reicht nicht bis Januar
    assert y["month"]["prev_year"] == 2025


def test_no_year_over_year_without_last_year():
    now = datetime(2026, 11, 20, 12, tzinfo=TZ)
    sessions = _priced([_session("c", utc(2026, 11, 5, 18), 50, 20.0)])
    assert stats.year_over_year(sessions, [], [], now) is None


def test_records_and_a_new_best():
    now = datetime(2026, 11, 20, 12, tzinfo=TZ)
    rows = [("a", 1, 40, 18.0, 30), ("b", 4, 30, 15.0, 25), ("c", 8, 50, 22.0, 40), ("d", 12, 20, 11.0, 15),
            ("e", 18, 45, 11.25, 20), ("tiny", 19, 2, 0.2, 5)]
    sessions = _priced([_session(sid, utc(2026, 11, day, 18), kwh, total,
                                 stop=utc(2026, 11, day, 18) + timedelta(minutes=minutes))
                        for sid, day, kwh, total, minutes in rows])
    odo = [(utc(2026, 9, 1), 1000.0), (utc(2026, 9, 30, 20), 2500.0), (utc(2026, 10, 1, 1), 2500.0),
           (utc(2026, 10, 31, 20), 3400.0), (utc(2026, 11, 2, 8), 3400.0), (utc(2026, 11, 2, 18), 3700.0)]
    # die langen Schritte über Wochen zählen für keinen einzelnen Tag
    r = stats.records(sessions, odo, [], TZ, now)
    assert r["cheapest"]["session_id"] == "e" and r["cheapest"]["value"] == 0.25
    assert r["priciest"]["session_id"] == "d"
    assert r["biggest"]["session_id"] == "c"
    assert r["fastest"]["session_id"] == "e" and r["fastest"]["value"] == 135.0
    assert r["longest_day"] == {"value": 300, "date": "2026-11-02"}
    assert r["most_km_month"] == {"value": 1500, "month": "2026-09"}
    assert r["new"] == ["cheapest", "fastest"]


def test_trips_split_at_stops_and_parking_without_reception():
    t = utc(2026, 11, 2, 7)
    odo = [(t, 100.0), (t + timedelta(minutes=5), 104.0), (t + timedelta(minutes=10), 110.0),   # Fahrt 1: 10 km
           (t + timedelta(hours=1, minutes=10), 110.0),                                          # steht
           (t + timedelta(hours=1, minutes=20), 118.0),                                          # Fahrt 2: 8 km
           (t + timedelta(hours=12), 121.0),                                                     # über Nacht ohne Empfang
           (t + timedelta(hours=12, minutes=20), 140.0)]                                         # Fahrt 3: 22 km
    trips = stats.trips(odo)
    assert [round(x["km"]) for x in trips] == [10, 8, 22]


def test_driving_by_weekday_slot_and_length():
    start = utc(2026, 11, 2, 6)   # Montag
    odo = []
    km = 0.0
    for d in range(14):
        day = start + timedelta(days=d)
        for hour, dist in ((6, 15.0), (16, 15.0)) if d % 7 < 5 else ((9, 120.0),):
            odo.append((day.replace(hour=hour), km))
            km += dist
            odo.append((day.replace(hour=hour, minute=30), km))
            odo.append((day.replace(hour=hour + 2), km))
    g = stats.driving(odo, TZ, utc(2026, 11, 15, 20), SLOT_HOURS)
    assert g["distance"] == 780 and g["trips"] == 24
    assert g["by_weekday"][0]["km"] == 30.0 and g["by_weekday"][5]["km"] == 120.0
    assert {s["id"]: s["km"] for s in g["by_slot"]} == {"night": 0, "morning": 630, "midday": 0,
                                                       "afternoon": 150, "evening": 0}
    assert {b["id"]: b["trips"] for b in g["buckets"]} == {"short": 0, "city": 20, "regional": 4, "long": 0}


def test_dashboard_and_sensor_carry_the_new_statistics(settings):
    settings = dataclasses.replace(settings, lang="de", tz=TZ)
    odo, soc = _garage_week(utc(2026, 11, 10))
    now = utc(2026, 11, 16)
    sessions = [_session("a", utc(2026, 11, 3, 18), 40, 16.0), _session("b", utc(2026, 11, 4, 18), 40, 18.0)]
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings={"soc": [], "soc_last": soc[-1], "range_last": None, "odometer": odo, "soc_long": soc},
                        settings=settings, meta={}, now=now)
    assert d["standby"] is None or d["standby"]["periods"] >= 3
    assert d["driving"]["distance"] == 197
    assert "records" in d and "yoy" in d
    attrs = build_states(d, "de")["sensor.ladecockpit_consumption"][1]
    assert attrs["distance_per_day"] == d["driving"]["per_day"]
    assert "standby_pct_per_day" in attrs


def test_standby_tip_in_the_dashboard(settings, monkeypatch):
    settings = dataclasses.replace(settings, lang="de", tz=TZ)
    fake = {"pct_day": 1.8, "kwh_day": 1.35, "cost_day": 0.54, "cost_month": 16.2, "kwh_month": 40.5}
    monkeypatch.setattr(stats, "standby", lambda **kw: fake)
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings={"soc": [], "soc_last": None,
                        "range_last": None}, settings=settings, meta={}, now=utc(2026, 11, 16))
    tip = next(i for i in d["insights"] if i["kind"] == "standby")
    assert "1,8 % Akku am Tag" in tip["text"] and "16,20" in tip["text"]
    assert tip["action"] == {"go": "standby"}


def test_standby_tip_names_the_biggest_consumer(settings, monkeypatch):
    settings = dataclasses.replace(settings, lang="de", tz=TZ)
    drain = {"source": "learned", "wakes_day": 3.4, "parts": [
        {"key": "sleep", "share": 0.5, "hours_day": 12.0},
        {"key": "awake", "share": 0.4, "hours_day": 5.5},
        {"key": "sentry", "share": 0.1, "hours_day": 1.0}]}
    fake = {"pct_day": 1.8, "kwh_day": 1.35, "cost_day": 0.54, "cost_month": 16.2, "kwh_month": 40.5, "drain": drain}
    monkeypatch.setattr(stats, "standby", lambda **kw: fake)
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings={"soc": [], "soc_last": None,
                        "range_last": None}, settings=settings, meta={}, now=utc(2026, 11, 16))
    tip = next(i for i in d["insights"] if i["kind"] == "standby")
    assert "etwa 40 % davon, weil das Auto wach ist" in tip["text"] and "3,4× am Tag geweckt" in tip["text"]
    drain["parts"][1]["share"] = 0.2           # unter 25 %: allgemeiner Tipp
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings={"soc": [], "soc_last": None,
                        "range_last": None}, settings=settings, meta={}, now=utc(2026, 11, 16))
    tip = next(i for i in d["insights"] if i["kind"] == "standby")
    assert "Wächter-Modus, Kabinenschutz und Apps" in tip["text"]


# --- Akkustand an den Grenzen --------------------------------------------------------------------

def _two_halves():
    """Je 1.000 km mit 20 kWh/100 km, aber der Akku wird im Sommer leer gefahren (80 → 10 %) und im Winter geladen."""
    odo = [(utc(2026, 10, 1), 0.0), (utc(2026, 10, 24, 20), 1000.0), (utc(2026, 10, 26), 1000.0),
           (utc(2026, 11, 24), 2000.0)]
    soc = [(utc(2026, 10, 1), 80.0), (utc(2026, 10, 24, 20), 10.0), (utc(2026, 11, 24), 80.0)]
    sessions = _priced([_session("s", utc(2026, 10, 10, 18), 130, 52.0),       # 200 kWh − 70 % aus dem Akku
                        _session("w", utc(2026, 11, 10, 18), 270, 108.0)])
    return odo, soc, sessions


def test_seasons_count_the_battery_level_at_the_boundary():
    from app.analytics import _seasons
    odo, soc, sessions = _two_halves()
    now = utc(2026, 11, 25)
    plain = _seasons(odo, sessions, [], TZ, now)
    assert [s["kwh_per_100"] for s in plain["seasons"]] == [27.0, 13.0]
    s = _seasons(odo, sessions, [], TZ, now, soc, 1.0)
    assert [(x["kwh_per_100"], x["per_100"]) for x in s["seasons"]] == [(20.0, 8.0), (20.0, 8.0)]
    assert [x["kwh"] for x in s["seasons"]] == [270, 130] and s["kwh_diff_pct"] == 0
    autumn = next(q for q in s["quarters"] if q["id"] == "autumn")
    assert autumn["kwh_per_100"] == 20.0


def test_seasons_without_a_battery_level_keep_the_old_sum():
    from app.analytics import _seasons
    odo, soc, sessions = _two_halves()
    now = utc(2026, 11, 25)
    plain = _seasons(odo, sessions, [], TZ, now)
    assert _seasons(odo, sessions, [], TZ, now, soc, None) == plain
    assert _seasons(odo, sessions, [], TZ, now, soc[2:], 1.0) == plain      # Anfang unbekannt
    assert _seasons(odo, sessions, [], TZ, now, soc, 5.0) == plain          # ergäbe negativen Verbrauch


def test_a_season_in_two_pieces_adds_both():
    from app.analytics import _is_summer, _spans
    spans = _spans(utc(2026, 1, 10), utc(2026, 12, 10), lambda t: "s" if _is_summer(t, TZ) else "w")
    assert [k for k, _, _ in spans] == ["w", "s", "w"]
    assert abs(spans[0][2] - utc(2026, 3, 29, 1)) <= timedelta(minutes=1)
    assert abs(spans[1][2] - utc(2026, 10, 25, 1)) <= timedelta(minutes=1)


def test_best_month_counts_the_battery_level():
    odo = [(utc(2026, 8, 31, 23), 0.0), (utc(2026, 9, 30, 20), 1000.0), (utc(2026, 10, 1), 1000.0),
           (utc(2026, 10, 31, 20), 2000.0)]
    soc = [(utc(2026, 8, 31, 20), 80.0), (utc(2026, 9, 30, 20), 20.0), (utc(2026, 10, 31, 20), 80.0)]
    sessions = _priced([_session("a", utc(2026, 9, 10, 18), 160, 64.0), _session("b", utc(2026, 10, 10, 18), 240, 72.0)])
    now = datetime(2026, 11, 20, 12, tzinfo=TZ)
    assert stats.records(sessions, odo, [], TZ, now)["efficient_month"] == {"value": 16.0, "month": "2026-09"}
    r = stats.records(sessions, odo, [], TZ, now, soc, 1.0)
    assert r["efficient_month"] == {"value": 18.0, "month": "2026-10"}
    assert r["cheapest_month"] == {"value": 5.4, "month": "2026-10"}


def test_year_over_year_corrects_both_years_or_none():
    now = datetime(2026, 11, 20, 12, tzinfo=TZ)
    sessions = _priced([_session("a", utc(2025, 11, 5, 18), 50, 25.0), _session("c", utc(2026, 11, 5, 18), 80, 32.0)])
    odo = [(utc(2025, 11, 1, 0), 1000.0), (utc(2025, 11, 20, 10), 1800.0),
           (utc(2026, 10, 31, 23), 9000.0), (utc(2026, 11, 20, 10), 10000.0)]
    this = [(utc(2026, 10, 31, 20), 60.0), (utc(2026, 11, 20, 10), 40.0)]
    before = [(utc(2025, 10, 31, 20), 50.0), (utc(2025, 11, 20, 10), 50.0)]
    m = stats.year_over_year(sessions, odo, [], now, before + this, 1.0)["month"]
    assert (m["before"]["kwh_per_100"], m["now"]["kwh_per_100"]) == (6.2, 10.0)
    assert not [k for k in m["now"] if k.startswith("_")]
    m = stats.year_over_year(sessions, odo, [], now, this, 1.0)["month"]
    assert m["now"]["kwh_per_100"] == 8.0
