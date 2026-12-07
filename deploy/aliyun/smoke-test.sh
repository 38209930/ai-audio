#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${1:-http://127.0.0.1:8080}"
SMOKE_DEVICE_ID="${SMOKE_DEVICE_ID:-smoke-device}"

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
curl -fsS \
  -H "Content-Type: application/json" \
  -d "{\"deviceId\":\"${SMOKE_DEVICE_ID}\",\"osName\":\"Linux\",\"osVersion\":\"ECS\",\"appVersion\":\"0.2.0\"}" \
  "${BASE_URL}/v1/auth/guest/login"
echo

echo "== captcha challenge =="
curl -fsS \
  -H "Content-Type: application/json" \
  -d '{"phone":"13800138000"}' \
  "${BASE_URL}/v1/captcha/challenge"
echo
