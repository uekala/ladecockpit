"""Freie Plätze an Superchargern in der Nähe.

Tesla nennt freie und vorhandene Plätze nur für die Supercharger rund um das Auto (etwa die nächsten vier bis
sechs, meist im Umkreis von 20 bis 50 km), nicht für einen Ort, an dem das Auto nicht ist. Ladecockpit fragt
deshalb nur unterwegs:

* während der Fahrt mit Navigationsziel oder wenn der Akku nahe der Untergrenze ist, höchstens alle
  ``EVERY`` Minuten, und
* auf Knopfdruck in der App (höchstens alle ``EVERY_FORCED``), wenn das Auto wach ist.

Ein schlafendes Auto weckt Ladecockpit nicht (Tesla antwortet dann mit HTTP 408). Jede Abfrage zählt zum
Monatsbudget der Tesla-Anfragen. Braucht die Fahrzeugdaten (Scope ``vehicle_device_data``): einmal neu bei
Tesla anmelden. ``NEARBY_SITES=0`` schaltet es ab.
"""
from __future__ import annotations

import asyncio
import json
import logging
from datetime import UTC, datetime, timedelta

from . import carstate
from .config import Settings
from .db import DB
from .tesla import Rejected, TeslaClient, TeslaError

log = logging.getLogger("ladecockpit.nearby")

KV = "nearby_sites"
KV_VIN = "tesla_vin_auto"
MILE_KM = 1.609344
EVERY = timedelta(minutes=5)
EVERY_FORCED = timedelta(minutes=1)
SHOW_FOR = timedelta(minutes=30)     # so lange gelten die Zahlen in der App
LOW_MARGIN = 20                       # „nahe der Untergrenze“: höchstens so viele Prozent darüber
CHECK_EVERY_S = 60


def parse(response: dict) -> list[dict]:
    """[{"name", "km", "free", "total", "closed"}] nach Entfernung, aus nearby_charging_sites."""
    out = []
    for site in response.get("superchargers") or []:
        if not isinstance(site, dict) or not site.get("name"):
            continue
        miles = site.get("distance_miles")
        out.append({"name": str(site["name"]).removesuffix(", Germany"),
                    "km": round(float(miles) * MILE_KM, 1) if isinstance(miles, int | float) else None,
                    "free": site.get("available_stalls") if isinstance(site.get("available_stalls"), int) else None,
                    "total": site.get("total_stalls") if isinstance(site.get("total_stalls"), int) else None,
                    "closed": bool(site.get("site_closed"))})
    return sorted(out, key=lambda s: (s["km"] is None, s["km"] or 0))


def driving(state: dict | None, now: datetime | None = None) -> bool:
    """Fährt das Auto gerade? Nur mit frischem Stand aus Home Assistant."""
    if not state or state.get("awake") is False or carstate.shift_value(state.get("shift")) != 0.0:
        return False
    try:
        return (now or datetime.now(UTC)) - datetime.fromisoformat(state["ts"]) <= carstate.FRESH
    except (KeyError, TypeError, ValueError):
        return False


def wanted(state: dict | None, soc: float | None, floor: int, now: datetime | None = None) -> bool:
    """Unterwegs fragen: beim Fahren mit Navigationsziel oder mit wenig Akku."""
    if not driving(state, now):
        return False
    return bool(state.get("destination")) or (soc is not None and soc <= floor + LOW_MARGIN)


def tip(sites: list[dict], n: int = 3) -> list[dict]:
    """Die nächsten offenen Supercharger mit freien Plätzen, für den Tipp."""
    return [s for s in sites if not s["closed"] and (s["free"] or 0) > 0][:n]


def match(sites: list[dict], name: str | None) -> dict | None:
    """Der Eintrag zu einem Standortnamen aus den Rechnungen („Weiterstadt“ ↔ „Weiterstadt, Germany“)."""
    if not name:
        return None
    key = name.casefold().split(",")[0].strip()
    return next((s for s in sites if s["name"].casefold().split(",")[0].strip() == key), None)


class Nearby:
    def __init__(self, settings: Settings, db: DB, tesla: TeslaClient):
        self.s = settings
        self.db = db
        self.tesla = tesla
        self._lock = asyncio.Lock()

    def _load(self) -> dict:
        try:
            data = json.loads(self.db.kv_get(KV) or "{}")
        except ValueError:
            return {}
        return data if isinstance(data, dict) else {}

    def view(self, now: datetime) -> dict | None:
        """{"as_of", "sites"} (leer, wenn nichts Frisches da ist), {"error": "scope"} wenn Tesla die Fahrzeugdaten
        verweigert, None wenn abgeschaltet."""
        if not self.s.nearby_sites:
            return None
        data = self._load()
        if data.get("error") == "scope":
            return {"error": "scope"}
        try:
            fresh = now - datetime.fromisoformat(data["ts"]) <= SHOW_FOR
        except (KeyError, ValueError):
            fresh = False
        if not fresh:
            return {"as_of": None, "sites": []}
        return {"as_of": data["ts"], "sites": data.get("sites") or []}

    async def _vin(self) -> str | None:
        if self.s.tesla_vin:
            return self.s.tesla_vin
        vin = self.db.kv_get(KV_VIN)
        if vin:
            return vin
        cars = await self.tesla.vehicles()
        vin = next((c.get("vin") for c in cars if c.get("vin")), None)
        if vin:
            self.db.kv_set(KV_VIN, vin)
        return vin

    async def refresh(self, now: datetime, force: bool = False) -> str:
        """"ok", "asleep", "scope", "wait", "off" oder "failed"."""
        if not self.s.nearby_sites or not self.tesla.connected:
            return "off"
        async with self._lock:
            data = self._load()
            try:
                last = datetime.fromisoformat(data.get("tried") or "")
            except ValueError:
                last = None
            if last and now - last < (EVERY_FORCED if force else EVERY):
                return "wait"
            data["tried"] = now.isoformat()
            self.db.kv_set(KV, json.dumps(data))
            try:
                vin = await self._vin()
                if not vin:
                    return "failed"
                response = await self.tesla.nearby_sites(vin)
            except Rejected as e:
                text = str(e)
                if "HTTP 408" in text:
                    return "asleep"
                if "HTTP 403" in text or "HTTP 401" in text:
                    data["error"] = "scope"
                    self.db.kv_set(KV, json.dumps(data))
                    log.warning("Tesla refused vehicle data for nearby sites – sign in to Tesla again")
                    return "scope"
                log.info("Nearby sites: %s", text)
                return "failed"
            except TeslaError as e:
                log.info("Nearby sites: %s", e)
                return "failed"
            data.update(ts=now.isoformat(), sites=parse(response))
            data.pop("error", None)
            self.db.kv_set(KV, json.dumps(data))
            return "ok"

    def clear_error(self) -> None:
        """Nach einer neuen Anmeldung bei Tesla wieder versuchen."""
        data = self._load()
        if data.pop("error", None):
            self.db.kv_set(KV, json.dumps(data))

    async def run_forever(self) -> None:
        await asyncio.sleep(90)
        while True:
            try:
                now = datetime.now(UTC)
                state = carstate.load(self.db.kv_get("vehicle_state"))
                soc = self.db.last_reading("soc")
                floor = self.s.soc_floor
                if wanted(state, soc[1] if soc else None, floor, now) and self._load().get("error") != "scope":
                    await self.refresh(now)
            except Exception:  # beim nächsten Mal
                log.exception("Nearby check failed")
            await asyncio.sleep(CHECK_EVERY_S)
