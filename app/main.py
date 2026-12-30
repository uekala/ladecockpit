"""Ladecockpit – web app and API."""
from __future__ import annotations

import asyncio
import base64
import io
import json
import logging
import os
import re
import secrets
import tempfile
import time
import zipfile
from contextlib import asynccontextmanager
from datetime import UTC, datetime, timedelta
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from fastapi import FastAPI, HTTPException, Query, Request
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import FileResponse, JSONResponse, RedirectResponse, Response
from pydantic import BaseModel, Field
from starlette.background import BackgroundTask

from . import (
    __version__,
    analytics,
    areas,
    backup,
    budget,
    carimage,
    carlimit,
    carstate,
    checks,
    config,
    curve,
    demo,
    drain,
    invoices,
    logbook,
    mailbox,
    monthpdf,
    networks,
    notices,
    pdfview,
    providers,
    sentry,
    stations,
    stats,
    trip,
    web,
    yearpdf,
)
from .alerts import StandbyAlerter
from .analytics import build_dashboard
from .budget import BudgetNotifier
from .calendarplan import Calendar, CalendarNotifier
from .config import settings
from .db import DB
from .entities import EntityPublisher
from .export import sessions_csv
from .homeassistant import HAClient
from .lowbattery import LowBatteryNotifier
from .nearby import Nearby
from .reports import MonthReporter
from .sync import SyncService
from .tesla import TeslaClient, TeslaError
from .tomorrow import Forecast, TomorrowNotifier
from .unplug import UnplugNotifier
from .watcher import STAT_KEY, Watcher, car_stale_alert, car_stale_since
from .yearreview import YearNotifier

networks.configure(settings.multipass_min_price, settings.site_operators)

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
# httpx schreibt jede Anfrage mit INFO ins Log – mit dem Home-Assistant-Watcher sind das etwa ein
# Dutzend Zeilen pro Minute, die echte Probleme verdecken. Fehler schreibt Ladecockpit weiter selbst.
logging.getLogger("httpx").setLevel(logging.WARNING)


class _SkipHealthCheck(logging.Filter):
    """Die Zustandsprüfung von Docker (jede Minute) aus dem Zugriffslog heraushalten."""

    def filter(self, record: logging.LogRecord) -> bool:
        return "/healthz" not in record.getMessage()


logging.getLogger("uvicorn.access").addFilter(_SkipHealthCheck())
log = logging.getLogger("ladecockpit")

STATIC = Path(__file__).parent / "static"

db = DB(settings.data_dir / "ladecockpit.db")
tesla = TeslaClient(settings, db)
ha = HAClient(settings)
sync = SyncService(settings, db, tesla, ha)
watcher = Watcher(settings, db, ha, sync)
_limit = carlimit.Saver(settings, db, ha, watcher)
inbox = mailbox.Mailbox(settings, db)
_nearby = Nearby(settings, db, tesla)

_live_cache: dict = {"at": 0.0, "data": None}


@asynccontextmanager
async def lifespan(_app: FastAPI):
    if settings.require_password and not settings.demo and not settings.app_password:
        raise RuntimeError(
            "APP_PASSWORD must be set for a live standalone installation. "
            "Set a strong password in .env, or explicitly set APP_REQUIRE_PASSWORD=false "
            "only when authentication is provided by a trusted reverse proxy."
        )
    tasks = []
    if not settings.demo:
        tasks.append(asyncio.create_task(sync.run_forever()))
        if settings.nearby_sites:
            tasks.append(asyncio.create_task(_nearby.run_forever()))
        if inbox.configured:
            tasks.append(asyncio.create_task(inbox.run_forever(_after_import)))
        if ha.configured and ha.entities():
            tasks.append(asyncio.create_task(watcher.run_forever()))
        if ha.configured and settings.publish_entities:
            tasks.append(asyncio.create_task(EntityPublisher(settings, ha, dashboard).run_forever()))
        # Den Monatsbericht zeigt auch das Handy; er braucht Home Assistant nicht.
        tasks.append(asyncio.create_task(MonthReporter(settings, db, ha, dashboard).run_forever()))
        if ha.configured:
            tasks.append(asyncio.create_task(StandbyAlerter(settings, db, ha, dashboard).run_forever()))
            tasks.append(asyncio.create_task(TomorrowNotifier(settings, db, ha, dashboard).run_forever()))
            tasks.append(asyncio.create_task(LowBatteryNotifier(settings, db, ha, dashboard).run_forever()))
            tasks.append(asyncio.create_task(CalendarNotifier(settings, db, ha, dashboard).run_forever()))
            tasks.append(asyncio.create_task(YearNotifier(settings, db, ha, dashboard).run_forever()))
            tasks.append(asyncio.create_task(BudgetNotifier(settings, db, ha, dashboard).run_forever()))
            tasks.append(asyncio.create_task(UnplugNotifier(settings, db, ha, dashboard, _charging_now).run_forever()))
    log.info("Ladecockpit %s started (%s, language %s)", __version__,
             "demo mode" if settings.demo else "live", settings.lang)
    yield
    for task in tasks:
        task.cancel()
    # Sie ihr Aufräumen beenden lassen, bevor der Prozess endet.
    await asyncio.gather(*tasks, return_exceptions=True)
    await _limit.stop()


app = FastAPI(title="Ladecockpit", version=__version__, lifespan=lifespan,
              docs_url=None, redoc_url=None, openapi_url=None)
# Die Seite ist eine einzige Datei von gut 200 KB; komprimiert sind es rund 50 KB.
app.add_middleware(GZipMiddleware, minimum_size=1024)


# --- access control: trusted Home Assistant Ingress or direct app password ----------
SUPERVISOR_INGRESS_IP = "172.30.32.2"


def _is_trusted_ingress(request: Request) -> bool:
    """Ingress nur vertrauen, wenn die TCP-Gegenstelle der Supervisor ist und seine Kennung vorliegt.

    Der Header allein reicht nicht: Direkte Clients können HTTP-Header fälschen.
    Home Assistant dokumentiert 172.30.32.2 als einzige Quelle, die eine
    Ingress-App erreichen darf. Für diese Entscheidung nie X-Forwarded-For nutzen.
    """
    peer = request.client.host if request.client else ""
    return (
        peer == SUPERVISOR_INGRESS_IP
        and request.headers.get("x-hass-source") == "core.ingress"
        and request.headers.get("x-ingress-path", "").startswith("/api/hassio_ingress/")
    )


@app.middleware("http")
async def basic_auth(request: Request, call_next):
    # Keep the local container health check available.
    if request.url.path == "/healthz" and request.client and request.client.host in {
        "127.0.0.1", "::1", SUPERVISOR_INGRESS_IP
    }:
        return await call_next(request)

    # Ingress von Home Assistant hat den Nutzer schon angemeldet. Nur Anfragen
    # vertrauen, die wirklich von der festen Netzwerk-IP des Supervisors kommen.
    if _is_trusted_ingress(request):
        return await call_next(request)

    # Jede Anfrage ohne Ingress ist direkter Zugriff und braucht ein eigenes Passwort.
    if settings.addon and not settings.app_password:
        return Response(
            status_code=403,
            content="Direct access is disabled until an app password is configured.",
        )

    # Der Abruf der Mitteilungen hat einen eigenen Schlüssel und prüft ihn selbst (new_notices).
    if request.url.path == "/api/notices/new" and request.method == "GET":
        return await call_next(request)

    if settings.app_password:
        header = request.headers.get("authorization", "")
        ok = False
        if header.lower().startswith("basic "):
            try:
                _, _, pw = base64.b64decode(header[6:]).decode().partition(":")
                ok = secrets.compare_digest(pw, settings.app_password)
            except Exception:
                ok = False
        if not ok:
            return Response(status_code=401, headers={"WWW-Authenticate": 'Basic realm="Ladecockpit"'})
    return await call_next(request)


# --- pages ----------------------------------------------------------------------------
_SHELL = (
    '<!doctype html>\n<html lang="{lang}">\n<head>\n<meta charset="utf-8">\n'
    '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\n'
    "<style>:root{{padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px)}}</style>\n"
)


@app.get("/", include_in_schema=False)
async def index():
    # Die Seite (app/static/web) enthält nur den Seiteninhalt (dieselbe Seite dient auch als
    # eigenständige Vorschau), deshalb werden Doctype und Viewport hier ergänzt.
    body = web.page()
    return Response(_SHELL.format(lang=settings.lang) + body, media_type="text/html; charset=utf-8",
                    headers={"Cache-Control": "no-cache"})


@app.get("/healthz", include_in_schema=False)
async def healthz():
    return {"ok": True, "version": __version__, "mode": "demo" if settings.demo else "live"}


_forecast = Forecast(settings, ha)
_calendar = Calendar(settings, db, ha)


def _charging_now() -> bool:
    state = ((watcher.latest or {}).get("raw") or {}).get("charging") or ""
    return state.strip().lower() == settings.charging_value.strip().lower()


# --- dashboard --------------------------------------------------------------------------
async def _live() -> dict:
    if watcher.latest is not None:
        return watcher.latest  # vom Watcher alle HA_POLL_SECONDS aufgefrischt
    if time.time() - _live_cache["at"] < 30 and _live_cache["data"] is not None:
        return _live_cache["data"]
    data = await ha.live()
    _live_cache.update(at=time.time(), data=data)
    return data


def _home(since: datetime) -> list[tuple[datetime, float, float | None]]:
    """Schritte beim Laden zu Hause: (Zeit, kWh, Kosten oder None ohne Preis)."""
    costs = dict(db.readings_since("home_cost", since))
    return [(ts, kwh, costs.get(ts)) for ts, kwh in db.readings_since("home_kwh", since)]


async def _readings(now: datetime) -> dict:
    month_start = now.astimezone(settings.tz).replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    odo_since = min(month_start - timedelta(days=160), now - timedelta(days=14))
    soc = db.readings_since("soc", now - timedelta(days=14))
    readings = {
        "soc": soc,
        "soc_last": db.last_reading("soc"),
        "range_last": db.last_reading("range"),
        "odometer": db.readings_since("odometer", min(odo_since, now - timedelta(days=400))),
        "soc_long": db.readings_since("soc", now - timedelta(days=365)),
        "range_long": db.readings_since("range", now - timedelta(days=365)),
        "temp": db.readings_since("temp", now - timedelta(days=365)),
        "soc_stat": db.readings_since(STAT_KEY["soc"], now - timedelta(days=365)),
        "temp_stat": db.readings_since(STAT_KEY["temp"], now - timedelta(days=365)),
        "home": _home(min(odo_since, now - timedelta(days=365))),
        "fuel_cost": db.readings_since("fuel_cost", now - timedelta(days=120)),
        "fuel_litres": db.readings_since("fuel_litres", now - timedelta(days=120)),
        "fuel_price": db.readings_since("fuel_price", min(odo_since, now - timedelta(days=200))),
        "states": {k: db.readings_since(drain.READING[k], now - timedelta(days=stats.STANDBY_DAYS + stats.STANDBY_MAX_DAYS))
                   for k in drain.STATES},
        "drain_sources": drain.load_sources(db.kv_get("drain_entities")),
        "power": db.readings_since("st_power", now - timedelta(days=stats.STANDBY_DAYS + stats.STANDBY_MAX_DAYS)),
        "forecast_temp": await _forecast.temp(now),
        "calendar": await _calendar.events(now),
        "heater_long": db.readings_since(drain.READING["heater"], now - timedelta(days=365)),
        "shift": db.readings_since("st_shift", now - timedelta(days=stats.STANDBY_DAYS + stats.STANDBY_MAX_DAYS)),
        "vehicle": carstate.view(carstate.load(db.kv_get("vehicle_state")), now),
        "limit_applied": carlimit.applied(db),
        "budget": budget.amount(settings, db),
        "nearby": _nearby.view(now),
        "trip": trip.view(settings, db, now),
    }
    if len(soc) < 3 and settings.ent_soc:
        # Neuinstallation: für die Prognose auf den eigenen Verlauf von Home Assistant zurückgreifen.
        readings["soc_ha"] = await ha.history(settings.ent_soc, now - timedelta(days=10))
    return readings


def _vin(sessions: list[dict] | None = None) -> str | None:
    """Die VIN des Autos: aus den Einstellungen, sonst aus der neuesten Ladung der Ladehistorie."""
    if settings.tesla_vin:
        return settings.tesla_vin
    return next((s["vin"] for s in (db.sessions() if sessions is None else sessions) if s.get("vin")), None)


def _car(sessions: list[dict] | None = None) -> dict:
    return carimage.current(db, None if settings.demo else _vin(sessions), settings.lang)


def _iso(ts: datetime | None) -> str | None:
    return ts.isoformat(timespec="seconds") if ts else None


def _when(iso: str | None) -> str:
    """Eine Abgleichzeit für die Einrichtungsschritte in Ortszeit: "21.11. 08:14" / "Nov 21, 08:14"."""
    if not iso:
        return ""
    try:
        t = datetime.fromisoformat(iso).astimezone(settings.tz)
    except ValueError:
        return ""
    return f"{t:%d.%m. %H:%M}" if settings.lang == "de" else f"{t:%b} {t.day}, {t:%H:%M}"


@app.get("/api/dashboard")
async def dashboard_view():
    """Das Dashboard für Web-App und Handy-App, ohne die ausgeblendeten Bereiche (areas.py)."""
    return areas.apply(await dashboard(), areas.load(db))


async def dashboard():
    """Das vollständige Dashboard; Home-Assistant-Werte und Berichte nutzen es ungefiltert."""
    if settings.demo:
        years = yearpdf.years(demo.demo_sessions(settings, datetime.now(UTC)), settings.tz)
        return {**demo.build_demo(_with_window()), "car": _car(), "look": _look(), "years": years}
    now = datetime.now(UTC)
    live = await _live() if ha.configured else {"available": False, "values": {}, "units": {}}
    meta = {
        "mode": "live",
        "setup": {
            "tesla_configured": settings.tesla_configured,
            "tesla_open_source": settings.tesla_open_source,
            "tesla_connected": tesla.connected,
            "tesla_auth_error": tesla.auth_error,
            "ha_configured": ha.configured,
            "ha_ok": bool(live.get("available")),
            "ha_error": live.get("error"),
            "missing_entities": live.get("missing", []),
            "redirect_uri": settings.tesla_redirect_uri,
            "push_since": db.kv_get("push_since"),
            "entities": sorted(ha.entities()),
            "addon": settings.addon,
            "checks": None,
        },
        "sync": {"last": sync.last_sync, "next": sync.next_sync,
                 "error": sync.last_error, "burst": sync.bursting,
                 "problem": db.kv_get("problem_kind"),
                 "car_stale_since": _iso(car_stale_since(db, now)),
                 "car_stale_alert": car_stale_alert(db, settings, now)},
        "api_calls": db.calls_this_month(),
        "mailbox": inbox.status(),
    }
    sessions = db.sessions()
    car_last = db.last_reading("soc") or db.last_reading("odometer") or db.last_reading("range")
    meta["setup"]["checks"] = checks.report(settings, ha.entities(), live, {
        "tesla_connected": tesla.connected, "tesla_auth_error": tesla.auth_error,
        "last_sync": sync.last_sync, "sync_error": sync.last_error, "sessions": len(sessions),
        "ha_ok": bool(live.get("available")), "ha_error": live.get("error"),
        "when": _when(sync.last_sync), "car_when": _when(car_last[0].isoformat()) if car_last else None},
        hidden=_hidden_hints())
    d = build_dashboard(sessions=sessions, live=live, readings=await _readings(now),
                        settings=_with_window(), meta=meta, now=now)
    # Der Schalter „Ladelimit auch im Auto setzen“ erscheint nur, wenn Home Assistant die Entität hat.
    if (d.get("status") or {}).get("window"):
        d["status"]["window"]["car_available"] = bool(ha.configured and carlimit.entity(db))
        # Der Reise-Knopf braucht dieselbe Entität.
        d["status"]["trip_available"] = d["status"]["window"]["car_available"]
    # Wächter-Modus je Ort: nur anbieten, wenn Home Assistant Schalter und Standort des Autos hat.
    if ha.configured and sentry.entity(db) and sentry.has_location(db):
        opts = sentry.options(settings, db)
        d["sentry_auto"] = {"on": opts["on"], "zones": opts["zones"]}
    d["car"] = _car(sessions)
    d["look"] = _look()
    d["notices"] = True              # die Handy-App kann Mitteilungen selbst zeigen (PUT /api/notices)
    d["years"] = yearpdf.years(sessions, settings.tz)
    return d


# --- Mitteilungen der Handy-App (notices.py) ----------------------------------------------------------
class NoticesIn(BaseModel):
    phone: str = Field(min_length=16, max_length=64)      # zufällige Kennung, die sich die App selbst gibt
    enabled: bool


@app.put("/api/notices")
async def switch_notices(body: NoticesIn):
    """Mitteilungen eines Handys ein- oder ausschalten; beim Einschalten kommt der Schlüssel für den Abruf."""
    if settings.demo:
        raise HTTPException(409, "Not available in demo mode")
    if body.enabled:
        return {"enabled": True, **notices.turn_on(db, body.phone, settings.app_password)}
    notices.turn_off(db, body.phone)
    return {"enabled": False}


@app.get("/api/notices/new")
async def new_notices(request: Request, after: int = Query(0, ge=0, le=2**53)):
    """Was seit ``after`` neu ist. Meldet sich mit dem Schlüssel aus ``PUT /api/notices`` an."""
    kind, _, token = request.headers.get("authorization", "").partition(" ")
    if kind.lower() == "bearer" and notices.known(db, token.strip()[:200], settings.app_password):
        return notices.pull(db, after, charging=_charging_now())
    # Am Kopf erkennt die App, dass wirklich Ladecockpit ablehnt und nicht ein fremdes Gerät unter derselben Adresse.
    return JSONResponse({"detail": "Notices are off for this phone."}, status_code=401, headers={"X-Notices": "off"})


# --- Ladefenster (Untergrenze und Ladelimit, im Winter optional anders) --------------------------------
_WINDOW_KEY = config.WINDOW_KEY


def _with_window():
    """Die Einstellungen mit dem in der App gespeicherten Ladefenster; es geht vor SOC_FLOOR und Co."""
    return config.with_window(settings, db.kv_get(_WINDOW_KEY))


class WindowIn(BaseModel):
    floor: int
    target: int
    floor_winter: int | None = None
    target_winter: int | None = None
    winter_months: str | None = None
    to_car: bool = False


class BudgetIn(BaseModel):
    amount: float | None = None


@app.put("/api/budget")
async def budget_save(body: BudgetIn):
    """Monatsbudget für Ladekosten in der App festlegen; ``amount`` null oder 0 schaltet es ab."""
    try:
        value = budget.clean(body.amount)
    except ValueError as err:
        raise HTTPException(400, str(err)) from err
    budget.save(db, value)
    return {"amount": value}


@app.delete("/api/budget")
async def budget_reset():
    """Zurück zum Wert aus den Einstellungen des Servers (BUDGET_MONTH)."""
    budget.reset(db)
    return {"amount": budget.amount(settings, db)}


@app.post("/api/nearby/refresh")
async def nearby_refresh():
    """Freie Plätze an den Superchargern rund ums Auto jetzt abfragen (weckt das Auto nicht).
    ``result``: ok, asleep (Auto schläft), scope (neu bei Tesla anmelden), wait, off oder failed."""
    _nearby.clear_error()
    result = await _nearby.refresh(datetime.now(UTC), force=True)
    return {"result": result, "nearby": _nearby.view(datetime.now(UTC))}


@app.put("/api/charge-window")
async def charge_window_save(body: WindowIn):
    """Das Ladefenster in der App einstellen. Ohne Winterwerte gilt ein Fenster fürs ganze Jahr.
    Mit ``to_car`` setzt Ladecockpit das Ladelimit der Jahreszeit über Home Assistant auch im Auto;
    ``car`` in der Antwort sagt, was daraus wurde (siehe carlimit.apply), "pending" heißt: das Auto wird noch
    geweckt, gespeichert ist schon."""
    try:
        window = config.clean_window(body.model_dump())
    except ValueError as err:
        raise HTTPException(400, str(err)) from err
    db.kv_set(_WINDOW_KEY, json.dumps(window))
    car = "off"
    if window["to_car"] and not settings.demo:
        car = await _limit.save()
    else:
        _limit.drop()
    return {**window, "car": car, "car_target": _with_window().charge_window(datetime.now(UTC))[1]}


@app.delete("/api/charge-window")
async def charge_window_reset():
    """Zurück zu den Werten aus den Einstellungen des Servers (SOC_FLOOR, SOC_TARGET, …)."""
    db.kv_set(_WINDOW_KEY, "")
    return config.window_values(settings)


# --- Reise-Knopf: Ladelimit 100 % bis nach der Abfahrt (trip.py) -------------------------------------
@app.post("/api/trip")
async def trip_start():
    """Ladelimit im Auto für eine Reise auf 100 % stellen. ``car``: "set", "unchanged" (stand schon so),
    "failed" (Auto nicht erreichbar, Ladecockpit holt es nach) oder "no_entity"."""
    if settings.demo or not ha.configured:
        raise HTTPException(409, "Home Assistant is not configured")
    now = datetime.now(UTC)
    car = await trip.start(settings, db, ha, now)
    if car == "no_entity":
        raise HTTPException(409, "Home Assistant has no charge limit entity")
    watcher.trip_tried = now if car == "failed" else None
    return {"car": car, "trip": trip.view(settings, db, now)}


@app.delete("/api/trip")
async def trip_stop():
    """Reise beenden: das Limit gleich zurückstellen (Ladelimit der Jahreszeit oder das von vorher)."""
    now = datetime.now(UTC)
    back = trip.back_target(settings, db, now, trip.load(db))
    car = await trip.stop(settings, db, ha, now)
    watcher.trip_tried = now if car == "failed" else None
    return {"car": car, "back": back, "trip": trip.view(settings, db, now)}


# --- Wächter-Modus je Ort (an sicheren Zonen aus, sonst an) -------------------------------------------
@app.get("/api/sentry-auto")
async def sentry_auto_get():
    """Einstellung, Zonen von Home Assistant und was zuletzt geschaltet wurde (siehe sentry.py)."""
    zones = await ha.zones() if ha.configured and hasattr(ha, "zones") else []
    return sentry.view(settings, db, zones)


class SentryIn(BaseModel):
    on: bool = False
    zones: list[str] = []


@app.put("/api/sentry-auto")
async def sentry_auto_save(body: SentryIn):
    """Wächter-Modus automatisch schalten ein/aus und die sicheren Zonen. Eingeschaltet wird sofort für den
    aktuellen Ort geschaltet; ``result`` sagt, was daraus wurde (siehe sentry.apply)."""
    try:
        opts = sentry.clean(body.model_dump())
    except ValueError as err:
        raise HTTPException(400, str(err)) from err
    db.kv_set(sentry.SETTINGS_KEY, json.dumps(opts))
    result = "disabled"
    if opts["on"] and not settings.demo:
        result = await sentry.apply(settings, db, ha, datetime.now(UTC), force=True)
        watcher.sentry_fails = 0           # neu gespeichert: die Abstände beginnen von vorn
        watcher.sentry_result(result, datetime.now(UTC))
    return {**sentry.view(settings, db), "result": result}


# --- Bereiche ein- und ausblenden (areas.py) ----------------------------------------------------------
@app.get("/api/areas")
async def areas_get():
    return areas.load(db)


@app.put("/api/areas")
async def areas_save(body: dict):
    """Bereiche ein- oder ausblenden, z. B. ``{"costs": false}``; nicht genannte bleiben an."""
    try:
        chosen = areas.clean(body)
    except ValueError as err:
        raise HTTPException(400, str(err)) from err
    db.kv_set(areas.KEY, json.dumps(chosen))
    return chosen


# --- Design der Web-App -----------------------------------------------------------------------------
LOOKS = ("classic", "dynamic")  # das erste ist der Standard
OLD_LOOKS = {"modern": "dynamic"}  # 0.9–0.10 had "modern" where "dynamic" is now


def _look() -> str:
    """Das Design der Web-App, in der Web-App gewählt und für jedes Gerät gespeichert."""
    look = db.kv_get("ui_look")
    look = OLD_LOOKS.get(look, look)
    return look if look in LOOKS else LOOKS[0]


class LookIn(BaseModel):
    look: str


@app.put("/api/look")
async def look_save(body: LookIn):
    look = OLD_LOOKS.get(body.look, body.look)
    if look not in LOOKS:
        raise HTTPException(400, f"Use one of: {', '.join(LOOKS)}.")
    db.kv_set("ui_look", look)
    return {"look": look}


# --- ausgeblendete Tipps der Einrichtungsprüfung ---------------------------------------------------
_HIDDEN_HINTS_KEY = "hints_hidden"


def _hidden_hints() -> set[str]:
    try:
        saved = json.loads(db.kv_get(_HIDDEN_HINTS_KEY) or "[]")
    except ValueError:
        saved = []
    return {str(x) for x in saved} if isinstance(saved, list) else set()


class HintIn(BaseModel):
    id: str
    hidden: bool = True


@app.put("/api/hint")
async def hint_save(body: HintIn):
    """Einen Tipp der Einrichtungsprüfung ausblenden (oder wieder zeigen). Nur Tipps lassen sich ausblenden:
    Eine halb eingerichtete Funktion bleibt in der Liste, bis sie behoben ist."""
    if settings.demo:
        raise HTTPException(404, "The demo keeps its tips.")
    if body.id not in checks.HINT_IDS:
        raise HTTPException(400, "Unknown tip.")
    hidden = _hidden_hints()
    if body.hidden:
        hidden.add(body.id)
    else:
        hidden.discard(body.id)
    db.kv_set(_HIDDEN_HINTS_KEY, json.dumps(sorted(hidden)))
    return {"hidden": sorted(hidden)}


@app.delete("/api/hints/hidden")
async def hints_show_all():
    """Show every hidden tip again."""
    if settings.demo:
        raise HTTPException(404, "The demo keeps its tips.")
    db.kv_set(_HIDDEN_HINTS_KEY, "[]")
    return {"hidden": []}


# --- operators assigned by hand ------------------------------------------------------------------
_ASSIGNED_KEY = "site_operators"


def _load_assigned_sites() -> dict[str, str]:
    try:
        saved = json.loads(db.kv_get(_ASSIGNED_KEY) or "{}")
    except ValueError:
        saved = {}
    return {str(k): str(v) for k, v in saved.items()} if isinstance(saved, dict) else {}


if not settings.demo:
    networks.set_assigned_sites(_load_assigned_sites())


class OperatorIn(BaseModel):
    site: str
    operator: str | None = None


@app.get("/api/operators")
async def operators_get():
    """Einzelnen Standorten zugeordnete Betreiber und die Namen, die zur Auswahl angeboten werden."""
    return {"assigned": {} if settings.demo else _load_assigned_sites(), "known": networks.known_operators()}


@app.put("/api/operator")
async def operator_save(body: OperatorIn):
    """Einem Standort einen Betreiber zuordnen (alle seine Ladungen, frühere und künftige); ein leerer Betreiber entfernt ihn."""
    if settings.demo:
        raise HTTPException(404, "The demo has no stations of your own to assign.")
    site = " ".join(body.site.split())
    name = " ".join((body.operator or "").split())
    if not site or len(site) > 200 or len(name) > 60:
        raise HTTPException(400, "Name the site and an operator of at most 60 characters.")
    assigned = {k: v for k, v in _load_assigned_sites().items() if k.casefold() != site.casefold()}
    if name:
        assigned[site] = name
    db.kv_set(_ASSIGNED_KEY, json.dumps(assigned, ensure_ascii=False))
    networks.set_assigned_sites(assigned)
    _report_cache.clear()
    return {"site": site, "operator": name or None, "assigned": assigned}


# --- Bild des Autos -------------------------------------------------------------------------------
class CarIn(BaseModel):
    generation: str | None = None
    trim: str | None = None
    paint: str | None = None
    wheel: str | None = None
    view: str | None = None


def _car_response(car: dict) -> dict:
    return {**car, "catalog": carimage.catalog(settings.lang)}


@app.get("/api/car")
async def car_get():
    """Das aktuelle Bild und alles, was sich wählen lässt."""
    return _car_response(_car())


@app.post("/api/car/preview")
async def car_preview(body: CarIn):
    """What a choice would look like – nothing is saved."""
    vin = None if settings.demo else _vin()
    return carimage.describe(carimage.normalize(body.model_dump(), vin), settings.lang, auto=False)


@app.put("/api/car")
async def car_save(body: CarIn):
    vin = None if settings.demo else _vin()
    carimage.save_choice(db, carimage.normalize(body.model_dump(), vin))
    return _car_response(_car())


@app.delete("/api/car")
async def car_reset():
    """Zurück zum Auto, das an der VIN erkannt wurde."""
    carimage.reset_choice(db)
    return _car_response(_car())


@app.get("/api/ha")
async def ha_summary():
    """Flat values for a REST sensor in Home Assistant."""
    d = await dashboard()
    last = d.get("last_charge") or {}
    return {
        "next_charge_date": d["forecast"].get("date_floor"),
        "days_to_next_charge": d["forecast"].get("days_to_floor"),
        "consumption_pct_per_day": d["forecast"].get("rate_pct_day"),
        "month_cost": d["month"].get("cost"),
        "month_kwh": d["month"].get("kwh"),
        "month_price_per_kwh": d["month"].get("avg_price"),
        "month_cost_per_100": d["month"].get("per_100"),
        "last_charge_cost": last.get("cost"),
        "last_charge_price": last.get("price"),
        "last_charge_site": last.get("site"),
        "idle_fees_total": d["totals"].get("idle"),
        "currency": d.get("currency"),
        "tip": next((i["text"] for i in d["insights"] if i["kind"] == "slot"), None),
        "last_sync": d["sync"].get("last"),
    }


# --- sync -------------------------------------------------------------------------------
@app.post("/api/sync")
async def sync_after_charge():
    """Nach dem Ende einer Ladung aufrufen: sucht in kurzen Abständen nach der neuen Rechnung."""
    if settings.demo:
        return {"ok": True, "demo": True}
    sync.trigger_burst()
    return {"ok": True, "mode": "looking for invoice", "minutes": settings.burst_duration_min}


@app.post("/api/sync/now")
async def sync_now():
    if settings.demo:
        return {"ok": True, "demo": True, "new": 0}
    if not tesla.connected:
        raise HTTPException(409, "Not connected to Tesla yet.")
    try:
        new = await asyncio.wait_for(sync.sync_once(), timeout=90)
    except TeslaError as e:
        sync.last_error = str(e)
        raise HTTPException(502, str(e)) from e
    except TimeoutError as e:
        raise HTTPException(504, "Tesla did not answer in time.") from e
    return {"ok": True, "new": new}


# --- invoices ------------------------------------------------------------------------------
async def _invoice_pdf(s: dict) -> Path:
    """Pfad des zwischengespeicherten Rechnungs-PDFs einer Ladung (beim ersten Bedarf von Tesla geholt).
    Eine noch nicht geprüfte Ladung bekommt ihr Netz sofort aus der Rechnung."""
    path = await invoices.pdf_path(tesla, settings.data_dir, s)
    if s.get("invoice_network") is None:
        db.set_invoice_network(s["session_id"], invoices.network_from_pdf(path.read_bytes()))
    return path


def _pdf_name(s: dict) -> str:
    kind = s.get("provider") or ("multipass" if s.get("network") == networks.MULTIPASS else "supercharger")
    site = re.sub(r"[^A-Za-z0-9]+", "-", (s.get("site") or kind)).strip("-")[:40]
    return f"{kind}-{(s.get('start_ts') or '')[:10]}-{site}-{s['session_id']}.pdf"


@app.get("/api/session/{session_id}/curve")
async def session_curve(session_id: str):
    """Ladekurve einer Ladung: Leistung und Akkustand über die Zeit (aus eigenen Messwerten oder HA)."""
    if settings.demo:
        for s in demo.demo_sessions(settings, datetime.now(UTC)):
            if s["session_id"] == session_id:
                return curve.demo(s)
        raise HTTPException(404, "No such session.")
    s = db.session(session_id)
    if not s:
        raise HTTPException(404, "No such session.")
    span = curve.window(s)
    if span is None:
        return curve.build(s, [], [])
    lo, hi = span
    soc = db.readings_since("soc", lo - timedelta(minutes=20))
    result = curve.build(s, db.readings_since(curve.KEY, lo), soc)
    if not result["points"] and settings.ent_charge_power and ha.configured \
            and datetime.now(UTC) - lo < timedelta(days=12):
        history = curve.guess_kw(await ha.history(settings.ent_charge_power, lo, hi))
        result = curve.build(s, history, soc, source="ha")
    return result


async def _invoice_source(session_id: str) -> tuple[Path, str]:
    """Zwischengespeichertes Rechnungs-PDF einer Ladung und sein Download-Name; HTTP-Fehler, wenn es keines gibt."""
    if settings.demo:
        raise HTTPException(404, "The demo has no real invoices.")
    s = db.session(session_id)
    if not s or not s["invoices"]:
        raise HTTPException(404, "No invoice for this session (yet).")
    try:
        return await _invoice_pdf(s), _pdf_name(s)
    except TeslaError as e:
        raise HTTPException(502, str(e)) from e


@app.get("/api/invoice/{session_id}")
async def invoice(session_id: str):
    path, name = await _invoice_source(session_id)
    return FileResponse(path, media_type="application/pdf", filename=name)


# --- PDF-Ansicht: Seiten als Bilder (die Home-Assistant-App hat keinen PDF-Betrachter) -----------
def _page_response(data: bytes, page: int, cache_path: Path | None = None) -> Response:
    if cache_path is not None and cache_path.exists():
        png = cache_path.read_bytes()
    else:
        try:
            png = pdfview.page_png(data, page)
        except IndexError as e:
            raise HTTPException(404, "No such page.") from e
        if cache_path is not None:
            cache_path.write_bytes(png)
    # Rechnungen ändern sich nie, der Monatsbericht schon; nur Rechnungsseiten dürfen zwischengespeichert werden.
    cache = "private, max-age=86400" if cache_path is not None else "no-store"
    return Response(png, media_type="image/png", headers={"Cache-Control": cache})


@app.get("/api/invoice/{session_id}/pages")
async def invoice_pages(session_id: str):
    path, name = await _invoice_source(session_id)
    return {"pages": pdfview.page_count(path.read_bytes()), "name": name}


@app.get("/api/invoice/{session_id}/page/{page}.png")
async def invoice_page(session_id: str, page: int):
    path, _ = await _invoice_source(session_id)
    return _page_response(path.read_bytes(), page, path.with_name(f"{path.stem}.p{page}.png"))


@app.get("/api/invoices/{month}.zip")
async def invoices_zip(month: str):
    """Alle Rechnungen eines Monats (JJJJ-MM, Ortszeit) als ZIP-Datei."""
    if not re.fullmatch(r"\d{4}-\d{2}", month):
        raise HTTPException(400, "Use the format YYYY-MM.")
    if settings.demo:
        raise HTTPException(404, "The demo has no real invoices.")
    chosen = [s for s in db.sessions() if s.get("invoices") and s.get("start_ts")
              and datetime.fromisoformat(s["start_ts"]).astimezone(settings.tz).strftime("%Y-%m") == month]
    if not chosen:
        raise HTTPException(404, "No invoices in this month.")
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as zf:
        for s in chosen:
            try:
                zf.write(await _invoice_pdf(s), _pdf_name(s))
            except TeslaError as e:
                raise HTTPException(502, str(e)) from e
    return Response(buffer.getvalue(), media_type="application/zip",
                    headers={"Content-Disposition": f'attachment; filename="supercharger-{month}.zip"'})


@app.get("/api/report/{month}.pdf")
async def month_report_pdf(month: str):
    """Deckblatt mit allen Ladungen eines Monats (netto, MwSt., brutto, Gutschriften) plus Teslas Rechnungen."""
    data, name = await _month_report(month)
    return Response(data, media_type="application/pdf", headers={"Content-Disposition": f'attachment; filename="{name}"'})


# Die PDF-Ansicht fragt nach der Seitenzahl und dann nach jeder Seite; den Bericht für diese kurze
# Zeit behalten, statt ihn je Seite neu zu bauen.
_report_cache: dict[str, tuple[float, bytes, str]] = {}
_REPORT_TTL = 300


async def _month_report_cached(month: str) -> tuple[bytes, str]:
    now = time.monotonic()
    for key in [k for k, v in _report_cache.items() if now - v[0] > _REPORT_TTL]:
        del _report_cache[key]
    if month not in _report_cache:
        data, name = await _month_report(month)
        _report_cache[month] = (now, data, name)
    _, data, name = _report_cache[month]
    return data, name


@app.get("/api/report/{month}/pages")
async def month_report_pages(month: str):
    _report_cache.pop(month, None)  # das Öffnen der Ansicht zeigt immer die aktuellen Zahlen
    data, name = await _month_report_cached(month)
    return {"pages": pdfview.page_count(data), "name": name}


@app.get("/api/report/{month}/page/{page}.png")
async def month_report_page(month: str, page: int):
    data, _ = await _month_report_cached(month)
    return _page_response(data, page)


async def _month_report(month: str) -> tuple[bytes, str]:
    if not re.fullmatch(r"\d{4}-\d{2}", month):
        raise HTTPException(400, "Use the format YYYY-MM.")
    now = datetime.now(UTC)
    sessions = demo.demo_sessions(settings, now) if settings.demo else db.sessions()
    chosen = sorted((s for s in sessions if s.get("start_ts") and s.get("total") is not None
                     and datetime.fromisoformat(s["start_ts"]).astimezone(settings.tz).strftime("%Y-%m") == month),
                    key=lambda s: s["start_ts"])
    stations.describe(sessions)  # benennt auch in `chosen` die Betreiber der MultiPass-Stationen
    d = await dashboard()
    entry = next((m for m in d.get("monthly") or [] if m["key"] == month), {})
    if not chosen and not entry.get("home_kwh"):
        raise HTTPException(404, "No sessions in this month.")
    home = {"kwh": entry.get("home_kwh"), "cost": entry.get("home_cost")} if entry.get("home_kwh") else None
    cover = monthpdf.cover(month, chosen, lang=settings.lang, tz=settings.tz, currency=d.get("currency") or "EUR",
                           home=home, distance=entry.get("distance"), unit=d.get("distance_unit") or "km",
                           per_100=entry.get("per_100"), kwh_per_100=entry.get("kwh_per_100"), now=now)
    pdfs = []
    if not settings.demo:
        for s in chosen:
            if s.get("invoices"):
                try:
                    pdfs.append((await _invoice_pdf(s)).read_bytes())
                except TeslaError as e:
                    raise HTTPException(502, str(e)) from e
    name = f"ladekosten-{month}.pdf" if settings.lang == "de" else f"charging-{month}.pdf"
    return monthpdf.merge(cover, pdfs), name


# --- Jahresübersicht: eine Seite mit einer Zeile je Monat ------------------------------------------
async def _year_report(year: int) -> tuple[bytes, str]:
    if not 2000 <= year <= 2100:
        raise HTTPException(400, "Use a four-digit year.")
    now = datetime.now(UTC)
    sessions = demo.demo_sessions(settings, now) if settings.demo else db.sessions()
    if not any(yearpdf.in_year(s, year, settings.tz) for s in sessions):
        raise HTTPException(404, "No sessions in this year.")
    start = datetime(year, 1, 1, tzinfo=settings.tz)
    end = datetime(year + 1, 1, 1, tzinfo=settings.tz)
    if settings.demo:
        readings = demo.demo_readings(settings, sessions, now)
        odometer, home_steps, unit = readings["odometer"], readings["home"], "km"
    else:
        # Etwas vor dem Jahr mitnehmen: Gibt es Stände davor, war der Kilometerstand das ganze Jahr da.
        odometer = db.readings_since("odometer", start - timedelta(days=30))
        home_steps = _home(start)
        live = await _live() if ha.configured else {}
        unit = analytics.distance_unit(live.get("units") or {})
    home = analytics._home_sum(home_steps, start, end)
    currency = next((s["currency"] for s in sessions if s.get("currency")), "EUR")
    data = yearpdf.cover(year, sessions, lang=settings.lang, tz=settings.tz, currency=currency,
                         home=home if home.get("kwh") else None, odometer=odometer, home_steps=home_steps,
                         unit=unit, now=now)
    return data, (f"ladekosten-{year}.pdf" if settings.lang == "de" else f"charging-{year}.pdf")


@app.get("/api/year/{year}.pdf")
async def year_report_pdf(year: int):
    """Ladekosten eines Jahres: Ladungen, kWh, netto, MwSt., brutto und Gutschriften je Monat, mit
    Kilometerstand auch die Strecke und die Kosten pro 100 km."""
    data, name = await _year_report(year)
    return Response(data, media_type="application/pdf", headers={"Content-Disposition": f'attachment; filename="{name}"'})


@app.get("/api/year/{year}/pages")
async def year_report_pages(year: int):
    data, name = await _year_report(year)
    return {"pages": pdfview.page_count(data), "name": name}


@app.get("/api/year/{year}/page/{page}.png")
async def year_report_page(year: int, page: int):
    data, _ = await _year_report(year)
    return _page_response(data, page)


# --- backup and restore -------------------------------------------------------------------------
@app.get("/api/backup.zip")
async def backup_download():
    """Ladehistorie, Messwerte und zwischengespeicherte Rechnungen in einer Datei – ohne die Tesla-Anmeldung."""
    if settings.demo:
        raise HTTPException(404, "The demo has nothing to back up.")
    handle, path = tempfile.mkstemp(prefix="ladecockpit-backup-", suffix=".zip")
    target = Path(path)
    try:
        os.close(handle)
        await asyncio.to_thread(backup.create, db, settings.data_dir, __version__, target)
    except Exception:
        target.unlink(missing_ok=True)
        raise
    name = f"ladecockpit-backup-{datetime.now(settings.tz):%Y-%m-%d}.zip"
    return FileResponse(target, media_type="application/zip", filename=name,
                        headers={"Cache-Control": "no-store"},
                        background=BackgroundTask(target.unlink, missing_ok=True))


@app.post("/api/restore")
async def backup_restore(request: Request):
    """Die Ladehistorie durch eine Sicherung ersetzen. Der Inhalt der Anfrage ist die ZIP-Datei selbst."""
    if settings.demo:
        raise HTTPException(400, "The demo cannot restore a backup.")
    # Ein einfaches seitenübergreifendes Formular kann diesen Content-Type nicht senden, eine andere Website also nicht hierher posten.
    if request.headers.get("content-type", "").split(";")[0].strip().lower() != "application/zip":
        raise HTTPException(415, "Send the backup as application/zip.")
    handle, path = tempfile.mkstemp(prefix="ladecockpit-restore-", suffix=".zip")
    source = Path(path)
    try:
        size = 0
        with open(handle, "wb") as out:
            async for chunk in request.stream():
                size += len(chunk)
                if size > backup.MAX_UPLOAD:
                    raise HTTPException(413, "The backup is too large.")
                out.write(chunk)
        try:
            result = await asyncio.to_thread(backup.restore, db, settings.data_dir, source)
        except backup.BackupError as e:
            raise HTTPException(400, str(e)) from e
    finally:
        source.unlink(missing_ok=True)
    sync.last_sync = db.kv_get("last_sync")
    networks.set_assigned_sites(_load_assigned_sites())
    _report_cache.clear()
    log.info("Backup restored: %s sessions, %s invoices", result["sessions"], result["invoices"])
    return {"ok": True, **result}


async def _after_import(new: list[dict]) -> None:
    _report_cache.clear()
    if new and getattr(sync, "bursting", False) and mailbox.ended_recently(new):
        sync.burst_until = 0.0
    try:
        await sync.push_pending()
    except Exception:
        log.exception("Could not send imported sessions to Home Assistant")


@app.post("/api/import/invoice")
async def import_invoice(request: Request):
    if settings.demo:
        raise HTTPException(400, "The demo cannot import invoices.")
    if request.headers.get("content-type", "").split(";")[0].strip().lower() != "application/pdf":
        raise HTTPException(415, "Send the invoice as application/pdf.")
    data = bytearray()
    async for chunk in request.stream():
        data.extend(chunk)
        if len(data) > providers.MAX_UPLOAD:
            raise HTTPException(413, "The file is too large for an invoice.")
    try:
        session, is_new = await asyncio.to_thread(
            providers.import_pdf, db, settings.data_dir, bytes(data), settings.tz, db.kv_get("push_since")
        )
    except providers.InvoiceError as exc:
        raise HTTPException(400, str(exc)) from exc
    await _after_import([session] if is_new else [])
    return {"ok": True, "new": is_new, "session_id": session["session_id"], "provider": networks.provider_name(session["provider"]), "site": session["site"], "start": session["start_ts"], "kwh": session["kwh"], "total": session["total"], "currency": session["currency"]}


@app.get("/api/export.csv")
async def export_csv():
    sessions = demo.demo_sessions(settings, datetime.now(UTC)) if settings.demo else db.sessions()
    return Response(sessions_csv(sessions, settings), media_type="text/csv; charset=utf-8",
                    headers={"Content-Disposition": 'attachment; filename="ladecockpit-sessions.csv"'})


@app.get("/api/logbook/{period}.csv")
async def logbook_csv(period: str):
    """Fahrtenbuch eines Jahres (JJJJ) oder Monats (JJJJ-MM) aus dem Kilometerstand."""
    span = logbook.bounds(period, settings.tz)
    if span is None:
        raise HTTPException(400, "Use the format YYYY or YYYY-MM.")
    start, end = span
    if settings.demo:
        odo = demo.demo_readings(settings, demo.demo_sessions(settings, datetime.now(UTC)), datetime.now(UTC))["odometer"]
        shift = []
        unit = "km"
    else:
        odo = db.readings_since("odometer", start.astimezone(UTC) - timedelta(days=1))
        shift = db.readings_since("st_shift", start.astimezone(UTC) - timedelta(days=1))
        unit = analytics.distance_unit((await _live()).get("units", {}))
    rows = logbook.entries([p for p in odo if p[0] < end + timedelta(days=1)], start, end,
                           [p for p in shift if p[0] < end + timedelta(days=1)])
    name = f"ladecockpit-{'fahrtenbuch' if settings.lang == 'de' else 'logbook'}-{period}.csv"
    return Response(logbook.csv_text(rows, settings.lang, settings.tz, unit), media_type="text/csv; charset=utf-8",
                    headers={"Content-Disposition": f'attachment; filename="{name}"'})


# --- installierbare Web-App (Symbol auf dem Startbildschirm) ----------------------------------
@app.get("/manifest.webmanifest", include_in_schema=False)
async def manifest():
    return JSONResponse({
        "name": "Ladecockpit", "short_name": "Ladecockpit", "start_url": ".", "scope": ".",
        "display": "standalone", "background_color": "#000000", "theme_color": "#000000",
        "icons": [{"src": "icon-192.png", "sizes": "192x192", "type": "image/png"},
                  {"src": "icon-512.png", "sizes": "512x512", "type": "image/png", "purpose": "any maskable"}],
    }, media_type="application/manifest+json")


FONTS = ("geist-latin.woff2", "geist-latin-ext.woff2",   # both looks
         "saira-latin.woff2", "saira-latin-ext.woff2")    # Ziffern des dynamischen Designs


@app.get("/fonts/{name}", include_in_schema=False)
async def font(name: str):
    """Die Schriften der Web-App (Geist, Saira – SIL Open Font License, siehe
    static/fonts/OFL-*.txt), hier ausgeliefert, damit die Seite keinen fremden Schriftdienst braucht.
    Ein Browser lädt nur die Dateien des genutzten Designs."""
    if name not in FONTS:
        raise HTTPException(404)
    return FileResponse(STATIC / "fonts" / name, media_type="font/woff2",
                        headers={"Cache-Control": "max-age=604800"})


@app.get("/icon-{size}.png", include_in_schema=False)
async def icon(size: int):
    if size not in (192, 512):
        raise HTTPException(404)
    return FileResponse(STATIC / f"icon-{size}.png", media_type="image/png",
                        headers={"Cache-Control": "max-age=86400"})


# --- Tesla connection -------------------------------------------------------------------------
def _start_login() -> str:
    """Neue Anmeldung bei Tesla beginnen; liefert die Adresse der Tesla-Anmeldeseite."""
    if not settings.tesla_configured:
        raise HTTPException(400, "TESLA_CLIENT_ID is missing.")
    state = secrets.token_urlsafe(16)
    db.kv_set("oauth_state", state)
    verifier = None
    if settings.tesla_open_source:
        # Kein Client-Secret: Die Anmeldung ist stattdessen an diesen Verifier gebunden (PKCE).
        verifier = secrets.token_urlsafe(64)
        db.kv_set("oauth_verifier", verifier)
    else:
        db.kv_del("oauth_verifier")
    return tesla.authorize_url(state, verifier)


@app.get("/auth/login", include_in_schema=False)
async def auth_login():
    return RedirectResponse(_start_login())


@app.post("/auth/start")
async def auth_start():
    """Für die Handy-App: dieselbe Anmeldung wie /auth/login, aber als JSON. Die App öffnet die Adresse selbst
    im Browser (der kennt das App-Passwort nicht) und schickt die Weiterleitung danach an /auth/code."""
    return {"url": _start_login(), "redirect_uri": settings.tesla_redirect_uri}


@app.get("/auth/callback", include_in_schema=False)
async def auth_callback(code: str = "", state: str = "", error: str = ""):
    if error:
        return RedirectResponse(f"/?error={error}")
    if not code or state != db.kv_get("oauth_state"):
        raise HTTPException(400, "Invalid response from Tesla (state mismatch). Please connect again.")
    await _finish_login(code)
    return RedirectResponse("/?connected=1")


class CodeIn(BaseModel):
    value: str


@app.post("/auth/code")
async def auth_code(body: CodeIn):
    """Landet die Weiterleitung nicht hier: die ganze Adresse oder nur den Code einfügen."""
    value = body.value.strip()
    code = value
    if "code=" in value:
        query = urlparse(value).query or value.split("?", 1)[-1]
        code = (parse_qs(query).get("code") or [""])[0]
    if not code:
        log.warning("Tesla sign-in: no code in the pasted text")
        raise HTTPException(400, "No code found.")
    await _finish_login(code)
    return {"ok": True}


async def _finish_login(code: str) -> None:
    verifier = db.kv_get("oauth_verifier") if settings.tesla_open_source else None
    if settings.tesla_open_source and not verifier:
        raise HTTPException(400, "This sign-in was not started here. Please connect to Tesla again.")
    try:
        await tesla.exchange_code(code, verifier)
    except TeslaError as e:
        # Ohne den Grund im Log bleibt eine gescheiterte Anmeldung aus der Handy-App ein Rätsel.
        log.warning("Tesla sign-in failed: %s", e)
        raise HTTPException(400, str(e)) from e
    db.kv_del("oauth_state", "oauth_verifier")
    _nearby.clear_error()
    sync.wake()


@app.post("/auth/logout")
async def auth_logout():
    tesla.disconnect()
    return {"ok": True}


# --- troubleshooting ----------------------------------------------------------------------------
@app.get("/api/debug/raw")
async def debug_raw():
    """Letzte Rohantwort der Tesla-Ladehistorie (zum Prüfen der Feldnamen)."""
    return JSONResponse(tesla.last_raw if tesla.last_raw is not None else {"note": "No sync has run yet."})
