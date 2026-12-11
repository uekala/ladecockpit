"""0.59.0: Neu bei Tesla anmelden aus der Handy-App (POST /auth/start, danach /auth/code)."""
import asyncio
import dataclasses
from urllib.parse import parse_qs, urlparse

from fastapi.testclient import TestClient

from app import main
from tests.test_tesla_open_source import configured, wire


def test_start_returns_the_tesla_address_and_the_redirect(settings, tmp_path, monkeypatch):
    settings = dataclasses.replace(configured(settings, tmp_path), tesla_client_secret="secret")
    database, _posted, _sync = wire(monkeypatch, settings, tmp_path)
    started = asyncio.run(main.auth_start())
    query = parse_qs(urlparse(started["url"]).query)
    assert started["redirect_uri"] == settings.tesla_redirect_uri
    assert query["state"] == [database.kv_get("oauth_state")]
    assert "vehicle_device_data" in query["scope"][0]


def test_sign_in_again_while_connected_replaces_the_tokens(settings, tmp_path, monkeypatch):
    settings = configured(settings, tmp_path)
    database, posted, sync = wire(monkeypatch, settings, tmp_path)
    database.kv_set("tesla_refresh_token", "old-refresh")
    database.kv_set("tesla_access_token", "old-access")
    asyncio.run(main.auth_start())
    pasted = "http://localhost:8077/auth/callback?code=new-code&state=x"
    assert asyncio.run(main.auth_code(main.CodeIn(value=pasted))) == {"ok": True}
    assert posted[0][1]["code"] == ["new-code"]
    assert database.kv_get("tesla_refresh_token") == "refresh"
    assert database.kv_get("tesla_access_token") == "access"
    assert sync.woke == 1


def test_start_needs_the_app_password(settings, tmp_path, monkeypatch):
    settings = dataclasses.replace(configured(settings, tmp_path), app_password="pw")
    wire(monkeypatch, settings, tmp_path)
    client = TestClient(main.app)
    assert client.post("/auth/start").status_code == 401
    client.auth = ("ladecockpit", "pw")
    assert client.post("/auth/start").status_code == 200
