"""0.58.0: Freie Plätze an Superchargern in der Nähe."""
import asyncio
import dataclasses
import json
from datetime import UTC, datetime, timedelta
from urllib.parse import parse_qs, urlparse

from app import nearby
from app.analytics import build_dashboard
from app.tesla import Rejected, TeslaClient

NOW = datetime(2026, 12, 10, 17, 0, tzinfo=UTC)

RESPONSE = {"superchargers": [
    {"name": "Talheim, Germany", "distance_miles": 7.5, "available_stalls": 0, "total_stalls": 8, "site_closed": False},
    {"name": "Altdorf, Germany", "distance_miles": 2.1, "available_stalls": 5, "total_stalls": 12, "site_closed": False},
    {"name": "Kirchdorf, Germany", "distance_miles": 10.4, "available_stalls": 3, "total_stalls": 16, "site_closed": True},
    {"distance_miles": 1.0},
]}


def test_parse_sorts_and_cleans():
    sites = nearby.parse(RESPONSE)
    assert [s["name"] for s in sites] == ["Altdorf", "Talheim", "Kirchdorf"]
    assert sites[0] == {"name": "Altdorf", "km": 3.4, "free": 5, "total": 12, "closed": False}
    assert [s["name"] for s in nearby.tip(sites)] == ["Altdorf"]     # ohne volle und geschlossene
    assert nearby.match(sites, "Talheim, Germany")["free"] == 0
    assert nearby.match(sites, "Mainz") is None


def test_wanted_only_while_driving():
    fresh = (NOW - timedelta(minutes=2)).isoformat()
    drive = {"ts": fresh, "shift": "D", "awake": True}
    assert not nearby.wanted(drive, soc=80, floor=20, now=NOW)                        # viel Akku, kein Ziel
    assert nearby.wanted(drive, soc=35, floor=20, now=NOW)                            # nahe der Untergrenze
    assert nearby.wanted({**drive, "destination": "Köln"}, soc=80, floor=20, now=NOW)
    assert not nearby.wanted({**drive, "shift": "P", "destination": "Köln"}, soc=10, floor=20, now=NOW)
    old = {**drive, "ts": (NOW - timedelta(hours=2)).isoformat(), "destination": "Köln"}
    assert not nearby.wanted(old, soc=10, floor=20, now=NOW)                          # alter Stand


class FakeTesla:
    connected = True

    def __init__(self, error=None):
        self.error = error
        self.calls = 0

    async def vehicles(self):
        return [{"vin": "VIN1"}]

    async def nearby_sites(self, vin):
        self.calls += 1
        if self.error:
            raise self.error
        return RESPONSE


def test_refresh_stores_and_throttles(settings, db):
    fake = FakeTesla()
    n = nearby.Nearby(settings, db, fake)
    assert asyncio.run(n.refresh(NOW)) == "ok"
    assert db.kv_get(nearby.KV_VIN) == "VIN1"
    view = n.view(NOW + timedelta(minutes=5))
    assert view["as_of"] == NOW.isoformat() and view["sites"][0]["name"] == "Altdorf"
    assert asyncio.run(n.refresh(NOW + timedelta(minutes=2))) == "wait"
    assert asyncio.run(n.refresh(NOW + timedelta(minutes=2), force=True)) == "ok"
    assert fake.calls == 2
    assert n.view(NOW + timedelta(hours=1)) == {"as_of": None, "sites": []}           # zu alt


def test_refresh_asleep_and_scope(settings, db):
    n = nearby.Nearby(settings, db, FakeTesla(Rejected("Tesla refused the request (HTTP 408): asleep")))
    assert asyncio.run(n.refresh(NOW)) == "asleep"
    n = nearby.Nearby(settings, db, FakeTesla(Rejected("Tesla refused the request (HTTP 403): missing scope")))
    assert asyncio.run(n.refresh(NOW + timedelta(minutes=10))) == "scope"
    assert n.view(NOW) == {"error": "scope"}
    n.clear_error()
    assert n.view(NOW) == {"as_of": None, "sites": []}


def test_switched_off(settings, db):
    s = dataclasses.replace(settings, nearby_sites=False)
    n = nearby.Nearby(s, db, FakeTesla())
    assert n.view(NOW) is None
    assert asyncio.run(n.refresh(NOW)) == "off"


def test_sign_in_asks_for_vehicle_data(settings, db):
    url = TeslaClient(settings, db).authorize_url("state")
    assert "vehicle_device_data" in parse_qs(urlparse(url).query)["scope"][0]
    url = TeslaClient(dataclasses.replace(settings, nearby_sites=False), db).authorize_url("state")
    assert "vehicle_device_data" not in parse_qs(urlparse(url).query)["scope"][0]


def test_dashboard_tip(settings):
    sites = nearby.parse(RESPONSE)
    readings = {"soc": [], "soc_last": None, "range_last": None, "odometer": [],
                "nearby": {"as_of": NOW.isoformat(), "sites": sites}}
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings=readings,
                        settings=settings, meta={}, now=NOW)
    assert d["nearby"]["sites"][0]["name"] == "Altdorf"
    tip = next(i for i in d["insights"] if i["kind"] == "nearby")
    assert "Altdorf 5 of 12 (3 km)" in tip["text"] and "Talheim" not in tip["text"]
    json.dumps(d)
