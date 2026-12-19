#!/usr/bin/env bash
# Despliega system-fraud-detector-service (imagen jvm o native ya publicada en el ACR
# emulado) como Azure Container App sobre Floci-AZ, apuntando a la misma base de datos
# Neon. Cada variante es una Container App independiente que coexiste con la otra en el
# mismo managed environment; el ingress se proxya por el puerto 4577 con el header
# Host: <fqdn> (Floci-AZ no publica un puerto fijo por variante como el ECS de Floci).
#
# Uso (desde cualquier directorio):
#   export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
#   export DB_USER="neondb_owner" DB_PASSWORD="<password>"
#   bash scripts/azure/deploy-containerapps.sh [jvm|native]   (default: native)
#
# Qué hace (idempotente, pensado para Floci-AZ local; ARM por curl directo):
#   1. Crea el resource group y el managed environment (si no existen).
#   2. Localiza el data plane del ACR emulado (properties.localPort) para la imagen.
#   3. PUT de la Container App system-fraud-detector-service-<variante> con:
#      - secrets db-user/db-password (credenciales de Neon, nunca versionadas)
#        referenciados por secretRef en el env del contenedor; DB_URL como env plano,
#      - ingress externo en targetPort 8080 (PORT=8080 como env),
#      - scale minReplicas=0 / maxReplicas=5 (scale-to-zero: Floci-AZ arranca una
#        réplica en el primer request al ingress).
#      Cada ejecución usa un revisionSuffix nuevo (timestamp) para forzar una revisión
#      nueva tras rebuild de la imagen.
#   4. Imprime el FQDN de ingress para llamar por el puerto 4577 con Host: <fqdn>.
#
# Requisitos: curl y Floci-AZ en ejecución (http://localhost:4577) con
# FLOCI_AZ_SERVICES_CONTAINER_APPS_MOCKED=false y FLOCI_AZ_SERVICES_ACR_MOCKED=false,
# y la imagen publicada con scripts/azure/build-and-push-image.sh <variante>.
#
# Variables opcionales:
#   ACR_REGISTRY    (default: frauddetectorlocal)
#   IMAGE_TAG       (default: <variante>)
#   AZ_ENDPOINT_URL (default: http://localhost:4577)
#   SUBSCRIPTION    (default: la suscripción única que expone Floci-AZ, descubierta con
#                    GET /subscriptions; es la que lee la consola web)
#   RESOURCE_GROUP  (default: fraud-detector-local)
#   ACA_ENVIRONMENT (default: fraud-detector-local)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VARIANT="${1:-native}"

case "$VARIANT" in
  jvm|native) ;;
  *)
    echo "Variante no válida: '$VARIANT'. Usa: jvm | native" >&2
    exit 1
    ;;
esac

if [ "$VARIANT" = "jvm" ]; then
  CPU="1.0"; MEMORY="2Gi"
else
  CPU="0.5"; MEMORY="1Gi"
fi

AZ_ENDPOINT_URL="${AZ_ENDPOINT_URL:-http://localhost:4577}"
# La consola web de Floci-AZ solo lista los recursos de la suscripción única que expone
# el emulador (GET /subscriptions): se descubre en lugar de fijar un nombre, si no se
# pasa SUBSCRIPTION en el entorno.
SUBSCRIPTION="${SUBSCRIPTION:-$(curl -fsS "$AZ_ENDPOINT_URL/subscriptions?api-version=2022-12-01" 2>/dev/null \
  | tr -d '\n' | grep -o '"subscriptionId"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 \
  | sed 's/.*"\([^"]*\)"$/\1/')}"
SUBSCRIPTION="${SUBSCRIPTION:-00000000-0000-0000-0000-000000000001}"
RESOURCE_GROUP="${RESOURCE_GROUP:-fraud-detector-local}"
ACA_ENVIRONMENT="${ACA_ENVIRONMENT:-fraud-detector-local}"
REGISTRY_NAME="${ACR_REGISTRY:-frauddetectorlocal}"
TAG="${IMAGE_TAG:-$VARIANT}"
APP_NAME="system-fraud-detector-service-$VARIANT"
APP_API_VERSION="2025-07-01"
ACR_API_VERSION="2023-07-01"

RG_URL="$AZ_ENDPOINT_URL/subscriptions/$SUBSCRIPTION/resourceGroups/$RESOURCE_GROUP"
ENV_ID="/subscriptions/$SUBSCRIPTION/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.App/managedEnvironments/$ACA_ENVIRONMENT"
ENV_URL="$AZ_ENDPOINT_URL$ENV_ID"
APP_URL="$AZ_ENDPOINT_URL/subscriptions/$SUBSCRIPTION/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.App/containerApps/$APP_NAME"
ACR_URL="$AZ_ENDPOINT_URL/subscriptions/$SUBSCRIPTION/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.ContainerRegistry/registries/$REGISTRY_NAME"

: "${DB_URL:?Falta DB_URL (connection string de Neon, no se commitea)}"
: "${DB_USER:?Falta DB_USER (credencial de Neon, no se commitea)}"
: "${DB_PASSWORD:?Falta DB_PASSWORD (credencial de Neon, no se commitea)}"

command -v curl >/dev/null 2>&1 || { echo "Falta curl en el PATH." >&2; exit 1; }

# Extrae el valor de una propiedad JSON simple (string o número) de la respuesta ARM.
json_value() { # json key
  printf '%s' "$1" | tr -d '\n' \
    | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\{0,1\}\([^,\"}]*\)\"\{0,1\}.*/\1/p"
}

# Escapa un valor para incrustarlo como string JSON (backslash, comilla, tab).
json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\t/\\t/g'
}

# PUT ARM genérico con body JSON; falla si la respuesta no es 2xx.
arm_put() { # url body descripcion
  local code
  code="$(curl -sS -o /dev/null -w '%{http_code}' -X PUT "$1" \
    -H 'Content-Type: application/json' -d "$2")"
  case "$code" in
    2??) : ;;
    *)
      echo "Error creando/actualizando $3 (HTTP $code). ¿Floci-AZ en $AZ_ENDPOINT_URL?" >&2
      exit 1
      ;;
  esac
}

echo "==> Resource group ($RESOURCE_GROUP)"
arm_put "$RG_URL?api-version=2021-04-01" '{"location":"eastus"}' "el resource group"
echo "    listo (PUT idempotente)"

echo "==> Managed environment ($ACA_ENVIRONMENT)"
arm_put "$ENV_URL?api-version=$APP_API_VERSION" '{"location":"eastus","properties":{}}' "el managed environment"
echo "    listo (PUT idempotente)"

echo "==> Imagen ACR ($REGISTRY_NAME:$TAG)"
LOCAL_PORT="$(json_value "$(curl -fsS "$ACR_URL?api-version=$ACR_API_VERSION" 2>/dev/null || true)" localPort)"
if [ -z "$LOCAL_PORT" ]; then
  echo "No existe el registro ACR '$REGISTRY_NAME' o está en modo mocked." >&2
  echo "Ejecuta primero scripts/azure/build-and-push-image.sh $VARIANT." >&2
  exit 1
fi
IMAGE_URI="localhost:$LOCAL_PORT/$REGISTRY_NAME/system-fraud-detector-service:$TAG"
echo "    $IMAGE_URI"

REVISION_SUFFIX="r$(date +%Y%m%d%H%M%S)"

echo "==> Container App ($APP_NAME, revisión $REVISION_SUFFIX)"
# JSON con heredoc; DB_URL y las credenciales se escapan para incrustarse con seguridad
# (ni la URL ni los valores de los secretos se versionan en el repo).
DB_URL_JSON="$(json_escape "$DB_URL")"
DB_USER_JSON="$(json_escape "$DB_USER")"
DB_PASSWORD_JSON="$(json_escape "$DB_PASSWORD")"
APP_JSON="{
  \"location\": \"eastus\",
  \"properties\": {
    \"environmentId\": \"$ENV_ID\",
    \"configuration\": {
      \"activeRevisionsMode\": \"Single\",
      \"secrets\": [
        { \"name\": \"db-user\", \"value\": \"$DB_USER_JSON\" },
        { \"name\": \"db-password\", \"value\": \"$DB_PASSWORD_JSON\" }
      ],
      \"ingress\": { \"external\": true, \"targetPort\": 8080, \"transport\": \"auto\" }
    },
    \"template\": {
      \"revisionSuffix\": \"$REVISION_SUFFIX\",
      \"containers\": [{
        \"name\": \"system-fraud-detector-service\",
        \"image\": \"$IMAGE_URI\",
        \"env\": [
          { \"name\": \"PORT\", \"value\": \"8080\" },
          { \"name\": \"DB_URL\", \"value\": \"$DB_URL_JSON\" },
          { \"name\": \"DB_USER\", \"secretRef\": \"db-user\" },
          { \"name\": \"DB_PASSWORD\", \"secretRef\": \"db-password\" }
        ],
        \"resources\": { \"cpu\": $CPU, \"memory\": \"$MEMORY\" }
      }],
      \"scale\": { \"minReplicas\": 0, \"maxReplicas\": 5 }
    }
  }
}"
arm_put "$APP_URL?api-version=$APP_API_VERSION" "$APP_JSON" "la Container App"

echo "==> Esperando el FQDN de ingress (hasta 60 s)..."
FQDN=""
for _ in $(seq 1 30); do
  FQDN="$(json_value "$(curl -fsS "$APP_URL?api-version=$APP_API_VERSION" 2>/dev/null || true)" fqdn)"
  [ -n "$FQDN" ] && break
  sleep 2
done
if [ -z "$FQDN" ]; then
  echo "La Container App no devolvió el fqdn de ingress." >&2
  exit 1
fi

echo
echo "Listo. Container App: $APP_NAME (environment $ACA_ENVIRONMENT, variante $VARIANT)"
echo "  Imagen: $IMAGE_URI"
echo "  Scale-to-zero: minReplicas=0; Floci-AZ arranca la réplica en el primer request."
echo "  El ingress se llama por el puerto 4577 con el header Host: $FQDN, por ejemplo:"
echo "    curl -H \"Host: $FQDN\" $AZ_ENDPOINT_URL/api/v1/system/fraud-detector-service/q/health/ready"
echo "  Verifica con: bash scripts/azure/smoke-test.sh $VARIANT"
