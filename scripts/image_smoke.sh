#!/usr/bin/env bash
# Startet ein fertig gebautes Image im Demo-Modus und ruft Gesundheitscheck, Seite und Dashboard auf.
# Fängt Fehler ab, die die Tests nicht sehen, weil sie nur im Image stecken (wie 0.38.0: jede Anfrage 500).
# Aufruf: scripts/image_smoke.sh IMAGE
set -euo pipefail

image="${1:?Image angeben, z. B. ladecockpit:ci}"
name="ladecockpit-smoke-$$"
password="smoke-test"

cleanup() {
  docker logs "$name" 2>&1 | tail -n 40 || true
  docker rm -f "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker run -d --name "$name" -p 127.0.0.1:18077:8077 \
  -e APP_MODE=demo -e APP_PASSWORD="$password" "$image" >/dev/null

fetch() {
  curl -fsS --max-time 10 -u "smoke:$password" -o /dev/null -w "%{http_code} $1\n" "http://127.0.0.1:18077$1"
}

for _ in $(seq 1 30); do
  if fetch /healthz >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

fetch /healthz
fetch /
fetch /api/dashboard
curl -fsS --max-time 10 -u "smoke:$password" http://127.0.0.1:18077/api/dashboard \
  | python3 -c "import json, sys; d = json.load(sys.stdin); assert d.get('mode') == 'demo', d.get('mode')"
# Ohne Passwort muss der Zugriff gesperrt sein.
code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" http://127.0.0.1:18077/api/dashboard)
[ "$code" = "401" ] || { echo "Expected 401 without password, got $code"; exit 1; }
echo "Image smoke test passed: $image"
