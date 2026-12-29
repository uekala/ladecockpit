"""0.35.0: Laden am Navigationsziel."""
import dataclasses
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

import pytest

from app import route
from app.analytics import _cheaper_from, build_dashboard
from app.demo import demo_readings, demo_sessions

SITES = [
    {"label": "Hamburg-Ost", "site_name": "Hamburg-Ost, Germany", "network": "supercharger", "avg_price": 0.45, "sessions": 4},
    {"label": "Hamburg Elbe", "site_name": "Hamburg Elbe, Germany", "network": "supercharger", "avg_price": 0.39, "sessions": 2},
    {"label": "Hamburg - IONITY", "site_name": "Hamburg - IONITY", "network": "multipass", "avg_price": 0.30, "sessions": 1},
    {"label": "Mainz", "site_name": "Mainz, Germany", "network": "supercharger", "avg_price": 0.35, "sessions": 9},
]
RADAR = [{"site_name": "Hamburg Elbe, Germany", "slots": [
    {"label": "Nachts", "range": "0–6 Uhr", "avg_price": 0.33, "solid": True},
    {"label": "Abends", "range": "20–24 Uhr", "avg_price": 0.30, "solid": False}]}]


def test_cheapest_supercharger_at_the_destination():
    r = route.suggest({"destination": "Elbchaussee 1, 22763 Hamburg", "arrival_soc": 40}, SITES, RADAR, 10)
    assert r["site"] == "Hamburg Elbe" and r["avg_price"] == 0.39 and not r["low_arrival"]
    assert r["slot"] == {"label": "Nachts", "range": "0–6 Uhr", "avg_price": 0.33}


def test_low_arrival_without_a_known_site():
    r = route.suggest({"destination": "Kopenhagen", "arrival_soc": 6}, SITES, RADAR, 10)
    assert r["low_arrival"] and r["site"] is None
    assert route.suggest({"destination": "Kopenhagen", "arrival_soc": 30}, SITES, RADAR, 10) is None
    assert route.suggest(None, SITES, RADAR, 10) is None


def test_generic_words_do_not_match():
    assert route.suggest({"destination": "Supercharger Berlin, Germany", "arrival_soc": 50}, SITES, RADAR, 10) is None


def test_dashboard_tip(settings):
    s = dataclasses.replace(settings, lang="de")
    now = datetime(2026, 12, 4, 12, tzinfo=UTC)
    sessions = demo_sessions(s, now)
    readings = demo_readings(s, sessions, now)
    site = sessions[0]["site"]
    readings["vehicle"] = {"route": {"destination": f"Bahnhofstraße 3, {site}", "arrival_soc": 5, "minutes": 40}}
    d = build_dashboard(sessions=sessions, live={"values": {}, "units": {}}, readings=readings, settings=s,
                        meta={}, now=now)
    tip = d["insights"][0]
    assert tip["kind"] == "route" and "unter deiner Untergrenze von 10 %" in tip["text"]
    assert f"Supercharger {site}" in tip["text"] and tip["action"]["go"] == "radar"
    assert d["route_charge"]["site"] == site


BERLIN = ZoneInfo("Europe/Berlin")


def _at(day, hour, minute=0):
    return datetime(2026, 12, day, hour, minute, tzinfo=BERLIN)


def _charge(at, price, kwh=30.0):
    return {"_local": at, "kwh": kwh, "list_cost": kwh * price}


TWO_TARIFFS = [_charge(_at(1, 13), 0.53), _charge(_at(3, 18, 30), 0.53), _charge(_at(5, 20, 12), 0.39),
               _charge(_at(8, 21, 5), 0.39)]


def test_cheaper_from_uses_the_earliest_proven_time():
    assert _cheaper_from(TWO_TARIFFS, _at(10, 18, 40)) == {"time": "20:12", "price": 0.39, "peak": 0.53}
    morning = _charge(_at(9, 7), 0.53)                       # teuer am Morgen danach: sagt nichts über den Abend
    assert _cheaper_from([*TWO_TARIFFS, morning], _at(10, 18, 40))["time"] == "20:12"


@pytest.mark.parametrize("items, at", [
    (TWO_TARIFFS, _at(10, 17)),                                          # mehr als drei Stunden
    (TWO_TARIFFS, _at(10, 20, 30)),                                      # schon günstig
    (TWO_TARIFFS[:3], _at(10, 18, 40)),                                  # nur eine günstige Ladung am Abend
    ([*TWO_TARIFFS, _charge(_at(9, 20, 40), 0.53)], _at(10, 18, 40)),    # später am Abend auch teuer
    (TWO_TARIFFS, _at(10, 18, 40) + timedelta(days=120)),                # zu alt
])
def test_cheaper_from_stays_silent_without_proof(items, at):
    assert _cheaper_from(items, at) is None


def test_matches_counts_places_not_rows():
    a = {**SITES[3], "address": "Weg 1, Mainz"}
    b = {**SITES[3], "address": "Allee 9, Mainz"}
    count = lambda *s: route.suggest({"destination": "Mainz"}, list(s), [], 10)["matches"]  # noqa: E731
    assert count(SITES[3]) == 1 and count(a, SITES[3]) == 1 and count(a, b) == 2


def _dashboard(settings, minutes, destination="Bahnhofstraße 3, Lindenau", extra=()):
    s = dataclasses.replace(settings, lang="de", tz=BERLIN)
    now = _at(10, 18).astimezone(UTC)
    sessions = []
    for n, (site, x) in enumerate([*(("Lindenau, Germany", x) for x in TWO_TARIFFS), *extra]):
        start = x["_local"].astimezone(UTC)
        sessions.append({"session_id": f"s{n}", "site": site, "start_ts": start.isoformat(),
                         "stop_ts": (start + timedelta(minutes=25)).isoformat(), "kwh": x["kwh"],
                         "charge_cost": x["list_cost"], "idle_fee": 0.0, "total": x["list_cost"], "currency": "EUR",
                         "vin": None, "billing_type": None, "invoices": [], "updated_at": start.isoformat(),
                         "station": None, "credit": 0.0, "list_cost": x["list_cost"]})
    vehicle = {"as_of": now.isoformat(), "route": {"destination": destination, "arrival_soc": 40, "minutes": minutes}}
    return build_dashboard(sessions=sorted(sessions, key=lambda x: x["start_ts"], reverse=True),
                           live={"values": {}, "units": {}}, settings=s, meta={}, now=now,
                           readings={"soc": [], "soc_last": None, "range_last": None, "odometer": [], "vehicle": vehicle})


def test_dashboard_says_from_when_it_is_cheaper(settings):
    tip = lambda d: next(i["text"] for i in d["insights"] if i["kind"] == "route")  # noqa: E731
    d = _dashboard(settings, 40)
    assert d["route_charge"]["cheaper_from"]["time"] == "20:12"
    assert "gegen 18:40 Uhr an. Spätestens ab 20:12 Uhr" in tip(d) and "0,39" in tip(d) and "0,53" in tip(d)
    assert "Warten kann sich lohnen" in tip(_dashboard(settings, 0))               # angekommen
    assert _dashboard(settings, None)["route_charge"]["cheaper_from"] is None      # Fahrzeit unbekannt
    other = [("Lindenau Nord, Germany", _charge(_at(2, 12), 0.50))]
    assert _dashboard(settings, 40, extra=other)["route_charge"]["cheaper_from"] is None    # nicht eindeutig
