#!/usr/bin/env bash
# requirements.txt aus requirements.in erzeugen: jedes Paket, auch die Unterabhängigkeiten, mit fester Version.
# So bauen Tests und Image mit denselben Versionen (0.38.0 bekam im Image ein neueres opentelemetry-api als die Tests).
# Neue Versionen holen: tools/lock-requirements.sh --upgrade  (oder --upgrade-package NAME)
set -euo pipefail
cd "$(dirname "$0")/.."
uv pip compile --universal --python-version 3.14 requirements.in -o requirements.txt "$@"
