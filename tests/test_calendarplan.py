"""0.53.0: Ladeplan aus dem Kalender."""
import asyncio
import dataclasses
import json
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

import httpx

from app import calendarplan

TZ = ZoneInfo("Europe/Berlin")
NOW = datetime(2026, 12, 9, 9, 0, tzinfo=UTC)            # Mittwoch, 10:00 Ortszeit


def ev(days: float, km, place="Hamburg", title="Kundentermin"):
    return {"start": (NOW + timedelta(days=days)).isoformat(), "all_day": False, "title": title,
            "place": place, "km": km}


def test_parse_start_and_place():
    when, all_day = calendarplan.parse_start({"date": "2026-12-11"}, TZ)
    assert all_day and when == datetime(2026, 12, 11, 7, 0, tzinfo=UTC)      # 08:00 Ortszeit
    when, all_day = calendarplan.parse_start({"dateTime": "2026-12-11T09:30:00+01:00"}, TZ)
    assert not all_day and when == datetime(2026, 12, 11, 8, 30, tzinfo=UTC)
    assert calendarplan.parse_start({"dateTime": "kaputt"}, TZ) is None
    assert calendarplan.short_place("Musterstraße 1, 20095 Hamburg, Deutschland") == "Hamburg"
    assert calendarplan.short_place("Messe Essen") == "Messe Essen"
    assert calendarplan.entities("calendar.privat, sensor.x ,calendar.arbeit") == ["calendar.privat", "calendar.arbeit"]


def test_plan_low_need_and_cumulative():
    p = calendarplan.plan([ev(3, 50.0), ev(1, 100.0), ev(2, 5.0)], soc=70, rate_pct_day=2.0, pct_km=0.2,
                          floor=20, now=NOW, tz=TZ)
    first, second = p["trips"]                                   # 5 km ist zu nah
    assert first["km"] == 100 and first["pct"] == 40.0 and first["soc_before"] == 68
    assert first["end_soc"] == 28 and not first["low"]
    # zweiter Termin: 70 − 3 × 2 − 40 = 24 % vorher, 20 % Bedarf → 4 %, unter 20 %
    assert second["soc_before"] == 24 and second["end_soc"] == 4 and second["low"]
    assert second["need"] == 40 and not second["stop"]
    assert p["next_low"] is second
    text = calendarplan.text("de", second, NOW, TZ)
    assert "Sa. 10:00" in text and "Hamburg" in text and "mindestens 40 %" in text and "100 km" in text


def test_plan_long_trip_needs_a_stop_and_miles():
    p = calendarplan.plan([ev(1, 300.0)], soc=90, rate_pct_day=0, pct_km=0.2, floor=10, now=NOW, tz=TZ)
    t = p["trips"][0]
    assert t["stop"] and t["low"] and t["need"] == 100
    assert "Ladestopp" in calendarplan.text("de", t, NOW, TZ)
    p = calendarplan.plan([ev(1, 160.934)], soc=90, rate_pct_day=0, pct_km=0.2, floor=10, now=NOW, tz=TZ, unit="mi")
    assert p["trips"][0]["km"] == 100 and p["trips"][0]["pct"] == 40.0
    assert calendarplan.plan([ev(-1, 50.0)], soc=90, rate_pct_day=0, pct_km=0.2, floor=10, now=NOW, tz=TZ) is None
    assert calendarplan.plan([ev(1, 50.0)], soc=None, rate_pct_day=0, pct_km=0.2, floor=10, now=NOW, tz=TZ) is None


class FakeHA:
    configured = True

    def __init__(self, items):
        self.items = items
        self.events, self.calls = [], []

    async def calendar_events(self, entity_id, start, end):
        return self.items if entity_id == "calendar.privat" else []

    async def state(self, entity_id):
        return {"attributes": {"latitude": 53.123456, "longitude": 9.987654}} if entity_id == "zone.home" else None

    async def fire_event(self, event_type, data):
        self.events.append((event_type, data))
        return True

    async def call_service(self, domain, service, data, timeout=None):
        self.calls.append((domain, service, data))
        return True


def test_refresh_sends_only_the_place_and_caches(settings, db):
    asked = []

    def handler(request: httpx.Request):
        asked.append(request.url)
        if "nominatim" in request.url.host:
            if "Nirgendwo" in request.url.params["q"]:
                return httpx.Response(200, json=[])
            return httpx.Response(200, json=[{"lat": "53.55", "lon": "10.0"}])
        return httpx.Response(200, json={"routes": [{"distance": 123400.0}]})

    items = [
        {"summary": "Geheimes Treffen", "location": "Musterstraße 1, 20095 Hamburg",
         "start": {"dateTime": "2026-12-11T09:30:00+01:00"}},
        {"summary": "Ohne Ort", "start": {"dateTime": "2026-12-11T12:00:00+01:00"}},
        {"summary": "Vorbei", "location": "Bremen", "start": {"dateTime": "2026-12-01T12:00:00+01:00"}},
        {"summary": "Unbekannt", "location": "Nirgendwo 7", "start": {"date": "2026-12-12"}},
    ]
    s = dataclasses.replace(settings, tz=TZ, ent_calendar="calendar.privat", map_lookup=True)
    cal = calendarplan.Calendar(s, db, FakeHA(items), transport=httpx.MockTransport(handler), pause_s=0)
    found = asyncio.run(cal.refresh(NOW))
    assert [e["title"] for e in found] == ["Geheimes Treffen", "Unbekannt"]
    assert found[0]["km"] == 123.4 and found[0]["place"] == "Hamburg" and "location" not in found[0]
    assert found[1]["km"] is None and found[1]["all_day"]
    assert all("Geheimes" not in str(u) for u in asked)                 # der Titel geht nirgendwohin
    osrm = [u for u in asked if "osrm" in u.host]
    assert len(osrm) == 1 and "9.988,53.123" in str(osrm[0])            # Home gerundet
    places = json.loads(db.kv_get(calendarplan.KV_PLACES))
    assert set(places) == {"musterstrasse 1, 20095 hamburg", "nirgendwo 7"}
    asked.clear()
    asyncio.run(cal.refresh(NOW + timedelta(hours=1)))
    assert asked == []                                                  # aus dem Speicher


def test_refresh_without_map_lookup(settings, db):
    items = [{"summary": "X", "location": "Hamburg", "start": {"dateTime": "2026-12-11T09:30:00+01:00"}}]
    s = dataclasses.replace(settings, tz=TZ, ent_calendar="calendar.privat", map_lookup=False)

    def handler(request):
        raise AssertionError("no request expected")

    cal = calendarplan.Calendar(s, db, FakeHA(items), transport=httpx.MockTransport(handler), pause_s=0)
    found = asyncio.run(cal.refresh(NOW))
    assert found[0]["km"] is None


def test_notifier_once_per_appointment(settings, db):
    p = calendarplan.plan([ev(3, 300.0), ev(1, 150.0)], soc=60, rate_pct_day=1.0, pct_km=0.2, floor=20,
                          now=NOW, tz=TZ)
    charging = {"on": True}

    async def build():
        return {"calendar": p, "status": {"charging": charging["on"]}}

    ha = FakeHA([])
    s = dataclasses.replace(settings, tz=TZ, lang="de", ent_calendar="calendar.privat", calendar_notify=True)
    n = calendarplan.CalendarNotifier(s, db, ha, build)
    assert asyncio.run(n.check(NOW)) is None                           # lädt gerade
    charging["on"] = False
    msg = asyncio.run(n.check(NOW))
    assert msg["kind"] == "calendar" and "morgen" in msg["text"] and msg["need"] == 80
    assert asyncio.run(n.check(NOW + timedelta(minutes=30))) is None   # einmal je Termin; der zweite ist noch weit
    msg = asyncio.run(n.check(NOW + timedelta(days=2)))
    assert msg and "Ladestopp" in msg["text"]
    assert len(ha.events) == 2 and ha.events[0][0] == "ladecockpit_notice"
