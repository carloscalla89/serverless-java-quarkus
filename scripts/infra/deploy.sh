#!/usr/bin/env bash
# Despliega la infraestructura base compartida del repo en el cluster kind
# (k8s-demos-cluster): namespace de la app y PostgreSQL.
#
# Kafka y sus tópicos se despliegan aparte con scripts/infra/deploy-kafka.sh.
# Knative Serving se instala aparte con scripts/infra/install-knative.sh.
# El microservicio se despliega por variante (jvm|native).
#
# Uso: bash scripts/infra/deploy.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

echo "==> Namespace apps"
kubectl apply -f "$ROOT_DIR/k8s/namespace.yaml"

echo "==> PostgreSQL (namespace databases)"
kubectl apply -f "$ROOT_DIR/k8s/db/"
kubectl -n databases rollout status statefulset/postgres-fraud --timeout=180s

echo
echo "Infraestructura base lista. Ahora despliega Kafka y sus tópicos:"
echo "  bash scripts/infra/deploy-kafka.sh"
echo
echo "Y después el microservicio (antes instala Knative con scripts/infra/install-knative.sh):"
echo "  bash scripts/apps/system-fraud-detector/build-and-load-image.sh [jvm|native]"
echo "  bash scripts/apps/system-fraud-detector/deploy-kind.sh [jvm|native]"
