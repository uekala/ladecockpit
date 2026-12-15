"""0.60.0: Mitteilungen, die die Handy-App selbst abholt."""
import asyncio
import base64
import dataclasses
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app import main, notices
from app.sync import SyncService

PHONE = "p" * 32


class FakeHA:
    def __init__(self, configured=True):
        self.configured, self.calls, self.events = configured, [], []

    async def call_service(self, domain, service, data):
        self.calls.append((service, data["notification_id"]))

    async def fire_event(self, event, data):
        self.events.append(event)
        return True


def _say(db, ha, title="Ladecockpit: hoher Verlust", **kw):
    asyncio.run(notices.announce(db, ha, "n1", title, "Text", **kw))


def test_the_phone_replaces_the_home_assistant_notification(db):
    ha = FakeHA()
    _say(db, ha)
    assert ha.calls == [("create", "n1")] and db.read("SELECT * FROM notices") == []
    on = notices.turn_on(db, PHONE, "pw")
    _say(db, ha, target="standby")
    assert len(ha.calls) == 1
    out = notices.pull(db, on["after"])
    assert [(n["kind"], n["title"], n["target"]) for n in out["items"]] == [("hints", "Hoher Verlust", "standby")]
    assert notices.pull(db, out["after"])["items"] == []
    notices.turn_off(db, PHONE)
    _say(db, ha)
    assert len(ha.calls) == 2


def test_a_solved_problem_is_not_shown_later(db):
    ha = FakeHA()
    on = notices.turn_on(db, PHONE, "")
    _say(db, ha, kind="problems")
    asyncio.run(notices.withdraw(db, ha, "n1"))
    assert notices.pull(db, on["after"])["items"] == [] and ha.calls == [("dismiss", "n1")]


def test_notices_expire_and_silent_phones_give_way(db):
    now = datetime.now(UTC)
    notices.turn_on(db, PHONE, "", now)
    notices.add(db, "hints", "k", "T", "M", "cockpit", hours=0.75, now=now)
    assert notices.pull(db, 0, now=now + timedelta(minutes=40))["items"]
    assert not notices.pull(db, 0, now=now + timedelta(minutes=50))["items"]
    assert notices.listening_since(db, now + timedelta(days=2))
    assert notices.listening_since(db, now + timedelta(days=notices.SILENT_DAYS, hours=1)) is None


def test_keys_are_replaced_and_end_with_the_password(db):
    old, new = notices.turn_on(db, PHONE, "a"), notices.turn_on(db, PHONE, "a")
    assert not notices.known(db, old["token"], "a") and notices.known(db, new["token"], "a")
    assert not notices.known(db, new["token"], "b") and not notices.known(db, "", "a")


def _session(n, **kw):
    start = datetime.now(UTC) - timedelta(hours=2)
    return {"session_id": f"s{n}", "site": f"Ort {n}", "start_ts": start.isoformat(), "kwh": 40.0, "charge_cost": 16.0,
            "idle_fee": 0.0, "other_fee": 0.0, "total": 16.0, "currency": "EUR", "price": 0.4, "invoices": "[]",
            "raw": "{}", **kw}


@pytest.mark.parametrize("configured", [True, False])
def test_new_invoices_reach_the_phone_once_also_without_home_assistant(settings, db, configured):
    ha = FakeHA(configured)
    service = SyncService(settings, db, SimpleNamespace(), ha)
    db.upsert_session(_session(1, kwh=None), "new")
    db.upsert_session(_session(2), "new")
    db.write("UPDATE sessions SET first_seen=? WHERE session_id='s2'",
             ((datetime.now(UTC) - timedelta(days=1)).isoformat(timespec="seconds"),))
    on = notices.turn_on(db, PHONE, "")
    db.upsert_session(_session(3), "new")
    for _ in range(2):
        asyncio.run(service.push_pending())
    items = notices.pull(db, on["after"])["items"]
    assert [(n["kind"], n["title"], n["target"]) for n in items] == [("invoices", "New invoice: Ort 3", "sessions")]
    assert "40.0 kWh" in items[0]["message"]
    assert len(ha.events) == (2 if configured else 0)


def test_the_api_hands_out_a_key_that_only_reads_notices(db, monkeypatch):
    monkeypatch.setattr(main, "db", db)
    monkeypatch.setattr(main, "settings", dataclasses.replace(main.settings, app_password="pw", force_demo=False,
                                                              tesla_client_id="x"))
    login = {"Authorization": "Basic " + base64.b64encode(b"app:pw").decode()}
    client = TestClient(main.app)                      # ohne lifespan: keine Hintergrundaufgaben
    assert not main.settings.demo
    assert client.put("/api/notices", json={"phone": PHONE, "enabled": True}).status_code == 401
    assert client.put("/api/notices", json={"phone": "kurz", "enabled": True}, headers=login).status_code == 422
    on = client.put("/api/notices", json={"phone": PHONE, "enabled": True}, headers=login).json()
    key = {"Authorization": f"Bearer {on['token']}"}
    assert client.get("/api/notices/new", headers=key).json() == {"items": [], "after": 0, "soon": 0}
    monkeypatch.setattr(main, "_charging_now", lambda: True)
    assert client.get("/api/notices/new", headers=key).json()["soon"] == notices.CHARGING_S
    assert client.get("/api/dashboard", headers=key).status_code == 401
    for headers in ({}, login, {"Authorization": "Bearer falsch"}):
        refused = client.get("/api/notices/new", headers=headers)
        assert refused.status_code == 401 and refused.headers["x-notices"] == "off"
    assert client.put("/api/notices", json={"phone": PHONE, "enabled": False}, headers=login).json() == {"enabled": False}
    assert client.get("/api/notices/new", headers=key).status_code == 401


def test_a_backup_leaves_the_phones_out(db, tmp_path):
    import sqlite3
    notices.turn_on(db, PHONE, "")
    notices.add(db, "hints", "k", "T", "M", "cockpit")
    db.snapshot(tmp_path / "copy.db")
    copy = sqlite3.connect(tmp_path / "copy.db")
    assert [copy.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] for t in ("notices", "notice_phones")] == [0, 0]
