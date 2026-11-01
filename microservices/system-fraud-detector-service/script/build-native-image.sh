#!/usr/bin/env bash
# Construye la imagen nativa del servicio (GraalVM/Mandrel 25). Tarda varios minutos.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
docker build -f docker/Dockerfile.native -t system-fraud-detector-service:native .
