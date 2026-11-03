#!/usr/bin/env bash
# Despliega la app system-fraud-detector-service como Knative Service en el cluster
# kind (k8s-demos-cluster). La infraestructura compartida (namespace, Postgres,
# tópicos Kafka) y Knative Serving se despliegan aparte:
#   bash scripts/infra/deploy.sh
#   bash scripts/infra/install-knative.sh
#
# Uso: bash scripts/apps/system-fraud-detector/deploy-kind.sh [jvm|native]   (default: jvm)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
VARIANT="${1:-jvm}"

case "$VARIANT" in
  jvm|native) ;;
  *)
    echo "Variante no válida: '$VARIANT'. Usa: jvm | native" >&2
    exit 1
    ;;
esac

echo "==> ConfigMap compartido (namespace apps)"
kubectl apply -k "$ROOT_DIR/k8s/apps/system-fraud-detector/shared"

echo "==> Secret con las credenciales de la BD (namespace apps)"
bash "$ROOT_DIR/scripts/apps/system-fraud-detector/apply-secrets.sh"

echo "==> Knative Service (namespace apps, variante: $VARIANT)"
kubectl apply -k "$ROOT_DIR/k8s/apps/system-fraud-detector/overlays/$VARIANT"
kubectl -n apps wait --for=condition=Ready "ksvc/system-fraud-detector-service-$VARIANT" --timeout=300s

echo
echo "Listo. Acceso desde el host a través del gateway Istio (no hay ingress-nginx):"
echo "  bash scripts/apps/system-fraud-detector/port-forward.sh $VARIANT 8080"
echo "  curl -H 'Host: system-fraud-detector-service-$VARIANT.apps.127.0.0.1.nip.io' \\"
echo "    http://localhost:8080/api/v1/system/fraud-detector-service/q/health/ready"
echo
echo "Nota: si vienes del despliegue sin Knative, borra una sola vez los recursos"
echo "antiguos para no duplicar pods:"
echo "  kubectl -n apps delete deployment,service,ingress -l app=system-fraud-detector-service --ignore-not-found"
