"""Einstellungen – aus Umgebungsvariablen (siehe .env.example) oder aus den Optionen
der Home-Assistant-App (/data/options.json), wenn sie als HA-App läuft."""
from __future__ import annotations

import json
import os
from dataclasses import dataclass, replace
from pathlib import Path
from zoneinfo import ZoneInfo

FLEET_BASE = {
    "eu": "https://fleet-api.prd.eu.vn.cloud.tesla.com",
    "na": "https://fleet-api.prd.na.vn.cloud.tesla.com",
}
AUTH_AUTHORIZE_URL = "https://auth.tesla.com/oauth2/v3/authorize"
AUTH_TOKEN_URL = "https://fleet-auth.prd.vn.cloud.tesla.com/oauth2/v3/token"
# Tesla-„Open Source Apps“ haben kein Client-Secret und melden sich an diesem Endpunkt mit PKCE an.
AUTH_TOKEN_URL_OPEN_SOURCE = "https://auth.tesla.com/oauth2/v3/token"

# Nur, was gebraucht wird: Anmeldung, Refresh-Token und die Ladehistorie samt Rechnungen (mit NEARBY_SITES
# dazu die Fahrzeugdaten für freie Plätze in der Nähe).
# Tesla fasst Ladehistorie und Ladebefehle im selben Scope zusammen.
# Bei Tesla ruft Ladecockpit nur lesende Endpunkte auf (siehe tesla.py) – es gibt keinen Code für Tesla-Befehle.
# Die Ausnahmen vom Nur-Lesen laufen über Home Assistant und sind standardmäßig aus: carlimit.py, sentry.py.
SCOPES = "openid offline_access vehicle_charging_cmds"
# Freie Plätze an Superchargern in der Nähe (nearby.py) brauchen zusätzlich die Fahrzeugdaten; nur lesend.
SCOPE_NEARBY = "vehicle_device_data"

DEFAULT_LOCALES = {"de": "de-DE", "en": "en-US"}

ADDON_OPTIONS_PATH = Path(os.environ.get("ADDON_OPTIONS_PATH", "/data/options.json"))

# Optionsname der Home-Assistant-App → Umgebungsvariable
ADDON_OPTION_MAP = {
    "language": "APP_LANG",
    "locale": "APP_LOCALE",
    "mobile_app_password": "APP_PASSWORD",
    "tesla_client_id": "TESLA_CLIENT_ID",
    "tesla_client_secret": "TESLA_CLIENT_SECRET",
    "tesla_redirect_uri": "TESLA_REDIRECT_URI",
    "tesla_region": "TESLA_REGION",
    "tesla_vin": "TESLA_VIN",
    "entity_battery": "HA_ENT_SOC",
    "entity_range": "HA_ENT_RANGE",
    "entity_odometer": "HA_ENT_ODOMETER",
    "entity_charging": "HA_ENT_CHARGING",
    "charging_state": "HA_CHARGING_STATE",
    "entity_charge_power": "HA_ENT_CHARGE_POWER",
    "entity_time_to_full": "HA_ENT_TIME_TO_FULL",
    "entity_cost_total": "HA_ENT_COST_TOTAL",
    "entity_kwh_total": "HA_ENT_KWH_TOTAL",
    "entity_reference_price": "HA_ENT_REFERENCE_PRICE",
    "reference_price": "REFERENCE_PRICE",
    "entity_fuel_month": "HA_ENT_FUEL_MONTH",
    "fuel_label": "FUEL_LABEL",
    "fuel_consumption": "FUEL_CONSUMPTION",
    "entity_fuel_consumption": "HA_ENT_FUEL_CONSUMPTION",
    "fuel_price": "FUEL_PRICE",
    "entity_fuel_price": "HA_ENT_FUEL_PRICE",
    "entity_fuel_cost_total": "HA_ENT_FUEL_COST_TOTAL",
    "entity_fuel_litres_total": "HA_ENT_FUEL_LITRES_TOTAL",
    "fuel_price_daily": "FUEL_PRICE_DAILY",
    "month_report": "MONTH_REPORT",
    "standby_alert": "STANDBY_ALERT_PCT",
    "unplug_notify": "UNPLUG_NOTIFY",
    "low_notify": "LOW_NOTIFY",
    "low_margin": "LOW_MARGIN",
    "tomorrow_notify": "TOMORROW_NOTIFY",
    "tomorrow_hour": "TOMORROW_HOUR",
    "entity_weather": "HA_ENT_WEATHER",
    "entity_calendar": "HA_ENT_CALENDAR",
    "calendar_days": "CALENDAR_DAYS",
    "calendar_notify": "CALENDAR_NOTIFY",
    "year_notify": "YEAR_NOTIFY",
    "budget_month": "BUDGET_MONTH",
    "budget_notify": "BUDGET_NOTIFY",
    "nearby_sites": "NEARBY_SITES",
    "car_offline_alert_hours": "CAR_OFFLINE_ALERT_H",
    "charge_refresh_seconds": "CHARGE_REFRESH_SECONDS",
    "multipass_min_price": "MULTIPASS_MIN_PRICE",
    "operator_lookup": "OPERATOR_LOOKUP",
    "map_lookup": "MAP_LOOKUP",
    "site_operators": "SITE_OPERATORS",
    "entity_outside_temp": "HA_ENT_OUTSIDE_TEMP",
    "entity_home_energy": "HA_ENT_HOME_ENERGY",
    "home_price": "HOME_PRICE",
    "entity_home_price": "HA_ENT_HOME_PRICE",
    "soc_floor": "SOC_FLOOR",
    "soc_target": "SOC_TARGET",
    "soc_floor_winter": "SOC_FLOOR_WINTER",
    "soc_target_winter": "SOC_TARGET_WINTER",
    "winter_months": "WINTER_MONTHS",
    "soc_target_to_car": "SOC_TARGET_TO_CAR",
    "notify_problems": "NOTIFY_PROBLEMS",
    "publish_entities": "PUBLISH_ENTITIES",
    "sync_interval_hours": "SYNC_INTERVAL_H",
    "api_budget_requests": "API_BUDGET_REQUESTS",
    "imap_host": "IMAP_HOST",
    "imap_port": "IMAP_PORT",
    "imap_user": "IMAP_USER",
    "imap_password": "IMAP_PASSWORD",
    "imap_folder": "IMAP_FOLDER",
    "mailbox_interval_min": "MAILBOX_INTERVAL_MIN",
    "mailbox_days": "MAILBOX_DAYS",
}


def _refresh_seconds(value: int) -> int:
    """0 oder weniger schaltet ab, sonst mindestens jede Minute (jede Abfrage kostet bei Tesla)."""
    return 0 if value <= 0 else max(60, value)


def addon_overlay() -> dict[str, str]:
    """Beim Lauf als Home-Assistant-App: ihre Optionen auf die Einstellungen abbilden."""
    token = os.environ.get("SUPERVISOR_TOKEN")
    if not token or not ADDON_OPTIONS_PATH.exists():
        return {}
    try:
        options = json.loads(ADDON_OPTIONS_PATH.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    env = {"HA_URL": "http://supervisor/core", "HA_TOKEN": token,
           "DATA_DIR": str(ADDON_OPTIONS_PATH.parent), "ADDON": "1"}
    for key, var in ADDON_OPTION_MAP.items():
        value = options.get(key)
        if value is None or value == "":
            continue
        if isinstance(value, bool):
            value = "1" if value else "0"
        env[var] = str(value)
    return env


_OVERLAY: dict[str, str] = {}


def _env(name: str, default: str = "") -> str:
    value = _OVERLAY.get(name)
    if value is None:
        value = os.environ.get(name)
    if value is None or value.strip() == "":
        return default
    return value.strip()


def _bool(name: str, default: bool) -> bool:
    raw = _env(name).lower()
    if raw == "":
        return default
    return raw in ("1", "true", "yes", "on")


def _float(name: str, default: float | None) -> float | None:
    raw = _env(name)
    if raw == "":
        return default
    try:
        return float(raw.replace(",", "."))
    except ValueError:
        return default


def _int(name: str, default: int) -> int:
    try:
        return int(float(_env(name, str(default))))
    except ValueError:
        return default


def _opt_int(name: str) -> int | None:
    raw = _env(name)
    if raw == "":
        return None
    try:
        return int(float(raw.replace(",", ".")))
    except ValueError:
        return None


def parse_months(text: str) -> frozenset[int]:
    """Monate aus "11-3" (November bis März, über den Jahreswechsel), "12,1,2" oder "11-12,1-3".
    Unlesbares ergibt eine leere Menge."""
    months: set[int] = set()
    for part in (text or "").replace(";", ",").split(","):
        a, sep, b = part.strip().partition("-")
        try:
            start = int(a)
            end = int(b) if sep else start
        except ValueError:
            continue
        if not (1 <= start <= 12 and 1 <= end <= 12):
            continue
        m = start
        while True:
            months.add(m)
            if m == end:
                break
            m = m % 12 + 1
    return frozenset(months)


@dataclass(frozen=True)
class Settings:
    data_dir: Path
    tz: ZoneInfo
    lang: str
    locale: str
    # Tesla
    tesla_client_id: str
    tesla_client_secret: str
    tesla_redirect_uri: str
    tesla_region: str
    tesla_vin: str
    # Home Assistant (all entities optional)
    ha_url: str
    ha_token: str
    ha_event: str
    ha_poll_seconds: int
    # Beim Schnellladen die Tesla-Integration in HA so oft zum Abfragen anstoßen (0 = aus)
    charge_refresh_seconds: int
    ent_soc: str
    ent_range: str
    ent_odometer: str
    ent_charging: str
    charging_value: str
    # Beim Laden (optional): Ladeleistung und Zeit bis zum Erreichen des Ladelimits
    ent_charge_power: str
    ent_time_to_full: str
    ent_cost_total: str
    ent_kwh_total: str
    ent_reference_price: str
    reference_price: float | None
    ent_fuel_month: str
    fuel_label: str
    # Vergleich mit einem Verbrenner (beides optional: Entität geht vor festem Wert)
    fuel_consumption: float | None
    ent_fuel_consumption: str
    fuel_price: float | None
    ent_fuel_price: str
    # Was du wirklich bezahlt hast: zwei Summen, die beim Tanken wachsen (Geld und Liter). Sie gehen
    # vor dem Spritpreis oben.
    ent_fuel_cost_total: str
    ent_fuel_litres_total: str
    # Die Strecke jedes Tages zum Tagesdurchschnitt der Spritpreis-Entität bewerten (statt zum
    # bezahlten Preis).
    fuel_price_daily: bool
    ent_outside_temp: str
    # Laden zu Hause: ein Energiezähler der Wallbox (kWh, steigend) und der Strompreis
    ent_home_energy: str
    home_price: float | None
    ent_home_price: str
    # Behaviour
    soc_floor: int
    soc_target: int
    sync_interval_h: float
    burst_interval_min: float
    burst_duration_min: float
    push_max_age_h: float
    api_budget: int
    app_password: str
    require_password: bool
    force_demo: bool
    addon: bool
    notify_problems: bool
    publish_entities: bool
    month_report: bool
    standby_alert_pct: float
    # Beim Schnellladen melden, ab wann sich Weiterladen kaum noch lohnt (siehe unplug.py)
    unplug_notify: bool = True
    # Melden, wenn der Akku unter Untergrenze + low_margin fällt (lowbattery.py)
    low_notify: bool = True
    low_margin: int = 5
    # Abends melden, wenn der Akku morgen voraussichtlich unter die Untergrenze fällt (tomorrow.py)
    tomorrow_notify: bool = True
    tomorrow_hour: int = 20
    ent_weather: str = ""
    # Ladeplan aus Terminen in Kalendern von Home Assistant (calendarplan.py); leer = aus
    ent_calendar: str = ""
    calendar_days: int = 7
    calendar_notify: bool = True
    # Am 31. Dezember der Jahresrückblick als Benachrichtigung (yearreview.py)
    year_notify: bool = True
    # Monatsbudget für Ladekosten (budget.py); 0 = aus, in der App einstellbar
    budget_month: float = 0.0
    budget_notify: bool = True
    # Freie Plätze an Superchargern in der Nähe, unterwegs von Tesla (nearby.py)
    nearby_sites: bool = True
    # MultiPass price rule (EUR/kWh; 0 = off), see networks.classify
    multipass_min_price: float = 0.50
    # Betreiber deutscher MultiPass-Stationen im Register der Bundesnetzagentur nachschlagen
    operator_lookup: bool = True
    # OpenStreetMap nach dem Betreiber einer Station fragen, die das Register nicht hat (ganz Europa)
    map_lookup: bool = True
    # Von Hand zugeordnete Betreiber: "Text in Standortname oder Adresse=Betreiber; …", siehe networks.configure
    site_operators: str = ""
    # Zustände fürs Aufteilen des Standverlusts, falls die automatische Suche sie nicht findet:
    # "sentry=switch.x; awake=binary_sensor.y" (Schlüssel siehe drain.STATES)
    drain_entities: str = ""
    imap_host: str = ""
    imap_port: int = 993
    imap_user: str = ""
    imap_password: str = ""
    imap_folder: str = "INBOX"
    mailbox_interval_min: float = 30
    mailbox_days: int = 120
    # Ladefenster im Winter (None = wie das ganze Jahr: soc_floor/soc_target) und welche Monate Winter sind
    soc_floor_winter: int | None = None
    soc_target_winter: int | None = None
    winter_months: str = "11-3"
    # Das Ladelimit des Fensters über Home Assistant auch im Auto setzen (beim Ändern und beim Jahreszeitwechsel)
    limit_to_car: bool = False
    # Meldet sich das Auto nicht (Tiefgarage ohne Empfang), ist das erst nach so vielen Stunden ein Problem
    # mit Benachrichtigung; bis dahin zeigt Ladecockpit ruhig den letzten Stand. 0 = nie melden.
    car_offline_alert_h: float = 24.0
    # Wächter-Modus je Ort über Home Assistant schalten: an sicheren Orten (Zonen von HA) aus, sonst an.
    # In der App einstellbar (sentry.py); die Variablen sind nur der Startwert.
    sentry_auto: bool = False
    sentry_safe_zones: str = "home"
    # Nur für die Entwicklung: die App auf einen Mock-Server zeigen lassen
    api_base_override: str = ""
    token_url_override: str = ""

    @property
    def drain_overrides(self) -> dict[str, str]:
        out = {}
        for part in self.drain_entities.replace(",", ";").split(";"):
            key, _, entity = part.partition("=")
            if key.strip() and entity.strip():
                out[key.strip()] = entity.strip()
        return out

    @property
    def seasonal(self) -> bool:
        """Ein eigenes Ladefenster für den Winter ist eingestellt."""
        return (self.soc_floor_winter is not None or self.soc_target_winter is not None) \
            and bool(parse_months(self.winter_months))

    def charge_window(self, when) -> tuple[int, int, str | None]:
        """Untergrenze, Ladelimit und Jahreszeit ("winter"/"summer", ohne Wintereinstellung None)
        für einen Zeitpunkt in der Zeitzone der Einstellungen."""
        if not self.seasonal:
            return self.soc_floor, self.soc_target, None
        if when.astimezone(self.tz).month in parse_months(self.winter_months):
            floor = self.soc_floor_winter if self.soc_floor_winter is not None else self.soc_floor
            target = self.soc_target_winter if self.soc_target_winter is not None else self.soc_target
            return floor, target, "winter"
        return self.soc_floor, self.soc_target, "summer"

    @property
    def fleet_base(self) -> str:
        return self.api_base_override or FLEET_BASE.get(self.tesla_region, FLEET_BASE["eu"])

    @property
    def token_url(self) -> str:
        if self.token_url_override:
            return self.token_url_override
        return AUTH_TOKEN_URL_OPEN_SOURCE if self.tesla_open_source else AUTH_TOKEN_URL

    @property
    def tesla_configured(self) -> bool:
        return bool(self.tesla_client_id)

    @property
    def tesla_open_source(self) -> bool:
        """Eine Client-ID ohne Secret: eine Tesla-„Open Source App“, angemeldet mit PKCE."""
        return bool(self.tesla_client_id and not self.tesla_client_secret)

    @property
    def ha_configured(self) -> bool:
        return bool(self.ha_url and self.ha_token)

    @property
    def demo(self) -> bool:
        return self.force_demo or not (self.tesla_configured or self.ha_configured)


WINDOW_KEY = "charge_window"   # das in der App gespeicherte Ladefenster in der Datenbank (kv)


def window_values(settings: Settings) -> dict:
    """Das Ladefenster, wie es die Apps zum Bearbeiten zeigen."""
    return {"floor": settings.soc_floor, "target": settings.soc_target,
            "floor_winter": settings.soc_floor_winter, "target_winter": settings.soc_target_winter,
            "winter_months": settings.winter_months, "to_car": settings.limit_to_car}


def clean_window(raw: dict) -> dict:
    """Ein in der App eingegebenes Ladefenster prüfen: Untergrenze 0–50 %, Ladelimit 50–100 %,
    Winter ganz oder gar nicht. Wirft ValueError mit einem Satz für die Antwort."""
    def pct(key: str, low: int, high: int) -> int:
        value = raw.get(key)
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not low <= value <= high:
            raise ValueError(f"{key} must be between {low} and {high}.")
        return int(value)

    out = {"floor": pct("floor", 0, 50), "target": pct("target", 50, 100),
           "floor_winter": None, "target_winter": None, "winter_months": "11-3"}
    if raw.get("floor_winter") is not None or raw.get("target_winter") is not None:
        out["floor_winter"] = pct("floor_winter", 0, 50)
        out["target_winter"] = pct("target_winter", 50, 100)
    months = str(raw.get("winter_months") or "11-3").strip()
    if len(months) > 40 or not parse_months(months) or len(parse_months(months)) == 12:
        raise ValueError("winter_months must name some months, e.g. 11-3.")
    out["winter_months"] = months
    out["to_car"] = raw.get("to_car") is True
    return out


def with_window(settings: Settings, saved: str | None) -> Settings:
    """Die Einstellungen mit dem in der App gespeicherten Ladefenster (JSON); es geht vor den
    Umgebungsvariablen. Unlesbares wird übergangen."""
    if not saved:
        return settings
    try:
        w = clean_window(json.loads(saved))
    except (ValueError, TypeError):
        return settings
    return replace(settings, soc_floor=w["floor"], soc_target=w["target"], soc_floor_winter=w["floor_winter"],
                   soc_target_winter=w["target_winter"], winter_months=w["winter_months"],
                   limit_to_car=w["to_car"])


def load() -> Settings:
    global _OVERLAY
    _OVERLAY = addon_overlay()
    lang = _env("APP_LANG", "en").lower()[:2]
    if lang not in DEFAULT_LOCALES:
        lang = "en"
    addon = _env("ADDON") == "1"
    return Settings(
        data_dir=Path(_env("DATA_DIR", "./data")),
        tz=ZoneInfo(_env("TZ", "Europe/Berlin")),
        lang=lang,
        locale=_env("APP_LOCALE", DEFAULT_LOCALES[lang]),
        tesla_client_id=_env("TESLA_CLIENT_ID"),
        tesla_client_secret=_env("TESLA_CLIENT_SECRET"),
        tesla_redirect_uri=_env("TESLA_REDIRECT_URI", "http://localhost:8077/auth/callback"),
        tesla_region=_env("TESLA_REGION", "eu").lower(),
        tesla_vin=_env("TESLA_VIN"),
        ha_url=_env("HA_URL").rstrip("/"),
        ha_token=_env("HA_TOKEN"),
        ha_event=_env("HA_EVENT", "ladecockpit_invoice"),
        ha_poll_seconds=max(15, _int("HA_POLL_SECONDS", 30)),
        charge_refresh_seconds=_refresh_seconds(_int("CHARGE_REFRESH_SECONDS", 120)),
        ent_soc=_env("HA_ENT_SOC"),
        ent_range=_env("HA_ENT_RANGE"),
        ent_odometer=_env("HA_ENT_ODOMETER"),
        ent_charging=_env("HA_ENT_CHARGING"),
        charging_value=_env("HA_CHARGING_STATE", "charging"),
        ent_charge_power=_env("HA_ENT_CHARGE_POWER"),
        ent_time_to_full=_env("HA_ENT_TIME_TO_FULL"),
        ent_cost_total=_env("HA_ENT_COST_TOTAL"),
        ent_kwh_total=_env("HA_ENT_KWH_TOTAL"),
        ent_reference_price=_env("HA_ENT_REFERENCE_PRICE"),
        reference_price=_float("REFERENCE_PRICE", None),
        ent_fuel_month=_env("HA_ENT_FUEL_MONTH"),
        fuel_label=_env("FUEL_LABEL"),
        fuel_consumption=_float("FUEL_CONSUMPTION", None),
        ent_fuel_consumption=_env("HA_ENT_FUEL_CONSUMPTION"),
        fuel_price=_float("FUEL_PRICE", None),
        ent_fuel_price=_env("HA_ENT_FUEL_PRICE"),
        ent_fuel_cost_total=_env("HA_ENT_FUEL_COST_TOTAL"),
        ent_fuel_litres_total=_env("HA_ENT_FUEL_LITRES_TOTAL"),
        fuel_price_daily=_bool("FUEL_PRICE_DAILY", False),
        ent_outside_temp=_env("HA_ENT_OUTSIDE_TEMP"),
        ent_home_energy=_env("HA_ENT_HOME_ENERGY"),
        home_price=_float("HOME_PRICE", None),
        ent_home_price=_env("HA_ENT_HOME_PRICE"),
        soc_floor=_int("SOC_FLOOR", 10),
        soc_target=_int("SOC_TARGET", 80),
        soc_floor_winter=_opt_int("SOC_FLOOR_WINTER"),
        soc_target_winter=_opt_int("SOC_TARGET_WINTER"),
        winter_months=_env("WINTER_MONTHS", "11-3"),
        limit_to_car=_bool("SOC_TARGET_TO_CAR", False),
        car_offline_alert_h=max(0.0, _float("CAR_OFFLINE_ALERT_H", 24.0) or 0.0),
        sentry_auto=_bool("SENTRY_AUTO", False),
        sentry_safe_zones=_env("SENTRY_SAFE_ZONES", "home"),
        sync_interval_h=_float("SYNC_INTERVAL_H", 6) or 6,
        burst_interval_min=_float("BURST_INTERVAL_MIN", 10) or 10,
        burst_duration_min=_float("BURST_DURATION_MIN", 180) or 180,
        push_max_age_h=_float("PUSH_MAX_AGE_H", 72) or 72,
        api_budget=_int("API_BUDGET_REQUESTS", 1500),
        app_password=_env("APP_PASSWORD"),
        # Direkte Live-Installationen müssen sich standardmäßig anmelden. Ingress von Home Assistant
        # meldet Nutzer schon an; dessen interne Route funktioniert weiter ohne Basic Auth.
        require_password=_bool("APP_REQUIRE_PASSWORD", not addon),
        force_demo=_env("APP_MODE", "").lower() == "demo",
        addon=addon,
        notify_problems=_bool("NOTIFY_PROBLEMS", True),
        publish_entities=_bool("PUBLISH_ENTITIES", True),
        month_report=_bool("MONTH_REPORT", True),
        standby_alert_pct=max(0.0, _float("STANDBY_ALERT_PCT", 3.0) or 0.0),
        unplug_notify=_bool("UNPLUG_NOTIFY", True),
        low_notify=_bool("LOW_NOTIFY", True),
        low_margin=min(30, max(0, _int("LOW_MARGIN", 5))),
        tomorrow_notify=_bool("TOMORROW_NOTIFY", True),
        tomorrow_hour=min(23, max(0, _int("TOMORROW_HOUR", 20))),
        ent_weather=_env("HA_ENT_WEATHER"),
        ent_calendar=_env("HA_ENT_CALENDAR"),
        calendar_days=min(14, max(1, _int("CALENDAR_DAYS", 7))),
        calendar_notify=_bool("CALENDAR_NOTIFY", True),
        year_notify=_bool("YEAR_NOTIFY", True),
        budget_month=max(0.0, _float("BUDGET_MONTH", 0.0) or 0.0),
        budget_notify=_bool("BUDGET_NOTIFY", True),
        nearby_sites=_bool("NEARBY_SITES", True),
        multipass_min_price=max(0.0, _float("MULTIPASS_MIN_PRICE", 0.50) or 0.0),
        operator_lookup=_bool("OPERATOR_LOOKUP", True),
        map_lookup=_bool("MAP_LOOKUP", True),
        site_operators=_env("SITE_OPERATORS"),
        drain_entities=_env("HA_ENT_DRAIN"),
        imap_host=_env("IMAP_HOST"),
        imap_port=_int("IMAP_PORT", 993),
        imap_user=_env("IMAP_USER"),
        imap_password=_env("IMAP_PASSWORD"),
        imap_folder=_env("IMAP_FOLDER", "INBOX"),
        mailbox_interval_min=max(5.0, _float("MAILBOX_INTERVAL_MIN", 30) or 30),
        mailbox_days=max(1, _int("MAILBOX_DAYS", 120)),
        api_base_override=_env("TESLA_API_BASE_OVERRIDE").rstrip("/"),
        token_url_override=_env("TESLA_TOKEN_URL_OVERRIDE"),
    )


settings = load()
