# scripts/ — scripts de apoyo

Scripts del repo agrupados por destino:

- `db/`: **Flyway independiente** contra Neon (el esquema no lo migra la app).
- `aws/`: **despliegue local en AWS con Floci** (ECS Fargate emulado, ECR emulado y
  Secrets Manager emulado) usando la imagen nativa de GraalVM.

El despliegue gestionado en **Google Cloud Run** va por GitHub Actions
(`.github/workflows/cloud-run.yml`, ver `CLOUDRUN.md`); no tiene scripts aquí.

## Estructura

```
scripts/
├── db/
│   └── migrate-neon.sh                 # Flyway independiente contra Neon
├── aws/
│   ├── build-and-push-native.sh        # build native + push al ECR emulado de Floci
│   ├── deploy-ecs.sh                   # task definition + service ECS Fargate en Floci
│   └── smoke-test.sh                   # health, 201 con alerta, 200 idempotente, 400
└── README.md
```

## Esquema (Flyway independiente)

### `scripts/db/migrate-neon.sh`

Aplica `flyway/sql/` contra Neon con la imagen oficial de Flyway, **fuera** del
microservicio (la app no migra al arrancar). Necesita `DB_URL`, `DB_USER` y
`DB_PASSWORD` (conexión directa de Neon, sin `-pooler`):

```bash
DB_URL="jdbc:postgresql://<ep>...aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="..." \
bash scripts/db/migrate-neon.sh
```

## Despliegue local en AWS (Floci)

Requisitos: Docker Desktop con Floci en `http://localhost:4566` (compose con
`FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true` y
`FLOCI_SERVICES_ECR_URI_STYLE=path`) y AWS CLI en el `PATH`. Los scripts asumen los
valores por defecto de Floci (`AWS_ENDPOINT_URL=http://localhost:4566`,
`AWS_DEFAULT_REGION=us-east-1`, credenciales dummy) si no están en el entorno.

| Script | Uso | Qué hace |
|---|---|---|
| `aws/build-and-push-native.sh` | `bash scripts/aws/build-and-push-native.sh` | Crea el repo ECR si falta, `docker login`, `docker build` de `docker/Dockerfile.native` (`linux/amd64`) y `docker push` como `:native`. Default: `jvm` no aplica; tag `native`. |
| `aws/deploy-ecs.sh` | `DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/aws/deploy-ecs.sh` | Crea/actualiza secretos (`DB_USER`/`DB_PASSWORD`) en Secrets Manager, renderiza `aws/ecs/task-definition-native.json`, registra revisión y crea/actualiza el service ECS Fargate; espera la tarea `RUNNING`. |
| `aws/smoke-test.sh` | `bash scripts/aws/smoke-test.sh` | Verifica por HTTP `http://localhost:8080/...`: health UP, `POST /transactions/evaluate` 201 con `HIGH_AMOUNT`, reenvío 200 idempotente y `event-invalid.json` 400. |

```bash
bash scripts/aws/build-and-push-native.sh
DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/aws/deploy-ecs.sh
bash scripts/aws/smoke-test.sh
```

Detalle del flujo, recursos emulados y troubleshooting: [`../aws/README.md`](../aws/README.md).

## Imágenes del servicio

Las imágenes (jvm y native) también se pueden construir localmente desde la carpeta del
microservicio:

```bash
cd microservices/system-fraud-detector-service
docker build -f docker/Dockerfile.jvm    -t system-fraud-detector-service:jvm .
docker build -f docker/Dockerfile.native -t system-fraud-detector-service:native .
```
