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
HEALTH_BODY=""
for _ in $(seq 1 15); do
  if HEALTH_BODY="$(curl -fsS "${HEALTH_URL}" 2>/dev/null)"; then
    break
  fi
  sleep 1
done

if [[ -z "${HEALTH_BODY}" ]]; then
  echo "Health check failed: ${HEALTH_URL} unreachable." >&2
  exit 1
fi

echo "== health =="
echo "${HEALTH_BODY}"
if [[ "${HEALTH_BODY}" != *'"status":"ok"'* ]]; then
  echo "Health check degraded: check MySQL and Redis dependencies." >&2
  exit 1
fi

if [[ "${WITH_SMOKE_TEST}" -eq 1 ]]; then
  bash "${APP_DIR}/deploy/aliyun/smoke-test.sh" "http://127.0.0.1:8080"
fi
