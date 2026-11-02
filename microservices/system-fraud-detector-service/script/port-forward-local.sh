#!/usr/bin/env bash
# Expone el PostgreSQL del cluster kind en el host para probar el microservicio
# localmente SIN Dev Services.
#
#   Postgres (postgres-fraud) : localhost:5432
set -euo pipefail

PG_NAMESPACE="${PG_NAMESPACE:-databases}"
PG_SERVICE="${PG_SERVICE:-postgres-fraud}"
PG_LOCAL_PORT="${PG_LOCAL_PORT:-5432}"
PG_REMOTE_PORT="${PG_REMOTE_PORT:-5432}"

PIDS=()
cleanup() {
  echo
  echo "Cerrando port-forwards..."
  for pid in "${PIDS[@]}"; do
    kill "$pid" 2>/dev/null || true
  done
}
trap cleanup EXIT INT TERM

kubectl -n "$PG_NAMESPACE" port-forward "svc/$PG_SERVICE" "${PG_LOCAL_PORT}:${PG_REMOTE_PORT}" &
PIDS+=("$!")

sleep 2
echo
echo "== Port-forward activo =="
echo "  Postgres : localhost:${PG_LOCAL_PORT}      (base fraud-detector-db, user fraud)"
echo
echo "== Ejecuta el servicio local apuntando al cluster =="
echo "  ./mvnw quarkus:dev"
echo "  (application-dev.properties ya apunta a localhost:${PG_LOCAL_PORT})"
echo
echo "Ctrl+C para detener el port-forward."
wait
