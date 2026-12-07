#!/usr/bin/env bash
set -euo pipefail

WITH_SMOKE_TEST=0
for arg in "$@"; do
  case "${arg}" in
    --with-smoke-test)
      WITH_SMOKE_TEST=1
      ;;
    *)
      echo "Unknown argument: ${arg}" >&2
      echo "Usage: bash deploy/aliyun/restart-api.sh [--with-smoke-test]" >&2
      exit 1
      ;;
  esac
done

command -v python3 >/dev/null 2>&1 || { echo "python3 is required to validate readiness." >&2; exit 1; }

APP_DIR="${APP_DIR:-/home/ai-audio/api}"
cd "${APP_DIR}/deploy/aliyun"

if [[ ! -f ".env" ]]; then
  echo "Missing ${APP_DIR}/deploy/aliyun/.env." >&2
  exit 1
fi

docker compose -f docker-compose.aliyun.yml --env-file .env up -d --build

if [[ -f "${APP_DIR}/deploy/aliyun/render-nginx-conf.sh" ]]; then
  bash "${APP_DIR}/deploy/aliyun/render-nginx-conf.sh"
fi

HEALTH_URL="${HEALTH_URL:-http://127.0.0.1:8080/health}"
READY=0
for ((attempt = 1; attempt <= 15; attempt++)); do
  if curl -fsS --max-time 5 "${HEALTH_URL}" 2>/dev/null | python3 -c '
import json, sys
try:
    response = json.load(sys.stdin)
    ready = response.get("data", {}).get("status") == "ok"
except (AttributeError, ValueError):
    ready = False
raise SystemExit(0 if ready else 1)
'; then
    READY=1
    break
  fi
  if ((attempt < 15)); then sleep 1; fi
done

if [[ "${READY}" -ne 1 ]]; then
  echo "API did not become ready after 15 attempts. Check HTTP, MySQL and Redis." >&2
  exit 1
fi
echo "API is ready."

if [[ "${WITH_SMOKE_TEST}" -eq 1 ]]; then
  bash "${APP_DIR}/deploy/aliyun/smoke-test.sh" "http://127.0.0.1:8080"
fi
