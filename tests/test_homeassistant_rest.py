"""HAClient gegen eine nachgestellte REST-API von Home Assistant: Zonen, Verlauf, Dienste, Kalender – auch,
wenn Home Assistant Fehler oder gar kein JSON liefert (etwa die Anmeldeseite eines vorgeschalteten Proxys)."""
import asyncio
import dataclasses
from datetime import UTC, datetime, timedelta

import httpx

from app.homeassistant import HAClient

START = datetime(2026, 12, 1, tzinfo=UTC)
HTML = httpx.Response(200, text="<html>Bitte anmelden</html>", headers={"content-type": "text/html"})


def _client(settings, handler):
    s = dataclasses.replace(settings, ha_url="http://ha.test", ha_token="t")
    return HAClient(s, transport=httpx.MockTransport(handler))


def _run(coro):
    return asyncio.run(coro)


def test_zones_sorted_with_home_first_and_passive_zones_dropped(settings):
    states = [
        {"entity_id": "sensor.x", "state": "1", "attributes": {}},
        {"entity_id": "zone.work", "state": "0", "attributes": {"friendly_name": "Arbeit"}},
        {"entity_id": "zone.home", "state": "1", "attributes": {"friendly_name": "Zuhause"}},
        {"entity_id": "zone.garage", "state": "0", "attributes": {}},
        {"entity_id": "zone.hidden", "state": "0", "attributes": {"friendly_name": "Versteckt", "passive": True}},
    ]
    ha = _client(settings, lambda r: httpx.Response(200, json=states))
    assert _run(ha.zones()) == [
        {"id": "zone.home", "name": "Zuhause"},     # Home immer zuerst, der Rest nach Name
        {"id": "zone.work", "name": "Arbeit"},
        {"id": "zone.garage", "name": "garage"},    # ohne friendly_name gilt die ID ohne "zone."
    ]


def test_zones_survive_errors_and_non_json_answers(settings):
    assert _run(_client(settings, lambda r: httpx.Response(401)).zones()) == []
    assert _run(_client(settings, lambda r: HTML).zones()) == []
    assert _run(_client(settings, lambda r: httpx.Response(200, json={"message": "nope"})).zones()) == []

    def down(request):
        raise httpx.ConnectError("refused")

    assert _run(_client(settings, down).zones()) == []
    assert _run(HAClient(dataclasses.replace(settings, ha_url="", ha_token="")).zones()) == []


def test_state_returns_none_for_unknown_entities_errors_and_non_json(settings):
    ha = _client(settings, lambda r: httpx.Response(404))
    assert _run(ha.state("sensor.x")) is None
    assert ha.last_error is None                      # eine fehlende Entität ist kein Fehler

    ha = _client(settings, lambda r: httpx.Response(500))
    assert _run(ha.state("sensor.x")) is None
    assert ha.last_error == "Home Assistant answered HTTP 500"

    ha = _client(settings, lambda r: HTML)
    assert _run(ha.state("sensor.x")) is None
    assert ha.last_error == "Home Assistant did not answer with JSON"


def test_history_states_sorted_and_robust(settings):
    series = [[
        {"state": "online", "last_changed": "2026-12-02T10:00:00+00:00"},
        {"state": "asleep", "last_changed": "2026-12-01T08:00:00Z"},
        {"state": "kaputt", "last_changed": "gestern"},          # ohne gültige Zeit: weglassen
        {"state": "unknown", "last_updated": "2026-12-03T00:00:00"},
    ]]

    def handler(request):
        assert request.url.path.startswith("/api/history/period/")
        assert request.url.params["filter_entity_id"] == "binary_sensor.car_asleep"
        return httpx.Response(200, json=series)

    got = _run(_client(settings, handler).history_states("binary_sensor.car_asleep", START))
    assert got == [
        (datetime(2026, 12, 1, 8, tzinfo=UTC), "asleep"),
        (datetime(2026, 12, 2, 10, tzinfo=UTC), "online"),
        (datetime(2026, 12, 3, tzinfo=UTC), "unknown"),
    ]
    assert _run(_client(settings, lambda r: httpx.Response(503)).history_states("sensor.x", START)) == []
    assert _run(_client(settings, lambda r: HTML).history_states("sensor.x", START)) == []
    assert _run(_client(settings, lambda r: httpx.Response(200, json={"a": 1})).history_states("sensor.x", START)) == []
    assert _run(_client(settings, handler).history_states("", START)) == []


def test_history_survives_non_json_answers(settings):
    assert _run(_client(settings, lambda r: HTML).history("sensor.x", START)) == []
    assert _run(_client(settings, lambda r: httpx.Response(200, json={"a": 1})).history("sensor.x", START)) == []


def test_service_response_returns_the_response_part_only(settings):
    seen = {}

    def handler(request):
        seen["url"] = str(request.url)
        return httpx.Response(200, json={"changed_states": [], "service_response": {"weather.home": {"forecast": [1]}}})

    ha = _client(settings, handler)
    assert _run(ha.service_response("weather", "get_forecasts", {"type": "daily"})) == {"weather.home": {"forecast": [1]}}
    assert seen["url"].endswith("/api/services/weather/get_forecasts?return_response")
    assert _run(_client(settings, lambda r: httpx.Response(400)).service_response("weather", "x", {})) is None
    assert _run(_client(settings, lambda r: HTML).service_response("weather", "x", {})) is None
    assert _run(_client(settings, lambda r: httpx.Response(200, json=[1])).service_response("weather", "x", {})) is None


def test_calendar_events_returns_a_list_or_none(settings):
    seen = {}

    def handler(request):
        seen["path"], seen["params"] = request.url.path, dict(request.url.params)
        return httpx.Response(200, json=[{"summary": "Termin", "start": {"dateTime": "2026-12-05T09:00:00+01:00"}}])

    end = START + timedelta(days=7)
    got = _run(_client(settings, handler).calendar_events("calendar.privat", START, end))
    assert got and got[0]["summary"] == "Termin"
    assert seen["path"] == "/api/calendars/calendar.privat"
    assert seen["params"] == {"start": START.isoformat(), "end": end.isoformat()}

    ha = _client(settings, lambda r: httpx.Response(404))
    assert _run(ha.calendar_events("calendar.privat", START, end)) is None
    assert ha.last_error == "Home Assistant answered HTTP 404 for calendar.privat"
    assert _run(_client(settings, lambda r: HTML).calendar_events("calendar.privat", START, end)) is None
    assert _run(_client(settings, lambda r: httpx.Response(200, json={"a": 1})).calendar_events("calendar.privat", START, end)) is None
    assert _run(_client(settings, handler).calendar_events("", START, end)) is None


def test_call_service_and_events_report_failures(settings):
    ha = _client(settings, lambda r: httpx.Response(200, json=[]))
    assert _run(ha.call_service("number", "set_value", {"entity_id": "number.x", "value": 80}, timeout=5)) is True
    assert _run(_client(settings, lambda r: httpx.Response(500)).call_service("number", "set_value", {})) is False

    def down(request):
        raise httpx.ConnectError("refused")

    assert _run(_client(settings, down).call_service("number", "set_value", {})) is False
    ha = _client(settings, down)
    assert _run(ha.fire_event("ladecockpit_notice", {})) is False
    assert ha.last_error == "Could not send event to Home Assistant (ConnectError)"
    ha = _client(settings, lambda r: httpx.Response(403))
    assert _run(ha.fire_event("ladecockpit_notice", {})) is False
    assert ha.last_error == "Home Assistant rejected the event (HTTP 403)"


def test_failed_service_call_keeps_a_short_reason(settings):
    answers = [httpx.Response(500, json={"message": "Vehicle\n is " + "x" * 500}), httpx.Response(502, text="Bad Gateway"),
               httpx.Response(200, json=[])]

    async def go():
        ha = _client(settings, lambda request: answers.pop(0))
        assert not await ha.call_service("switch", "turn_on", {})
        assert ha.last_call_error.startswith("HTTP 500: Vehicle is xxx") and len(ha.last_call_error) < 220
        assert not await ha.call_service("switch", "turn_on", {})
        assert ha.last_call_error == "HTTP 502: Bad Gateway"
        assert await ha.call_service("switch", "turn_on", {}) and ha.last_call_error is None

        def down(request):
            raise httpx.ConnectError("no route")
        ha = _client(settings, down)
        assert not await ha.call_service("switch", "turn_on", {})
        assert ha.last_call_error == "not reachable (ConnectError)"

    _run(go())
