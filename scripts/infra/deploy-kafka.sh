#!/usr/bin/env bash
# Despliega Kafka y sus tópicos, separado de deploy.sh (que solo hace namespace + Postgres).
#
# Comportamiento condicional e idempotente:
#   1. Si el broker ya existe en el namespace "kafka" (StatefulSet kafka), se REUSA.
#   2. Si NO existe, crea el namespace y aplica el stack de referencia
#      k8s/kafka/standalone/ (KRaft + PVC + Kafka UI) y espera el rollout.
#   3. Siempre (re)crea los tópicos del servicio con el Job idempotente fraud-topics.
#
# Uso: bash scripts/infra/deploy-kafka.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KAFKA_NS="kafka"

if kubectl -n "$KAFKA_NS" get statefulset kafka >/dev/null 2>&1; then
  echo "==> Kafka ya existe en el namespace '$KAFKA_NS' (se reusa)"
else
  echo "==> Kafka no existe: desplegando k8s/kafka/standalone/"
  kubectl create namespace "$KAFKA_NS" --dry-run=client -o yaml | kubectl apply -f -
  kubectl apply -f "$ROOT_DIR/k8s/kafka/standalone/"
  kubectl -n "$KAFKA_NS" rollout status statefulset/kafka --timeout=300s
fi

echo "==> Tópicos del servicio (Job fraud-topics)"
# Se borra y recrea para que un Job completado/fallido no impida re-crear los tópicos.
kubectl -n "$KAFKA_NS" delete job fraud-topics --ignore-not-found
kubectl apply -f "$ROOT_DIR/k8s/kafka/kafka-topics-job.yaml"
kubectl -n "$KAFKA_NS" wait --for=condition=complete job/fraud-topics --timeout=300s

echo
echo "Kafka listo. Broker: kafka.kafka.svc.cluster.local:9092"
echo "Tópicos: fraud.transactions.v1.{jvm,native}(.dlq)"
