#!/usr/bin/env bash
# Construye la imagen nativa (GraalVM/Mandrel) de system-fraud-detector-service y la
# publica en el ECR emulado de Floci.
#
# Uso (desde cualquier directorio):
#   bash scripts/aws/build-and-push-native.sh
#
# Requisitos: Docker, AWS CLI y Floci en ejecución (por defecto http://localhost:4566).
# Variables opcionales:
#   ECR_REPOSITORY   (default: system-fraud-detector-service)
#   IMAGE_TAG        (default: native)
#   AWS_ENDPOINT_URL (default: http://localhost:4566)
#   AWS_DEFAULT_REGION (default: us-east-1)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SERVICE_DIR="$ROOT_DIR/microservices/system-fraud-detector-service"
REPO_NAME="${ECR_REPOSITORY:-system-fraud-detector-service}"
TAG="${IMAGE_TAG:-native}"

# Floci acepta credenciales dummy; si no se define el endpoint se asume el emulador local.
export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:4566}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"

command -v aws >/dev/null 2>&1 || { echo "Falta el AWS CLI (aws) en el PATH." >&2; exit 1; }
command -v docker >/dev/null 2>&1 || { echo "Falta docker en el PATH." >&2; exit 1; }

echo "==> Repositorio ECR: $REPO_NAME (endpoint $AWS_ENDPOINT_URL)"
if REPO_URI="$(aws ecr describe-repositories --repository-names "$REPO_NAME" \
      --query 'repositories[0].repositoryUri' --output text 2>/dev/null)" \
    && [ -n "$REPO_URI" ] && [ "$REPO_URI" != "None" ]; then
  echo "    existente: $REPO_URI"
else
  REPO_URI="$(aws ecr create-repository --repository-name "$REPO_NAME" \
    --query 'repository.repositoryUri' --output text)"
  echo "    creado: $REPO_URI"
fi

IMAGE_URI="${REPO_URI}:${TAG}"
REGISTRY_HOST="${REPO_URI%%/*}"

echo "==> docker login $REGISTRY_HOST"
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY_HOST"

echo "==> docker build $IMAGE_URI (Dockerfile.native; tarda varios minutos)"
cd "$SERVICE_DIR"
docker build --platform linux/amd64 -f docker/Dockerfile.native -t "$IMAGE_URI" .

echo "==> docker push $IMAGE_URI"
docker push "$IMAGE_URI"

echo "Listo: imagen publicada en $IMAGE_URI"
