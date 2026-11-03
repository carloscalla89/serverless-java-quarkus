#!/usr/bin/env bash
# Crea el namespace `apps` del cluster kind.
#
# La infraestructura de PostgreSQL y Kafka en kind se movió al repo del curso
# (2026_IV_QRK_INSTRUCTOR): este repo usa Neon como base de datos y no consume Kafka.
#
# Uso: bash scripts/infra/deploy.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

echo "==> Namespace apps"
kubectl apply -f "$ROOT_DIR/k8s/namespace.yaml"

echo
echo "Namespace listo. Siguiente paso:"
echo "  bash scripts/infra/install-knative.sh                              # Knative Serving (una vez)"
echo "  bash scripts/apps/system-fraud-detector/build-and-load-image.sh [jvm|native]"
echo "  bash scripts/apps/system-fraud-detector/deploy-kind.sh [jvm|native]"
