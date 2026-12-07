#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_FILE="${ROOT_DIR}/deploy/aliyun/.env"

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "Missing ${ENV_FILE}. Copy env.example to .env first." >&2
  exit 1
fi

set -a
source "${ENV_FILE}"
set +a

export MYSQL_PWD="${MYSQL_PASSWORD}"

for migration in \
  001_base_schema.sql \
  002_seed_model_catalog.sql \
  003_seed_app_versions.sql \
  004_guest_trials.sql \
  005_align_model_catalog.sql
do
  mysql \
    --host="${MYSQL_HOST}" \
    --port="${MYSQL_PORT:-3306}" \
    --user="${MYSQL_USER}" \
    --database="${MYSQL_DATABASE}" \
    --default-character-set=utf8mb4 \
    < "${ROOT_DIR}/db/migrations/${migration}"
done

unset MYSQL_PWD
echo "Migrations applied to ${MYSQL_DATABASE}."
