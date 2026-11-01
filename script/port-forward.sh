#!/usr/bin/env bash
# Expone la app del cluster kind en el host (este cluster no tiene ingress-nginx
# ni puertos 80/443 mapeados). 8080 y 8081 suelen estar ocupados en esta máquina.
set -euo pipefail
PORT="${1:-8082}"
echo "App disponible en http://localhost:${PORT}/mitocode/api/v1/system/fraud-detector-service"
kubectl -n apps port-forward svc/system-fraud-detector-service "${PORT}:80"
