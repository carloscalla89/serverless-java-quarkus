#!/usr/bin/env bash
# Apaga los port-forwards de Kafka y Postgres que abre port-forward-local.sh.
#
#   Kafka    : localhost:9094
#   Postgres : localhost:5432
#
# En Windows usa `taskkill` porque `kill` de Git Bash no termina kubectl.exe
# (deja el puerto ocupado con "Only one usage of each socket address").
set -euo pipefail

KAFKA_LOCAL_PORT="${KAFKA_LOCAL_PORT:-9094}"
PG_LOCAL_PORT="${PG_LOCAL_PORT:-5432}"

# Imprime los PIDs que escuchan en el puerto local indicado.
port_pids() {
  if command -v lsof >/dev/null 2>&1; then
    lsof -ti tcp:"$1" 2>/dev/null || true
  else
    netstat -ano | tr -s ' ' | grep ":$1 " | grep -i LISTENING | awk '{print $NF}' | sort -u
  fi
}

# Cierra el puerto local, matando de forma fiable en Windows o Unix.
close_port() {
  local port="$1"
  local pids
  pids="$(port_pids "$port")"
  if [ -z "$pids" ]; then
    echo "  puerto ${port}: sin port-forward activo"
    return
  fi
  for pid in $pids; do
    echo "  puerto ${port}: cerrando proceso ${pid}"
    if command -v taskkill >/dev/null 2>&1; then
      taskkill //F //PID "$pid" >/dev/null 2>&1 || true
    else
      kill -9 "$pid" 2>/dev/null || true
    fi
  done
}

echo "Apagando port-forwards de Kafka y Postgres..."
close_port "$KAFKA_LOCAL_PORT"
close_port "$PG_LOCAL_PORT"
echo "Listo. Puertos ${KAFKA_LOCAL_PORT} y ${PG_LOCAL_PORT} liberados."
