#!/usr/bin/env bash
# Expone el gateway Istio del cluster kind en el host. Knative enruta por el header
# Host de cada Route, así que el acceso se hace con el FQDN del Knative Service.
# (Este cluster no tiene ingress-nginx ni MetalLB, por eso no hay IP externa.)
#
# Uso: bash scripts/apps/system-fraud-detector/port-forward.sh [jvm|native] [puerto]
#   (default: jvm 8080)
#   bash scripts/apps/system-fraud-detector/port-forward.sh native        # native en 8080
#   bash scripts/apps/system-fraud-detector/port-forward.sh native 8084   # native en otro puerto
#   bash scripts/apps/system-fraud-detector/port-forward.sh 8090          # equivale a jvm 8090
set -euo pipefail

# Acepta tanto `port-forward.sh [variante] [puerto]` como `port-forward.sh [puerto]`.
if [[ "${1:-}" =~ ^[0-9]+$ ]]; then
  VARIANT="${2:-jvm}"
  PORT="$1"
else
  VARIANT="${1:-jvm}"
  PORT="${2:-8080}"
fi

case "$VARIANT" in
  jvm|native) ;;
  *)
    echo "Variante no válida: '$VARIANT'. Usa: jvm | native" >&2
    exit 1
    ;;
esac

HOST="system-fraud-detector-service-${VARIANT}.apps.127.0.0.1.nip.io"
BASE_PATH="/api/v1/system/fraud-detector-service"

cat <<EOF
Gateway Istio en http://localhost:${PORT}
Knative Service (${VARIANT}) vía header Host: ${HOST}

  curl -H 'Host: ${HOST}' http://localhost:${PORT}${BASE_PATH}/q/health/ready

  curl -X POST -H 'Host: ${HOST}' -H 'Content-Type: application/json' \\
    --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json \\
    http://localhost:${PORT}${BASE_PATH}/transactions/evaluate
EOF

kubectl -n istio-system port-forward svc/istio-ingressgateway "${PORT}:80"
