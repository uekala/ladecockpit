import asyncio
import dataclasses
from datetime import UTC, datetime, timedelta

from app.analytics import build_dashboard
from app.entities import build_states
from app.reports import EVENT, MonthReporter, build_report

NOW = datetime(2026, 10, 23, 12, tzinfo=UTC)


def _s(sid, start, kwh, price, site="Bad Homburg, Germany", minutes=30):
    total = round(kwh * price, 2)
    return {"session_id": sid, "site": site, "start_ts": start.isoformat(timespec="seconds"),
            "stop_ts": (start + timedelta(minutes=minutes)).isoformat(timespec="seconds"),
            "kwh": kwh, "charge_cost": total, "idle_fee": 0.0, "total": total, "currency": "EUR",
            "price": price, "invoices": [], "push_state": "pushed", "network": "supercharger"}


def _sessions():
    utc = UTC
    return [
        _s("1", datetime(2026, 10, 22, 20, 7, tzinfo=utc), 40.0, 0.22),            # 22:07 local, cheap
        _s("2", datetime(2026, 10, 20, 14, 33, tzinfo=utc), 50.0, 0.37, "Mainz, Germany"),
        _s("3", datetime(2026, 10, 15, 16, 58, tzinfo=utc), 50.0, 0.37, "Mainz, Germany"),
        _s("4", datetime(2026, 10, 7, 17, 43, tzinfo=utc), 40.0, 0.37, "Mainz, Germany"),
        _s("5", datetime(2026, 9, 29, 19, 36, tzinfo=utc), 58.0, 0.22),
    ]


def _readings():
    soc = [(NOW - timedelta(days=6 - i), 90.0 - 10 * i) for i in range(7)]   # 10 % per day
    odo = [(datetime(2026, 9, 28, 8, tzinfo=UTC) + timedelta(days=i), 1000.0 + 50 * i) for i in range(26)]
    return {"soc": soc, "soc_last": soc[-1], "range_last": None, "odometer": odo}


def _dash(settings, values=None):
    live = {"values": {"soc": 30.0, **(values or {})}, "units": {"odometer": "km"}}
    return build_dashboard(sessions=_sessions(), live=live, readings=_readings(),
                           settings=dataclasses.replace(settings, lang="de"), meta={}, now=NOW)


def test_fuel_comparison_and_projection(settings):
    d = _dash(dataclasses.replace(settings, fuel_consumption=8.0, fuel_price=2.0))
    m = d["month"]
    assert d["compare"]["fuel"] == {"consumption": 8.0, "price": 2.0, "per_100": 16.0, "source": "fixed",
                                    "paid_days": None, "paid_litres": None}
    assert m["fuel_equivalent"] == round(16.0 * m["distance"] / 100, 2)
    assert m["savings"] == round(m["fuel_equivalent"] - m["distance_cost"], 2) and m["savings"] > 0
    assert any(i["kind"] == "fuel" for i in d["insights"])
    p = d["projection"]
    assert p["basis_days"] == 25 and p["distance"] == 18200          # 50 km/day
    assert p["savings"] is not None and p["cost"] < p["fuel_cost"]
    # Werte der Entitäten gehen den festen vor; ohne jeden Wert gibt es keinen Vergleich
    d2 = _dash(settings, {"fuel_consumption": 6.0, "fuel_price": 1.5})
    assert d2["compare"]["fuel"]["per_100"] == 9.0 and d2["compare"]["fuel"]["source"] == "entity"
    # what was actually paid wins over both
    d4 = _dash(dataclasses.replace(settings, fuel_price=2.0),
               {"fuel_consumption": 6.0, "fuel_price": 1.5, "fuel_cost_total": 945.19, "fuel_litres_total": 441.92})
    assert d4["compare"]["fuel"]["source"] == "paid" and d4["compare"]["fuel"]["price"] == 2.139
    assert d4["compare"]["fuel"]["per_100"] == round(6.0 * 2.139, 2) and d4["compare"]["fuel"]["paid_days"] is None
    d3 = _dash(settings)
    assert d3["compare"]["fuel"] is None and d3["month"]["savings"] is None
    assert d3["projection"]["savings"] is None


def test_fuel_comparison_waits_for_a_reliable_distance(settings):
    s = dataclasses.replace(settings, fuel_consumption=8.0, fuel_price=2.0, lang="de")
    live = {"values": {"soc": 30.0}, "units": {"odometer": "km"}}
    readings = _readings()
    readings["odometer"] = [
        (datetime(2026, 10, 1, 8, tzinfo=UTC), 1000.0),
        (datetime(2026, 10, 23, 12, tzinfo=UTC), 1072.0),
    ]
    d = build_dashboard(sessions=_sessions(), live=live, readings=readings, settings=s, meta={}, now=NOW)
    m = d["month"]
    assert m["distance"] == 72
    assert m["per_100"] is None and m["kwh_per_100"] is None
    assert m["fuel_equivalent"] is None and m["savings"] is None
    assert m["fuel_comparison_min_distance"] == 100
    attrs = build_states(d, "de")["sensor.ladecockpit_month_cost"][1]
    assert attrs["distance"] == 72 and attrs["savings"] is None
    assert attrs["fuel_comparison_min_distance"] == 100


def test_negative_fuel_savings_are_preserved_as_extra_costs(settings):
    d = _dash(dataclasses.replace(settings, fuel_consumption=8.0, fuel_price=0.5))
    m = d["month"]
    assert m["savings"] < 0
    assert round(m["fuel_equivalent"] - m["savings"], 2) == m["distance_cost"]


def test_idle_fees_are_not_counted_as_vehicle_energy_cost(settings):
    sessions = _sessions()
    sessions[0]["idle_fee"] = 10.0
    sessions[0]["total"] += 10.0
    live = {"values": {"soc": 30.0}, "units": {"odometer": "km"}}
    d = build_dashboard(sessions=sessions, live=live, readings=_readings(),
                        settings=dataclasses.replace(settings, lang="de"), meta={}, now=NOW)
    october = [x for x in sessions if x["start_ts"].startswith("2026-10")]
    assert d["month"]["cost"] == round(sum(x["total"] for x in october), 2)
    # Kosten der Strecke: Verbrauch zum Ladepreis ohne Blockiergebühr
    m = d["month"]
    price = sum(x["charge_cost"] for x in october) / sum(x["kwh"] for x in october)
    assert abs(m["distance_cost"] - m["kwh_per_100"] * m["distance"] / 100 * price) < 0.5


def test_month_cost_per_100_uses_consumption_not_charged_energy(settings):
    """Eine große Ladung am Monatsanfang ist nicht der Preis der ersten paar Kilometer im Monat."""
    s = dataclasses.replace(settings, fuel_consumption=8.3, fuel_price=1.813, lang="de")
    now = datetime(2026, 12, 5, 21, tzinfo=UTC)
    sessions = [_s(str(i), datetime(2026, 10, 2, 12, tzinfo=UTC) + timedelta(days=3 * i), 40.0, 0.40)
                for i in range(20)]                                    # Okt./Nov.: 800 kWh
    sessions += [_s("d1", datetime(2026, 12, 1, 9, tzinfo=UTC), 30.0, 0.45),
                 _s("d2", datetime(2026, 12, 5, 10, tzinfo=UTC), 22.5, 0.477)]
    odo = [(datetime(2026, 10, 1, 8, tzinfo=UTC) + timedelta(days=i), 200.0 + 60 * i) for i in range(61)]
    odo += [(datetime(2026, 12, 1, 8, tzinfo=UTC), 3860.0), (datetime(2026, 12, 5, 20, tzinfo=UTC), 3980.0)]
    readings = {"soc": [], "soc_last": None, "range_last": None, "odometer": odo}
    live = {"values": {"soc": 50.0}, "units": {"odometer": "km"}}
    m = build_dashboard(sessions=sessions, live=live, readings=readings, settings=s, meta={}, now=now)["month"]
    assert m["distance"] == 120 and m["cost"] == round(30 * 0.45 + 22.5 * 0.477, 2)
    # vorher: 52,5 kWh auf 120 km = 43,8 kWh/100 km und über 20 €/100 km
    assert 20 < m["kwh_per_100"] < 24
    price = m["cost"] / 52.5
    assert m["per_100"] == round(m["kwh_per_100"] * price, 2)
    assert m["savings"] > 0 and m["distance_cost"] < m["fuel_equivalent"]


def test_plan_picks_cheapest_site_and_window_before_floor(settings):
    d = _dash(settings)
    f = d["forecast"]
    assert f["days_to_floor"] == 2.0                                   # 30 % → 10 % at 10 %/day
    plan = f["plan"]
    assert plan["site"] == "Bad Homburg, Germany" and plan["range"] == "20–24 Uhr"
    assert plan["date"] == "2026-10-24"                                # letzter Abend vor der Untergrenze
    assert "Bad Homburg laden" in plan["text"] and "Germany" not in plan["text"]
    assert plan["saving"] > 0
    states = build_states(d, "de")
    assert states["sensor.ladecockpit_next_charge"][1]["plan"] == plan["text"]


def test_no_plan_when_prices_are_flat(settings):
    sessions = [dict(s, price=0.37, charge_cost=s["kwh"] * 0.37, total=s["kwh"] * 0.37) for s in _sessions()]
    live = {"values": {"soc": 30.0}, "units": {}}
    d = build_dashboard(sessions=sessions, live=live, readings=_readings(), settings=settings, meta={}, now=NOW)
    assert d["forecast"]["plan"] is None


def test_report_text(settings):
    d = _dash(dataclasses.replace(settings, fuel_consumption=8.0, fuel_price=2.0))
    r = build_report(d, "2026-10", "de")
    assert r["label"] == "Oktober 2026" and r["sessions"] == 4
    assert r["text"].startswith("4 Ladungen, 180 kWh") and "gespart" in r["text"]
    assert build_report(d, "2026-08", "de") is None


def test_report_distance_uses_the_unit_of_the_odometer():
    d = {"distance_unit": "mi", "monthly": [{"key": "2026-10", "sessions": 2, "kwh": 60.0, "cost": 24.0,
                                             "avg_price": 0.4, "distance": 400, "per_100": 6.0}]}
    for lang, driven in (("de", "400 mi gefahren"), ("en", "400 mi driven")):
        text = build_report(d, "2026-10", lang)["text"]
        assert driven in text and "100 mi" in text and "km" not in text


class EventHA:
    def __init__(self, ok=True):
        self.ok, self.events, self.calls = ok, [], []

    async def fire_event(self, event, data):
        self.events.append((event, data))
        return self.ok

    async def call_service(self, domain, service, data):
        self.calls.append((domain, service, data))
        return True


def test_reporter_once_per_month(settings, db):
    data = _dash(settings)
    data["setup"] = {"ha_ok": True}

    async def build():
        return data

    ha = EventHA()
    rep = MonthReporter(dataclasses.replace(settings, lang="de"), db, ha, build)
    nov = datetime(2026, 11, 1, 9, tzinfo=UTC)

    async def go():
        assert await rep.check(NOW) is None and ha.events == []        # fresh install: only remembers
        assert await rep.check(NOW + timedelta(days=3)) is None         # same month
        report = await rep.check(nov)
        assert report["month"] == "2026-10"
        assert await rep.check(nov + timedelta(hours=1)) is None        # only once
        return report

    report = asyncio.run(go())
    assert [e for e, _ in ha.events] == [EVENT]
    assert ha.calls[0][1] == "create" and ha.calls[0][2]["title"] == "Ladecockpit · Oktober 2026"
    assert report["text"] == ha.calls[0][2]["message"]


def test_reporter_retries_when_ha_is_away(settings, db):
    data = _dash(settings)

    async def build():
        return data

    ha = EventHA(ok=False)
    rep = MonthReporter(dataclasses.replace(settings, month_report=False), db, ha, build)
    db.kv_set("report_month", "2026-10")
    nov = datetime(2026, 11, 1, 9, tzinfo=UTC)
    assert asyncio.run(rep.check(nov)) is None and db.kv_get("report_month") == "2026-10"
    ha.ok = True
    assert asyncio.run(rep.check(nov))["month"] == "2026-10"
    assert ha.calls == []                                               # notification switched off
