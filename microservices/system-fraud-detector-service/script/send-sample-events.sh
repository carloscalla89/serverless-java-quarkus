#!/usr/bin/env bash
# Publica los eventos de ejemplo en el tópico fraud.transactions.v1.
# Lee los JSON de postman/bodies/ (fuente única) y antepone un header
# traceparent W3C para probar la propagación de la traza.
#
# Uso: bash script/send-sample-events.sh [evento...]
#   Sin argumentos envía los 4 eventos; con argumentos, solo los indicados
#   (event-high-amount, event-international-transfer, event-normal-transaction, event-invalid).
set -euo pipefail

# Git Bash (Windows) convierte rutas tipo /opt/... a rutas de Windows al pasarlas
# como argumentos a kubectl exec; se desactiva esa conversión.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL="*"

NAMESPACE="${KAFKA_NAMESPACE:-kafka}"
POD="${KAFKA_POD:-kafka-0}"
TOPIC="${KAFKA_TOPIC:-fraud.transactions.v1}"
BODIES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../postman/bodies" && pwd)"

hex() {
  # $1 = número de caracteres hex deseados (bytes * 2)
  od -An -N"$(($1 / 2))" -tx1 /dev/urandom | tr -d ' \n'
}

send_event() {
  local file="$1"
  local traceparent="00-$(hex 32)-$(hex 16)-01"
  # El mensaje informativo va a stderr: stdout está conectado al productor
  echo "Enviando $(basename "$file") (traceparent: $traceparent)" >&2
  # Con parse.headers=true el delimitador entre headers y valor es TAB
  printf 'traceparent:%s\t%s\n' "$traceparent" "$(tr -d '\n' < "$BODIES_DIR/$file")"
}

if [ "$#" -gt 0 ]; then
  EVENTS=("$@")
else
  EVENTS=(event-high-amount event-international-transfer event-normal-transaction event-invalid)
fi

{
  for event in "${EVENTS[@]}"; do
    send_event "$event.json"
  done
} | kubectl -n "$NAMESPACE" exec -i "$POD" -- \
  /opt/kafka/bin/kafka-console-producer.sh \
  --bootstrap-server localhost:9092 \
  --topic "$TOPIC" \
  --property parse.headers=true

echo "Eventos enviados. Verifica las alertas con:"
echo "  kubectl -n databases exec postgres-fraud-0 -- psql -U fraud -d fraud-detector-db \\"
echo "    -c \"SELECT rule_code, account_id, amount, status FROM fraud_alert ORDER BY detected_at DESC;\""
