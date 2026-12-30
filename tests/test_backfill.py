import asyncio
import dataclasses
import json
from datetime import UTC, datetime, timedelta

from app.homeassistant import HAClient, websocket_url
from app.watcher import Watcher, battery_points

NOW = datetime(2026, 11, 29, 12, tzinfo=UTC)


def test_websocket_url_for_addon_and_standalone():
    assert websocket_url("http://supervisor/core") == "ws://supervisor/core/websocket"
    assert websocket_url("http://192.168.1.5:8123/") == "ws://192.168.1.5:8123/api/websocket"
    assert websocket_url("https://ha.example.org") == "wss://ha.example.org/api/websocket"


class FakeWS:
    def __init__(self, result, auth="auth_ok"):
        self.sent = []
        self.inbox = [{"type": "auth_required"}, {"type": auth},
                      {"id": 1, "type": "result", "success": True, "result": result}]
        self.closed = False

    async def recv(self):
        return json.dumps(self.inbox.pop(0))

    async def send(self, text):
        self.sent.append(json.loads(text))

    async def close(self):
        self.closed = True


def _client(settings, ws):
    s = dataclasses.replace(settings, ha_url="http://ha.test:8123", ha_token="tok")
    seen = {}

    async def connect(url):
        seen["url"] = url
        return ws

    return HAClient(s, ws_connect=connect), seen


def test_statistics_reads_hourly_values(settings):
    start_ms = int(datetime(2026, 11, 1, tzinfo=UTC).timestamp() * 1000)
    ws = FakeWS({"sensor.odo": [
        {"start": start_ms, "end": start_ms + 3_600_000, "state": 1650.5, "max": None},
        {"start": start_ms + 3_600_000, "end": start_ms + 7_200_000, "state": None, "max": 1660.0},
        {"start": start_ms + 7_200_000, "end": start_ms + 10_800_000, "state": "unknown"},
    ]})
    ha, seen = _client(settings, ws)
    points = asyncio.run(ha.statistics("sensor.odo", NOW - timedelta(days=30), NOW))
    assert seen["url"] == "ws://ha.test:8123/api/websocket"
    assert ws.sent[0] == {"type": "auth", "access_token": "tok"}
    assert ws.sent[1]["type"] == "recorder/statistics_during_period" and ws.sent[1]["period"] == "hour"
    assert [v for _, v in points] == [1650.5, 1660.0]
    assert points[0][0] == datetime(2026, 11, 1, 1, tzinfo=UTC)
    assert ws.closed


def test_statistics_empty_when_login_fails(settings):
    ha, _ = _client(settings, FakeWS({}, auth="auth_invalid"))
    assert asyncio.run(ha.statistics("sensor.odo", NOW - timedelta(days=1), NOW)) == []


class StatsHA:
    def __init__(self, points):
        self.points = points
        self.asked = []

    def entities(self):
        return {"odometer": "sensor.odo"}

    async def statistics(self, entity, start, end):
        self.asked.append((start, end))
        return [p for p in self.points if start <= p[0] <= end]


def _hours(start, values):
    return [(start + timedelta(hours=i), v) for i, v in enumerate(values)]


def test_backfill_fills_time_before_first_reading(settings, db):
    db.add_reading("odometer", 3000.0, datetime(2026, 11, 20, tzinfo=UTC))
    db.add_reading("odometer", 3800.0, NOW - timedelta(hours=1))
    stats = _hours(datetime(2026, 11, 1, tzinfo=UTC), [1650.0, 1650.0, 1700.0, 1800.0, 2950.0, 3100.0])
    watcher = Watcher(settings, db, StatsHA(stats), sync=None)
    assert asyncio.run(watcher.backfill_odometer(NOW)) == 4          # 3100 > first own value, duplicate dropped
    values = [v for _, v in db.readings_since("odometer", datetime(2026, 10, 1, tzinfo=UTC))]
    assert values == [1650.0, 1700.0, 1800.0, 2950.0, 3000.0, 3800.0]


def test_backfill_fills_gaps_where_the_car_drove(settings, db):
    t0 = datetime(2026, 11, 25, 8, tzinfo=UTC)
    db.add_reading("odometer", 3000.0, NOW - timedelta(days=365))
    db.add_reading("odometer", 3000.0, t0)
    db.add_reading("odometer", 3300.0, t0 + timedelta(days=2))      # Lücke mit 300 km
    db.add_reading("odometer", 3300.0, NOW)                          # Lücke ohne Strecke: nicht fragen
    stats = _hours(t0 + timedelta(hours=1), [3000.0, 3120.0, 3290.0, 3310.0])
    ha = StatsHA(stats)
    watcher = Watcher(settings, db, ha, sync=None)
    assert asyncio.run(watcher.backfill_odometer(NOW)) == 2
    assert len(ha.asked) == 1
    values = [v for _, v in db.readings_since("odometer", t0)]
    assert values == [3000.0, 3120.0, 3290.0, 3300.0, 3300.0]


def test_backfill_without_statistics_changes_nothing(settings, db):
    db.add_reading("odometer", 3000.0, datetime(2026, 11, 20, tzinfo=UTC))
    watcher = Watcher(settings, db, StatsHA([]), sync=None)
    assert asyncio.run(watcher.backfill_odometer(NOW)) == 0


class CarHA:
    def __init__(self, rows):
        self.rows = rows
        self.asked = []

    def entities(self):
        return {"soc": "sensor.soc", "outside_temp": "sensor.temp"}

    async def statistics_rows(self, entity, start, end):
        self.asked.append(entity)
        return self.rows.get(entity, [])


def _row(ts, low, high, mean):
    return ts, {"state": None, "min": low, "max": high, "mean": mean}


def test_battery_points_follow_driving_and_charging():
    t = datetime(2026, 11, 1, tzinfo=UTC)
    rows = [_row(t + timedelta(hours=i), low, high, None)
            for i, (low, high) in enumerate([(70, 70), (60, 70), (20, 60), (15, 80), (80, 80)])]
    assert [v for _, v in battery_points(rows)] == [70, 60, 20, 15, 80, 80]


def test_backfill_car_reads_the_time_before_the_first_reading_once(settings, db):
    first = datetime(2026, 11, 20, tzinfo=UTC)
    t = datetime(2026, 11, 1, 10, tzinfo=UTC)
    db.add_reading("soc", 50.0, first)
    db.add_reading("temp", 5.0, first)
    ha = CarHA({"sensor.soc": [_row(t, 60, 70, 66.0), _row(first, 55, 55, 55.0)],
                "sensor.temp": [_row(t, 8, 12, 10.0)]})
    watcher = Watcher(settings, db, ha, sync=None)
    assert asyncio.run(watcher.backfill_car(NOW)) == 2
    since = NOW - timedelta(days=300)
    assert db.readings_since("soc_stat", since) == [(t, 60.0)]
    assert db.readings_since("temp_stat", since) == [(t - timedelta(minutes=30), 10.0)]
    assert len(db.readings_since("soc", since)) == 1                    # eigene Messwerte bleiben unberührt
    assert asyncio.run(watcher.backfill_car(NOW)) == 0 and len(ha.asked) == 2


def test_earlier_values_fill_the_temperature_bands(settings):
    from app.analytics import build_dashboard
    odo, soc, temp = [], [], []
    for i in range(5):
        day = datetime(2026, 10, 1 + i, 8, tzinfo=UTC)
        odo += [(day, 1000.0 + 50 * i), (day + timedelta(hours=1), 1050.0 + 50 * i)]
        soc += [(day, 90.0 - 10 * i), (day + timedelta(hours=1), 80.0 - 10 * i)]
        temp.append((day, 15.0))
    readings = {"odometer": odo, "soc_stat": soc, "temp_stat": temp}
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings=readings, settings=settings, meta={}, now=NOW)
    assert [(b["days"], b["distance"], b["pct_per_100"]) for b in d["climate"]["bands"]] == [(5, 250, 20.0)]


def test_a_weather_entity_falls_back_to_the_temperature_of_the_car(settings, db):
    first = datetime(2026, 11, 20, tzinfo=UTC)
    t = datetime(2026, 11, 1, 10, tzinfo=UTC)
    db.add_reading("temp", 5.0, first)

    class WeatherHA(CarHA):
        def entities(self):
            return {"outside_temp": "weather.home"}

        async def entity_registry(self):
            return [{"entity_id": "sensor.auto_aussen", "platform": "tesla_fleet", "device_id": "d",
                     "translation_key": "climate_state_outside_temp"}]

    ha = WeatherHA({"sensor.auto_aussen": [_row(t, 8, 12, 10.0), _row(first, 1, 1, 1.0)]})
    assert asyncio.run(Watcher(settings, db, ha, sync=None).backfill_car(NOW)) == 1
    assert ha.asked == ["weather.home", "sensor.auto_aussen"]
    assert db.readings_since("temp_stat", NOW - timedelta(days=300)) == [(t - timedelta(minutes=30), 10.0)]


def test_backfill_car_without_any_statistics_stores_nothing(settings, db):
    db.add_reading("temp", 5.0, datetime(2026, 11, 20, tzinfo=UTC))
    assert asyncio.run(Watcher(settings, db, CarHA({}), sync=None).backfill_car(NOW)) == 0
