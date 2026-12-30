"""Home Assistant via its REST API: read states, read history, fire events."""
from __future__ import annotations

import asyncio
import contextlib
import json
import logging
from datetime import UTC, datetime
from urllib.parse import quote

import httpx

from .config import Settings

log = logging.getLogger("ladecockpit.ha")

INVALID_STATES = ("unknown", "unavailable", "none", "")


def as_float(value) -> float | None:
    if value is None or str(value).lower() in INVALID_STATES:
        return None
    try:
        f = float(str(value).replace(",", "."))
    except (TypeError, ValueError):
        return None
    return f if f == f else None  # drop NaN


def parse_dt(value) -> datetime | None:
    if not value:
        return None
    try:
        dt = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    except ValueError:
        return None
    return dt if dt.tzinfo else dt.replace(tzinfo=UTC)


def json_list(response: httpx.Response) -> list:
    """Die Antwort als Liste – leer, wenn Home Assistant etwas anderes liefert, etwa die Anmeldeseite eines
    vorgeschalteten Proxys mit HTTP 200."""
    try:
        body = response.json()
    except ValueError:
        return []
    return body if isinstance(body, list) else []


def _call_error(response: httpx.Response) -> str:
    """Warum ein Dienst scheiterte: HTTP-Status und die Meldung von Home Assistant, in einer Zeile und gekürzt."""
    try:
        body = response.json()
    except ValueError:
        body = None
    text = body.get("message") if isinstance(body, dict) else response.text
    text = " ".join(str(text or "").split())[:200]
    return f"HTTP {response.status_code}" + (f": {text}" if text else "")


def websocket_url(ha_url: str) -> str:
    """WebSocket-Adresse zur REST-Adresse: im Add-on über den Supervisor-Proxy, sonst /api/websocket."""
    base = ha_url.rstrip("/")
    if base.startswith("https://"):
        base = "wss://" + base[len("https://"):]
    elif base.startswith("http://"):
        base = "ws://" + base[len("http://"):]
    return base + ("/websocket" if base.endswith("/core") else "/api/websocket")


async def _default_ws_connect(url: str):
    from websockets.asyncio.client import connect
    return await connect(url, open_timeout=15, max_size=16 * 1024 * 1024)


class HAClient:
    def __init__(self, settings: Settings, transport: httpx.AsyncBaseTransport | None = None,
                 ws_connect=None):
        self.s = settings
        self._ws_connect = ws_connect or _default_ws_connect
        self.last_error: str | None = None
        self.last_call_error: str | None = None   # warum call_service zuletzt scheiterte, gekürzt fürs Log
        self._http = (
            httpx.AsyncClient(
                base_url=settings.ha_url,
                headers={"Authorization": f"Bearer {settings.ha_token}"},
                timeout=15,
                transport=transport,
            )
            if settings.ha_configured
            else None
        )

    @property
    def configured(self) -> bool:
        return self._http is not None

    def entities(self) -> dict[str, str]:
        """Configured entities by role (empty ones left out)."""
        s = self.s
        roles = {
            "soc": s.ent_soc, "range": s.ent_range, "odometer": s.ent_odometer,
            "charging": s.ent_charging, "charge_power": s.ent_charge_power, "time_to_full": s.ent_time_to_full,
            "cost_total": s.ent_cost_total, "kwh_total": s.ent_kwh_total,
            "reference_price": s.ent_reference_price, "fuel_month": s.ent_fuel_month,
            "fuel_consumption": s.ent_fuel_consumption, "fuel_price": s.ent_fuel_price,
            "fuel_cost_total": s.ent_fuel_cost_total, "fuel_litres_total": s.ent_fuel_litres_total,
            "outside_temp": s.ent_outside_temp,
            "home_energy": s.ent_home_energy, "home_price": s.ent_home_price,
        }
        return {k: v for k, v in roles.items() if v}

    async def state(self, entity_id: str) -> dict | None:
        if not self._http or not entity_id:
            return None
        try:
            r = await self._http.get(f"/api/states/{entity_id}")
        except httpx.HTTPError as e:
            self.last_error = f"Home Assistant not reachable ({e.__class__.__name__})"
            return None
        if r.status_code == 404:
            return None
        if r.status_code >= 400:
            self.last_error = f"Home Assistant answered HTTP {r.status_code}"
            return None
        try:
            return r.json()
        except ValueError:
            self.last_error = "Home Assistant did not answer with JSON"
            return None

    async def zones(self) -> list[dict]:
        """Die Zonen von Home Assistant: [{"id": "zone.home", "name": "Home"}, …] – für den Wächter-Modus."""
        if not self._http:
            return []
        try:
            r = await self._http.get("/api/states")
        except httpx.HTTPError:
            return []
        if r.status_code >= 400:
            return []
        out = []
        for item in json_list(r):
            eid = str(item.get("entity_id") or "")
            if eid.startswith("zone."):
                attrs = item.get("attributes") or {}
                if attrs.get("passive"):
                    continue          # passive Zonen setzen den Tracker nicht
                out.append({"id": eid, "name": str(attrs.get("friendly_name") or eid.removeprefix("zone."))})
        return sorted(out, key=lambda z: (z["id"] != "zone.home", z["name"].casefold()))

    async def live(self) -> dict:
        """Current values of all configured entities."""
        roles = self.entities()
        if not self.configured or not roles:
            return {"available": False, "error": None, "missing": [], "values": {}, "raw": {}, "units": {}}
        self.last_error = None
        results = await asyncio.gather(*(self.state(eid) for eid in roles.values()))
        values, raw, units, missing = {}, {}, {}, []
        for (role, eid), item in zip(roles.items(), results, strict=False):
            if not item:
                missing.append(eid)
                continue
            attrs = item.get("attributes") or {}
            raw[role] = str(item.get("state", ""))
            values[role] = as_float(item.get("state"))
            if eid.startswith("weather."):  # eine Wetter-Entität führt die Temperatur in einem Attribut
                values[role] = as_float(attrs.get("temperature"))
            unit = attrs.get("unit_of_measurement") or attrs.get("temperature_unit")
            if unit:
                units[role] = unit
        reachable = self.last_error is None
        return {"available": reachable, "error": self.last_error,
                "missing": missing if reachable else [], "values": values, "raw": raw, "units": units}

    async def history(self, entity_id: str, start: datetime,
                      end: datetime | None = None) -> list[tuple[datetime, float]]:
        """Zahlenverlauf einer Entität seit start, bis end oder jetzt (HA hält standardmäßig etwa 10 Tage)."""
        if not self._http or not entity_id:
            return []
        ts = quote(start.astimezone(UTC).isoformat(timespec="seconds"), safe="")
        # Ohne end_time liefert Home Assistant nur den ersten Tag nach start.
        until = (end or datetime.now(UTC)).astimezone(UTC).isoformat(timespec="seconds")
        try:
            r = await self._http.get(
                f"/api/history/period/{ts}",
                params={"filter_entity_id": entity_id, "end_time": until,
                        "minimal_response": "", "no_attributes": ""},
            )
        except httpx.HTTPError:
            return []
        if r.status_code >= 400:
            return []
        points: list[tuple[datetime, float]] = []
        for series in json_list(r):
            for row in series:
                val = as_float(row.get("state"))
                dt = parse_dt(row.get("last_changed") or row.get("last_updated"))
                if val is not None and dt is not None:
                    points.append((dt, val))
        points.sort(key=lambda p: p[0])
        return points

    async def statistics(self, entity_id: str, start: datetime, end: datetime) -> list[tuple[datetime, float]]:
        """Stundenwerte eines Zählers aus der Langzeitstatistik: der Stand am Ende der Stunde
        (`state`, bei Messwerten ersatzweise `max`). Für Werte, die auch fallen, siehe statistics_rows."""
        points = [(ts, r["state"] if r["state"] is not None else r["max"])
                  for ts, r in await self.statistics_rows(entity_id, start, end)]
        return [p for p in points if p[1] is not None]

    async def statistics_rows(self, entity_id: str, start: datetime, end: datetime) -> list[tuple[datetime, dict]]:
        """Stunden aus der Langzeitstatistik von Home Assistant (bleibt anders als der Verlauf dauerhaft):
        Ende der Stunde und {"state", "min", "max", "mean"}, was fehlt ist None.

        Nur über die WebSocket-API erreichbar. Fehler ergeben eine leere Liste."""
        if not self._http or not entity_id:
            return []
        command = {"type": "recorder/statistics_during_period",
                   "start_time": start.astimezone(UTC).isoformat(timespec="seconds"),
                   "end_time": end.astimezone(UTC).isoformat(timespec="seconds"),
                   "statistic_ids": [entity_id], "period": "hour", "types": ["state", "min", "max", "mean"]}
        msg = await self._ws(command, "statistics")
        if not msg or not msg.get("success"):
            return []
        rows: list[tuple[datetime, dict]] = []
        for row in (msg.get("result") or {}).get(entity_id) or []:
            stamp = row.get("end")
            if isinstance(stamp, (int, float)):
                ts = datetime.fromtimestamp(stamp / 1000, UTC)
            else:
                ts = parse_dt(stamp)
            if ts is not None:
                rows.append((ts, {k: as_float(row.get(k)) for k in ("state", "min", "max", "mean")}))
        rows.sort(key=lambda p: p[0])
        return rows

    async def _ws(self, command: dict, what: str) -> dict | None:
        """Ein Befehl über die WebSocket-API (Langzeitstatistik, Entitätsregister). Fehler ergeben None."""
        ws = None
        try:
            ws = await self._ws_connect(websocket_url(self.s.ha_url))
            async with asyncio.timeout(60):
                if json.loads(await ws.recv()).get("type") != "auth_required":
                    return None
                await ws.send(json.dumps({"type": "auth", "access_token": self.s.ha_token}))
                if json.loads(await ws.recv()).get("type") != "auth_ok":
                    log.warning("Home Assistant refused the WebSocket login for the %s", what)
                    return None
                await ws.send(json.dumps({"id": 1, **command}))
                while True:
                    msg = json.loads(await ws.recv())
                    if msg.get("id") == 1:
                        return msg
        except Exception as e:  # nur eine Ergänzung
            log.info("No %s from Home Assistant (%s)", what, e.__class__.__name__)
            return None
        finally:
            if ws is not None:
                with contextlib.suppress(Exception):
                    await ws.close()

    async def entity_registry(self) -> list[dict] | None:
        """Das Entitätsregister (auch deaktivierte Entitäten) – oder None, wenn es nicht gelesen werden kann."""
        if not self._http:
            return None
        msg = await self._ws({"type": "config/entity_registry/list"}, "entity registry")
        if not msg or not msg.get("success") or not isinstance(msg.get("result"), list):
            return None
        return msg["result"]

    async def history_states(self, entity_id: str, start: datetime) -> list[tuple[datetime, str]]:
        """Verlauf einer Entität als Text-Zustände (an/aus, online/asleep …) seit start."""
        if not self._http or not entity_id:
            return []
        ts = quote(start.astimezone(UTC).isoformat(timespec="seconds"), safe="")
        until = datetime.now(UTC).isoformat(timespec="seconds")
        try:
            r = await self._http.get(
                f"/api/history/period/{ts}",
                params={"filter_entity_id": entity_id, "end_time": until,
                        "minimal_response": "", "no_attributes": ""},
            )
        except httpx.HTTPError:
            return []
        if r.status_code >= 400:
            return []
        out: list[tuple[datetime, str]] = []
        for series in json_list(r):
            for row in series:
                dt = parse_dt(row.get("last_changed") or row.get("last_updated"))
                if dt is not None:
                    out.append((dt, str(row.get("state", ""))))
        out.sort(key=lambda p: p[0])
        return out

    async def components(self) -> set[str] | None:
        """Die Integrationen, die Home Assistant geladen hat – oder None, wenn es nicht gefragt werden kann."""
        if not self._http:
            return None
        try:
            r = await self._http.get("/api/config")
            r.raise_for_status()
            return set(r.json().get("components") or [])
        except (httpx.HTTPError, ValueError, AttributeError):
            return None

    async def fire_event(self, event_type: str, data: dict) -> bool:
        if not self._http:
            return False
        try:
            r = await self._http.post(f"/api/events/{event_type}", json=data)
        except httpx.HTTPError as e:
            self.last_error = f"Could not send event to Home Assistant ({e.__class__.__name__})"
            return False
        if r.status_code >= 400:
            self.last_error = f"Home Assistant rejected the event (HTTP {r.status_code})"
            return False
        return True

    async def call_service(self, domain: str, service: str, data: dict, timeout: float | None = None) -> bool:
        self.last_call_error = None
        if not self._http:
            self.last_call_error = "Home Assistant is not configured"
            return False
        try:
            extra = {"timeout": timeout} if timeout else {}
            r = await self._http.post(f"/api/services/{domain}/{service}", json=data, **extra)
        except httpx.HTTPError as e:
            self.last_call_error = f"not reachable ({e.__class__.__name__})"
            return False
        if r.status_code >= 400:
            self.last_call_error = _call_error(r)
            return False
        return True

    async def service_response(self, domain: str, service: str, data: dict) -> dict | None:
        """Einen Dienst mit Antwort aufrufen (z. B. weather.get_forecasts); die service_response oder None."""
        if not self._http:
            return None
        try:
            r = await self._http.post(f"/api/services/{domain}/{service}?return_response", json=data)
            if r.status_code >= 400:
                return None
            body = r.json()
        except (httpx.HTTPError, ValueError):
            return None
        return body.get("service_response") if isinstance(body, dict) else None

    async def calendar_events(self, entity_id: str, start: datetime, end: datetime) -> list[dict] | None:
        """Die Termine eines Kalenders zwischen start und end (GET /api/calendars); None, wenn es nicht klappt."""
        if not self._http or not entity_id:
            return None
        try:
            r = await self._http.get(f"/api/calendars/{entity_id}",
                                     params={"start": start.isoformat(), "end": end.isoformat()})
            if r.status_code >= 400:
                self.last_error = f"Home Assistant answered HTTP {r.status_code} for {entity_id}"
                return None
            body = r.json()
        except (httpx.HTTPError, ValueError):
            return None
        return body if isinstance(body, list) else None

    async def set_state(self, entity_id: str, state: str, attributes: dict) -> bool:
        """Eine eigene Entität anlegen oder aktualisieren (siehe entities.py)."""
        if not self._http:
            return False
        try:
            r = await self._http.post(f"/api/states/{entity_id}",
                                      json={"state": state, "attributes": attributes})
        except httpx.HTTPError:
            return False
        if r.status_code >= 400:
            log.warning("Home Assistant rejected %s (HTTP %s)", entity_id, r.status_code)
            return False
        return True
