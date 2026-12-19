#!/usr/bin/env bash
# Prueba de humo del despliegue local en Floci-AZ (Azure Container Apps): health,
# evaluación con alerta (201), idempotencia (200) y transacción inválida (400) por HTTP.
# El ingress de Floci-AZ se llama por su puerto (4577) con el header Host: <fqdn>.
#
# Uso (desde cualquier directorio):
#   bash scripts/azure/smoke-test.sh [jvm|native]   (default: native)
#
# Requisitos: curl y la Container App desplegada con
# scripts/azure/deploy-containerapps.sh <variante>. Con minReplicas=0 el primer request
# despierta la réplica (scale-to-zero), por eso el health reintenta hasta ~120 s.
#
# Variables opcionales:
#   FQDN            (default: descubierto por ARM con GET de la Container App)
#   AZ_ENDPOINT_URL (default: http://localhost:4577)
#   SUBSCRIPTION    (default: la suscripción única que expone Floci-AZ, descubierta con
#                    GET /subscriptions; es la que lee la consola web)
#   RESOURCE_GROUP  (default: fraud-detector-local)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BODY_DIR="$ROOT_DIR/microservices/system-fraud-detector-service/postman/bodies"
VARIANT="${1:-native}"

case "$VARIANT" in
  jvm|native) ;;
  *)
    echo "Variante no válida: '$VARIANT'. Usa: jvm | native" >&2
    exit 1
    ;;
esac

AZ_ENDPOINT_URL="${AZ_ENDPOINT_URL:-http://localhost:4577}"
# Misma suscripción que usan los otros scripts: la única que expone Floci-AZ (la que
# lee la consola web), descubierta con GET /subscriptions si SUBSCRIPTION no viene fijado.
SUBSCRIPTION="${SUBSCRIPTION:-$(curl -fsS "$AZ_ENDPOINT_URL/subscriptions?api-version=2022-12-01" 2>/dev/null \
  | tr -d '\n' | grep -o '"subscriptionId"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 \
  | sed 's/.*"\([^"]*\)"$/\1/')}"
SUBSCRIPTION="${SUBSCRIPTION:-00000000-0000-0000-0000-000000000001}"
RESOURCE_GROUP="${RESOURCE_GROUP:-fraud-detector-local}"
APP_NAME="system-fraud-detector-service-$VARIANT"
BASE_PATH="/api/v1/system/fraud-detector-service"

command -v curl >/dev/null 2>&1 || { echo "Falta curl en el PATH." >&2; exit 1; }

# Extrae el valor de una propiedad JSON simple (string o número) de la respuesta ARM.
json_value() { # json key
  printf '%s' "$1" | tr -d '\n' \
    | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\{0,1\}\([^,\"}]*\)\"\{0,1\}.*/\1/p"
}

if [ -z "${FQDN:-}" ]; then
  APP_URL="$AZ_ENDPOINT_URL/subscriptions/$SUBSCRIPTION/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.App/containerApps/$APP_NAME"
  FQDN="$(json_value "$(curl -fsS "$APP_URL?api-version=2025-07-01" 2>/dev/null || true)" fqdn)"
  if [ -z "$FQDN" ]; then
    echo "No se encontró el fqdn de '$APP_NAME'. ¿Desplegada con deploy-containerapps.sh $VARIANT?" >&2
    exit 1
  fi
fi
BASE_URL="$AZ_ENDPOINT_URL$BASE_PATH"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
FAILURES=0

check() { # descripcion esperado obtenido
  if [ "$3" = "$2" ]; then
    echo "OK   $1 ($3)"
  else
    echo "FAIL $1 (esperado $2, obtenido $3)"
    FAILURES=$((FAILURES + 1))
  fi
}

# Genera un UUID-like válido para UUID.fromString (hex con guiones).
uuid_like() { # salt
  awk -v seed="$$$(date +%s)$1" 'BEGIN {
    srand(seed);
    printf "%04x%04x-%04x-4%03x-8%03x-%04x%04x%04x\n",
      int(rand()*65536), int(rand()*65536), int(rand()*65536), int(rand()*4096),
      int(rand()*4096), int(rand()*65536), int(rand()*65536), int(rand()*65536)
  }'
}

echo "==> Smoke test variante $VARIANT en $BASE_URL (Host: $FQDN)"
echo "==> Health en $BASE_URL/q/health/ready (el primer request despierta la réplica)"
HEALTH_CODE="000"
for _ in $(seq 1 60); do
  if HEALTH_CODE="$(curl -sS -o "$TMP_DIR/health.json" -w '%{http_code}' \
        -H "Host: $FQDN" "$BASE_URL/q/health/ready" 2>/dev/null)"; then
    if [ "$HEALTH_CODE" = "200" ] && grep -q '"status"[[:space:]]*:[[:space:]]*"UP"' "$TMP_DIR/health.json"; then
      break
    fi
  fi
  sleep 2
done
if [ "$HEALTH_CODE" != "200" ] || ! grep -q '"status"[[:space:]]*:[[:space:]]*"UP"' "$TMP_DIR/health.json" 2>/dev/null; then
  echo "FAIL health: el servicio no respondió UP (último código: $HEALTH_CODE)"
  echo "     ¿Floci-AZ arrancó con FLOCI_AZ_SERVICES_CONTAINER_APPS_MOCKED=false y la revisión está activa?"
  [ -f "$TMP_DIR/health.json" ] && cat "$TMP_DIR/health.json"
  exit 1
fi
check "GET /q/health/ready" 200 "$HEALTH_CODE"

# Body nuevo con eventId/transactionId aleatorios para garantizar el 201 (evita la idempotencia).
EVENT_ID="$(uuid_like 1)"
TRANSACTION_ID="$(uuid_like 2)"
sed -e "s/0f0b6f1e-6a4e-4a1e-9a3f-2f6d1c8b7a10/$EVENT_ID/" \
    -e "s/a1b2c3d4-0000-4000-8000-000000000001/$TRANSACTION_ID/" \
    "$BODY_DIR/event-high-amount.json" > "$TMP_DIR/event-high-amount-fresh.json"

echo "==> POST /transactions/evaluate (evento de alto monto, eventId nuevo)"
CODE="$(curl -sS -o "$TMP_DIR/evaluate.json" -w '%{http_code}' -X POST \
  -H "Host: $FQDN" -H 'Content-Type: application/json' \
  --data-binary "@$TMP_DIR/event-high-amount-fresh.json" \
  "$BASE_URL/transactions/evaluate")"
check "POST evaluate con alerta" 201 "$CODE"
if [ "$CODE" = "201" ]; then
  if grep -q '"ruleCode"[[:space:]]*:[[:space:]]*"HIGH_AMOUNT"' "$TMP_DIR/evaluate.json"; then
    echo "OK   la respuesta incluye la alerta HIGH_AMOUNT"
  else
    echo "FAIL la respuesta 201 no contiene ruleCode HIGH_AMOUNT"
    FAILURES=$((FAILURES + 1))
  fi
else
  cat "$TMP_DIR/evaluate.json"; echo
fi

echo "==> POST /transactions/evaluate (reenvío del mismo evento)"
CODE="$(curl -sS -o "$TMP_DIR/idempotent.json" -w '%{http_code}' -X POST \
  -H "Host: $FQDN" -H 'Content-Type: application/json' \
  --data-binary "@$TMP_DIR/event-high-amount-fresh.json" \
  "$BASE_URL/transactions/evaluate")"
check "POST evaluate reenviado (idempotente)" 200 "$CODE"
if [ "$CODE" = "200" ]; then
  if grep -Eq '"alerts"[[:space:]]*:[[:space:]]*\[[[:space:]]*\]' "$TMP_DIR/idempotent.json"; then
    echo "OK   la respuesta 200 trae alerts vacío"
  else
    echo "FAIL la respuesta 200 no trae alerts vacío"
    FAILURES=$((FAILURES + 1))
  fi
else
  cat "$TMP_DIR/idempotent.json"; echo
fi

echo "==> POST /transactions/evaluate (transacción inválida)"
CODE="$(curl -sS -o "$TMP_DIR/invalid.json" -w '%{http_code}' -X POST \
  -H "Host: $FQDN" -H 'Content-Type: application/json' \
  --data-binary "@$BODY_DIR/event-invalid.json" \
  "$BASE_URL/transactions/evaluate")"
check "POST evaluate inválido" 400 "$CODE"
if [ "$CODE" != "400" ]; then
  cat "$TMP_DIR/invalid.json"; echo
fi

echo
if [ "$FAILURES" -gt 0 ]; then
  echo "Smoke test con $FAILURES fallo(s)." >&2
  exit 1
fi
echo "Smoke test OK ($VARIANT en $BASE_URL, Host: $FQDN)."
