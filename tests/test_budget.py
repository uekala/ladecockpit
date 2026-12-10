"""0.57.0: Monatsbudget für Ladekosten."""
import asyncio
import dataclasses
from datetime import UTC, datetime
from zoneinfo import ZoneInfo

import pytest

from app import budget

TZ = ZoneInfo("Europe/Berlin")


def test_amount_from_app_overrides_env(settings, db):
    s = dataclasses.replace(settings, budget_month=150.0)
    assert budget.amount(s, db) == 150.0
    budget.save(db, 120.0)
    assert budget.amount(s, db) == 120.0
    budget.save(db, None)                       # in der App abgeschaltet: auch BUDGET_MONTH aus
    assert budget.amount(s, db) is None
    budget.reset(db)
    assert budget.amount(s, db) == 150.0
    assert budget.clean(0) is None and budget.clean(99.999) == 100.0
    with pytest.raises(ValueError):
        budget.clean(-5)
    with pytest.raises(ValueError):
        budget.clean(True)


def test_status_states():
    mid = datetime(2026, 12, 15, 12, tzinfo=TZ)
    ok = budget.status(120, spent=40, last30_cost=60, now_local=mid)
    assert ok["state"] == "ok" and ok["pct"] == 33 and ok["projected"] == 73.0 and ok["days_left"] == 16
    assert ok["per_day_left"] == 4.85
    warn = budget.status(120, spent=80, last30_cost=150, now_local=mid)
    assert warn["state"] == "warn" and warn["projected"] == 162.5
    early = budget.status(120, spent=80, last30_cost=150, now_local=datetime(2026, 12, 3, tzinfo=TZ))
    assert early["state"] == "ok"                                   # zu früh im Monat für eine Warnung
    over = budget.status(120, spent=130, last30_cost=150, now_local=mid)
    assert over["state"] == "over" and over["per_day_left"] is None
    assert budget.status(None, spent=10, last30_cost=10, now_local=mid) is None
    money = lambda v: f"{v:.2f} €"   # noqa: E731
    assert "über dem Budget" in budget.text("de", warn, "Dezember", money)
    assert "überschritten" in budget.text("de", over, "Dezember", money)
    assert budget.text("de", ok, "Dezember", money) is None


class FakeHA:
    configured = True

    def __init__(self):
        self.events = []

    async def fire_event(self, event_type, data):
        self.events.append(data)
        return True

    async def call_service(self, domain, service, data, timeout=None):
        return True


def test_notifier_once_per_state_and_month(settings, db):
    mid = datetime(2026, 12, 15, 12, tzinfo=TZ)
    current = {"b": budget.status(120, spent=80, last30_cost=150, now_local=mid)}

    async def build():
        return {"budget": current["b"], "budget_text": budget.text("de", current["b"], "Dezember", str)}

    budget.save(db, 120.0)
    ha = FakeHA()
    n = budget.BudgetNotifier(dataclasses.replace(settings, tz=TZ, lang="de", budget_notify=True), db, ha, build)
    now = mid.astimezone(UTC)
    assert asyncio.run(n.check(now))["state"] == "warn"
    assert asyncio.run(n.check(now)) is None                         # einmal „droht“
    current["b"] = budget.status(120, spent=130, last30_cost=150, now_local=mid)
    assert asyncio.run(n.check(now))["state"] == "over"
    assert asyncio.run(n.check(now)) is None
    assert [e["state"] for e in ha.events] == ["warn", "over"]
    current["b"] = budget.status(120, spent=80, last30_cost=150, now_local=datetime(2027, 1, 15, tzinfo=TZ))
    assert asyncio.run(n.check(datetime(2027, 1, 15, 12, tzinfo=TZ).astimezone(UTC)))["state"] == "warn"


def test_budget_api():
    from fastapi.testclient import TestClient

    from app.main import app
    with TestClient(app) as client:
        _api(client)


def _api(client):
    r = client.put("/api/budget", json={"amount": 90})
    assert r.status_code == 200 and r.json() == {"amount": 90.0}
    assert client.put("/api/budget", json={"amount": -1}).status_code == 400
    assert client.delete("/api/budget").status_code == 200
