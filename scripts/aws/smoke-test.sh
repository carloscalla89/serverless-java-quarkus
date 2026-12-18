#!/usr/bin/env bash
# Prueba de humo del despliegue local en Floci (ECS Fargate): health, evaluación con
# alerta (201), idempotencia (200) y transacción inválida (400) por HTTP.
#
# Uso (desde cualquier directorio):
#   bash scripts/aws/smoke-test.sh [jvm|native]   (default: native)
#
# Requisitos: curl y el servicio accesible en BASE_URL. Por defecto usa el puerto
# publicado por Floci para la variante: native 8080, jvm 8081.
#
# Variables opcionales:
#   BASE_URL (default: http://localhost:<puerto de la variante>/api/v1/system/fraud-detector-service)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BODY_DIR="$ROOT_DIR/microservices/system-fraud-detector-service/postman/bodies"
VARIANT="${1:-native}"

case "$VARIANT" in
  jvm) DEFAULT_PORT=8081 ;;
  native) DEFAULT_PORT=8080 ;;
  *)
    echo "Variante no válida: '$VARIANT'. Usa: jvm | native" >&2
    exit 1
    ;;
esac

PORT="${PORT:-$DEFAULT_PORT}"
BASE_URL="${BASE_URL:-http://localhost:$PORT/api/v1/system/fraud-detector-service}"
BASE_URL="${BASE_URL%/}"

command -v curl >/dev/null 2>&1 || { echo "Falta curl en el PATH." >&2; exit 1; }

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

echo "==> Smoke test variante $VARIANT en $BASE_URL"
echo "==> Health en $BASE_URL/q/health/ready"
HEALTH_CODE="000"
for _ in $(seq 1 30); do
  if HEALTH_CODE="$(curl -sS -o "$TMP_DIR/health.json" -w '%{http_code}' \
        "$BASE_URL/q/health/ready" 2>/dev/null)"; then
    if [ "$HEALTH_CODE" = "200" ] && grep -q '"status"[[:space:]]*:[[:space:]]*"UP"' "$TMP_DIR/health.json"; then
      break
    fi
  fi
  sleep 2
done
if [ "$HEALTH_CODE" != "200" ] || ! grep -q '"status"[[:space:]]*:[[:space:]]*"UP"' "$TMP_DIR/health.json" 2>/dev/null; then
  echo "FAIL health: el servicio no respondió UP en $BASE_URL (último código: $HEALTH_CODE)"
  echo "     ¿Floci se arrancó con FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true y la tarea está RUNNING?"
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
  -H 'Content-Type: application/json' \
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
  -H 'Content-Type: application/json' \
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
  -H 'Content-Type: application/json' \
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
echo "Smoke test OK ($VARIANT en $BASE_URL)."
