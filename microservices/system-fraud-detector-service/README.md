# system-fraud-detector-service

Microservicio Quarkus 3.40.1.1 (Java 21) **request-driven**: recibe una transacción por
HTTP (`POST /transactions/evaluate`), evalúa reglas de fraude y registra alertas en
PostgreSQL. Expone además REST de consulta. El enfoque request-driven permite desplegarlo
en plataformas serverless con scale-to-zero (**Google Cloud Run**).

> La ingesta por Kafka se retiró del servicio: es puramente request-driven y la base de
> datos es Neon (PostgreSQL serverless).

## Reglas de negocio

| Código | Condición | Severidad |
|---|---|---|
| `HIGH_AMOUNT` | `amount > fraud.rules.high-amount.threshold` (default 5000 USD) | HIGH |
| `INTERNATIONAL_TRANSFER` | `TRANSFER` con `originCountry != destinationCountry` | MEDIUM |
| `RAPID_SUCCESSION` (opcional) | ≥ N alertas de la misma cuenta en X minutos | HIGH |

## Desarrollo local

El perfil `dev` apunta al PostgreSQL serverless de Neon leyendo `DB_URL`, `DB_USER` y
`DB_PASSWORD` del entorno; Dev Services no se levanta (ver `application-dev.properties`).

```bash
export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
export DB_USER="neondb_owner"
export DB_PASSWORD="<password>"
./mvnw quarkus:dev
```

El esquema se migra aparte con `scripts/db/migrate-neon.sh` (`flyway/sql/`); la app ya
no ejecuta Flyway al arrancar.

API: `http://localhost:8080/api/v1/system/fraud-detector-service`

## Contrato de la transacción (body del POST)

```json
{
  "eventId": "0f0b6f1e-6a4e-4a1e-9a3f-2f6d1c8b7a10",
  "eventType": "TRANSACTION_AUTHORIZED",
  "occurredAt": "2026-10-31T14:32:10Z",
  "transactionId": "a1b2c3d4-0000-4000-8000-000000000001",
  "accountId": "ACC-000123",
  "customerId": "CUS-00045",
  "transactionType": "TRANSFER",
  "amount": 6500.00,
  "currency": "USD",
  "originCountry": "GT",
  "destinationCountry": "GT",
  "channel": "ONLINE",
  "description": "Pago a proveedor nacional"
}
```

Obligatorios: `eventId`, `transactionId`, `accountId`, `transactionType`, `amount > 0`,
`currency`, `occurredAt`. Una transacción inválida devuelve **400** con `ErrorResponseDto`.

## API REST

| Método | Ruta | Descripción |
|---|---|---|
| POST | `/transactions/evaluate` | Evalúa la transacción: **201** con alertas nuevas, **200** si no hay fraude; `data = { eventId, transactionId, alerts }` (alertas delgadas) |
| GET | `/alerts?page=1&size=10&status=OPEN&accountId=` | Listado paginado |
| GET | `/alerts/{id}` | Detalle |
| PATCH | `/alerts/{id}/status` | Cambiar a `ACKNOWLEDGED` o `DISMISSED` |

Colección `serverless-java-quarkus` (carpeta `system-fraud-detector-service`) y entorno
`serverless-java-quarkus-env` en `postman/` (ver `postman/README.md`).

## Imágenes

Desde la carpeta del módulo:

```bash
docker build -f docker/Dockerfile.jvm    -t system-fraud-detector-service:jvm .
docker build -f docker/Dockerfile.native -t system-fraud-detector-service:native .   # Mandrel 25, tarda varios minutos
```

## Despliegue en Cloud Run

Las variantes jvm y native se despliegan como servicios Cloud Run independientes
(`-jvm`/`-native`) compartiendo la misma BD de Neon. La app escucha en `$PORT`
(`quarkus.http.port=${PORT:8080}`); el esquema lo aplica Flyway externo
(`scripts/db/migrate-neon.sh`) y las credenciales llegan por Secret Manager/env vars.
Para minimizar el cold start: pool perezoso (`initial-size=0`/`min-size=0`),
`--cpu-boost` y startup probe sobre `/q/health/live`. Ver el README de la raíz del
repositorio y `../../docs/demo2-cloudrun-mermaid.md`.

## Despliegue local en AWS (Floci)

La variante **native** (y también la **jvm**) se puede desplegar como ECS Fargate en un
AWS emulado con Floci (Docker Desktop): ECR y Secrets Manager emulados contra la misma BD
de Neon. Desde la raíz del repo:
`scripts/aws/build-and-push-image.sh [jvm|native]`,
`scripts/aws/deploy-ecs.sh [jvm|native]` (con `DB_URL`/`DB_USER`/`DB_PASSWORD`) y
`scripts/aws/smoke-test.sh [jvm|native]`. Guía: `../../aws/README.md`.
