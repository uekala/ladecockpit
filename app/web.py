"""Die Web-App aus ihren Teilen zusammensetzen.

Die Seite liegt in ``app/static/web``: ``page.html`` ist das Gerüst, ``css/`` die Designs und
``js/`` das Skript in Abschnitten. Ausgeliefert wird weiter eine einzige Seite ohne Nachladen
(Home-Assistant-Ingress, Vorschau als eine Datei): ``/*@include datei*/`` und ``//@include js/*.js``
werden beim ersten Aufruf durch den Inhalt ersetzt. Die JS-Teile stehen in Namensreihenfolge
im selben Funktionsrahmen, teilen sich also ihre Variablen wie vorher in einer Datei.
"""
from __future__ import annotations

import re
from functools import lru_cache
from pathlib import Path

WEB = Path(__file__).parent / "static" / "web"
_INCLUDE = re.compile(r"^(?:/\*@include (?P<css>[^*]+)\*/|//@include (?P<js>\S+))$", re.MULTILINE)


def _files(pattern: str) -> list[Path]:
    files = sorted(WEB.glob(pattern))
    if not files:
        raise FileNotFoundError(f"web/{pattern} not found")
    return files


def build() -> str:
    def include(match: re.Match) -> str:
        pattern = (match["css"] or match["js"]).strip()
        return "".join(p.read_text(encoding="utf-8") for p in _files(pattern)).rstrip("\n")

    return _INCLUDE.sub(include, (WEB / "page.html").read_text(encoding="utf-8"))


@lru_cache(maxsize=1)
def _cached(stamp: float) -> str:
    return build()


def page() -> str:
    """Die fertige Seite; neu gebaut, sobald sich eine Datei geändert hat (bequem beim Entwickeln)."""
    return _cached(max(f.stat().st_mtime for f in WEB.rglob("*") if f.is_file()))
