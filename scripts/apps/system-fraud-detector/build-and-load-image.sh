#!/usr/bin/env bash
# Compila, construye la imagen (jvm|native) y la carga en el nodo de kind.
# Como el tag es fijo (:jvm / :native) y Knative no detecta el rebuild de la imagen,
# al final se fuerza una nueva revisión del Knative Service con un patch de anotación.
#
# Uso: bash scripts/apps/system-fraud-detector/build-and-load-image.sh [jvm|native]   (default: jvm)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SERVICE_DIR="$ROOT_DIR/microservices/system-fraud-detector-service"
VARIANT="${1:-jvm}"
IMAGE="kind.local/system-fraud-detector-service:$VARIANT"
KIND_CLUSTER_NAME="${KIND_CLUSTER_NAME:-k8s-demos-cluster}"

case "$VARIANT" in
  jvm|native) ;;
  *)
    echo "Variante no válida: '$VARIANT'. Usa: jvm | native" >&2
    exit 1
    ;;
esac

cd "$SERVICE_DIR"

if [ "$VARIANT" = "jvm" ]; then
  echo "==> mvn package"
  ./mvnw -B package -DskipTests

  echo "==> docker build $IMAGE"
  docker build -f docker/Dockerfile.jvm -t "$IMAGE" .
else
  # El Dockerfile.native compila el binario (-Pnative) dentro del builder Mandrel,
  # así que no hace falta el `mvn package` local.
  echo "==> docker build $IMAGE (compilación nativa, tarda varios minutos)"
  docker build -f docker/Dockerfile.native -t "$IMAGE" .
fi

echo "==> kind load docker-image $IMAGE (cluster: $KIND_CLUSTER_NAME)"
kind load docker-image "$IMAGE" --name "$KIND_CLUSTER_NAME"

echo "==> nueva revisión Knative (si el ksvc ya existe)"
# Cambiar una anotación del revision template obliga a Knative a crear revisión/pods
# nuevos, que resuelven de nuevo el tag contra la imagen recién cargada en kind.
kubectl -n apps patch "ksvc/system-fraud-detector-service-$VARIANT" --type merge \
  -p "{\"spec\":{\"template\":{\"metadata\":{\"annotations\":{\"demo/restartedAt\":\"$(date +%s)\"}}}}}" 2>/dev/null || true

echo "Listo: $IMAGE cargada en kind."
