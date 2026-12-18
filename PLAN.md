# Plan — system-fraud-detector-service

Microservicio Quarkus que evalúa transacciones de fraude por HTTP (`POST /transactions/evaluate`) y persiste alertas en PostgreSQL, con Clean Architecture + Arquitectura Hexagonal y despliegue serverless en Google Cloud Run.

> **Nota:** la ingesta por Kafka se retiró del microservicio para hacerlo puramente
> request-driven (scale-to-zero). Las secciones históricas sobre Kafka describen la
> infraestructura que se movió al repo del curso `2026_IV_QRK_INSTRUCTOR`; la app no
> la consume y la base de datos es Neon.

## Decisiones cerradas

| Tema | Decisión |
|---|---|
| Servicio | `microservices/system-fraud-detector-service` |
| Stack | Quarkus 3.40.1.1 LTS, Java 21, Maven |
| Arquitectura | Clean Architecture + Hexagonal (puertos en `domain`, adaptadores en `infrastructure`) |
| Entrada | HTTP `POST /transactions/evaluate` + REST de consulta |
| Reglas | `HIGH_AMOUNT` (5000 configurable) e `INTERNATIONAL_TRANSFER`; `RAPID_SUCCESSION` opcional |
| Persistencia | PostgreSQL 16 + Flyway + Panache bloqueante |
| Idempotencia | `UNIQUE (event_id, rule_code)` + `INSERT ... ON CONFLICT DO NOTHING` |
| Tests | Sin suite automatizada; verificación manual con Postman/curl/SQL/scripts |
| Base de datos | Neon (PostgreSQL serverless); credenciales por variables de entorno (no están en el repo) |
| Esquema | Flyway externo (`scripts/db/migrate-neon.sh`); la app no migra al arrancar |
| Despliegue | Google Cloud Run (scale-to-zero); acceso HTTP por la URL `*.run.app` del servicio |
| Imagen | `docker build` con `docker/Dockerfile.jvm` / `docker/Dockerfile.native` |
| Variantes | jvm y native como servicios independientes (sufijo `-jvm`/`-native`) compartiendo BD; difieren solo en imagen y recursos |
| Postman | Colección `serverless-java-quarkus` (carpeta `system-fraud-detector-service`) + entorno `serverless-java-quarkus-env` + `bodies/`; solo REST |

## Contrato del evento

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
  "destinationCountry": "US",
  "channel": "ONLINE",
  "description": "Pago a proveedor"
}
```

Obligatorios: `eventId`, `transactionId`, `accountId`, `transactionType`, `amount > 0`, `currency`, `occurredAt`. Transacción inválida → **400** con `ErrorResponseDto`.

## Reglas

| Código | Condición | Severidad |
|---|---|---|
| `HIGH_AMOUNT` | `amount > fraud.rules.high-amount.threshold` (5000) | HIGH |
| `INTERNATIONAL_TRANSFER` | `TRANSFER` y `originCountry != destinationCountry` | MEDIUM |
| `RAPID_SUCCESSION` (opcional) | ≥ 3 alertas de la misma cuenta en 10 min | HIGH |

Configurables por `@ConfigMapping` (`fraud.rules.*`).

## Esquema Postgres

`V1__create_fraud_alert.sql`: tabla `fraud_alert` con `UNIQUE (event_id, rule_code)` e índices por `account_id`, `status`, `detected_at DESC`.

## Estructura del repositorio

```
serverless-java-quarkus/
├── PLAN.md
├── microservices/
│   └── system-fraud-detector-service/
│       ├── pom.xml, mvnw, .mvn/
│       ├── docker/ (Dockerfile.jvm, Dockerfile.native, dockerignores)
│       ├── postman/ (colección, entorno, bodies/, README.md)
│       ├── src/main/java/com/system/frauddetectorservice/
│       │   ├── domain/{model,service,dto}
│       │   ├── application/
│       │   └── infrastructure/{input/rest,output/persistence,exception,filter,config}
│       ├── src/main/resources/ (application*.properties, db/migration/)
│       ├── AGENTS.md
│       └── README.md
├── docs/
│   └── demo2-cloudrun-mermaid.md (diagramas de la demo en Cloud Run)
├── scripts/
│   ├── README.md
│   └── db/ (migrate-neon.sh: Flyway independiente contra Neon)
└── README.md
```

## Orden de implementación

| Fase | Entregable |
|---|---|
| 1 | Bootstrap Quarkus 3.40.1.1, `pom.xml`, Lombok, Dockerfiles |
| 2 | Contrato del evento, `V1__create_fraud_alert.sql`, properties, JSONs en `postman/bodies/` |
| 3 | Dominio: modelos, `FraudRuleEngine`, reglas, puerto, `FraudRulesConfig` |
| 4 | Aplicación: `EvaluateTransactionUseCase`, `GetFraudAlertsUseCase` |
| 5 | Persistencia: entidad, Panache repo, adaptador con upsert idempotente |
| 6 | Kafka: consumidor `@Incoming`/`@Blocking`, DLQ, reintentos, `traceparent` a MDC |
| 7 | REST: resource, DTOs, `GenericResponseDto`, `ErrorResponseDto`, mappers |
| 8 | Observabilidad: OTel, health DB/Kafka, métricas |
| 9 | `k8s/`: namespaces, apps, db, kafka, Kafka UI, scripts de deploy y eventos |
| 10 | Postman (colección + entorno + bodies + README), `AGENTS.md`, READMEs |

## Resultado de la ejecución (2026-10-31)

> Histórico: describe la versión con ingesta por Kafka, conservada como referencia de la
> infraestructura. El servicio actual recibe la transacción por HTTP.

Todo verificado en dev (Dev Services) y en kind (`k8s-demos-cluster`):

- `./mvnw package` compila; imagen JVM construida y cargada en kind.
- Health UP (Kafka + DB + canal). Flyway aplica `V1__create_fraud_alert.sql`.
- `event-high-amount` → alerta `HIGH_AMOUNT`; `event-international-transfer` →
  `INTERNATIONAL_TRANSFER`; transacción normal no genera alerta.
- Reenvío del mismo evento → sin duplicados (unique `event_id + rule_code`).
- `event-invalid` → DLQ con el payload JSON y headers `dead-letter-reason` + `traceparent`.
- `trace_id` del header `traceparent` presente en logs y en la columna `trace_id`.
- REST: listado paginado, filtros, PATCH de estado, `400/404` con `ErrorResponseDto`,
  métrica `fraud_alerts_created_total{rule}` con exemplars de traza.
- Reinicio de `postgres-fraud-0` → los datos persisten (PVC).
- Acceso desde el host: port-forward al servicio (localhost:8080).

Trampas resueltas durante la ejecución: `Message<T>` exige `CompletionStage` (+`@Blocking`),
deserializador/serializer con subclase tipada, delimitador de headers TAB en
`kafka-console-producer`, `MSYS_NO_PATHCONV` en scripts con `kubectl exec`, columnas
`VARCHAR` en lugar de `CHAR`, propiedades de reintento por canal
(`mp.messaging.incoming.*.retry-attempts`) y exporter OTel `cdi` por defecto (no `otlp`).

## Pruebas locales (datasource en Neon, sin Dev Services)

El perfil `dev` apunta al PostgreSQL serverless de **Neon** leyendo `DB_URL`, `DB_USER`
y `DB_PASSWORD` del entorno (las credenciales no están en el repo):

```bash
cd microservices/system-fraud-detector-service
export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
export DB_USER="neondb_owner"
export DB_PASSWORD="<password>"
./mvnw quarkus:dev
```

Notas: `quarkus:dev` aplica el perfil `dev` automáticamente (sin flags `-D...`).
Definir `quarkus.datasource.jdbc.url` desactiva Dev Services y enruta a Neon. El
esquema lo aplica Flyway externo (`scripts/db/migrate-neon.sh`). La ingesta es HTTP
(`POST /transactions/evaluate`), no Kafka.

## Verificación final

1. `./mvnw package` compila.
2. En local (`quarkus:dev`): `POST /transactions/evaluate` con `event-high-amount.json` → **201** + alerta `HIGH_AMOUNT`; `event-normal-transaction.json` → **200** con `data: []`; `event-invalid.json` → **400**.
3. Reenvío del mismo evento → **200** con `data: []` (sin duplicados).
4. `GET /alerts` y `PATCH /alerts/{id}/status` → 200.
5. `GET /q/health/ready` → UP (solo DB).
6. Postman: colección `serverless-java-quarkus` → carpeta `system-fraud-detector-service` →
   Health → Evaluate → Alerts → Errors, con `alertId` encadenado.
7. Logs con `trace_id` del header `traceparent`.

> El despliegue serverless (scale-to-zero) tiene como destino **Google Cloud Run**; la
> arquitectura de la demo está en [`docs/demo2-cloudrun-mermaid.md`](docs/demo2-cloudrun-mermaid.md).

## Cambio a request-driven

Para desplegar el servicio como servicio serverless con scale-to-zero se retiró el
acoplamiento a Kafka:

- Se eliminó `infrastructure/input/kafka/` (consumidor, deserializador/serializer y extractor de traza).
- Se añadió `infrastructure/input/rest/TransactionEvaluationResource`:
  `POST /transactions/evaluate` → **201** con alertas nuevas, **200** con `data: []`.
- Se quitó `quarkus-messaging-kafka` y toda la configuración `mp.messaging.*` / `kafka.*`.
- Manifiestos (histórico): sin `wait-for-kafka` ni `KAFKA_BOOTSTRAP_SERVERS`. Esos
  manifiestos Kubernetes ya no existen en el repo: el despliegue es Cloud Run.
- Postman: la carpeta `01 - Evaluate` (HTTP) reemplaza a `03 - Kafka events`.

Validación local: `./mvnw quarkus:dev` con el datasource apuntando a Neon
(`DB_URL`/`DB_USER`/`DB_PASSWORD`) + verificaciones manuales con curl/Postman.
