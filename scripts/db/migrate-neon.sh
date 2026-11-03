#!/usr/bin/env bash
# Aplica las migraciones Flyway (flyway/sql/) contra Neon, FUERA del microservicio.
#
# Es el proceso independiente de esquema: la app ya no ejecuta Flyway al arrancar.
# Usa la conexión DIRECTA de Neon (sin `-pooler`), porque Flyway hace DDL.
#
# Uso:
#   DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
#   DB_USER="neondb_owner" \
#   DB_PASSWORD="..." \
#   bash scripts/db/migrate-neon.sh
#
# Variables opcionales:
#   FLYWAY_IMAGE   imagen de Flyway (default: redgate/flyway:latest; pinéala en CI)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FLYWAY_IMAGE="${FLYWAY_IMAGE:-redgate/flyway:latest}"

: "${DB_URL:?Falta DB_URL (JDBC de Neon, conexión directa)}"
: "${DB_USER:?Falta DB_USER}"
: "${DB_PASSWORD:?Falta DB_PASSWORD}"

# En Git Bash (Windows) `pwd -W` devuelve la ruta en formato Windows y
# MSYS_NO_PATHCONV evita que MSYS reescriba los `-v`; en Linux/macOS `pwd -W` no
# existe y se cae al `pwd` normal.
SQL_DIR="$(cd "$ROOT_DIR/flyway/sql" && { pwd -W 2>/dev/null || pwd; })"

echo "==> Flyway migrate ($FLYWAY_IMAGE) contra ${DB_URL%%\?*}"
MSYS_NO_PATHCONV=1 docker run --rm \
  -v "${SQL_DIR}:/flyway/sql" \
  -e FLYWAY_LOCATIONS="filesystem:/flyway/sql" \
  -e FLYWAY_URL="$DB_URL" \
  -e FLYWAY_USER="$DB_USER" \
  -e FLYWAY_PASSWORD="$DB_PASSWORD" \
  "$FLYWAY_IMAGE" migrate
