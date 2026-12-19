# system-fraud-detector-service

Microservicio Quarkus 3.40.1.1 (Java 21) **request-driven**: recibe una transacción por
HTTP (`POST /transactions/evaluate`), evalúa reglas de fraude y registra alertas en
PostgreSQL. Expone además REST de consulta. El enfoque request-driven permite desplegarlo
en plataformas serverless con scale-to-zero (**Google Cloud Run**).

> La ingesta por Kafka se retiró del servicio: es puramente request-driven y la base de
> datos es Neon (PostgreSQL serverless).

Es un **detector de fraude transaccional en tiempo real**: cada transacción autorizada
que llega se pasa por el motor de reglas y, si alguna se cumple, se **genera y persiste
una alerta** en PostgreSQL. Un analista consulta después esas alertas y las gestiona
(revisar, confirmar, descartar). No consume Kafka ni hace streaming: la evaluación es
on-demand por petición.

## Reglas de negocio

Cada regla es un componente del dominio (`FraudRule`) que recibe el evento y devuelve un
match opcional con código, severidad y mensaje; se activan y parametrizan por
configuración (`fraud.rules.*` en `application.properties`):

| Regla | Dispara cuando | Severidad | Configuración (default) |
|---|---|---|---|
| `HIGH_AMOUNT` | El `amount` de la transacción **supera el umbral** (movimiento inusualmente grande, p. ej. $6500 en una cuenta cuyo patrón normal son cientos). | **HIGH** | `high-amount.enabled=true`, `threshold=5000`, `currency=USD` (la moneda es referencial: el umbral se compara sobre el monto sin conversión de divisa) |
| `INTERNATIONAL_TRANSFER` | La transacción es tipo `TRANSFER` **y el país de origen ≠ país de destino** (patrón clásico de cuenta comprometida sacando fondos al extranjero, p. ej. GT→US). | **MEDIUM** | `international-transfer.enabled=true`, `home-country=GT` (país local, reservado para reglas futuras) |
| `RAPID_SUCCESSION` | La **misma cuenta acumula ≥ 3 alertas en los últimos 10 minutos**: no mira la transacción en sí sino el historial reciente (ráfagas de actividad sospechosa). Consulta las alertas previas vía una función inyectada para que el dominio no dependa del puerto de persistencia. | **HIGH** | `velocity.enabled=false` (desactivada por defecto), `max-alerts=3`, `window-minutes=10` |

Un ejemplo compuesto: una transferencia de **$6500 de GT→US** dispara las dos reglas
activas y el `POST /transactions/evaluate` responde **201** con ambas alertas
(`HIGH_AMOUNT` + `INTERNATIONAL_TRANSFER`) para la misma transacción.

**Idempotencia**: reenviar el mismo `eventId` no duplica alertas
(`UNIQUE (event_id, rule_code)` en la tabla `fraud_alert`): responde **200** con
`data.alerts: []`. Esto hace seguro el retry desde el cliente.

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

## API REST (funcionalmente)

| Método | Ruta | Para qué sirve |
|---|---|---|
| POST | `/transactions/evaluate` | **El corazón del servicio.** Recibe el evento de la transacción (monto, cuenta, tipo, países, canal...), evalúa todas las reglas activas y persiste las alertas resultantes. **201** con las alertas nuevas si detectó fraude; **200** con `alerts: []` si la transacción es limpia; **400** con `ErrorResponseDto` si el body es inválido. `data = { eventId, transactionId, alerts }` (alertas delgadas). |
| GET | `/alerts?page=1&size=10&status=OPEN&accountId=` | Bandeja de entrada del analista: listado paginado de alertas, filtrable por estado (`OPEN`, `ACKNOWLEDGED`, `DISMISSED`) y por cuenta. |
| GET | `/alerts/{id}` | Detalle de una alerta: regla que la disparó, severidad, monto, países y mensaje descriptivo. |
| PATCH | `/alerts/{id}/status` | Ciclo de vida de la alerta: de `OPEN` a `ACKNOWLEDGED` (fraude confirmado/en revisión) o `DISMISSED` (falso positivo). |
| GET | `/q/health/ready` · `/q/health/live` | Salud de Quarkus; la readiness se usa como startup probe en los despliegues (Cloud Run, ECS, Container Apps). |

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
repositorio y `../../docs/demo-cloudrun-mermaid.md`.

## Despliegue local en AWS (Floci)

La variante **native** (y también la **jvm**) se puede desplegar como ECS Fargate en un
AWS emulado con Floci (Docker Desktop): ECR y Secrets Manager emulados contra la misma BD
de Neon. Desde la raíz del repo:
`scripts/aws/build-and-push-image.sh [jvm|native]`,
`scripts/aws/deploy-ecs.sh [jvm|native]` (con `DB_URL`/`DB_USER`/`DB_PASSWORD`) y
`scripts/aws/smoke-test.sh [jvm|native]`. Guía: `../../aws/README.md`.
