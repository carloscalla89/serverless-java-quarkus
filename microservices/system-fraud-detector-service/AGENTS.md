# AGENTS.md — system-fraud-detector-service

## Qué es

Microservicio Quarkus 3.40.1.1 (Java 21) **request-driven**: recibe transacciones por
HTTP (`POST /transactions/evaluate`), evalúa reglas de fraude configurables y persiste
alertas en PostgreSQL (`fraud-detector-db`, tabla `fraud_alert`). También expone REST de
consulta. Arquitectura: Clean Architecture + Hexagonal (puertos en `domain`, adaptadores
en `infrastructure`).

> **Nota:** la ingesta por Kafka se retiró del servicio: es puramente **request-driven**,
> pensado para desplegarlo con scale-to-zero en **Google Cloud Run**. La infraestructura
> Kafka/Postgres de kind se movió al repo del curso `2026_IV_QRK_INSTRUCTOR`.

## Layout

```
src/main/java/com/system/frauddetectorservice/
├── domain/
│   ├── model/        records y enums, sin framework
│   ├── service/      puertos (FraudAlertRepository), FraudRule, FraudRuleEngine, rules/
│   └── dto/          contratos (TransactionEventDto, FraudAlertDto, GenericResponseDto, ErrorResponseDto)
├── application/      EvaluateTransactionUseCase, GetFraudAlertsUseCase
└── infrastructure/
    ├── input/rest/   FraudAlertResource (consulta) y TransactionEvaluationResource (ingesta)
    ├── output/persistence/  FraudAlertEntity, FraudAlertPanacheRepository, FraudAlertPersistenceAdapter
    ├── exception/    ConstraintViolation / WebApplication / Generic mappers
    ├── filter/       RequestResponseLoggingFilter ([START]/[END] + traceparent a MDC)
    └── config/       FraudRulesConfig (@ConfigMapping fraud.rules), FraudRuleProducer
```

Reglas de dependencias: `domain` no conoce a nadie; `application` solo depende de
`domain`; `infrastructure` depende de ambas para cablear adaptadores.

## Decisiones que no se reabren

- Respuestas exitosas: `GenericResponseDto<T>`; errores: `ErrorResponseDto` vía mappers.
- Ingesta: `POST /transactions/evaluate` responde **201** cuando crea alertas nuevas y
  **200** cuando no dispara reglas (o el evento ya se procesó). En ambos casos `data`
  es `{ eventId, transactionId, alerts: [...] }`; en el 200 `alerts` va vacío pero el
  `eventId`/`transactionId` evaluados siempre se devuelven.
- Cada elemento de `alerts` del POST es `EvaluatedAlertDto` (vista delgada):
  `id, eventId, transactionId, ruleCode, ruleName, severity, transactionType,
  description, status, eventOccurredAt, detectedAt, traceId, createdAt`. El detalle
  completo (cuenta, montos, países, etc.) sigue en `FraudAlertDto` para los GET/PATCH
  de `/alerts`.
- El esquema lo gestiona **Flyway externo** (`flyway/sql/` + `scripts/db/migrate-neon.sh`);
  la app no migra (`schema-management.strategy=none`).
- Idempotencia: `UNIQUE (event_id, rule_code)` + `INSERT ... ON CONFLICT DO NOTHING`
  (un reintento HTTP del mismo evento no duplica alertas).
- El resource no calcula: valida con Bean Validation (`@Valid`) y delega en el caso de uso.
- `@Transactional` solo en métodos de escritura del adaptador de persistencia.
- `traceId` se extrae del header W3C `traceparent` en `TransactionEvaluationResource`;
  `RequestResponseLoggingFilter` lo refleja en MDC/logs.
- Paginación 1-based, `size` default 10, máximo 100.
- Columnas `snake_case` mapeadas con `@Column(name = ...)`; usar `VARCHAR`, no `CHAR`
  (Hibernate valida `varchar` y falla contra `bpchar`).
- Sin suite de tests automatizados: verificación manual con Postman/curl/SQL/scripts.

## Endpoints

Base: `/api/v1/system/fraud-detector-service`

| Método | Ruta | Descripción |
|---|---|---|
| POST | `/transactions/evaluate` | Evalúa una transacción; **201** con alertas nuevas, **200** sin fraude; `data = { eventId, transactionId, alerts }` |
| GET | `/alerts?page=1&size=10&status=OPEN&accountId=` | Listado paginado |
| GET | `/alerts/{id}` | Detalle |
| PATCH | `/alerts/{id}/status` | `ACKNOWLEDGED` o `DISMISSED` (no `OPEN`) |
| GET | `/q/health`, `/q/metrics`, `/q/openapi` | Operación |

## Configuración clave

| Propiedad | Default |
|---|---|
| `fraud.rules.high-amount.threshold` | 5000 |
| `fraud.rules.high-amount.currency` | USD |
| `fraud.rules.international-transfer.home-country` | GT |
| `fraud.rules.velocity.enabled` | false |

En dev el datasource apunta al PostgreSQL serverless de **Neon** leyendo `DB_URL`,
`DB_USER` y `DB_PASSWORD` del entorno (`application-dev.properties`); en Cloud Run
llega por variables de entorno y Secret Manager (la URL sin credenciales como env var,
`DB_USER`/`DB_PASSWORD` como secretos; las credenciales no están en el repo).

## Comandos

Desde la raíz del módulo:

```bash
./mvnw package                          # compila y empaqueta
export DB_URL=... DB_USER=... DB_PASSWORD=...   # credenciales de Neon (no se commitean)
./mvnw quarkus:dev                      # dev apunta al PostgreSQL serverless (Neon)
```

Build de imágenes (desde la carpeta del módulo):

```bash
docker build -f docker/Dockerfile.jvm    -t system-fraud-detector-service:jvm .
docker build -f docker/Dockerfile.native -t system-fraud-detector-service:native .   # Mandrel 25, tarda varios minutos
```

El despliegue es en **Google Cloud Run** (servicios independientes por variante,
`-jvm`/`-native`, compartiendo la misma BD de Neon); la app escucha en `$PORT`
(`quarkus.http.port=${PORT:8080}`). La variante native también se puede desplegar como
ECS Fargate en el AWS emulado local con Floci (ver `../../../aws/README.md`).

## Verificación manual

1. `./mvnw package` compila.
2. En local (`quarkus:dev`): `POST /transactions/evaluate` con un evento de alto monto
   devuelve 201 con la alerta; una transacción normal devuelve 200 con `data.alerts: []`
   (y el `eventId`/`transactionId` evaluados); un evento inválido devuelve 400 con
   `ErrorResponseDto`.
3. En Cloud Run: servicio `Ready`, health UP (startup probe en `/q/health/live`),
   alertas persistidas, reenvío sin duplicados, Postman pasa Health → Evaluate →
   Alerts → Errors contra la URL `*.run.app`.
