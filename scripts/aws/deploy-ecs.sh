#!/usr/bin/env bash
# Despliega system-fraud-detector-service (imagen jvm o native ya publicada en ECR)
# como servicio ECS Fargate en Floci, apuntando a la misma base de datos Neon.
# Cada variante es un service independiente que coexiste con la otra en el cluster:
# native publica su puerto en localhost:8080 y jvm en localhost:8081.
#
# Uso (desde cualquier directorio):
#   export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
#   export DB_USER="neondb_owner" DB_PASSWORD="<password>"
#   bash scripts/aws/deploy-ecs.sh [jvm|native]   (default: native)
#
# Qué hace (idempotente, pensado para Floci local):
#   1. Verifica el repositorio ECR y apunta a la imagen :<variante> ya publicada.
#   2. Crea/actualiza los secretos DB_USER y DB_PASSWORD en Secrets Manager (emulado).
#   3. Renderiza aws/ecs/task-definition-<variante>.json (Fargate, awsvpc, awslogs).
#   4. Registra una nueva revisión del task definition y crea/actualiza el service ECS
#      (desiredCount=1, launchType=FARGATE) en la subnet por defecto del VPC emulado.
#   5. Espera a que la tarea quede RUNNING.
#
# Requisitos: AWS CLI, Floci en ejecución (http://localhost:4566) y la imagen publicada
# con scripts/aws/build-and-push-image.sh <variante>. Para acceder por HTTP desde el
# host, Floci debe arrancarse con FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true.
#
# Variables opcionales:
#   ECR_REPOSITORY   (default: system-fraud-detector-service)
#   IMAGE_TAG        (default: <variante>)
#   ECS_CLUSTER      (default: fraud-detector-local)
#   ECS_SERVICE      (default: system-fraud-detector-service-<variante>)
#   SECRET_DB_USER     (default: fraud-detector/db-user)
#   SECRET_DB_PASSWORD (default: fraud-detector/db-password)
#   AWS_ENDPOINT_URL   (default: http://localhost:4566)
#   AWS_DEFAULT_REGION (default: us-east-1)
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
  DEFAULT_HOST_PORT=8081
else
  DEFAULT_HOST_PORT=8080
fi
HOST_PORT="${HOST_PORT:-$DEFAULT_HOST_PORT}"
TASK_TEMPLATE="$ROOT_DIR/aws/ecs/task-definition-$VARIANT.json"

REPO_NAME="${ECR_REPOSITORY:-system-fraud-detector-service}"
TAG="${IMAGE_TAG:-$VARIANT}"
CLUSTER_NAME="${ECS_CLUSTER:-fraud-detector-local}"
SERVICE_NAME="${ECS_SERVICE:-system-fraud-detector-service-$VARIANT}"
SECRET_USER_NAME="${SECRET_DB_USER:-fraud-detector/db-user}"
SECRET_PASS_NAME="${SECRET_DB_PASSWORD:-fraud-detector/db-password}"

export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:4566}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"

: "${DB_URL:?Falta DB_URL (connection string de Neon, no se commitea)}"
: "${DB_USER:?Falta DB_USER (credencial de Neon, no se commitea)}"
: "${DB_PASSWORD:?Falta DB_PASSWORD (credencial de Neon, no se commitea)}"

command -v aws >/dev/null 2>&1 || { echo "Falta el AWS CLI (aws) en el PATH." >&2; exit 1; }
[ -f "$TASK_TEMPLATE" ] || { echo "No existe $TASK_TEMPLATE" >&2; exit 1; }

# Reemplaza un placeholder literal en un archivo (sin interpretar &, \, ni /).
replace_placeholder() {
  local file="$1" placeholder="$2" value="$3" tmp
  tmp="$(mktemp)"
  PLACEHOLDER="$placeholder" VALUE="$value" awk '
    BEGIN { ph = ENVIRON["PLACEHOLDER"]; val = ENVIRON["VALUE"] }
    {
      line = $0; out = ""
      while ((i = index(line, ph)) > 0) {
        out = out substr(line, 1, i - 1) val
        line = substr(line, i + length(ph))
      }
      print out line
    }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

# Crea o actualiza un secreto en Secrets Manager y devuelve su ARN.
ensure_secret() {
  local name="$1" value="$2" arn
  if arn="$(aws secretsmanager describe-secret --secret-id "$name" \
        --query 'ARN' --output text 2>/dev/null)" \
      && [ -n "$arn" ] && [ "$arn" != "None" ]; then
    aws secretsmanager put-secret-value --secret-id "$name" --secret-string "$value" >/dev/null
  else
    arn="$(aws secretsmanager create-secret --name "$name" --secret-string "$value" \
      --query 'ARN' --output text)"
  fi
  printf '%s\n' "$arn"
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Imagen ECR ($REPO_NAME:$TAG)"
if REPO_URI="$(aws ecr describe-repositories --repository-names "$REPO_NAME" \
      --query 'repositories[0].repositoryUri' --output text 2>/dev/null)" \
    && [ -n "$REPO_URI" ] && [ "$REPO_URI" != "None" ]; then
  IMAGE_URI="${REPO_URI}:${TAG}"
else
  echo "No existe el repositorio ECR '$REPO_NAME'. Ejecuta primero scripts/aws/build-and-push-image.sh $VARIANT." >&2
  exit 1
fi
echo "    $IMAGE_URI"

echo "==> Secretos de BD en Secrets Manager (emulado)"
DB_USER_SECRET_ARN="$(ensure_secret "$SECRET_USER_NAME" "$DB_USER")"
DB_PASSWORD_SECRET_ARN="$(ensure_secret "$SECRET_PASS_NAME" "$DB_PASSWORD")"
echo "    $DB_USER_SECRET_ARN"
echo "    $DB_PASSWORD_SECRET_ARN"

echo "==> Red y cluster ECS"
SUBNET_ID="$(aws ec2 describe-subnets --filters Name=default-for-az,Values=true \
  --query 'Subnets[0].SubnetId' --output text)"
SECURITY_GROUP_ID="$(aws ec2 describe-security-groups --filters Name=group-name,Values=default \
  --query 'SecurityGroups[0].GroupId' --output text)"
if [ -z "$SUBNET_ID" ] || [ "$SUBNET_ID" = "None" ] || [ -z "$SECURITY_GROUP_ID" ] || [ "$SECURITY_GROUP_ID" = "None" ]; then
  echo "No se encontró subnet o security group por defecto en el VPC emulado." >&2
  exit 1
fi
echo "    subnet: $SUBNET_ID  security group: $SECURITY_GROUP_ID"
aws ecs create-cluster --cluster-name "$CLUSTER_NAME" --query 'cluster.clusterName' --output text >/dev/null

echo "==> Task definition ($VARIANT: Fargate, awsvpc, awslogs)"
cp "$TASK_TEMPLATE" "$TMP_DIR/task-definition.json"
replace_placeholder "$TMP_DIR/task-definition.json" "__IMAGE_URI__" "$IMAGE_URI"
replace_placeholder "$TMP_DIR/task-definition.json" "__DB_URL__" "$DB_URL"
replace_placeholder "$TMP_DIR/task-definition.json" "__DB_USER_SECRET_ARN__" "$DB_USER_SECRET_ARN"
replace_placeholder "$TMP_DIR/task-definition.json" "__DB_PASSWORD_SECRET_ARN__" "$DB_PASSWORD_SECRET_ARN"
replace_placeholder "$TMP_DIR/task-definition.json" "__AWS_REGION__" "$AWS_DEFAULT_REGION"
TASK_DEF_ARN="$(cd "$TMP_DIR" && aws ecs register-task-definition \
  --cli-input-json file://task-definition.json \
  --query 'taskDefinition.taskDefinitionArn' --output text)"
echo "    $TASK_DEF_ARN"

echo "==> Service ECS ($SERVICE_NAME)"
NETWORK_CONFIGURATION="awsvpcConfiguration={subnets=[$SUBNET_ID],securityGroups=[$SECURITY_GROUP_ID],assignPublicIp=ENABLED}"
DEPLOYMENT_CONFIGURATION="minimumHealthyPercent=0,maximumPercent=200"
EXISTING_SERVICE="$(aws ecs describe-services --cluster "$CLUSTER_NAME" --services "$SERVICE_NAME" \
  --query 'services[0].serviceName' --output text 2>/dev/null || true)"

if [ -n "$EXISTING_SERVICE" ] && [ "$EXISTING_SERVICE" != "None" ]; then
  aws ecs update-service \
    --cluster "$CLUSTER_NAME" --service "$SERVICE_NAME" \
    --task-definition "$TASK_DEF_ARN" --desired-count 1 \
    --force-new-deployment \
    --deployment-configuration "$DEPLOYMENT_CONFIGURATION" \
    --query 'service.serviceName' --output text >/dev/null
  echo "    actualizado (nueva revisión + force-new-deployment)"
else
  aws ecs create-service \
    --cluster "$CLUSTER_NAME" --service-name "$SERVICE_NAME" \
    --task-definition "$TASK_DEF_ARN" --desired-count 1 --launch-type FARGATE \
    --network-configuration "$NETWORK_CONFIGURATION" \
    --deployment-configuration "$DEPLOYMENT_CONFIGURATION" \
    --query 'service.serviceName' --output text >/dev/null
  echo "    creado"
fi

echo "==> Esperando a que la tarea esté RUNNING (hasta 120 s)..."
TASK_ARN=""
for _ in $(seq 1 60); do
  TASK_ARNS="$(aws ecs list-tasks --cluster "$CLUSTER_NAME" --service-name "$SERVICE_NAME" \
    --desired-status RUNNING --query 'taskArns' --output text 2>/dev/null || true)"
  if [ -n "$TASK_ARNS" ] && [ "$TASK_ARNS" != "None" ]; then
    TASK_STATUS="$(aws ecs describe-tasks --cluster "$CLUSTER_NAME" --tasks $TASK_ARNS \
      --query 'tasks[0].lastStatus' --output text 2>/dev/null || true)"
    case "$TASK_STATUS" in
      RUNNING)
        TASK_ARN="${TASK_ARNS%% *}"
        break
        ;;
      STOPPED)
        echo "La tarea se detuvo antes de quedar RUNNING:" >&2
        aws ecs describe-tasks --cluster "$CLUSTER_NAME" --tasks $TASK_ARNS \
          --query 'tasks[0].[stopCode,stoppedReason,containers[0].reason]' --output text >&2
        exit 1
        ;;
    esac
  fi
  sleep 2
done

if [ -z "$TASK_ARN" ]; then
  echo "Timeout esperando a que la tarea quede RUNNING." >&2
  exit 1
fi

echo
echo "Listo. Servicio ECS: $SERVICE_NAME (cluster $CLUSTER_NAME, variante $VARIANT)"
echo "  Tarea: $TASK_ARN"
echo "  URL local: http://localhost:$HOST_PORT/api/v1/system/fraud-detector-service"
echo "  Verifica con: bash scripts/aws/smoke-test.sh $VARIANT"
