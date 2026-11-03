#!/usr/bin/env bash
# Aplica (crea o actualiza) el Secret con las credenciales de la BD en el
# namespace `apps`, sin escribir los valores en ningún archivo del repo.
#
# Uso:
#   NEON_DB_USER=neondb_owner NEON_DB_PASSWORD='...' \
#     bash scripts/apps/system-fraud-detector/apply-secrets.sh
#
# Si las variables no están definidas y el Secret ya existe, no hace nada:
# permite redeployar sin volver a exportar la password.
set -euo pipefail

NAMESPACE="${NAMESPACE:-apps}"
SECRET_NAME="${SECRET_NAME:-postgres-credentials}"

if [[ -z "${NEON_DB_USER:-}" || -z "${NEON_DB_PASSWORD:-}" ]]; then
  if kubectl -n "$NAMESPACE" get secret "$SECRET_NAME" >/dev/null 2>&1; then
    echo "AVISO: NEON_DB_USER/NEON_DB_PASSWORD no definidas; se reutiliza el Secret '$SECRET_NAME' existente." >&2
    exit 0
  fi
  echo "ERROR: faltan NEON_DB_USER y/o NEON_DB_PASSWORD y el Secret '$SECRET_NAME' no existe." >&2
  echo "       Ejecuta: NEON_DB_USER=... NEON_DB_PASSWORD='...' bash $0" >&2
  exit 1
fi

kubectl -n "$NAMESPACE" create secret generic "$SECRET_NAME" \
  --from-literal=username="$NEON_DB_USER" \
  --from-literal=password="$NEON_DB_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "Secret '$SECRET_NAME' aplicado en el namespace '$NAMESPACE'."
