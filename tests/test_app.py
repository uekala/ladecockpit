import json
import re
from pathlib import Path

import pytest
import yaml
from fastapi.testclient import TestClient

from app.main import app
from app.web import build as build_page

ROOT = Path(__file__).resolve().parent.parent


def test_demo_endpoints():
    with TestClient(app) as client:
        assert client.get("/healthz").json()["mode"] == "demo"
        page = client.get("/")
        assert page.status_code == 200 and page.text.startswith("<!doctype html>")
        d = client.get("/api/dashboard").json()
        assert d["mode"] == "demo" and d["sessions"]
        assert d["status"]["charging"] is True and d["status"]["refresh"] == 10   # Demo lädt gerade
        flat = client.get("/api/ha").json()
        assert flat["month_cost"] is not None and flat["currency"] == "EUR"
        assert client.post("/api/sync").json()["demo"] is True
        assert client.get("/api/invoice/demo-1000").status_code == 404
        assert client.get("/api/invoices/2026-10.zip").status_code == 404
        assert client.get("/api/invoices/oops.zip").status_code == 400
        csv_text = client.get("/api/export.csv").text
        assert csv_text.lstrip("\ufeff").startswith("Date,Start") and csv_text.count("\n") >= 8
        assert client.get("/manifest.webmanifest").json()["short_name"] == "Ladecockpit"
        assert client.get("/icon-192.png").headers["content-type"] == "image/png"
        assert client.get("/icon-64.png").status_code == 404
        from app.main import FONTS
        for name in FONTS:
            font = client.get(f"/fonts/{name}")
            assert font.status_code == 200 and font.headers["content-type"] == "font/woff2" and font.content[:4] == b"wOF2", name
        assert client.get("/fonts/../main.py").status_code == 404
        assert client.get("/fonts/other.woff2").status_code == 404
        assert "fonts.googleapis.com" not in page.text


class _Loader(yaml.SafeLoader):
    pass


_Loader.add_constructor("!input", lambda loader, node: {"__input__": loader.construct_scalar(node)})


def _inputs(section):
    found = {}
    for key, value in section.items():
        if "input" in value and "selector" not in value:
            found.update(_inputs(value["input"]))
        else:
            found[key] = value
    return found


def _refs(node):
    if isinstance(node, dict):
        if "__input__" in node:
            yield node["__input__"]
        for v in node.values():
            yield from _refs(v)
    elif isinstance(node, list):
        for v in node:
            yield from _refs(v)


@pytest.mark.parametrize("name", ["book_invoice", "notify_invoice", "notify_notice"])
def test_blueprint_is_consistent(name):
    bp = yaml.load((ROOT / f"blueprints/automation/ladecockpit/{name}.yaml").read_text(), Loader=_Loader)
    assert bp["blueprint"]["source_url"].endswith(f"/{name}.yaml")
    declared = _inputs(bp["blueprint"]["input"])
    body = {k: v for k, v in bp.items() if k != "blueprint"}
    used = set(_refs(body))
    assert used == set(declared), (used, set(declared))
    assert bp["triggers"][0]["event_type"] == ("ladecockpit_notice" if name == "notify_notice" else "ladecockpit_invoice")


def test_look_is_saved():
    with TestClient(app) as client:
        assert client.get("/api/dashboard").json()["look"] == "classic"
        assert client.put("/api/look", json={"look": "dynamic"}).json() == {"look": "dynamic"}
        assert client.get("/api/dashboard").json()["look"] == "dynamic"
        assert client.put("/api/look", json={"look": "modern"}).json() == {"look": "dynamic"}  # old name
        assert client.put("/api/look", json={"look": "neon"}).status_code == 400
        assert client.put("/api/look", json={"look": "classic"}).status_code == 200
        assert client.get("/api/dashboard").json()["look"] == "classic"


def test_charge_window_is_saved_and_reset():
    with TestClient(app) as client:
        before = client.get("/api/dashboard").json()["status"]["window"]
        body = {"floor": 15, "target": 75, "floor_winter": 20, "target_winter": 80, "winter_months": "1-12"}
        assert client.put("/api/charge-window", json=body).status_code == 400
        body["winter_months"] = "11-3"
        saved = client.put("/api/charge-window", json=body).json()
        assert saved == {**body, "to_car": False, "car": "off", "car_target": saved["car_target"]}
        st = client.get("/api/dashboard").json()["status"]
        assert {k: st["window"][k] for k in body} == body and st["season"] in ("winter", "summer")
        assert st["floor"] == (20 if st["season"] == "winter" else 15)
        assert client.delete("/api/charge-window").json() == before
        assert client.get("/api/dashboard").json()["status"]["window"] == before


def test_areas_hide_parts_of_the_dashboard():
    with TestClient(app) as client:
        full = client.get("/api/dashboard").json()
        assert full["areas"] == {"costs": True, "auto": True, "stats": True}
        assert client.get("/api/areas").json() == full["areas"]
        assert client.put("/api/areas", json={"neon": False}).status_code == 400
        assert client.put("/api/areas", json={"auto": "no"}).status_code == 400
        saved = client.put("/api/areas", json={"costs": False, "stats": False}).json()
        assert saved == {"costs": False, "auto": True, "stats": False}
        d = client.get("/api/dashboard").json()
        assert d["areas"] == saved
        assert all(k not in d for k in ("battery_health", "climate", "seasons", "records", "driving", "yoy"))
        assert not {i["kind"] for i in d["insights"]} & {"slot", "price", "site", "fuel", "climate", "season", "record"}
        assert d["month"] == full["month"]          # Kosten blendet die App aus, die Daten bleiben
        assert client.put("/api/areas", json={"auto": False}).json() == {"costs": True, "auto": False, "stats": True}
        d = client.get("/api/dashboard").json()
        assert "standby" not in d and "unplug" not in d and d["status"].get("trip_available") is not True
        assert client.put("/api/areas", json={}).json() == full["areas"]
        assert client.get("/api/dashboard").json().keys() == full.keys()


def test_trip_needs_home_assistant():
    with TestClient(app) as client:
        assert client.post("/api/trip").status_code == 409            # Demo: kein Home Assistant
        assert client.delete("/api/trip").json()["car"] == "none"
        assert client.get("/api/dashboard").json()["status"].get("trip") is None


def test_book_invoice_text_fits_the_input_text():
    bp = yaml.load((ROOT / "blueprints/automation/ladecockpit/book_invoice.yaml").read_text(), Loader=_Loader)
    branch = next(a for a in bp["actions"] if "if" in a)
    value = branch["then"][0]["data"]["value"]
    assert "state_attr(last_charge_text, 'max')" in value and "int(100)" in value


def test_map_link_is_big_enough_to_tap_on_a_phone():
    html = build_page()
    phone = re.findall(r"@media \(max-width: 560px\) \{[^\n]*\.map-link \{([^}]*)\}", html)
    assert len(phone) == 2                                   # both looks
    for rule in phone:
        assert "min-width: 44px" in rule and "min-height: 44px" in rule


def test_name_stays_without_tesla_and_subtitle_names_the_models():
    # Fleet-API-Vereinbarung § 7: „Tesla“ nie im Namen der App. § 14.4: als
    # Kompatibilitätshinweis zusammen mit den Modellnamen ist es erlaubt.
    html = build_page()
    assert "<title>Ladecockpit</title>" in html
    assert 'tagline: "Ladekosten und Rechnungen für Tesla Model S, 3, X und Y"' in html
    assert 'tagline: "Charging costs and invoices for Tesla Model S, 3, X and Y"' in html
    addon = yaml.safe_load((ROOT / "ladecockpit-app/config.yaml").read_text())
    assert addon["name"] == "Ladecockpit"
    assert "for Tesla Model S, 3, X and Y" in addon["description"]
    manifest = json.loads((ROOT / "custom_components/ladecockpit/manifest.json").read_text())
    assert "tesla" not in manifest["name"].lower()


def test_rare_sections_fold_and_remember_the_choice():
    """0.33.0: seltene Bereiche zu, bis man sie öffnet; Sprungleiste und Tipps öffnen ihr Ziel."""
    page = build_page()
    for heading in ("h-health", "h-climate", "h-season", "h-records", "h-driving", "h-yoy", "h-rec"):
        assert f'"{heading}"' in page.split("const FOLDED_FIRST = [", 1)[1].split("]", 1)[0]
    assert "localStorage.setItem(FOLD_KEY" in page
    assert "applyFolds();\n    renderJump();" in page
    assert page.count("unfold(el);") == 2                       # Sprungleiste und Tipps
    assert "section.folded > :not(.fold-head) { display: none !important; }" in page


def test_page_is_assembled_from_its_parts():
    from app import web
    page = web.page()
    assert "@include" not in page
    assert page.count('<script type="application/json" id="preview-data"></script>') == 1
    assert page.rstrip().endswith("})();\n</script>")
