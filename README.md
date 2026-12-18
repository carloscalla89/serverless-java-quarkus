# serverless-java-quarkus — system-fraud-detector-service

Backend request-driven que evalúa transacciones de fraude por HTTP
(`POST /transactions/evaluate`) y registra alertas en PostgreSQL. Arquitectura Clean
Architecture + Hexagonal. Se despliega en **Google Cloud Run** (scale-to-zero) y usa
**Neon** (PostgreSQL serverless) como base de datos.

> La ingesta por Kafka se retiró del microservicio: el servicio es puramente
> request-driven. El esquema de la BD lo aplica Flyway de forma externa
> (`scripts/db/migrate-neon.sh`); la app no migra al arrancar.

El plan del proyecto está en [PLAN.md](PLAN.md) y la arquitectura de la demo en
[docs/demo-cloudrun-mermaid.md](docs/demo-cloudrun-mermaid.md).

## Layout

```
├── microservices/
│   └── system-fraud-detector-service/   # servicio Quarkus (ver su README.md y AGENTS.md)
│       └── docker/                      # Dockerfile.jvm y Dockerfile.native
├── scripts/
│   ├── README.md                        # scripts de apoyo
│   ├── db/
│   │   └── migrate-neon.sh              # Flyway independiente contra Neon
│   ├── aws/
│   │   ├── build-and-push-image.sh      # [jvm|native] build + push al ECR emulado de Floci
│   │   ├── deploy-ecs.sh                # [jvm|native] ECS Fargate emulado en Floci
│   │   └── smoke-test.sh                # [jvm|native] verificación HTTP del despliegue local
│   └── azure/
│       ├── build-and-push-image.sh      # [jvm|native] build + push al ACR emulado de Floci-AZ
│       ├── deploy-containerapps.sh      # [jvm|native] Container Apps emulado en Floci-AZ
│       └── smoke-test.sh                # [jvm|native] verificación HTTP del despliegue local
├── aws/
│   ├── README.md                        # guía Floci (ECS Fargate + ECR + Secrets Manager)
│   └── ecs/
│       ├── task-definition-native.json  # plantilla del task definition Fargate native
│       └── task-definition-jvm.json     # plantilla del task definition Fargate jvm
├── azure/
│   ├── README.md                        # guía Floci-AZ (Container Apps + ACR)
│   └── docker-compose.floci-az.yml      # compose del emulador Floci-AZ (modo real)
├── docs/
│   ├── demo-cloudrun-mermaid.md         # diagramas de la demo en Cloud Run
│   ├── demo-ecs-fargate-mermaid.md      # diagramas de la demo en ECS Fargate con Floci
│   └── demo-containerapps-mermaid.md    # diagramas de la demo en Container Apps con Floci-AZ
├── PLAN.md
└── README.md
```

## Documentación por carpeta

| Documento | Qué cubre |
|---|---|
| [`microservices/system-fraud-detector-service/README.md`](microservices/system-fraud-detector-service/README.md) | Arquitectura, endpoints, contrato del evento y build JVM/native del servicio |
| [`microservices/system-fraud-detector-service/AGENTS.md`](microservices/system-fraud-detector-service/AGENTS.md) | Convenciones y decisiones cerradas del código |
| [`scripts/README.md`](scripts/README.md) | Flyway externo contra Neon y scripts de despliegue (AWS local con Floci y Azure local con Floci-AZ) |
| [`aws/README.md`](aws/README.md) | Despliegue local en AWS: GraalVM native en ECS Fargate emulado con Floci |
| [`azure/README.md`](azure/README.md) | Despliegue local en Azure: jvm y native en Container Apps emulado con Floci-AZ |
| [`docs/demo-cloudrun-mermaid.md`](docs/demo-cloudrun-mermaid.md) | Diagramas Mermaid de la demo en Cloud Run y GitHub Actions |
| [`docs/demo-ecs-fargate-mermaid.md`](docs/demo-ecs-fargate-mermaid.md) | Diagramas Mermaid de la demo en ECS Fargate local con Floci (jvm y native) |
| [`docs/demo-containerapps-mermaid.md`](docs/demo-containerapps-mermaid.md) | Diagramas Mermaid de la demo en Container Apps local con Floci-AZ (jvm y native) |
| [`microservices/system-fraud-detector-service/postman/README.md`](microservices/system-fraud-detector-service/postman/README.md) | Colección y entorno Postman |
| [`PLAN.md`](PLAN.md) | Plan completo del proyecto |
| [`AGENTS.md`](AGENTS.md) | Convenciones del repo y entorno |

## Recursos externos

- **Base de datos**: Neon (PostgreSQL serverless), configurada por `DB_URL`/`DB_USER`/
  `DB_PASSWORD` (las credenciales no están en el repo).
- **Despliegue**: Google Cloud Run; la app escucha en `$PORT`
  (`quarkus.http.port=${PORT:8080}`).

## Prerrequisitos

- Java 21 y Maven 3.9.x (o el `mvnw` del módulo)
- Docker (build de imágenes)
- `gcloud` CLI (despliegue en Cloud Run)
- Credenciales de Neon en el entorno (`DB_URL`, `DB_USER`, `DB_PASSWORD`)

## Puesta en marcha end-to-end

```bash
# 1. Aplicar el esquema en Neon (Flyway externo; la app no migra al arrancar)
DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="..." \
bash scripts/db/migrate-neon.sh

# 2. Construir la imagen (jvm por defecto; o: native)
cd microservices/system-fraud-detector-service
docker build -f docker/Dockerfile.jvm -t system-fraud-detector-service:jvm .

# 3. Desarrollo local contra Neon
export DB_URL=... DB_USER=... DB_PASSWORD=...
./mvnw quarkus:dev          # http://localhost:8080

# 4. Verificar salud
curl http://localhost:8080/api/v1/system/fraud-detector-service/q/health/ready

# 5. Evaluar una transacción de ejemplo (201 con alerta)
curl -X POST \
  -H 'Content-Type: application/json' \
  --data @postman/bodies/event-high-amount.json \
  http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate

# 6. Ver las alertas generadas (Neon)
psql "postgresql://<usuario>:<password>@<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
  -c "SELECT rule_code, account_id, amount, status FROM fraud_alert ORDER BY detected_at DESC;"

# 7. (Opcional) Ejecutar la colección de Postman `serverless-java-quarkus` (carpeta
#    `system-fraud-detector-service`, entorno `serverless-java-quarkus-env`): Health -> Evaluate ->
#    Alerts -> Errors  (microservices/system-fraud-detector-service/postman/)
```

## Resultado esperado de los eventos de ejemplo

| POST `event-*.json` | Resultado |
|---|---|
| `event-high-amount.json` (6500 USD, GT→GT) | **201** + alerta `HIGH_AMOUNT` |
| `event-international-transfer.json` (1200 USD, GT→US) | **201** + alerta `INTERNATIONAL_TRANSFER` |
| `event-normal-transaction.json` (250 USD, PAYMENT) | **200** con `data.alerts: []` (sin alerta) |
| `event-invalid.json` (sin eventId, amount negativo) | **400** con `ErrorResponseDto` |

Reenviar el mismo `eventId` no duplica alertas (`UNIQUE (event_id, rule_code)`): responde
**200** con `data.alerts: []`. En ambos casos `data` trae `{ eventId, transactionId, alerts }`.

## Variantes jvm / native

Las dos variantes comparten la misma BD (Neon) y difieren solo en la imagen y en los
recursos recomendados:

| Variante | Imagen | Cold start | Recursos sugeridos (Cloud Run) |
|---|---|---|---|
| jvm | `docker/Dockerfile.jvm` (UBI9 + run-java.sh) | segundos | 1 vCPU / 1 Gi |
| native | `docker/Dockerfile.native` (Mandrel 25) | milisegundos | 1 vCPU / 512 Mi |

## Despliegue local en AWS (Floci, variantes jvm y native)

Además de Cloud Run, las imágenes **native** (GraalVM/Mandrel) y **jvm** se pueden
desplegar en un **AWS emulado local** con [Floci](https://floci.io/floci/) en Docker
Desktop: ECS Fargate + ECR + Secrets Manager emulados, conectados a la misma BD de Neon.
Cada variante es un service independiente y coexisten: native en `localhost:8080` y jvm en
`localhost:8081`.

```bash
# Floci en http://localhost:4566 (compose con FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true
# y FLOCI_SERVICES_ECR_URI_STYLE=path) y AWS CLI en el PATH.

# 1. Build + push al ECR emulado (jvm|native; default native)
bash scripts/aws/build-and-push-image.sh native
bash scripts/aws/build-and-push-image.sh jvm

# 2. Task definition + service ECS Fargate (secretos en Secrets Manager emulado)
export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
export DB_USER="neondb_owner" DB_PASSWORD="<password>"
bash scripts/aws/deploy-ecs.sh native   # http://localhost:8080
bash scripts/aws/deploy-ecs.sh jvm      # http://localhost:8081

# 3. Prueba de humo HTTP (health, 201, 200 idempotente, 400)
bash scripts/aws/smoke-test.sh native
bash scripts/aws/smoke-test.sh jvm
```

La API queda en `http://localhost:8080/api/v1/system/fraud-detector-service` (native) y
`http://localhost:8081/api/v1/system/fraud-detector-service` (jvm). Detalle del flujo,
recursos emulados y troubleshooting en [aws/README.md](aws/README.md).

## Despliegue local en Azure (Floci-AZ, variantes jvm y native)

Las mismas imágenes **native** y **jvm** también se despliegan en un **Azure emulado
local** con [Floci-AZ](https://floci.io/floci-az/) en Docker Desktop: **Azure Container
Apps** + **ACR** emulados, conectados a la misma BD de Neon. Cada variante es una
Container App independiente en el mismo managed environment, con **scale-to-zero**
(`minReplicas=0`: Floci-AZ arranca la réplica en el primer request). El ingress de ambas
se llama por el puerto `4577` distinguiéndolas con el header `Host: <fqdn>`.

```bash
# Floci-AZ en http://localhost:4577 (compose del repo, modo real con Docker)
docker compose -f azure/docker-compose.floci-az.yml up -d

# 1. Build + push al ACR emulado (jvm|native; default native)
bash scripts/azure/build-and-push-image.sh native
bash scripts/azure/build-and-push-image.sh jvm

# 2. Resource group + managed environment + Container App (secretos db-user/db-password)
export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
export DB_USER="neondb_owner" DB_PASSWORD="<password>"
bash scripts/azure/deploy-containerapps.sh native   # imprime su FQDN
bash scripts/azure/deploy-containerapps.sh jvm      # imprime su FQDN

# 3. Prueba de humo HTTP (health, 201, 200 idempotente, 400)
bash scripts/azure/smoke-test.sh native
bash scripts/azure/smoke-test.sh jvm
```

La API queda en `http://localhost:4577/api/v1/system/fraud-detector-service` con
`Host: <fqdn de la variante>`. Detalle del flujo, recursos emulados y troubleshooting en
[azure/README.md](azure/README.md); diagramas en
[docs/demo-containerapps-mermaid.md](docs/demo-containerapps-mermaid.md).

## Scale-to-zero

En Cloud Run el servicio escala a 0 sin tráfico y se reactiva en la siguiente petición
(cold start). Para minimizarlo: pool de BD perezoso (`initial-size=0`/`min-size=0`),
`--cpu-boost` y startup probe sobre `/q/health/live`.

## Persistencia

La BD vive en Neon, así que sobrevive a reinicios y redeploys.
