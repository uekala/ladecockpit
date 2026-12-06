"""Rechnungen anderer Anbieter selbst aus dem Postfach holen (IMAP, nur lesend).

Electra schickt nach jeder Ladung eine Mail mit der Rechnung als PDF. Ist ein Postfach eingerichtet
(IMAP_HOST, IMAP_USER, IMAP_PASSWORD), sieht Ladecockpit dort regelmäßig nach Mails der bekannten
Anbieter und liest die PDFs wie beim Hochladen ein. Das Postfach wird nur gelesen: Mails bleiben
ungelesen und an ihrem Platz (EXAMINE und BODY.PEEK). Welche Mails schon gelesen sind, merkt sich
Ladecockpit über die UID; beim ersten Mal geht es MAILBOX_DAYS Tage zurück.
"""
from __future__ import annotations

import asyncio
import contextlib
import email
import imaplib
import logging
import re
from datetime import UTC, datetime, timedelta
from email import policy

from . import providers
from .config import Settings
from .db import DB, utcnow_iso

log = logging.getLogger("ladecockpit.mailbox")

# Absender der Rechnungs-Mails je Anbieter (Teil der Adresse, wie IMAP FROM ihn sucht).
SENDERS = {"electra": "go-electra.com"}
FIRST_DAYS = 120
TIMEOUT_S = 60
# Eine Ladung, die so kurz vor dem Import endete, hat wohl den Tesla-Schnellabgleich ausgelöst.
BURST_MATCH = timedelta(hours=4)


class MailboxError(Exception):
    pass


def _pdfs(raw: bytes) -> list[bytes]:
    """Die PDF-Anhänge einer Mail."""
    msg = email.message_from_bytes(raw, policy=policy.default)
    out = []
    for part in msg.walk():
        if part.is_multipart():
            continue
        name = (part.get_filename() or "").lower()
        if part.get_content_type() == "application/pdf" or name.endswith(".pdf"):
            data = part.get_payload(decode=True)
            if data:
                out.append(data)
    return out


def _uids(conn: imaplib.IMAP4, criteria: list[str]) -> list[int]:
    status, data = conn.uid("SEARCH", None, *criteria)
    if status != "OK":
        raise MailboxError(f"IMAP search failed: {status}")
    return sorted(int(x) for x in (data[0] or b"").split())


class Mailbox:
    def __init__(self, settings: Settings, db: DB, connect=None):
        self.s = settings
        self.db = db
        self._connect = connect or self._imap
        self.last_check: str | None = db.kv_get("mailbox_last_check")
        self.last_error: str | None = None
        self.imported = int(db.kv_get("mailbox_imported", "0") or 0)

    @property
    def configured(self) -> bool:
        return bool(self.s.imap_host and self.s.imap_user and self.s.imap_password)

    def _imap(self) -> imaplib.IMAP4:
        conn = imaplib.IMAP4_SSL(self.s.imap_host, self.s.imap_port, timeout=TIMEOUT_S)
        conn.login(self.s.imap_user, self.s.imap_password)
        return conn

    def status(self) -> dict:
        return {"configured": self.configured, "last_check": self.last_check, "error": self.last_error,
                "imported": self.imported, "folder": self.s.imap_folder if self.configured else None}

    def check(self, now: datetime | None = None) -> list[dict]:
        """Einmal ins Postfach sehen und neue Rechnungen einlesen. Gibt die neuen Ladungen zurück.
        Läuft blockierend (imaplib), also in einem eigenen Thread aufrufen."""
        now = now or datetime.now(UTC)
        conn = self._connect()
        new: list[dict] = []
        try:
            status, _ = conn.select(_quote(self.s.imap_folder), readonly=True)
            if status != "OK":
                raise MailboxError(f"Folder {self.s.imap_folder!r} not found")
            validity = str(conn.untagged_responses.get("UIDVALIDITY", [b""])[0], "ascii", "ignore")
            for provider, sender in SENDERS.items():
                key = f"mailbox_uid_{provider}"
                stored_validity, _, stored_uid = (self.db.kv_get(key) or "").partition(":")
                last = int(stored_uid) if stored_uid.isdigit() and stored_validity == validity else 0
                retry_key = f"mailbox_retry_{provider}"
                retry_raw = self.db.kv_get(retry_key, "") if stored_validity == validity else ""
                retry = {int(x) for x in retry_raw.split(",") if x.isdigit()}
                if last:
                    criteria = ["UID", f"{last + 1}:*", "FROM", f'"{sender}"']
                else:
                    since = _imap_date(now - timedelta(days=self.s.mailbox_days))
                    criteria = ["SINCE", since, "FROM", f'"{sender}"']
                uids = sorted({u for u in _uids(conn, criteria) if u > last} | retry)  # fehlgeschlagene Mails erneut versuchen
                for uid in uids:
                    status, data = conn.uid("FETCH", str(uid), "(BODY.PEEK[])")
                    raw = next((part[1] for part in data or [] if isinstance(part, tuple)), None)
                    if status != "OK" or raw is None:
                        raise MailboxError(f"Could not read mail {uid}")
                    mail_failed = False
                    for pdf in _pdfs(raw):
                        try:
                            session, is_new = providers.import_pdf(self.db, self.s.data_dir, pdf, self.s.tz,
                                                                   self.db.kv_get("push_since"))
                        except providers.InvoiceError as e:
                            log.warning("Mail %s from %s has an unreadable invoice attachment: %s", uid, sender, e)
                            mail_failed = True
                            continue
                        if is_new:
                            new.append(session)
                            log.info("Invoice from the mailbox: %s session %s", providers.name(provider),
                                     session["session_id"])
                    if mail_failed:
                        retry.add(uid)
                    else:
                        retry.discard(uid)
                    self.db.kv_set(retry_key, ",".join(str(x) for x in sorted(retry)))
                    if uid > last:
                        last = uid
                    self.db.kv_set(key, f"{validity}:{last}")
                if not last and not uids:
                    # Nichts gefunden: Ab jetzt nur noch neue Mails ansehen.
                    top = _uids(conn, ["ALL"])
                    self.db.kv_set(key, f"{validity}:{top[-1] if top else 0}")
        finally:
            with contextlib.suppress(Exception):
                conn.logout()
        self.last_check = utcnow_iso()
        self.db.kv_set("mailbox_last_check", self.last_check)
        if new:
            self.imported += len(new)
            self.db.kv_set("mailbox_imported", str(self.imported))
        return new

    async def run_forever(self, after_import) -> None:
        """Alle MAILBOX_INTERVAL_MIN Minuten nachsehen. after_import(neue Ladungen) wird mit den neuen
        Ladungen aufgerufen (an Home Assistant weitergeben, Schnellabgleich beenden)."""
        while True:
            try:
                new = await asyncio.to_thread(self.check)
                self.last_error = None
                if new:
                    await after_import(new)
            except Exception as e:  # der Dienst läuft weiter; beim nächsten Mal erneut
                self.last_error = _clean(str(e) or type(e).__name__, self.s.imap_password)
                log.warning("Mailbox check failed: %s", self.last_error)
            await asyncio.sleep(self.s.mailbox_interval_min * 60)


def ended_recently(sessions: list[dict], now: datetime | None = None) -> bool:
    """Ob eine der Ladungen vor kurzem endete (und damit den Tesla-Schnellabgleich ausgelöst hat)."""
    now = now or datetime.now(UTC)
    for s in sessions:
        end = s.get("stop_ts") or s.get("start_ts")
        if end:
            age = now - datetime.fromisoformat(end)
            if timedelta(0) <= age < BURST_MATCH:
                return True
    return False


_MONTHS = ("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")


def _imap_date(day: datetime) -> str:
    """„07-Aug-2026“, unabhängig von der Spracheinstellung des Systems (strftime %b wäre es nicht)."""
    return f"{day.day:02d}-{_MONTHS[day.month - 1]}-{day.year}"


def _quote(folder: str) -> str:
    return folder if re.fullmatch(r"[A-Za-z0-9_.-]+", folder) else '"' + folder.replace('"', '\\"') + '"'


def _clean(text: str, secret: str) -> str:
    """Fehlertext ohne Zugangsdaten (imaplib nennt sie nicht, aber sicher ist sicher)."""
    if secret:
        text = text.replace(secret, "***")
    return text[:200]
