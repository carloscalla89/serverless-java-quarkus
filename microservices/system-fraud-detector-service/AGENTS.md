# AGENTS.md — system-fraud-detector-service

## Qué es

Microservicio Quarkus 3.40.1.1 (Java 21) que consume eventos de transacciones desde
Apache Kafka (`fraud.transactions.v1`), evalúa reglas de fraude configurables y
persiste alertas en PostgreSQL (`fraud-detector-db`, tabla `fraud_alert`).
Arquitectura: Clean Architecture + Hexagonal (puertos en `domain`, adaptadores en
`infrastructure`).

## Layout

```
src/main/java/com/mitocode/system/frauddetectorservice/
├── domain/
│   ├── model/        records y enums, sin framework
│   ├── service/      puertos (FraudAlertRepository), FraudRule, FraudRuleEngine, rules/
│   └── dto/          contratos (TransactionEventDto, FraudAlertDto, GenericResponseDto, ErrorResponseDto)
├── application/      EvaluateTransactionUseCase, GetFraudAlertsUseCase
└── infrastructure/
    ├── input/kafka/  TransactionEventConsumer (@Incoming + @Blocking), TraceHeaderExtractor
    ├── input/rest/   FraudAlertResource
    ├── output/persistence/  FraudAlertEntity, FraudAlertPanacheRepository, FraudAlertPersistenceAdapter
    ├── exception/    ConstraintViolation / WebApplication / Generic mappers
    ├── filter/       RequestResponseLoggingFilter ([START]/[END] + traceparent a MDC)
    └── config/       FraudRulesConfig (@ConfigMapping fraud.rules), FraudRuleProducer
```

Reglas de dependencias: `domain` no conoce a nadie; `application` solo depende de
`domain`; `infrastructure` depende de ambas para cablear adaptadores.

## Decisiones que no se reabren

- Respuestas exitosas: `GenericResponseDto<T>`; errores: `ErrorResponseDto` vía mappers.
- Flyway es dueño del esquema (`schema-management.strategy=none`).
- Idempotencia: `UNIQUE (event_id, rule_code)` + `INSERT ... ON CONFLICT DO NOTHING`.
- Consumidor síncrono con `@Blocking` (Panache es bloqueante; nunca event loop).
- `@Transactional` solo en métodos de escritura del adaptador, nunca en el consumidor.
- Evento inválido o no deserializable → reintentos y DLQ `fraud.transactions.v1.dlq`.
  La DLQ usa `TransactionEventSerializer` para conservar el JSON del payload.
- `@Incoming` que consume `Message<T>` debe devolver `CompletionStage`; `@Blocking`
  fuerza worker thread (Panache es bloqueante).
- `ObjectMapperDeserializer`/`ObjectMapperSerializer` requieren subclases con el tipo
  concreto (`TransactionEventDeserializer`/`TransactionEventSerializer`).
- Paginación 1-based, `size` default 10, máximo 100.
- Columnas `snake_case` mapeadas con `@Column(name = ...)`; usar `VARCHAR`, no `CHAR`
  (Hibernate valida `varchar` y falla contra `bpchar`).
- En scripts con `kubectl exec` desde Git Bash: `MSYS_NO_PATHCONV=1` y el delimitador
  de headers de `kafka-console-producer` es TAB, no `|`.
- Sin suite de tests automatizados: verificación manual con Postman/SQL/scripts.

## Endpoints

Base: `/mitocode/api/v1/system/fraud-detector-service`

| Método | Ruta | Descripción |
|---|---|---|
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
| `mp.messaging.incoming.transactions-in.topic` | fraud.transactions.v1 |
| `mp.messaging.incoming.transactions-in.failure-strategy` | dead-letter-queue |

En dev/test, Dev Services levanta PostgreSQL y Kafka automáticamente. En prod,
datasource y bootstrap servers llegan por variables de entorno (ver
`k8s/apps/configmap.yaml` y `k8s/apps/secret.yaml`).

## Comandos

```bash
./mvnw package                          # compila y empaqueta
./mvnw quarkus:dev                      # desarrollo con Dev Services
bash script/build-jvm-image.sh          # imagen JVM
bash script/build-native-image.sh       # imagen nativa (Mandrel 25)
bash script/send-sample-events.sh       # publica eventos de ejemplo en kind
bash script/port-forward-local.sh       # expone Kafka (localhost:9094) y Postgres (localhost:5432) del cluster
bash script/port-forward-local-down.sh  # apaga esos port-forwards (libera 9094 y 5432)
```

## Verificación manual

1. `./mvnw package` compila.
2. En kind (ver README raíz): health UP, eventos generan alertas, reenvío no
   duplica, evento inválido va a la DLQ, Postman pasa Health → Alerts → Errors.
