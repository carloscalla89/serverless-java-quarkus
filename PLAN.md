# Plan — system-fraud-detector-service

Microservicio Quarkus que consume eventos de transacciones desde Apache Kafka, evalúa reglas de fraude y persiste alertas en PostgreSQL, con Clean Architecture + Arquitectura Hexagonal y despliegue en kind (Kubernetes).

## Decisiones cerradas

| Tema | Decisión |
|---|---|
| Servicio | `microservices/system-fraud-detector-service` |
| Stack | Quarkus 3.40.1.1 LTS, Java 21, Maven |
| Arquitectura | Clean Architecture + Hexagonal (puertos en `domain`, adaptadores en `infrastructure`) |
| Entrada | Kafka `fraud.transactions.v1` + REST de consulta |
| Reglas | `HIGH_AMOUNT` (5000 configurable) e `INTERNATIONAL_TRANSFER`; `RAPID_SUCCESSION` opcional |
| Persistencia | PostgreSQL 16 + Flyway + Panache bloqueante |
| Idempotencia | `UNIQUE (event_id, rule_code)` + `INSERT ... ON CONFLICT DO NOTHING` |
| Tests | Sin suite automatizada; verificación manual con Postman/SQL/scripts |
| Namespaces | `apps` (app, reusa el namespace existente); reusa `databases` (Postgres `postgres-fraud`) y `kafka` (broker existente) |
| Kafka k8s | Reusa el Kafka existente del cluster (apache/kafka:3.8.0, PVC); solo Job `fraud-topics`. Stack standalone en `k8s/kafka/standalone/` sin aplicar |
| Postgres k8s | StatefulSet `postgres-fraud` + PVC 5Gi + Secret en `databases` |
| Acceso HTTP | Port-forward (`localhost:8082`); Ingress nginx mantenido en el repo para clusters con ingress-nginx |
| Imagen | `docker build` + `kind load docker-image` (cluster `k8s-demos-cluster`) |
| Postman | Colección + entorno + `bodies/`; solo REST |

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

Obligatorios: `eventId`, `transactionId`, `accountId`, `transactionType`, `amount > 0`, `currency`, `occurredAt`. Evento inválido → DLQ `fraud.transactions.v1.dlq`.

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
jconfGuate26/
├── PLAN.md
├── microservices/
│   └── system-fraud-detector-service/
│       ├── pom.xml, mvnw, .mvn/
│       ├── docker/ (Dockerfile.jvm, Dockerfile.native, dockerignores)
│       ├── postman/ (colección, entorno, bodies/, README.md)
│       ├── script/ (build-*.sh, send-sample-events.sh, port-forward-local.sh, port-forward-local-down.sh)
│       ├── src/main/java/com/mitocode/system/frauddetectorservice/
│       │   ├── domain/{model,service,dto}
│       │   ├── application/
│       │   └── infrastructure/{input/{kafka,rest},output/persistence,exception,filter,config}
│       ├── src/main/resources/ (application*.properties, db/migration/)
│       ├── AGENTS.md
│       └── README.md
├── k8s/
│   ├── namespace.yaml
│   ├── apps/ (configmap, secret, deployment, service, ingress)
│   ├── db/ (postgres-secret, postgres-service, postgres-statefulset)
│   ├── kafka/ (kafka-service, kafka-statefulset, kafka-topics-job, kafka-ui, kafka-ui-ingress)
│   └── README.md
├── script/ (deploy-kind.sh, build-and-load-image.sh, port-forward.sh)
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
- Acceso desde el host: `bash script/port-forward.sh` (localhost:8082).

Trampas resueltas durante la ejecución: `Message<T>` exige `CompletionStage` (+`@Blocking`),
deserializador/serializer con subclase tipada, delimitador de headers TAB en
`kafka-console-producer`, `MSYS_NO_PATHCONV` en scripts con `kubectl exec`, columnas
`VARCHAR` en lugar de `CHAR`, propiedades de reintento por canal
(`mp.messaging.incoming.*.retry-attempts`) y exporter OTel `cdi` por defecto (no `otlp`).

## Pruebas locales contra el cluster (sin Dev Services)

`microservices/system-fraud-detector-service/script/port-forward-local.sh` expone
Kafka y Postgres del cluster kind en el host:

| Recurso | Local | Detalle |
|---|---|---|
| Kafka | `localhost:9094` | listener `EXTERNAL` (anunciado como `localhost:9094`, evita el problema del advertised listener interno) |
| Postgres | `localhost:5432` | `postgres-fraud`, base `fraud-detector-db`, user `fraud` |

```bash
bash microservices/system-fraud-detector-service/script/port-forward-local.sh
# ... y para apagarlos (libera 9094 y 5432, con taskkill en Windows):
bash microservices/system-fraud-detector-service/script/port-forward-local-down.sh
```

Y en otra terminal:

```bash
cd microservices/system-fraud-detector-service
./mvnw quarkus:dev \
  -Dkafka.bootstrap.servers=localhost:9094 \
  -Dmp.messaging.incoming.transactions-in.group.id=system-fraud-detector-service-local \
  -Dquarkus.datasource.jdbc.url=jdbc:postgresql://localhost:5432/fraud-detector-db \
  -Dquarkus.datasource.username=fraud \
  -Dquarkus.datasource.password=fraud-local-2026
```

Notas: el `group.id` `...-local` evita robarle particiones al despliegue del cluster
(mismo tópico, grupo distinto). Los `-Dquarkus.datasource.*` y `-Dkafka.bootstrap.servers`
desactivan Dev Services y enrutan al cluster.

## Verificación final

1. `./mvnw package` compila.
2. `docker build` + `kind load docker-image`.
3. `kubectl apply` en orden: namespaces → db → kafka → apps.
4. `/q/health/ready` → UP.
5. `script/send-sample-events.sh` → alertas `HIGH_AMOUNT` e `INTERNATIONAL_TRANSFER`; la normal no genera fila.
6. Reenvío del mismo evento → sin duplicados.
7. `event-invalid.json` → DLQ.
8. Borrar `postgres-0` y `kafka-0` → datos persisten (PVC).
9. Postman: Health → Alerts → Errors, con `alertId` encadenado.
10. Logs con `trace_id` del header `traceparent`.
