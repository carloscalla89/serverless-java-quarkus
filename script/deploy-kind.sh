#!/usr/bin/env bash
# Despliega el sistema en el cluster kind (k8s-demos-cluster), en el orden correcto.
# La app va al namespace "apps"; Kafka se reusa de "kafka" y Postgres de "databases".
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> Namespace apps"
kubectl apply -f "$ROOT_DIR/k8s/namespace.yaml"

echo "==> PostgreSQL (namespace databases)"
kubectl apply -f "$ROOT_DIR/k8s/db/"
kubectl -n databases rollout status statefulset/postgres-fraud --timeout=180s

echo "==> Tópicos en el Kafka existente (namespace kafka)"
kubectl apply -f "$ROOT_DIR/k8s/kafka/kafka-topics-job.yaml"
kubectl -n kafka wait --for=condition=complete job/fraud-topics --timeout=300s

echo "==> Aplicación (namespace apps)"
kubectl apply -f "$ROOT_DIR/k8s/apps/"
kubectl -n apps rollout status deployment/system-fraud-detector-service --timeout=300s

echo
echo "Listo. Para acceder desde el host (no hay ingress-nginx en este cluster):"
echo "  kubectl -n apps port-forward svc/system-fraud-detector-service 8082:80"
echo "  curl http://localhost:8082/mitocode/api/v1/system/fraud-detector-service/q/health/ready"
