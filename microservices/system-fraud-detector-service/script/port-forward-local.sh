#!/usr/bin/env bash
# Expone Kafka y PostgreSQL del cluster kind en el host para probar el
# microservicio localmente SIN Dev Services.
#
#   Kafka    (listener EXTERNAL) : localhost:9094
#   Postgres (postgres-fraud)    : localhost:5432
#
# Se reenvía el listener EXTERNAL de Kafka (anunciado como localhost:9094) para
# evitar el problema del advertised listener interno (kafka.kafka.svc.cluster.local),
# que no es resoluble desde el host.
set -euo pipefail

KAFKA_NAMESPACE="${KAFKA_NAMESPACE:-kafka}"
KAFKA_SERVICE="${KAFKA_SERVICE:-kafka}"
KAFKA_LOCAL_PORT="${KAFKA_LOCAL_PORT:-9094}"
KAFKA_REMOTE_PORT="${KAFKA_REMOTE_PORT:-9094}"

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

kubectl -n "$KAFKA_NAMESPACE" port-forward "svc/$KAFKA_SERVICE" "${KAFKA_LOCAL_PORT}:${KAFKA_REMOTE_PORT}" &
PIDS+=("$!")
kubectl -n "$PG_NAMESPACE" port-forward "svc/$PG_SERVICE" "${PG_LOCAL_PORT}:${PG_REMOTE_PORT}" &
PIDS+=("$!")

sleep 2
echo
echo "== Port-forward activo =="
echo "  Kafka    : localhost:${KAFKA_LOCAL_PORT}   (listener EXTERNAL)"
echo "  Postgres : localhost:${PG_LOCAL_PORT}      (base fraud-detector-db, user fraud)"
echo
echo "== Ejecuta el servicio local apuntando al cluster =="
echo "  ./mvnw quarkus:dev \\"
echo "    -Dkafka.bootstrap.servers=localhost:${KAFKA_LOCAL_PORT} \\"
echo "    -Dmp.messaging.incoming.transactions-in.group.id=system-fraud-detector-service-local \\"
echo "    -Dquarkus.datasource.jdbc.url=jdbc:postgresql://localhost:${PG_LOCAL_PORT}/fraud-detector-db \\"
echo "    -Dquarkus.datasource.username=fraud \\"
echo "    -Dquarkus.datasource.password=fraud-local-2026"
echo
echo "El group.id 'local' evita robarle mensajes al despliegue del cluster."
echo "Ctrl+C para detener los port-forwards."
wait
