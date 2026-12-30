"""Ladefenster nach Jahreszeit (SOC_FLOOR_WINTER, SOC_TARGET_WINTER, WINTER_MONTHS)."""
import dataclasses
from datetime import UTC, datetime
from zoneinfo import ZoneInfo

from app import config
from app.analytics import build_dashboard
from app.entities import build_states as build_entities

DEC = datetime(2026, 12, 9, 12, tzinfo=UTC)
JUL = datetime(2026, 7, 9, 12, tzinfo=UTC)


def _seasonal(settings, **kw):
    return dataclasses.replace(settings, lang="de", tz=ZoneInfo("Europe/Berlin"), soc_floor=15, soc_target=75,
                               soc_floor_winter=20, soc_target_winter=80, **kw)


def _dash(settings, now, vehicle=None):
    readings = {"soc": [], "soc_last": (now, 50.0), "range_last": None}
    if vehicle:
        readings["vehicle"] = vehicle
    return build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings=readings,
                           settings=settings, meta={}, now=now)


def test_parse_months():
    assert config.parse_months("11-3") == {11, 12, 1, 2, 3}
    assert config.parse_months("12,1,2") == {12, 1, 2}
    assert config.parse_months("6-8; 1") == {1, 6, 7, 8}
    assert config.parse_months("x, 13-2") == frozenset()


def test_window_follows_the_season(settings):
    s = _seasonal(settings)
    assert s.charge_window(DEC) == (20, 80, "winter")
    assert s.charge_window(JUL) == (15, 75, "summer")
    # Monatswechsel in Ortszeit: 31.03. 23:30 UTC ist in Berlin schon der 1. April
    assert s.charge_window(datetime(2026, 3, 31, 23, 30, tzinfo=UTC))[2] == "summer"
    assert dataclasses.replace(s, winter_months="12-2").charge_window(datetime(2026, 3, 9, tzinfo=UTC))[2] == "summer"


def test_without_winter_values_nothing_changes(settings):
    s = dataclasses.replace(settings, soc_floor=10, soc_target=80)
    assert s.charge_window(DEC) == (10, 80, None)
    st = _dash(s, DEC)["status"]
    assert (st["floor"], st["target"], st["season"], st["limit_hint"]) == (10, 80, None, None)


def test_dashboard_uses_the_winter_window(settings):
    st = _dash(_seasonal(settings), DEC)["status"]
    assert (st["floor"], st["target"], st["season"], st["season_target"]) == (20, 80, "winter", 80)
    assert st["target_source"] == "setting" and st["limit_hint"] is None
    st = _dash(_seasonal(settings), JUL)["status"]
    assert (st["floor"], st["target"], st["season"]) == (15, 75, "summer")


def test_car_limit_wins_and_a_differing_limit_gives_a_tip(settings):
    s = _seasonal(settings)
    d = _dash(s, DEC, {"charge_limit": 75.0})
    st = d["status"]
    assert st["target"] == 75 and st["target_source"] == "car" and st["floor"] == 20
    assert st["limit_hint"] == {"car": 75, "season": 80, "season_name": "winter"}
    tip = next(i for i in d["insights"] if i["kind"] == "limit_season")
    assert "75 %" in tip["text"] and "Winter sind 80 %" in tip["text"]
    d = _dash(s, DEC, {"charge_limit": 80.0})
    assert d["status"]["limit_hint"] is None
    assert not [i for i in d["insights"] if i["kind"] == "limit_season"]


def test_settings_from_env(monkeypatch):
    monkeypatch.setenv("SOC_FLOOR_WINTER", "20")
    monkeypatch.setenv("SOC_TARGET_WINTER", "80")
    monkeypatch.setenv("WINTER_MONTHS", "12-2")
    s = config.load()
    assert (s.soc_floor_winter, s.soc_target_winter, s.winter_months) == (20, 80, "12-2")
    monkeypatch.delenv("SOC_FLOOR_WINTER")
    monkeypatch.delenv("SOC_TARGET_WINTER")
    assert config.load().seasonal is False


def test_battery_entity_carries_the_season(settings):
    d = _dash(_seasonal(settings), DEC)
    attrs = build_entities(d, "de")["sensor.ladecockpit_battery"][1]
    assert (attrs["season"], attrs["season_target"], attrs["battery_floor"]) == ("winter", 80, 20)


# --- in der App eingestellt (PUT /api/charge-window) ---------------------------------------------------
def test_saved_window_overrides_the_environment(settings):
    s = dataclasses.replace(settings, soc_floor=10, soc_target=80, tz=ZoneInfo("Europe/Berlin"))
    saved = '{"floor": 15, "target": 75, "floor_winter": 20, "target_winter": 80, "winter_months": "11-3"}'
    w = config.with_window(s, saved)
    assert w.charge_window(DEC) == (20, 80, "winter") and w.charge_window(JUL) == (15, 75, "summer")
    # ohne Winterwerte gilt ein Fenster, auch wenn die Umgebung einen Winter kennt
    env = dataclasses.replace(s, soc_floor_winter=25, soc_target_winter=90)
    assert config.with_window(env, '{"floor": 12, "target": 70}').charge_window(DEC) == (12, 70, None)
    # nichts oder Unlesbares gespeichert: die Umgebung gilt
    assert config.with_window(env, "") is env and config.with_window(env, "{kaputt") is env
    assert config.with_window(env, '{"floor": 80, "target": 75}') is env


def test_clean_window_rejects_nonsense():
    import pytest
    ok = {"floor": 15, "target": 75, "floor_winter": 20, "target_winter": 80, "winter_months": "11-3", "to_car": False}
    assert config.clean_window(ok) == ok
    assert config.clean_window({**ok, "to_car": True})["to_car"] is True
    assert config.clean_window({"floor": 10, "target": 80})["floor_winter"] is None
    for bad in ({"floor": 60, "target": 80}, {"floor": 10, "target": 40}, {"floor": 10, "target": 80, "floor_winter": 20},
                {**ok, "winter_months": "x"}, {**ok, "winter_months": "1-12"}, {"floor": True, "target": 80}):
        with pytest.raises(ValueError):
            config.clean_window(bad)


def test_dashboard_carries_the_window_for_the_editor(settings):
    st = _dash(_seasonal(settings), DEC)["status"]
    assert st["window"] == {"floor": 15, "target": 75, "floor_winter": 20, "target_winter": 80,
                            "winter_months": "11-3", "to_car": False}


# --- das Ladelimit auch im Auto setzen (carlimit) ------------------------------------------------------
class _HA:
    configured = True

    def __init__(self, ok=True):
        self.ok, self.calls = ok, []

    async def call_service(self, domain, service, data, timeout=None):
        self.calls.append((domain, service, data))
        return self.ok


def _car(db, limit, entity="number.ladelimit", disabled=False):
    import json
    db.kv_set("car_entities", json.dumps({"charge_limit": {"entity": entity, "disabled": disabled}}))
    db.kv_set("vehicle_state", json.dumps({"charge_limit": limit}))


def _save(db, **kw):
    import json
    db.kv_set(config.WINDOW_KEY, json.dumps({"floor": 15, "target": 75, "floor_winter": 20, "target_winter": 80,
                                             "winter_months": "11-3", "to_car": True, **kw}))


def test_car_limit_is_set_when_the_season_changes_and_left_alone_in_between(settings, db):
    import asyncio

    from app import carlimit
    s = dataclasses.replace(settings, tz=ZoneInfo("Europe/Berlin"))
    run = lambda ha, now, **kw: asyncio.run(carlimit.apply(s, db, ha, now, **kw))  # noqa: E731
    ha = _HA()
    assert run(ha, DEC) == "off" and not ha.calls                     # nichts gespeichert: aus
    _save(db)
    assert run(ha, DEC) == "no_entity"
    _car(db, 75.0)
    assert run(ha, DEC) == "set"
    assert ha.calls == [("number", "set_value", {"entity_id": "number.ladelimit", "value": 80})]
    assert carlimit.applied(db) == 80
    _car(db, 100.0)                                                   # für eine Reise von Hand auf 100 %
    assert run(ha, DEC) == "unchanged" and len(ha.calls) == 1
    assert run(ha, JUL) == "set" and ha.calls[-1][2]["value"] == 75   # Sommer: wieder umstellen
    _car(db, 75.0)
    assert run(ha, JUL, force=True) == "unchanged" and len(ha.calls) == 2


def test_car_limit_failure_is_retried_and_a_matching_limit_needs_no_call(settings, db):
    import asyncio

    from app import carlimit
    s = dataclasses.replace(settings, tz=ZoneInfo("Europe/Berlin"))
    _save(db)
    _car(db, 75.0)
    bad = _HA(ok=False)
    assert asyncio.run(carlimit.apply(s, db, bad, DEC)) == "failed" and carlimit.applied(db) is None
    _car(db, 80.0)                                                    # inzwischen steht es schon richtig
    good = _HA()
    assert asyncio.run(carlimit.apply(s, db, good, DEC)) == "unchanged" and not good.calls
    assert carlimit.applied(db) == 80
    _save(db, to_car=False)
    _car(db, 60.0)
    assert asyncio.run(carlimit.apply(s, db, good, JUL)) == "off" and not good.calls
    _save(db)
    _car(db, 60.0, disabled=True)
    assert asyncio.run(carlimit.apply(s, db, good, JUL)) == "no_entity"


def test_pending_tip_only_until_the_limit_was_applied(settings):
    s = _seasonal(settings, limit_to_car=True)
    readings = {"soc": [], "soc_last": (DEC, 50.0), "range_last": None, "vehicle": {"charge_limit": 75.0}}
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings=readings, settings=s, meta={}, now=DEC)
    assert d["status"]["limit_hint"]["pending"] is True
    assert "sobald das Auto erreichbar ist" in next(i["text"] for i in d["insights"] if i["kind"] == "limit_season")
    d = build_dashboard(sessions=[], live={"values": {}, "units": {}}, readings={**readings, "limit_applied": 80},
                        settings=s, meta={}, now=DEC)
    assert d["status"]["limit_hint"] is None


def test_after_a_failure_the_watcher_waits_until_the_car_is_back(db):
    import json
    from datetime import timedelta

    from app import carlimit
    assert carlimit.due(None, db, DEC)
    db.kv_set("vehicle_state", json.dumps({"charge_limit": 75}))               # Tiefgarage: kein Wachzustand
    assert not carlimit.due(DEC, db, DEC + timedelta(hours=3))
    assert carlimit.due(DEC, db, DEC + timedelta(hours=12))
    db.kv_set("vehicle_state", json.dumps({"charge_limit": 75, "awake": True}))  # wieder da
    assert not carlimit.due(DEC, db, DEC + timedelta(minutes=2))
    assert carlimit.due(DEC, db, DEC + timedelta(minutes=5))


# --- Speichern wartet nicht auf ein schlafendes Auto (carlimit.Saver) ----------------------------------
class _SleepyHA(_HA):
    """Antwortet erst, wenn der Test das Auto weckt."""

    def __init__(self, ok=True):
        super().__init__(ok)
        import asyncio
        self.awake = asyncio.Event()

    async def call_service(self, domain, service, data, timeout=None):
        self.calls.append(data["value"])
        await self.awake.wait()
        return self.ok


def _saver(settings, db, ha):
    from types import SimpleNamespace

    from app import carlimit
    watcher = SimpleNamespace(limit_tried=None)
    return carlimit.Saver(dataclasses.replace(settings, tz=ZoneInfo("Europe/Berlin")), db, ha, watcher), watcher


def _all_year(db, target):
    _save(db, target=target, floor_winter=None, target_winter=None)


def test_saving_answers_while_the_car_is_still_asleep(settings, db):
    import asyncio

    from app import carlimit

    async def run():
        ha = _SleepyHA()
        saver, watcher = _saver(settings, db, ha)
        _car(db, 80.0)
        _all_year(db, 75)
        assert await saver.save(wait=0.01) == "pending"
        assert watcher.limit_tried is not None and carlimit.applied(db) is None   # der Watcher weckt nicht auch noch
        ha.awake.set()                                                            # der Lauf geht weiter
        await asyncio.gather(*saver._tasks)
        assert ha.calls == [75] and carlimit.applied(db) == 75 and watcher.limit_tried is None
        _car(db, 75.0)
        assert await saver.save() == "unchanged" and ha.calls == [75]
    asyncio.run(run())


def test_only_the_last_of_several_saves_goes_to_the_car(settings, db):
    import asyncio

    from app import carlimit

    async def run():
        ha = _SleepyHA()
        saver, watcher = _saver(settings, db, ha)
        _car(db, 80.0)
        for target in (75, 70, 80):      # am Ende wieder der Wert, den das Auto noch meldet
            _all_year(db, target)
            assert await saver.save(wait=0.01) == "pending"
        ha.awake.set()
        await asyncio.gather(*saver._tasks)
        assert ha.calls == [75, 80]      # 70 entfällt; 80 wird geschickt, obwohl der gemeldete Stand schon passt
        assert carlimit.applied(db) == 80 and watcher.limit_tried is None
    asyncio.run(run())


def test_a_late_failure_is_left_to_the_watcher(settings, db):
    import asyncio

    async def run():
        ha = _SleepyHA(ok=False)
        saver, watcher = _saver(settings, db, ha)
        _car(db, 80.0)
        _all_year(db, 75)
        assert await saver.save(wait=0.01) == "pending"
        watcher.limit_tried = None
        ha.awake.set()
        await asyncio.gather(*saver._tasks)
        assert watcher.limit_tried is not None
        _all_year(db, 70)                # Schalter fürs Auto aus: ein wartender Lauf entfällt
        ha.awake.clear()
        assert await saver.save(wait=0.01) == "pending"
        assert await saver.save(wait=0.01) == "pending"
        saver.drop()
        ha.awake.set()
        await asyncio.gather(*saver._tasks)
        assert ha.calls == [75, 70]
    asyncio.run(run())
