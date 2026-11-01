#!/usr/bin/env bash
# Compila la app, construye la imagen JVM y la carga en el nodo de kind.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE_DIR="$ROOT_DIR/microservices/system-fraud-detector-service"
IMAGE="system-fraud-detector-service:jvm"
KIND_CLUSTER_NAME="${KIND_CLUSTER_NAME:-k8s-demos-cluster}"

cd "$SERVICE_DIR"

echo "==> mvn package"
./mvnw -B package -DskipTests

echo "==> docker build $IMAGE"
docker build -f docker/Dockerfile.jvm -t "$IMAGE" .

echo "==> kind load docker-image $IMAGE (cluster: $KIND_CLUSTER_NAME)"
kind load docker-image "$IMAGE" --name "$KIND_CLUSTER_NAME"

echo "==> rollout restart"
kubectl -n apps rollout restart deployment/system-fraud-detector-service || true

echo "Listo: $IMAGE cargada en kind."
