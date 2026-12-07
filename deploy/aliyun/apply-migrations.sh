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

if [[ -n "${MYSQL_MIGRATION_USER:-}" || -n "${MYSQL_MIGRATION_PASSWORD:-}" ]]; then
  : "${MYSQL_MIGRATION_USER:?Set both MySQL migration credentials}"
  : "${MYSQL_MIGRATION_PASSWORD:?Set both MySQL migration credentials}"
  migration_user="${MYSQL_MIGRATION_USER}"
  migration_password="${MYSQL_MIGRATION_PASSWORD}"
else
  migration_user="${MYSQL_USER:?Set a MySQL user}"
  migration_password="${MYSQL_PASSWORD:?Set a MySQL password}"
fi

for migration in \
  001_base_schema.sql \
  002_seed_model_catalog.sql \
  003_seed_app_versions.sql \
  004_guest_trials.sql \
  005_align_model_catalog.sql
do
  MYSQL_PWD="${migration_password}" mysql \
    --host="${MYSQL_HOST}" \
    --port="${MYSQL_PORT:-3306}" \
    --user="${migration_user}" \
    --database="${MYSQL_DATABASE}" \
    --default-character-set=utf8mb4 \
    < "${ROOT_DIR}/db/migrations/${migration}"
done

echo "Migrations applied to ${MYSQL_DATABASE}."
