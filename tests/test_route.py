"""0.35.0: Laden am Navigationsziel."""
import dataclasses
from datetime import UTC, datetime

from app import route
from app.analytics import build_dashboard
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
