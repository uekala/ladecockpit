"""Mitteilungen, die die Handy-App selbst abholt und anzeigt, ohne Home Assistant und ohne fremden Dienst.

Jedes Handy mit eingeschaltetem Schalter hat einen eigenen Schlüssel, der nur Mitteilungen lesen darf; das
App-Passwort bleibt im sicheren Speicher der App. Ein neues App-Passwort macht alle Schlüssel ungültig.

``announce`` ersetzt den direkten Aufruf von ``persistent_notification``: Solange ein Handy selbst meldet, bekommt
Home Assistant die Meldung nicht auch noch. Die Events für Automationen kommen weiter wie bisher.
"""
from __future__ import annotations

import hashlib
import secrets
from datetime import UTC, datetime, timedelta

from .db import DB

# Ältere Mitteilungen zeigt ein Handy nicht mehr, das lange aus war.
SHOW_HOURS = 72
# Hat sich so lange kein Handy gemeldet, übernimmt wieder Home Assistant.
SILENT_DAYS = 3
KEEP_DAYS = 30
BATCH = 20
# Beim Laden zählt jede Minute (Zeit zum Abstecken), dann fragen die Handys öfter.
CHARGING_S = 180


def _stamp(now: datetime | None = None, **ago: float) -> str:
    return ((now or datetime.now(UTC)) - timedelta(**ago)).astimezone(UTC).isoformat(timespec="seconds")


def _hash(token: str, password: str) -> str:
    return hashlib.sha256(f"notices\0{password}\0{token}".encode()).hexdigest()


# --- Handys -----------------------------------------------------------------------------------------
def turn_on(db: DB, phone: str, password: str, now: datetime | None = None) -> dict:
    """Einschalten: ein neuer Schlüssel; ein früherer dieses Handys gilt nicht mehr."""
    token = secrets.token_urlsafe(32)
    db.write("INSERT INTO notice_phones(phone, token_hash, since, seen) VALUES(?, ?, ?, ?) "
             "ON CONFLICT(phone) DO UPDATE SET token_hash=excluded.token_hash, seen=excluded.seen",
             (phone, _hash(token, password), _stamp(now), _stamp(now)))
    # Gemeldet wird erst, was danach dazukommt.
    return {"token": token, "after": db.read("SELECT COALESCE(MAX(id), 0) AS last FROM notices")[0]["last"]}


def turn_off(db: DB, phone: str) -> None:
    db.write("DELETE FROM notice_phones WHERE phone=?", (phone,))


def known(db: DB, token: str, password: str, now: datetime | None = None) -> bool:
    """Ob der Schlüssel gilt; der Besuch des Handys wird vermerkt."""
    if not token:
        return False
    return db.write("UPDATE notice_phones SET seen=? WHERE token_hash=?", (_stamp(now), _hash(token, password))) > 0


def listening_since(db: DB, now: datetime | None = None) -> str | None:
    """Seit wann Handys selbst melden; None, wenn es gerade keines tut."""
    return db.read("SELECT MIN(since) AS since FROM notice_phones WHERE seen >= ?", (_stamp(now, days=SILENT_DAYS),))[0]["since"]


# --- Mitteilungen -------------------------------------------------------------------------------------
def add(db: DB, kind: str, key: str, title: str, message: str, target: str, hours: float = SHOW_HOURS,
        now: datetime | None = None) -> None:
    """Eine Mitteilung bereitlegen. ``kind`` ist der Kanal auf dem Handy, ``target`` die Stelle in der App."""
    db.write("DELETE FROM notices WHERE until < ?", (_stamp(now, days=KEEP_DAYS),))
    # Der Name der App steht schon über jeder Mitteilung.
    title = title.removeprefix("Ladecockpit: ")
    db.write("INSERT INTO notices(kind, key, title, message, target, until) VALUES(?, ?, ?, ?, ?, ?)",
             (kind, key, title[:1].upper() + title[1:], message, target, _stamp(now, hours=-hours)))


def pull(db: DB, after: int, charging: bool = False, now: datetime | None = None) -> dict:
    """Neues seit ``after``, ältestes zuerst; ``after`` in der Antwort ist der nächste Stand."""
    rows = db.read("SELECT id, kind, title, message, target FROM notices WHERE id > ? AND until >= ? ORDER BY id LIMIT ?",
                   (after, _stamp(now), BATCH))
    return {"items": rows, "after": rows[-1]["id"] if rows else after, "soon": CHARGING_S if charging else 0}


async def announce(db: DB, ha, notification_id: str, title: str, message: str, *, kind: str = "hints",
                   target: str = "cockpit", hours: float = SHOW_HOURS) -> None:
    """Melden: über die Handys, die das selbst tun, sonst als Benachrichtigung in Home Assistant."""
    if listening_since(db):
        add(db, kind, notification_id, title, message, target, hours)
        return
    if getattr(ha, "configured", True):
        await ha.call_service("persistent_notification", "create",
                              {"notification_id": notification_id, "title": title, "message": message})


async def withdraw(db: DB, ha, notification_id: str) -> None:
    """Erledigt: in Home Assistant entfernen und auf Handys, die noch nicht gefragt haben, gar nicht erst zeigen."""
    db.write("DELETE FROM notices WHERE key=?", (notification_id,))
    if getattr(ha, "configured", True):
        await ha.call_service("persistent_notification", "dismiss", {"notification_id": notification_id})
