#!/usr/bin/env bash
# Construye la imagen JVM del servicio. Se ejecuta desde la raíz del módulo.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
docker build -f docker/Dockerfile.jvm -t system-fraud-detector-service:jvm .
