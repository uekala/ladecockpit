import dataclasses
from datetime import UTC, datetime, timedelta

from app import i18n
from app.analytics import build_dashboard
from app.demo import build_demo


def test_money_and_numbers():
    assert i18n.money("de", 1234.5, "EUR") == "1.234,50 €"
    assert i18n.money("en", 1234.5, "EUR") == "€1,234.50"
    assert i18n.money("en", 0.37, "USD") == "$0.37"
    assert i18n.money("en", 2, "CHF") == "2.00 CHF"
    assert i18n.num("de", 7.45, 1) == "7,5" or i18n.num("de", 7.45, 1) == "7,4"


def test_demo_dashboard_en_and_de(settings):
    for lang in ("en", "de"):
        d = build_demo(dataclasses.replace(settings, lang=lang))
        assert d["lang"] == lang
        assert d["last_charge"]["kwh"] == 18.0
        assert d["forecast"]["days_to_floor"] is not None
        assert len(d["slots"]) == 5
        # (monatsabhängige Werte werden nicht geprüft: Die Demo ist relativ zu „jetzt“)
        assert {i["kind"] for i in d["insights"]} >= {"slot", "site", "idle", "network", "speed"}
        assert d["reconcile"]["inv_sessions"] == 11
        assert set(d["totals"]["by_network"]) == {"supercharger", "multipass"}


def _session(sid, start, kwh, total):
    return {"session_id": sid, "site": "S", "start_ts": start.isoformat(timespec="seconds"),
            "stop_ts": None, "kwh": kwh, "charge_cost": total, "idle_fee": 0.0, "total": total,
            "currency": "EUR", "price": total / kwh, "invoices": [], "push_state": "pushed"}


def test_cost_per_100_only_counts_sessions_after_first_odometer_reading(settings):
    now = datetime(2026, 10, 20, 12, tzinfo=UTC)
    sessions = [
        _session("a", datetime(2026, 10, 3, 18, tzinfo=UTC), 40, 20.0),   # before tracking
        _session("b", datetime(2026, 10, 15, 18, tzinfo=UTC), 30, 12.0),  # after tracking
    ]
    readings = {
        "soc": [], "soc_last": None, "range_last": None,
        "odometer": [(datetime(2026, 10, 10, tzinfo=UTC), 1000.0),
                     (datetime(2026, 10, 20, tzinfo=UTC), 1200.0)],
    }
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings=readings, settings=settings, meta={}, now=now)
    assert d["month"]["distance"] == 200
    assert d["month"]["per_100"] == 6.0          # 12 € / 200 km, session "a" left out
    assert d["month"]["cost"] == 32.0
    assert d["reconcile"] is None                  # no HA totals configured


def _odometer(first, last, km_per_day, start_km=1000.0):
    out, km, t = [], start_km, first
    while t <= last:
        out.append((t, km))
        km += km_per_day
        t += timedelta(days=1)
    return out


def test_totals_distance_since_the_first_session(settings):
    now = datetime(2026, 11, 24, 6, tzinfo=UTC)
    sessions = [
        _session("a", datetime(2026, 9, 29, 19, tzinfo=UTC), 50, 20.0),
        _session("b", datetime(2026, 11, 23, 18, tzinfo=UTC), 30, 12.0),
    ]
    # Kilometerstände schon vor der ersten Ladung: gezählt wird ab der ersten Ladung.
    odo = _odometer(datetime(2026, 9, 1, tzinfo=UTC), now, 40.0)
    home = [(datetime(2026, 10, 10, 20, tzinfo=UTC), 20.0, 6.0)]
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings={"soc": [], "soc_last": None, "range_last": None, "odometer": odo, "home": home},
                        settings=settings, meta={}, now=now)
    t = d["totals"]
    # Ab dem letzten Stand vor der ersten Ladung (29.9. 0 Uhr), damit diese Ladung mitzählt.
    first = [p for p in odo if p[0] < datetime(2026, 9, 29, 19, tzinfo=UTC)][-1]
    assert t["distance"] == round(odo[-1][1] - first[1]) == 56 * 40
    assert t["distance_since"] is None
    assert t["per_100"] == round((32.0 + 6.0) / 2240 * 100, 2)        # Rechnungen und Laden zu Hause
    assert t["kwh_per_100"] == round((80 + 20) / 2240 * 100, 1)
    assert t["cost"] == 32.0                                           # Ladekosten bleiben die Rechnungen


def test_totals_distance_starts_with_the_odometer_readings(settings):
    now = datetime(2026, 11, 24, 6, tzinfo=UTC)
    sessions = [
        _session("a", datetime(2026, 9, 29, 19, tzinfo=UTC), 50, 20.0),   # vor dem ersten Stand
        _session("b", datetime(2026, 11, 23, 18, tzinfo=UTC), 30, 12.0),
    ]
    odo = _odometer(datetime(2026, 10, 20, tzinfo=UTC), now, 40.0)
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings={"soc": [], "soc_last": None, "range_last": None, "odometer": odo},
                        settings=settings, meta={}, now=now)
    t = d["totals"]
    assert t["distance"] == 35 * 40
    assert t["distance_since"].startswith("2026-10-20")
    assert t["per_100"] == round(12.0 / 1400 * 100, 2)


def test_totals_without_odometer(settings):
    now = datetime(2026, 11, 24, 6, tzinfo=UTC)
    d = build_dashboard(sessions=[_session("a", now - timedelta(days=3), 30, 12.0)],
                        live={"values": {}, "units": {}}, readings={}, settings=settings, meta={}, now=now)
    assert d["totals"]["distance"] is None and d["totals"]["per_100"] is None


def test_same_tesla_site_label_keeps_different_invoice_addresses_separate(settings):
    now = datetime(2026, 11, 7, 12, tzinfo=UTC)
    sessions = [
        {
            **_session("aldi-linden", now - timedelta(days=2), 20, 8.0),
            "site": "ALDI SÜD Talheim",
            "network": "multipass",
            "station": {"street": "Lindenstraße", "number": "1", "postcode": "99801",
                        "city": "Talheim", "country": "DE"},
        },
        {
            **_session("aldi-hafen", now - timedelta(days=1), 30, 12.0),
            "site": "ALDI SÜD Talheim",
            "network": "multipass",
            "station": {"street": "Hafenstraße", "number": "1", "postcode": "99809",
                        "city": "Talheim", "country": "DE"},
        },
    ]
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {}},
                        readings={}, settings=settings, meta={}, now=now)

    assert len(d["sites"]) == 2
    assert {row["address"] for row in d["sites"]} == {
        "Lindenstraße 1, Talheim", "Hafenstraße 1, Talheim"
    }
    assert all(row["sessions"] == 1 for row in d["sites"])
    assert len(d["multipass"]["stations"]) == 2
    assert {row["address"] for row in d["multipass"]["stations"]} == {
        "Lindenstraße 1, Talheim", "Hafenstraße 1, Talheim"
    }


def test_forecast_from_readings(settings):
    now = datetime(2026, 10, 20, 12, tzinfo=UTC)
    soc = [(now - timedelta(days=4 - i), 70 - 8 * i) for i in range(5)]   # 8 %/day over 4 days
    readings = {"soc": soc, "soc_last": soc[-1], "range_last": None, "odometer": []}
    d = build_dashboard(sessions=[], live={"values": {}}, readings=readings,
                        settings=dataclasses.replace(settings, soc_floor=10), meta={}, now=now)
    assert d["status"]["soc"] == 38 and d["status"]["soc_source"] == "last"
    assert d["forecast"]["rate_pct_day"] == 8.0
    assert d["forecast"]["days_to_floor"] == 3.5
    assert d["forecast"]["calendar_days"] == 4   # Oct 20 14:00 + 3.5 d = Oct 24 04:00 local


def test_the_cheapest_slot_says_when_it_rests_on_one_session(settings):
    from zoneinfo import ZoneInfo
    settings = dataclasses.replace(settings, lang="de", tz=ZoneInfo("Europe/Berlin"))
    now = datetime(2026, 11, 1, 12, tzinfo=UTC)

    def session(day, hour_utc, price):
        return _session(f"s{day}-{hour_utc}", datetime(2026, 10, day, hour_utc, tzinfo=UTC), 40, 40 * price)

    # 6 UTC = 8:00 in Berlin in October (one cheap morning session), 11 UTC = 13:00, 16 UTC = 18:00.
    sessions = ([session(1, 6, 0.30)] + [session(d, 11, 0.38) for d in range(2, 6)]
                + [session(d, 16, 0.41) for d in range(6, 12)])
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {}},
                        readings={"soc": [], "soc_last": None, "range_last": None, "odometer": []},
                        settings=settings, meta={}, now=now)
    slots = {s["id"]: s for s in d["slots"]}
    assert slots["morning"]["sessions"] == 1 and slots["morning"]["solid"] is False
    assert slots["midday"]["sessions"] == 4 and slots["midday"]["solid"] is True
    slot_text = next(i["text"] for i in d["insights"] if i["kind"] == "slot")
    assert slot_text.startswith("Morgens") and "erst 1× geladen" in slot_text


def _tariff_dashboard(settings, rows, lang="de", now=None, values=None, **options):
    """rows: (site, day, hour UTC, kWh, price per kWh), all in October 2026"""
    from zoneinfo import ZoneInfo
    sessions = []
    for n, (site, day, hour, kwh, price) in enumerate(rows):
        s = _session(f"t{n}", datetime(2026, 10, day, hour, tzinfo=UTC), kwh, round(kwh * price, 2))
        s["site"] = site
        sessions.append(s)
    return build_dashboard(sessions=sessions, live={"values": values or {}, "units": {}},
                           readings={"soc": [], "soc_last": None, "range_last": None, "odometer": []},
                           settings=dataclasses.replace(settings, lang=lang, tz=ZoneInfo("Europe/Berlin"), **options),
                           meta={}, now=now or datetime(2026, 11, 1, 12, tzinfo=UTC))


def test_tariffs_per_site(settings):
    # Lindenau: früh morgens und spät nachts günstig, tagsüber teuer (Zeiten in UTC, Berlin = +2 h).
    d = _tariff_dashboard(settings, [
        ("Lindenau, Germany", 1, 4, 30, 0.28), ("Lindenau, Germany", 2, 21, 20, 0.28),
        ("Lindenau, Germany", 3, 11, 40, 0.46), ("Lindenau, Germany", 4, 15, 10, 0.46),
        # Altdorf: nur ein Preis – kein Tarif.
        ("Altdorf, Germany", 5, 12, 30, 0.40), ("Altdorf, Germany", 6, 16, 30, 0.40),
        # Seestadt: Der Preis stieg, die günstige Ladung war tagsüber – eine Preisänderung, kein Tarif.
        ("Seestadt, Germany", 7, 10, 30, 0.42), ("Seestadt, Germany", 20, 12, 30, 0.52),
        # Bergstadt: only a few cents apart – no tariff.
        ("Bergstadt, Germany", 8, 4, 30, 0.44), ("Bergstadt, Germany", 9, 12, 30, 0.47),
    ])
    t = d["tariffs"]
    assert [s["site_name"] for s in t["sites"]] == ["Lindenau, Germany"]
    lindenau = t["sites"][0]
    assert (lindenau["offpeak"], lindenau["peak"]) == (0.28, 0.46)
    assert (lindenau["off_sessions"], lindenau["peak_sessions"]) == (2, 2)
    assert lindenau["off_times"] == ["06:00", "23:00"]
    assert lindenau["saving"] == round(50 * 0.18, 2) and t["saving"] == 9.0
    assert t["off_share"] == 0.5 and t["peak_kwh"] == 50.0
    tip = next(i["text"] for i in d["insights"] if i["kind"] == "tariff")
    assert "Lindenau" in tip and "0,28 €" in tip and "0,46 €" in tip and "9,00 €" in tip


def test_no_tariffs_without_both_prices(settings):
    d = _tariff_dashboard(settings, [("Lindenau, Germany", 1, 11, 30, 0.46), ("Lindenau, Germany", 2, 12, 30, 0.47)])
    assert d["tariffs"] == {"sites": []}
    assert not [i for i in d["insights"] if i["kind"] == "tariff"]


# Lindenau hat einen Preis in Neben- und Hauptzeit, Altdorf nur einen Preis (Zeiten in UTC, Berlin = +2 h).
_DAY_PRICE_ROWS = [
    ("Lindenau, Germany", 1, 4, 30, 0.28), ("Lindenau, Germany", 2, 21, 20, 0.28),
    ("Lindenau, Germany", 3, 11, 40, 0.46), ("Lindenau, Germany", 4, 15, 10, 0.46),
    ("Altdorf, Germany", 5, 2, 30, 0.40), ("Altdorf, Germany", 6, 16, 30, 0.40),
]
_OCTOBER = datetime(2026, 10, 30, 12, tzinfo=UTC)


def test_reference_price_from_the_invoices_is_the_day_price_of_the_sites(settings):
    d = _tariff_dashboard(settings, _DAY_PRICE_ROWS, now=_OCTOBER)
    c = d["compare"]
    assert c["reference_source"] == "invoices"
    # Die 50 kWh der Nebenzeit in Lindenau zählen zu seinem Tagespreis; alles andere zu seinem eigenen Preis –
    # auch Altdorf nachts, das keinen günstigeren Nachtpreis hat.
    listed = 30 * 0.28 + 20 * 0.28 + 40 * 0.46 + 10 * 0.46 + 30 * 0.40 + 30 * 0.40
    assert c["actual_cost"] == round(listed, 2)
    assert c["reference_saving"] == 9.0 and c["reference_off_kwh"] == 50.0
    assert c["reference_cost"] == round(listed + 9.0, 2)
    assert c["reference_price"] == round((listed + 9.0) / 160, 4)
    tip = next(i for i in d["insights"] if i["kind"] == "reference")
    assert tip["action"] == {"go": "month"}
    assert tip["text"].startswith("Nachts und früh zu laden hat dir diesen Monat 9,00 € gespart")
    assert "(Ø 0,44 €/kWh) wären es 70,00 € gewesen statt 61,00 €" in tip["text"] and "50 kWh" in tip["text"]


def test_reference_price_from_the_invoices_counts_only_this_month(settings):
    # Im November verraten die Oktober-Ladungen nur den Tagespreis; es gibt noch keine Ladung zum Vergleich.
    d = _tariff_dashboard(settings, _DAY_PRICE_ROWS)
    assert d["compare"]["reference_source"] is None and d["compare"]["reference_cost"] is None
    assert not [i for i in d["insights"] if i["kind"] == "reference"]


def test_no_saving_from_the_invoices_without_an_off_peak_price(settings):
    # Eine Preisänderung (später teuer, tagsüber günstig) ist keine Ersparnis, ebenso wenig ein Standort mit einem Preis.
    d = _tariff_dashboard(settings, [
        ("Seestadt, Germany", 7, 10, 30, 0.42), ("Seestadt, Germany", 20, 12, 30, 0.52),
        ("Altdorf, Germany", 5, 2, 30, 0.40), ("Altdorf, Germany", 6, 16, 30, 0.40),
    ], lang="en", now=_OCTOBER)
    c = d["compare"]
    assert c["reference_source"] == "invoices"
    assert c["reference_saving"] == 0.0 and c["reference_cost"] == c["actual_cost"]
    assert not [i for i in d["insights"] if i["kind"] == "reference"]


def test_own_reference_price_comes_first(settings):
    d = _tariff_dashboard(settings, _DAY_PRICE_ROWS, now=_OCTOBER, reference_price=0.49)
    c = d["compare"]
    assert (c["reference_source"], c["reference_price"]) == ("fixed", 0.49)
    assert c["reference_cost"] == round(160 * 0.49, 2) and "reference_saving" not in c
    tip = next(i["text"] for i in d["insights"] if i["kind"] == "reference")
    assert tip.startswith("Mit dem Referenzpreis von 0,49 €/kWh")

    d = _tariff_dashboard(settings, _DAY_PRICE_ROWS, now=_OCTOBER, values={"reference_price": 0.45},
                          ent_reference_price="input_number.supercharger_preis")
    assert (d["compare"]["reference_source"], d["compare"]["reference_price"]) == ("entity", 0.45)


def test_reference_price_zero_or_an_unavailable_entity_turns_the_comparison_off(settings):
    for options in ({"reference_price": 0.0}, {"ent_reference_price": "input_number.supercharger_preis"}):
        d = _tariff_dashboard(settings, _DAY_PRICE_ROWS, now=_OCTOBER, **options)
        assert d["compare"]["reference_cost"] is None and "reference_saving" not in d["compare"]
        assert not [i for i in d["insights"] if i["kind"] == "reference"]


# --- price changes per site -------------------------------------------------------------------
_NOVEMBER = datetime(2026, 11, 1, 12, tzinfo=UTC)


def test_price_change_per_site(settings):
    # Altdorf: wochenlang ein Preis den ganzen Tag, dann teurer – auch abends, wo es vorher günstig war.
    d = _tariff_dashboard(settings, [
        ("Altdorf, Germany", 4, 12, 40, 0.37), ("Altdorf, Germany", 7, 17, 30, 0.3701),
        ("Altdorf, Germany", 15, 16, 30, 0.37), ("Altdorf, Germany", 22, 20, 6, 0.3704),
        ("Altdorf, Germany", 28, 19, 20, 0.3999),
        # Lindenau: night and day price – a tariff, no change.
        ("Lindenau, Germany", 1, 4, 30, 0.28), ("Lindenau, Germany", 2, 21, 20, 0.28),
        ("Lindenau, Germany", 3, 11, 40, 0.46), ("Lindenau, Germany", 4, 15, 10, 0.46),
    ], now=_NOVEMBER)
    assert [c["site_name"] for c in d["price_changes"]] == ["Altdorf, Germany"]
    c = d["price_changes"][0]
    assert (c["before"], c["now"], c["sessions_before"], c["sessions_now"]) == (0.37, 0.4, 4, 1)
    assert c["since"] == "2026-10-28T20:00:00+01:00"
    row = next(r for r in d["sites"] if r["site_name"] == "Altdorf, Germany")
    assert row["price_now"] == 0.4 and row["price_since"] == c["since"]
    assert next(r for r in d["sites"] if r["site_name"] == "Lindenau, Germany")["price_now"] is None
    tip = next(i for i in d["insights"] if i["kind"] == "price")
    assert tip["text"].startswith("Neuer Preis in Altdorf: Seit 28.10. kostet die kWh 0,40 € statt 0,37 € (+0,03 €/kWh).")
    assert tip["action"] == {"go": "radar", "site": "Altdorf, Germany"}


def test_latest_price_change_wins(settings):
    d = _tariff_dashboard(settings, [
        ("Talheim, Germany", 1, 19, 30, 0.45), ("Talheim, Germany", 3, 19, 30, 0.45),
        ("Talheim, Germany", 10, 19, 30, 0.31), ("Talheim, Germany", 12, 21, 30, 0.30),
        ("Talheim, Germany", 20, 19, 30, 0.35), ("Talheim, Germany", 25, 6, 30, 0.35),
    ], lang="en", now=_NOVEMBER)
    c = d["price_changes"][0]
    assert (c["before"], c["now"]) == (0.305, 0.35)
    tip = next(i["text"] for i in d["insights"] if i["kind"] == "price")
    assert tip.startswith("New price in Talheim: since Oct 20 a kWh costs €0.35 instead of €0.30 (+€0.04/kWh).")


def test_no_price_change_from_a_different_time_of_day(settings):
    # Nur nachts günstig, nur nachmittags teuer: Das kann ein Tarif nach Tageszeit sein.
    d = _tariff_dashboard(settings, [
        ("Seestadt, Germany", 1, 1, 30, 0.30), ("Seestadt, Germany", 3, 2, 30, 0.30),
        ("Seestadt, Germany", 20, 15, 30, 0.45), ("Seestadt, Germany", 25, 16, 30, 0.45),
    ], now=_NOVEMBER)
    assert d["price_changes"] == []


def test_no_price_change_tip_when_too_old_or_too_few_sessions(settings):
    rows = [("Altdorf, Germany", 2, 12, 40, 0.37), ("Altdorf, Germany", 3, 13, 30, 0.37),
            ("Altdorf, Germany", 5, 12, 20, 0.40)]
    old = _tariff_dashboard(settings, rows, now=datetime(2027, 1, 15, 12, tzinfo=UTC))
    assert len(old["price_changes"]) == 1 and not [i for i in old["insights"] if i["kind"] == "price"]
    few = _tariff_dashboard(settings, rows[1:], now=_NOVEMBER)
    assert few["price_changes"] == []


def _season_readings(points):
    return {"soc": [], "soc_last": None, "range_last": None, "odometer": points}


def test_winter_and_summer_time_compare_consumption_and_cost(settings):
    settings = dataclasses.replace(settings, lang="de")
    now = datetime(2026, 11, 25, 12, tzinfo=UTC)
    utc = lambda *a: datetime(*a, tzinfo=UTC)  # noqa: E731
    sessions = [
        _session("s1", utc(2026, 6, 10, 18), 50, 20.0),    # Sommerzeit
        _session("s2", utc(2026, 7, 20, 18), 50, 20.0),
        _session("w1", utc(2026, 11, 5, 18), 60, 27.0),    # Winterzeit
        _session("w2", utc(2026, 11, 20, 18), 60, 27.0),
    ]
    odo = [(utc(2026, 6, 1), 10000.0), (utc(2026, 8, 1), 10625.0),     # 625 km Sommerzeit
           (utc(2026, 11, 1), 10625.0), (utc(2026, 11, 25), 11225.0)]  # 600 km Winterzeit
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings=_season_readings(odo), settings=settings, meta={}, now=now)
    s = d["seasons"]
    winter, summer = s["seasons"]
    assert s["current"] == "winter"
    assert (summer["distance"], summer["kwh_per_100"], summer["per_100"]) == (625, 16.0, 6.4)
    assert winter["distance"] == 600 and winter["kwh_per_100"] == 20.0 and winter["per_100"] == 9.0
    assert s["kwh_diff_pct"] == 25 and s["cost_diff_pct"] == 41
    tip = next(i for i in d["insights"] if i["kind"] == "season")
    assert "25 % mehr Strom im Winter" in tip["text"] and tip["action"] == {"go": "season"}


def test_no_season_comparison_with_too_little_distance(settings):
    now = datetime(2026, 11, 25, 12, tzinfo=UTC)
    sessions = [_session("w1", datetime(2026, 11, 20, 18, tzinfo=UTC), 30, 12.0)]
    odo = [(datetime(2026, 11, 10, tzinfo=UTC), 100.0), (datetime(2026, 11, 25, tzinfo=UTC), 250.0)]
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings=_season_readings(odo), settings=settings, meta={}, now=now)
    assert d["seasons"] is None
    assert not any(i["kind"] == "season" for i in d["insights"])


def test_season_energy_only_counts_where_the_odometer_was_recorded(settings):
    """Laden vor dem ersten Kilometerstand darf den Verbrauch nicht aufblähen."""
    now = datetime(2026, 11, 25, 12, tzinfo=UTC)
    utc = lambda *a: datetime(*a, tzinfo=UTC)  # noqa: E731
    sessions = [
        _session("old1", utc(2026, 9, 20, 18), 70, 30.0),  # vor Beginn der Kilometerstände
        _session("old2", utc(2026, 10, 10, 18), 70, 30.0),
        _session("a1", utc(2026, 11, 5, 18), 60, 24.0),
        _session("a2", utc(2026, 11, 20, 18), 60, 24.0),
    ]
    odo = [(utc(2026, 11, 1), 20000.0), (utc(2026, 11, 25), 20600.0)]  # 600 km
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings=_season_readings(odo), settings=settings, meta={}, now=now)
    q = {x["id"]: x for x in d["seasons"]["quarters"]}
    winter, _ = d["seasons"]["seasons"]
    assert (q["autumn"]["distance"], q["autumn"]["kwh_per_100"], q["autumn"]["per_100"]) == (600, 20.0, 8.0)
    assert winter["kwh_per_100"] == 20.0


def test_season_energy_skips_charges_inside_a_dropped_odometer_jump(settings):
    now = datetime(2026, 11, 25, 12, tzinfo=UTC)
    utc = lambda *a: datetime(*a, tzinfo=UTC)  # noqa: E731
    sessions = [
        _session("gap", utc(2026, 10, 15, 18), 70, 30.0),  # in der verworfenen Lücke
        _session("a1", utc(2026, 11, 20, 18), 60, 24.0),
    ]
    odo = [(utc(2026, 10, 1), 1000.0), (utc(2026, 11, 1), 9000.0),     # Sprung, verworfen
           (utc(2026, 11, 25), 9300.0)]                                  # 300 km
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings=_season_readings(odo), settings=settings, meta={}, now=now)
    q = {x["id"]: x for x in d["seasons"]["quarters"]}
    assert (q["autumn"]["distance"], q["autumn"]["kwh_per_100"]) == (300, 20.0)


def test_four_seasons_split_consumption_by_meteorological_season(settings):
    now = datetime(2026, 11, 25, 12, tzinfo=UTC)
    utc = lambda *a: datetime(*a, tzinfo=UTC)  # noqa: E731
    sessions = [
        _session("s1", utc(2026, 7, 10, 18), 50, 20.0),    # Sommer
        _session("a1", utc(2026, 10, 5, 18), 60, 27.0),    # Herbst
        _session("a2", utc(2026, 11, 20, 18), 60, 27.0),
    ]
    odo = [(utc(2026, 7, 1), 10000.0), (utc(2026, 8, 1), 10400.0),     # 400 km Sommer
           (utc(2026, 9, 2), 10400.0), (utc(2026, 11, 25), 11000.0)]   # 600 km Herbst
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings=_season_readings(odo), settings=settings, meta={}, now=now)
    s = d["seasons"]
    q = {x["id"]: x for x in s["quarters"]}
    assert [x["id"] for x in s["quarters"]] == ["winter", "spring", "summer", "autumn"]
    assert s["current_quarter"] == "autumn"
    assert (q["summer"]["distance"], q["summer"]["kwh_per_100"]) == (400, 12.5)
    assert (q["autumn"]["distance"], q["autumn"]["kwh_per_100"], q["autumn"]["per_100"]) == (600, 20.0, 9.0)
    assert q["winter"]["kwh_per_100"] is None and q["spring"]["distance"] == 0


def test_quarter_follows_hemisphere():
    from zoneinfo import ZoneInfo

    from app.analytics import _quarter
    berlin, sydney = ZoneInfo("Europe/Berlin"), ZoneInfo("Australia/Sydney")
    jan = datetime(2026, 1, 15, 12, tzinfo=UTC)
    jul = datetime(2026, 7, 15, 12, tzinfo=UTC)
    assert (_quarter(jan, berlin), _quarter(jul, berlin)) == ("winter", "summer")
    assert (_quarter(jan, sydney), _quarter(jul, sydney)) == ("summer", "winter")
    assert _quarter(datetime(2026, 12, 1, 12, tzinfo=UTC), berlin) == "winter"
    assert _quarter(datetime(2026, 3, 1, 12, tzinfo=UTC), berlin) == "spring"
    assert _quarter(datetime(2026, 9, 1, 12, tzinfo=UTC), berlin) == "autumn"


def test_consumption_sensor_lists_the_four_seasons():
    from app.entities import _season_attrs
    seasons = {"seasons": [], "current": "winter", "kwh_diff_pct": None, "cost_diff_pct": None,
               "current_quarter": "autumn",
               "quarters": [{"id": "winter", "distance": 0, "kwh_per_100": None, "per_100": None, "avg_price": None},
                            {"id": "autumn", "distance": 600, "kwh_per_100": 20.0, "per_100": 9.0, "avg_price": 0.45}]}
    attrs = _season_attrs(seasons, "de", [])
    assert attrs["quarter_now"] == "Herbst"
    assert attrs["by_season"][1] == {"id": "autumn", "label": "Herbst", "current": True, "distance": 600,
                                     "kwh_per_100": 20.0, "cost_per_100": 9.0, "price_per_kwh": 0.45}
    assert _season_attrs(None, "de", [])["by_season"] == []


def test_last_30_days_and_stuck_integration_tip(settings):
    """Am Monatsanfang hat der Monat kaum Strecke; die letzten 30 Tage haben einen Verbrauch."""
    now = datetime(2026, 12, 3, 12, tzinfo=UTC)
    sessions = [_session("a", datetime(2026, 11, 20, 18, tzinfo=UTC), 40, 16.0),
                _session("b", datetime(2026, 12, 1, 18, tzinfo=UTC), 20, 8.0)]
    readings = {"soc": [], "soc_last": None, "range_last": None,
                "odometer": _odometer(datetime(2026, 11, 3, tzinfo=UTC), now, 10.0)}
    meta = {"sync": {"car_stale_since": "2026-12-03T08:05:00+00:00"}}
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {"odometer": "km"}},
                        readings=readings, settings=dataclasses.replace(settings, lang="de"), meta=meta, now=now)
    assert d["month"]["kwh_per_100"] is None         # erst 20 km im Dezember
    last_30 = d["month"]["last_30"]
    assert last_30["distance"] == 290 and last_30["kwh_per_100"] == round(60 / 290 * 100, 1)
    assert d["insights"][0]["kind"] == "car_stale" and "03.12. 09:05" in d["insights"][0]["text"]


def test_car_without_reception_gets_a_calm_tip_with_an_estimated_battery(settings, monkeypatch):
    from app import stats
    now = datetime(2026, 12, 9, 8, tzinfo=UTC)
    monkeypatch.setattr(stats, "standby", lambda **kw: {"pct_day": 1.0, "kwh_month": 20, "cost_month": None})
    readings = {"soc": [], "soc_last": (now - timedelta(days=4), 22.0), "range_last": None}
    s = dataclasses.replace(settings, lang="de", soc_floor=20)
    calm = {"sync": {"car_stale_since": "2026-12-05T08:00:00+00:00", "car_stale_alert": False}}
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings=readings, settings=s, meta=calm, now=now)
    tip = d["insights"][0]
    assert tip["kind"] == "car_stale" and tip["calm"] is True
    assert "vermutlich steht es ohne Empfang" in tip["text"] and "Tesla-Integration" not in tip["text"]
    assert "Zuletzt 22 %" in tip["text"] and "jetzt etwa 18 %" in tip["text"] and "bald laden" in tip["text"]
    assert d["status"]["soc_estimate"] == 18 and d["status"]["offline_since"] == "2026-12-05T08:00:00+00:00"
    alarm = {"sync": {**calm["sync"], "car_stale_alert": True}}
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings=readings, settings=s, meta=alarm, now=now)
    assert d["insights"][0]["calm"] is False and "Tesla-Integration" in d["insights"][0]["text"]
