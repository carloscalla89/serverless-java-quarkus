#!/usr/bin/env bash
# Construye la imagen (jvm o native) de system-fraud-detector-service y la publica en
# el ACR emulado de Floci-AZ (data plane anónimo en localhost:<localPort>).
#
# Uso (desde cualquier directorio):
#   bash scripts/azure/build-and-push-image.sh [jvm|native]   (default: native)
#
# Requisitos: Docker, curl y Floci-AZ en ejecución (por defecto http://localhost:4577)
# con FLOCI_AZ_SERVICES_ACR_MOCKED=false (ver azure/docker-compose.floci-az.yml).
# Variables opcionales:
#   ACR_REGISTRY    (default: frauddetectorlocal; 5-50 letras/dígitos, sin guiones)
#   IMAGE_TAG       (default: <variante>)
#   AZ_ENDPOINT_URL (default: http://localhost:4577)
#   SUBSCRIPTION    (default: la suscripción única que expone Floci-AZ, descubierta con
#                    GET /subscriptions; es la que lee la consola web)
#   RESOURCE_GROUP  (default: fraud-detector-local)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SERVICE_DIR="$ROOT_DIR/microservices/system-fraud-detector-service"
VARIANT="${1:-native}"
REGISTRY_NAME="${ACR_REGISTRY:-frauddetectorlocal}"

case "$VARIANT" in
  jvm|native) ;;
  *)
    echo "Variante no válida: '$VARIANT'. Usa: jvm | native" >&2
    exit 1
    ;;
esac

TAG="${IMAGE_TAG:-$VARIANT}"
DOCKERFILE="docker/Dockerfile.$VARIANT"

AZ_ENDPOINT_URL="${AZ_ENDPOINT_URL:-http://localhost:4577}"
# La consola web de Floci-AZ solo lista los recursos de la suscripción única que expone
# el emulador (GET /subscriptions): se descubre en lugar de fijar un nombre, si no se
# pasa SUBSCRIPTION en el entorno.
SUBSCRIPTION="${SUBSCRIPTION:-$(curl -fsS "$AZ_ENDPOINT_URL/subscriptions?api-version=2022-12-01" 2>/dev/null \
  | tr -d '\n' | grep -o '"subscriptionId"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 \
  | sed 's/.*"\([^"]*\)"$/\1/')}"
SUBSCRIPTION="${SUBSCRIPTION:-00000000-0000-0000-0000-000000000001}"
RESOURCE_GROUP="${RESOURCE_GROUP:-fraud-detector-local}"
API_VERSION="2023-07-01"
REGISTRY_ARM_URL="$AZ_ENDPOINT_URL/subscriptions/$SUBSCRIPTION/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.ContainerRegistry/registries/$REGISTRY_NAME"

command -v curl >/dev/null 2>&1 || { echo "Falta curl en el PATH." >&2; exit 1; }
command -v docker >/dev/null 2>&1 || { echo "Falta docker en el PATH." >&2; exit 1; }

# Extrae el valor de una propiedad JSON simple (string o número) de la respuesta ARM.
json_value() { # json key
  printf '%s' "$1" | tr -d '\n' \
    | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\{0,1\}\([^,\"}]*\)\"\{0,1\}.*/\1/p"
}

# Floci-AZ acepta cualquier credencial; el plano ARM se llama con curl directo.
echo "==> Registro ACR: $REGISTRY_NAME (ARM en $AZ_ENDPOINT_URL)"
if curl -fsS -o /dev/null "$REGISTRY_ARM_URL?api-version=$API_VERSION" 2>/dev/null; then
  echo "    existente"
else
  # PUT idempotente del registro; el resource group lo crea el propio ARM de Floci-AZ.
  HTTP_CODE="$(curl -sS -o /dev/null -w '%{http_code}' -X PUT \
    "$REGISTRY_ARM_URL?api-version=$API_VERSION" \
    -H 'Content-Type: application/json' \
    -d '{"location":"eastus","sku":{"name":"Basic"},"properties":{"adminUserEnabled":true}}')"
  if [ "$HTTP_CODE" != "200" ] && [ "$HTTP_CODE" != "201" ]; then
    echo "No se pudo crear el registro ACR '$REGISTRY_NAME' (HTTP $HTTP_CODE)." >&2
    echo "¿Está Floci-AZ en ejecución en $AZ_ENDPOINT_URL?" >&2
    exit 1
  fi
  echo "    creado"
fi

# El data plane anónimo del ACR emulado vive en el puerto publicado del contenedor
# registry:2 compartido (5000 por defecto; Floci-AZ lo reporta en properties.localPort).
LOCAL_PORT="$(json_value "$(curl -fsS "$REGISTRY_ARM_URL?api-version=$API_VERSION")" localPort)"
if [ -z "$LOCAL_PORT" ]; then
  echo "El registro no reporta properties.localPort: ¿ACR en modo mocked?" >&2
  echo "Arranca Floci-AZ con FLOCI_AZ_SERVICES_ACR_MOCKED=false (azure/docker-compose.floci-az.yml)." >&2
  exit 1
fi

IMAGE_URI="localhost:$LOCAL_PORT/$REGISTRY_NAME/system-fraud-detector-service:$TAG"

if [ "$VARIANT" = "jvm" ]; then
  echo "==> docker build $IMAGE_URI ($DOCKERFILE)"
else
  echo "==> docker build $IMAGE_URI ($DOCKERFILE; la compilación nativa tarda varios minutos)"
fi
cd "$SERVICE_DIR"
docker build --platform linux/amd64 -f "$DOCKERFILE" -t "$IMAGE_URI" .

echo "==> docker push $IMAGE_URI (anónimo, sin login)"
docker push "$IMAGE_URI"

echo "Listo: imagen ($VARIANT) publicada en $IMAGE_URI"
echo "  Despliega con: DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/azure/deploy-containerapps.sh $VARIANT"
