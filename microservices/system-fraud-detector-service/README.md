# system-fraud-detector-service

Microservicio Quarkus 3.40.1.1 (Java 21) **request-driven**: recibe una transacción por
HTTP (`POST /transactions/evaluate`), evalúa reglas de fraude y registra alertas en
PostgreSQL. Expone además REST de consulta. El enfoque request-driven permite desplegarlo
como Knative Service (scale-to-zero).

> La ingesta por Kafka se retiró del servicio para simplificar el PoC de Knative Serving.
> La infraestructura Kafka de kind se conserva, pero este microservicio ya no la consume.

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

Colección `jconfGuate26` (carpeta `system-fraud-detector-service`) y entorno
`jconfGuate26-env` en `postman/` (ver `postman/README.md`).

## Imágenes

Desde la raíz del repo:

```bash
bash scripts/apps/system-fraud-detector/build-and-load-image.sh jvm     # docker/Dockerfile.jvm
bash scripts/apps/system-fraud-detector/build-and-load-image.sh native  # docker/Dockerfile.native (Mandrel 25)
```

## Despliegue en kind

Infra compartida: `bash scripts/infra/deploy.sh`; Knative Serving:
`bash scripts/infra/install-knative.sh`; app:
`bash scripts/apps/system-fraud-detector/deploy-kind.sh [jvm|native]` (Knative Service).
Acceso desde el host: `bash scripts/apps/system-fraud-detector/port-forward.sh [jvm|native] [puerto]`
con header `Host: system-fraud-detector-service-<variante>.apps.127.0.0.1.nip.io`.
Ver el README de la raíz del repositorio, `../../k8s/README.md` y
`../../PLAN-KNATIVE.md`.
