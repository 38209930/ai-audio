#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${1:-http://127.0.0.1:8080}"
SMOKE_DEVICE_ID="${SMOKE_DEVICE_ID:-smoke-device}"
command -v python3 >/dev/null 2>&1 || { echo "python3 is required for the smoke test." >&2; exit 1; }

echo "NOTE: smoke-test writes guest_trials (${SMOKE_DEVICE_ID}) in MySQL and captcha/rate-limit keys in Redis."

echo "== health =="
curl -fsS "${BASE_URL}/health"
echo

echo "== models =="
curl -fsS "${BASE_URL}/v1/models/catalog"
echo

echo "== versions =="
curl -fsS "${BASE_URL}/v1/versions/check?platform=windows&version=0.1.0"
echo

echo "== guest login =="
GUEST_BODY="$(python3 -c 'import json,sys; print(json.dumps(dict(deviceId=sys.argv[1], osName="Linux", osVersion="ECS", appVersion="0.2.0")))' "${SMOKE_DEVICE_ID}")"
curl -fsS --max-time 15 \
  -H "Content-Type: application/json" \
  -d "${GUEST_BODY}" \
  "${BASE_URL}/v1/auth/guest/login" | python3 -c '
import json, sys
try:
    token = json.load(sys.stdin).get("data", {}).get("accessToken")
    valid = isinstance(token, str) and bool(token)
except (AttributeError, ValueError):
    valid = False
if not valid:
    sys.exit("Guest login failed or omitted its access token.")
print("Guest login succeeded.")
'

echo "== captcha challenge =="
curl -fsS --max-time 15 \
  -H "Content-Type: application/json" \
  -d '{"phone":"13800138000"}' \
  "${BASE_URL}/v1/captcha/challenge" | python3 -c '
import json, sys
try:
    challenge = json.load(sys.stdin).get("data", {})
    image = challenge.get("imageBase64", "")
    valid = bool(challenge.get("challengeId")) and isinstance(image, str) and image.startswith("data:image/png;base64,")
except (AttributeError, ValueError):
    valid = False
if not valid:
    sys.exit("Captcha challenge failed or omitted its PNG image.")
print("Captcha challenge returned a PNG image.")
'
