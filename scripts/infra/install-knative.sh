#!/usr/bin/env bash
# Instala Knative Serving (request-driven, scale-to-zero) sobre el Istio 1.31 ya
# presente en el cluster kind (k8s-demos-cluster). Idempotente: se puede re-ejecutar.
#
# Versiones: se instala el par Serving + net-istio v1.23.0 (net-istio todavía no
# publica la 1.24; mezclar versiones no está soportado). El cluster corre k8s
# v1.36.1, que cumple el mínimo de Serving 1.23 (>=1.34).
#
# Uso: bash scripts/infra/install-knative.sh
#   Variables opcionales:
#     KNATIVE_SERVING_VERSION   (default: v1.23.0)
#     KNATIVE_NET_ISTIO_VERSION (default: v1.23.0)
#     KNATIVE_DOMAIN            (default: 127.0.0.1.nip.io)
set -euo pipefail

SERVING_VERSION="${KNATIVE_SERVING_VERSION:-v1.23.0}"
NET_ISTIO_VERSION="${KNATIVE_NET_ISTIO_VERSION:-v1.23.0}"
DOMAIN="${KNATIVE_DOMAIN:-127.0.0.1.nip.io}"

SERVING_TAG="knative-${SERVING_VERSION}"
SERVING_BASE="https://github.com/knative/serving/releases/download/${SERVING_TAG}"
NET_ISTIO_URL="https://github.com/knative-extensions/net-istio/releases/download/knative-${NET_ISTIO_VERSION}/net-istio.yaml"

echo "==> Knative Serving ${SERVING_VERSION}: CRDs"
kubectl apply -f "${SERVING_BASE}/serving-crds.yaml"

echo "==> Knative Serving ${SERVING_VERSION}: core"
kubectl apply -f "${SERVING_BASE}/serving-core.yaml"

echo "==> net-istio ${NET_ISTIO_VERSION} (reusa el istio-ingressgateway existente)"
kubectl apply -f "${NET_ISTIO_URL}"

echo "==> Esperando los deployments de knative-serving"
kubectl wait --for=condition=Available deployment --all -n knative-serving --timeout=300s

echo "==> ingress-class = istio"
kubectl -n knative-serving patch configmap/config-network --type merge \
  -p '{"data":{"ingress-class":"istio.ingress.networking.knative.dev"}}'

echo "==> Dominio por defecto = ${DOMAIN}"
kubectl -n knative-serving patch configmap/config-domain --type merge \
  -p "{\"data\":{\"${DOMAIN}\":\"\"}}"

echo
echo "Knative Serving listo. Comprueba con:"
echo "  kubectl get pods -n knative-serving"
echo "  kubectl get ksvc -n apps"
echo
echo "Despliega la app (jvm|native) con:"
echo "  bash scripts/apps/system-fraud-detector/deploy-kind.sh [jvm|native]"
