# scripts/ — scripts de apoyo

Scripts del repo agrupados por destino:

- `db/`: **Flyway independiente** contra Neon (el esquema no lo migra la app).
- `aws/`: **despliegue local en AWS con Floci** (ECS Fargate emulado, ECR emulado y
  Secrets Manager emulado) usando la imagen nativa de GraalVM.
- `azure/`: **despliegue local en Azure con Floci-AZ** (Container Apps emulado y ACR
  emulado), con las variantes jvm y native y scale-to-zero (`minReplicas=0`).

El despliegue gestionado en **Google Cloud Run** va por GitHub Actions
(`.github/workflows/cloud-run.yml`, ver `CLOUDRUN.md`); no tiene scripts aquí.

## Estructura

```
scripts/
├── db/
│   └── migrate-neon.sh                 # Flyway independiente contra Neon
├── aws/
│   ├── build-and-push-image.sh         # [jvm|native] build + push al ECR emulado de Floci
│   ├── deploy-ecs.sh                   # [jvm|native] task definition + service ECS Fargate en Floci
│   └── smoke-test.sh                   # [jvm|native] health, 201 con alerta, 200 idempotente, 400
├── azure/
│   ├── build-and-push-image.sh         # [jvm|native] build + push al ACR emulado de Floci-AZ
│   ├── deploy-containerapps.sh         # [jvm|native] Container App en Floci-AZ (ARM por curl)
│   └── smoke-test.sh                   # [jvm|native] health, 201 con alerta, 200 idempotente, 400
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
Todas las variantes (`jvm|native`, default `native`) pueden coexistir como services
independientes: native publica en `localhost:8080` y jvm en `localhost:8081`.

| Script | Uso | Qué hace |
|---|---|---|
| `aws/build-and-push-image.sh` | `bash scripts/aws/build-and-push-image.sh [jvm\|native]` | Crea el repo ECR si falta, `docker login`, `docker build` de `docker/Dockerfile.<variante>` (`linux/amd64`) y `docker push` con tag `:<variante>`. Default: `native`. |
| `aws/deploy-ecs.sh` | `DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/aws/deploy-ecs.sh [jvm\|native]` | Crea/actualiza secretos (`DB_USER`/`DB_PASSWORD`) en Secrets Manager, renderiza `aws/ecs/task-definition-<variante>.json`, registra revisión y crea/actualiza el service `system-fraud-detector-service-<variante>` en ECS Fargate; espera la tarea `RUNNING`. |
| `aws/smoke-test.sh` | `bash scripts/aws/smoke-test.sh [jvm\|native]` | Verifica por HTTP (`localhost:8080` native / `localhost:8081` jvm): health UP, `POST /transactions/evaluate` 201 con `HIGH_AMOUNT`, reenvío 200 idempotente y `event-invalid.json` 400. |

```bash
bash scripts/aws/build-and-push-image.sh native   # o: jvm
DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/aws/deploy-ecs.sh native
bash scripts/aws/smoke-test.sh native

bash scripts/aws/build-and-push-image.sh jvm      # coexiste con native en 8081
DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/aws/deploy-ecs.sh jvm
bash scripts/aws/smoke-test.sh jvm
```

Detalle del flujo, recursos emulados y troubleshooting: [`../aws/README.md`](../aws/README.md).

## Despliegue local en Azure (Floci-AZ)

Requisitos: Docker Desktop con Floci-AZ en `http://localhost:4577`
(`docker compose -f azure/docker-compose.floci-az.yml up -d`; modo real con
`FLOCI_AZ_SERVICES_CONTAINER_APPS_MOCKED=false` y `FLOCI_AZ_SERVICES_ACR_MOCKED=false`)
y curl en el `PATH` (el plano ARM se llama por curl directo; Floci-AZ acepta cualquier
credencial). Las variantes (`jvm|native`, default `native`) coexisten como Container Apps
independientes en el managed environment `fraud-detector-local`; el ingress se llama por
el puerto `4577` con el header `Host: <fqdn>` (scale-to-zero: `minReplicas=0`).

| Script | Uso | Qué hace |
|---|---|---|
| `azure/build-and-push-image.sh` | `bash scripts/azure/build-and-push-image.sh [jvm\|native]` | Crea el registro ACR `frauddetectorlocal` si falta (ARM por curl), lee su `localPort` (5000), `docker build` de `docker/Dockerfile.<variante>` (`linux/amd64`) y `docker push` anónimo con tag `:<variante>`. Default: `native`. |
| `azure/deploy-containerapps.sh` | `DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/azure/deploy-containerapps.sh [jvm\|native]` | Crea resource group + managed environment (PUT idempotente) y crea/actualiza la Container App `system-fraud-detector-service-<variante>` con revisión nueva (`revisionSuffix` timestamp), secretos `db-user`/`db-password` vía `secretRef`, ingress externo `targetPort 8080` y `scale` `minReplicas=0`/`maxReplicas=5`; imprime el FQDN. |
| `azure/smoke-test.sh` | `bash scripts/azure/smoke-test.sh [jvm\|native]` | Descubre el FQDN por ARM y verifica con `Host: <fqdn>` en `localhost:4577`: health UP (reintenta hasta ~120 s por el scale-to-zero), `POST /transactions/evaluate` 201 con `HIGH_AMOUNT`, reenvío 200 idempotente y `event-invalid.json` 400. |

```bash
bash scripts/azure/build-and-push-image.sh native   # o: jvm
DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/azure/deploy-containerapps.sh native
bash scripts/azure/smoke-test.sh native

bash scripts/azure/build-and-push-image.sh jvm      # coexiste con native (otro FQDN)
DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/azure/deploy-containerapps.sh jvm
bash scripts/azure/smoke-test.sh jvm
```

Detalle del flujo, recursos emulados y troubleshooting:
[`../azure/README.md`](../azure/README.md).

## Imágenes del servicio

Las imágenes (jvm y native) también se pueden construir localmente desde la carpeta del
microservicio:

```bash
cd microservices/system-fraud-detector-service
docker build -f docker/Dockerfile.jvm    -t system-fraud-detector-service:jvm .
docker build -f docker/Dockerfile.native -t system-fraud-detector-service:native .
```
