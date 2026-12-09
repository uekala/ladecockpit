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
    ok = {"floor": 15, "target": 75, "floor_winter": 20, "target_winter": 80, "winter_months": "11-3"}
    assert config.clean_window(ok) == ok
    assert config.clean_window({"floor": 10, "target": 80})["floor_winter"] is None
    for bad in ({"floor": 60, "target": 80}, {"floor": 10, "target": 40}, {"floor": 10, "target": 80, "floor_winter": 20},
                {**ok, "winter_months": "x"}, {**ok, "winter_months": "1-12"}, {"floor": True, "target": 80}):
        with pytest.raises(ValueError):
            config.clean_window(bad)


def test_dashboard_carries_the_window_for_the_editor(settings):
    st = _dash(_seasonal(settings), DEC)["status"]
    assert st["window"] == {"floor": 15, "target": 75, "floor_winter": 20, "target_winter": 80, "winter_months": "11-3"}
