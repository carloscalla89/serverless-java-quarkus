# serverless-java-quarkus — system-fraud-detector-service

Backend request-driven que evalúa transacciones de fraude por HTTP
(`POST /transactions/evaluate`) y registra alertas en PostgreSQL. Arquitectura Clean
Architecture + Hexagonal, con **Neon** (PostgreSQL serverless) como base de datos.

El mismo microservicio (imágenes `jvm` y `native`) se despliega en **tres demos** que
coexisten y comparten la misma BD de Neon:

| # | Demo | Nube | Compute | Guía | Diagramas |
|---|---|---|---|---|---|
| 1 | **Cloud Run** (nube real) | Google Cloud | Cloud Run (scale-to-zero) + GitHub Actions | [CLOUDRUN.md](CLOUDRUN.md) | [docs/demo-cloudrun-mermaid.md](docs/demo-cloudrun-mermaid.md) |
| 2 | **AWS local** (emulada) | AWS | ECS Fargate + ECR + Secrets Manager con [Floci](https://floci.io/floci/) | [aws/README.md](aws/README.md) | [docs/demo-ecs-fargate-mermaid.md](docs/demo-ecs-fargate-mermaid.md) |
| 3 | **Azure local** (emulada) | Azure | Container Apps + ACR con [Floci-AZ](https://floci.io/floci-az/) | [azure/README.md](azure/README.md) | [docs/demo-containerapps-mermaid.md](docs/demo-containerapps-mermaid.md) |

> La ingesta por Kafka se retiró del microservicio: el servicio es puramente
> request-driven. El esquema de la BD lo aplica Flyway de forma externa
> (`scripts/db/migrate-neon.sh`); la app no migra al arrancar.

El plan general del proyecto está en [PLAN.md](PLAN.md).

## Demo 1 — Cloud Run (Google Cloud real)

Despliegue gestionado con CI/CD por GitHub Actions (`.github/workflows/cloud-run.yml`):
build de las dos variantes al Artifact Registry, migración Flyway contra Neon y deploy de
dos servicios Cloud Run (`-jvm` y `-native`) que coexisten con scale-to-zero
(`--min-instances 0`). La app escucha en `$PORT` (`quarkus.http.port=${PORT:8080}`).

```bash
gcloud auth login && gcloud config set project <PROJECT_ID>
# Configurar el secret GCP_SA_KEY en GitHub y hacer push a main (o workflow_dispatch)
```

Guía completa (prerrequisitos, APIs, secrets, costos) en [CLOUDRUN.md](CLOUDRUN.md).

## Demo 2 — AWS local emulada (Floci)

[Floci](https://floci.io/floci/) en Docker Desktop (`http://localhost:4566`) emula
**ECS Fargate + ECR + Secrets Manager**. Cada variante es un service independiente que
coexiste: native en `localhost:8080` y jvm en `localhost:8081`. Requiere AWS CLI.

```bash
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

Detalle, recursos emulados y troubleshooting en [aws/README.md](aws/README.md); scripts
en `scripts/aws/` (ver [scripts/README.md](scripts/README.md)).

## Demo 3 — Azure local emulada (Floci-AZ)

[Floci-AZ](https://floci.io/floci-az/) en Docker Desktop (`http://localhost:4577`) emula
**Azure Container Apps + ACR**. Cada variante es una Container App independiente en el
mismo managed environment, con scale-to-zero (`minReplicas=0`: la réplica arranca en el
primer request). El ingress se llama por el puerto `4577` distinguiendo cada app con el
header `Host: <fqdn>`. Requiere solo `curl` (el plano ARM se llama por curl directo).

```bash
# Floci-AZ con el compose del repo (modo real con Docker; UI en localhost:4501)
docker compose -f azure/docker-compose.floci-az.yml up -d

# 1. Build + push al ACR emulado (localhost:5000, anónimo)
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

### Headers `Host` para llamar a cada variante

El ingress de Floci-AZ enruta por FQDN, no por puerto: todas las llamadas van a
`http://localhost:4577` **con el header `Host` de la variante** que quieras atacar:

| Variante | Header `Host` |
|---|---|
| native | `Host: system-fraud-detector-service-native.fraud-detector-local.f76528e8113a368b81dec828cafcb5f3.azurecontainerapps.io` |
| jvm | `Host: system-fraud-detector-service-jvm.fraud-detector-local.f76528e8113a368b81dec828cafcb5f3.azurecontainerapps.io` |

```bash
# native: salud (el primer request despierta la réplica: minReplicas=0)
curl -H "Host: system-fraud-detector-service-native.fraud-detector-local.f76528e8113a368b81dec828cafcb5f3.azurecontainerapps.io" \
  http://localhost:4577/api/v1/system/fraud-detector-service/q/health/ready

# jvm: evaluar una transacción
curl -X POST \
  -H "Host: system-fraud-detector-service-jvm.fraud-detector-local.f76528e8113a368b81dec828cafcb5f3.azurecontainerapps.io" \
  -H "Content-Type: application/json" \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json \
  http://localhost:4577/api/v1/system/fraud-detector-service/transactions/evaluate
```

El hash del FQDN (`f76528e8...`) deriva de la suscripción del emulador: si borras el
estado (`azure/data/`) o cambias de suscripción, cambia. El `deploy-containerapps.sh` lo
imprime al final, o se re-obtiene por ARM (sustituye `-native` por `-jvm`):

```bash
curl -s "http://localhost:4577/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/fraud-detector-local/providers/Microsoft.App/containerApps/system-fraud-detector-service-native?api-version=2025-07-01" \
  | tr -d '\n' | sed -n 's/.*"fqdn"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
```

Alternativa sin header en cada llamada: añade los FQDN al archivo `hosts` apuntando a
`127.0.0.1` y llama a `http://<fqdn>:4577/...`; en Postman, define el FQDN como variable
de entorno y ponlo como header `Host` a nivel de colección.

Detalle, recursos emulados y troubleshooting en [azure/README.md](azure/README.md); scripts
en `scripts/azure/` (ver [scripts/README.md](scripts/README.md)).

## Layout

```
├── microservices/
│   └── system-fraud-detector-service/   # servicio Quarkus (ver su README.md)
│       ├── docker/                      # Dockerfile.jvm y Dockerfile.native
│       └── postman/                     # colección + entorno Postman (ver su README.md)
├── scripts/
│   ├── README.md                        # scripts de apoyo (guía transversal)
│   ├── db/
│   │   └── migrate-neon.sh              # Flyway independiente contra Neon
│   ├── aws/                             # scripts de la Demo 2 (ECR + ECS Fargate)
│   │   ├── build-and-push-image.sh      # [jvm|native] build + push al ECR emulado de Floci
│   │   ├── deploy-ecs.sh                # [jvm|native] ECS Fargate emulado en Floci
│   │   └── smoke-test.sh                # [jvm|native] verificación HTTP del despliegue local
│   └── azure/                           # scripts de la Demo 3 (ACR + Container Apps)
│       ├── build-and-push-image.sh      # [jvm|native] build + push al ACR emulado de Floci-AZ
│       ├── deploy-containerapps.sh      # [jvm|native] Container Apps emulado en Floci-AZ
│       └── smoke-test.sh                # [jvm|native] verificación HTTP del despliegue local
├── aws/                                 # guía de la Demo 2
│   ├── README.md                        # Floci (ECS Fargate + ECR + Secrets Manager)
│   └── ecs/
│       ├── task-definition-native.json  # plantilla del task definition Fargate native
│       └── task-definition-jvm.json     # plantilla del task definition Fargate jvm
├── azure/                               # guía de la Demo 3
│   ├── README.md                        # Floci-AZ (Container Apps + ACR)
│   └── docker-compose.floci-az.yml      # compose del emulador Floci-AZ (modo real)
├── docs/                                # diagramas Mermaid por demo
│   ├── demo-cloudrun-mermaid.md         # Demo 1: Cloud Run + GitHub Actions
│   ├── demo-ecs-fargate-mermaid.md      # Demo 2: ECS Fargate con Floci (jvm y native)
│   └── demo-containerapps-mermaid.md    # Demo 3: Container Apps con Floci-AZ (jvm y native)
├── .github/workflows/cloud-run.yml      # CI/CD de la Demo 1
├── CLOUDRUN.md                          # guía de la Demo 1 (Cloud Run real)
├── PLAN.md
└── README.md
```

## Documentación por carpeta

| Documento | Qué cubre |
|---|---|
| [`microservices/system-fraud-detector-service/README.md`](microservices/system-fraud-detector-service/README.md) | Arquitectura, endpoints, contrato del evento y build JVM/native del servicio |
| [`microservices/system-fraud-detector-service/postman/README.md`](microservices/system-fraud-detector-service/postman/README.md) | Colección y entorno Postman |
| [`CLOUDRUN.md`](CLOUDRUN.md) | Demo 1: despliegue real en Google Cloud Run con GitHub Actions |
| [`scripts/README.md`](scripts/README.md) | Flyway externo contra Neon y los scripts de las demos AWS/Azure |
| [`aws/README.md`](aws/README.md) | Demo 2: despliegue local en AWS (ECS Fargate + ECR + Secrets Manager con Floci) |
| [`azure/README.md`](azure/README.md) | Demo 3: despliegue local en Azure (Container Apps + ACR con Floci-AZ) |
| [`docs/demo-cloudrun-mermaid.md`](docs/demo-cloudrun-mermaid.md) | Diagramas Mermaid de la Demo 1 |
| [`docs/demo-ecs-fargate-mermaid.md`](docs/demo-ecs-fargate-mermaid.md) | Diagramas Mermaid de la Demo 2 |
| [`docs/demo-containerapps-mermaid.md`](docs/demo-containerapps-mermaid.md) | Diagramas Mermaid de la Demo 3 |
| [`PLAN.md`](PLAN.md) | Plan completo del proyecto |
| [`AGENTS.md`](AGENTS.md) | Convenciones del repo y entorno |

## Puesta en marcha del servicio (desarrollo local)

Común a las tres demos: la app siempre apunta a Neon por variables de entorno.

```bash
# 1. Aplicar el esquema en Neon (Flyway externo; la app no migra al arrancar)
DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="..." \
bash scripts/db/migrate-neon.sh

# 2. Desarrollo local contra Neon
cd microservices/system-fraud-detector-service
export DB_URL=... DB_USER=... DB_PASSWORD=...
./mvnw quarkus:dev          # http://localhost:8080

# 3. Verificar salud
curl http://localhost:8080/api/v1/system/fraud-detector-service/q/health/ready

# 4. Evaluar una transacción de ejemplo (201 con alerta)
curl -X POST \
  -H 'Content-Type: application/json' \
  --data @postman/bodies/event-high-amount.json \
  http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate

# 5. Ver las alertas generadas (Neon)
psql "postgresql://<usuario>:<password>@<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
  -c "SELECT rule_code, account_id, amount, status FROM fraud_alert ORDER BY detected_at DESC;"

# 6. (Opcional) Ejecutar la colección de Postman `serverless-java-quarkus` (carpeta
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
Las verificaciones 201/200/400 son exactamente las que hacen los `smoke-test.sh` de las
demos AWS y Azure.

## Variantes jvm / native

Las dos variantes comparten la misma BD (Neon) y difieren solo en la imagen y en los
recursos:

| Variante | Imagen | Cold start | Cloud Run (Demo 1) | ECS Fargate (Demo 2) | Container Apps (Demo 3) |
|---|---|---|---|---|---|
| jvm | `docker/Dockerfile.jvm` (UBI9 + run-java.sh) | segundos | 1 vCPU / 1 Gi | 1 vCPU / 2 GiB (`localhost:8081`) | 1 CPU / 2 Gi |
| native | `docker/Dockerfile.native` (Mandrel 25) | milisegundos | 1 vCPU / 512 Mi | 0.5 vCPU / 1 GiB (`localhost:8080`) | 0.5 CPU / 1 Gi |

## Scale-to-zero

- **Demo 1 (Cloud Run)**: `--min-instances 0`; para minimizar el cold start, pool de BD
  perezoso (`initial-size=0`/`min-size=0`), `--cpu-boost` y startup probe sobre
  `/q/health/live`.
- **Demo 3 (Floci-AZ)**: `minReplicas=0`/`maxReplicas=5` en la Container App; Floci-AZ
  arranca la réplica Docker en el primer request al ingress.
- **Demo 2 (Floci)**: ECS Fargate emulado no escala a cero; el service mantiene
  `desiredCount=1`.

## Persistencia

La BD vive en Neon, así que sobrevive a reinicios y redeploys de las tres demos.

## Prerrequisitos

- Java 21 y Maven 3.9.x (o el `mvnw` del módulo)
- Docker (build de imágenes; Docker Desktop para los emuladores)
- Demo 1: `gcloud` CLI y proyecto de GCP
- Demo 2: AWS CLI y Floci en `http://localhost:4566`
- Demo 3: `curl` y Floci-AZ (compose del repo, `http://localhost:4577`)
- Credenciales de Neon en el entorno (`DB_URL`, `DB_USER`, `DB_PASSWORD`; nunca en el repo)
