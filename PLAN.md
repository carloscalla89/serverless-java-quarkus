# Plan — system-fraud-detector-service

Microservicio Quarkus que evalúa transacciones de fraude por HTTP (`POST /transactions/evaluate`) y persiste alertas en PostgreSQL, con Clean Architecture + Arquitectura Hexagonal y despliegue en kind (Kubernetes).

> **Nota (PoC Knative Serving):** la ingesta por Kafka se retiró del microservicio para
> poder desplegarlo como servicio serverless request-driven. Las secciones históricas
> sobre Kafka describen la infraestructura que **se conserva** en kind (`k8s/kafka/`),
> pero la app ya no la consume. El plan de despliegue con Knative está en
> [`PLAN-KNATIVE.md`](PLAN-KNATIVE.md).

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
| Namespaces | `apps` (app, reusa el namespace existente); reusa `databases` (Postgres `postgres-fraud`) y `kafka` (broker existente) |
| Kafka k8s | Se conserva el Kafka existente del cluster (apache/kafka:3.8.0, PVC) y el Job `fraud-topics`; la app ya no lo consume |
| Postgres k8s | StatefulSet `postgres-fraud` + PVC 5Gi + Secret en `databases` |
| Acceso HTTP | Port-forward (`localhost:8080`); Ingress nginx mantenido en el repo para clusters con ingress-nginx |
| Imagen | `docker build` + `kind load docker-image` (cluster `k8s-demos-cluster`); variantes jvm y native en `k8s/apps/system-fraud-detector/overlays/` |
| Variantes | jvm y native coexisten (sufijo `-jvm`/`-native`) compartiendo BD; difieren solo en imagen y recursos/probes |
| Postman | Colección `jconfGuate26` (carpeta `system-fraud-detector-service`) + entorno `jconfGuate26-env` + `bodies/`; solo REST |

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
jconfGuate26/
├── PLAN.md
├── microservices/
│   └── system-fraud-detector-service/
│       ├── pom.xml, mvnw, .mvn/
│       ├── docker/ (Dockerfile.jvm, Dockerfile.native, dockerignores)
│       ├── postman/ (colección, entorno, bodies/, README.md)
│       ├── script/ (build-*.sh, send-sample-events.sh, port-forward-local.sh, port-forward-local-down.sh)
│       ├── src/main/java/com/system/frauddetectorservice/
│       │   ├── domain/{model,service,dto}
│       │   ├── application/
│       │   └── infrastructure/{input/rest,output/persistence,exception,filter,config}
│       ├── src/main/resources/ (application*.properties, db/migration/)
│       ├── AGENTS.md
│       └── README.md
├── k8s/
│   ├── namespace.yaml
│   ├── apps/system-fraud-detector/ (kustomize: base/ + overlays/{jvm,native})
│   ├── db/ (postgres-secret, postgres-service, postgres-statefulset)
│   ├── kafka/ (kafka-service, kafka-statefulset, kafka-topics-job, kafka-ui, kafka-ui-ingress)
│   └── README.md
├── scripts/
│   ├── README.md (convención: infra/ + apps/<servicio>/)
│   ├── infra/ (deploy.sh: namespace + Postgres; deploy-kafka.sh: Kafka + tópicos; install-knative.sh)
│   └── apps/system-fraud-detector/ (build-and-load-image.sh, deploy-kind.sh, port-forward.sh)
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
- Acceso desde el host: `bash scripts/apps/system-fraud-detector/port-forward.sh` (localhost:8080).

Trampas resueltas durante la ejecución: `Message<T>` exige `CompletionStage` (+`@Blocking`),
deserializador/serializer con subclase tipada, delimitador de headers TAB en
`kafka-console-producer`, `MSYS_NO_PATHCONV` en scripts con `kubectl exec`, columnas
`VARCHAR` en lugar de `CHAR`, propiedades de reintento por canal
(`mp.messaging.incoming.*.retry-attempts`) y exporter OTel `cdi` por defecto (no `otlp`).

## Pruebas locales contra el cluster (sin Dev Services)

`microservices/system-fraud-detector-service/script/port-forward-local.sh` expone
solo el PostgreSQL del cluster kind en el host:

| Recurso | Local | Detalle |
|---|---|---|
| Postgres | `localhost:5432` | `postgres-fraud`, base `fraud-detector-db`, user `fraud` |

```bash
bash microservices/system-fraud-detector-service/script/port-forward-local.sh
# ... y para apagarlo (libera 5432):
bash microservices/system-fraud-detector-service/script/port-forward-local-down.sh
```

Y en otra terminal:

```bash
cd microservices/system-fraud-detector-service
./mvnw quarkus:dev
```

Notas: `quarkus:dev` aplica el perfil `dev` automáticamente, así que la conexión a
`localhost:5432` ya está en `src/main/resources/application-dev.properties` (sin flags
`-D...`). Definir `quarkus.datasource.jdbc.url` desactiva Dev Services y enruta al
Postgres del cluster. La ingesta es HTTP (`POST /transactions/evaluate`), no Kafka.

## Verificación final

1. `./mvnw package` compila.
2. En local (`quarkus:dev`): `POST /transactions/evaluate` con `event-high-amount.json` → **201** + alerta `HIGH_AMOUNT`; `event-normal-transaction.json` → **200** con `data: []`; `event-invalid.json` → **400**.
3. Reenvío del mismo evento → **200** con `data: []` (sin duplicados).
4. `GET /alerts` y `PATCH /alerts/{id}/status` → 200.
5. `GET /q/health/ready` → UP (solo DB).
6. Postman: colección `jconfGuate26` → carpeta `system-fraud-detector-service` →
   Health → Evaluate → Alerts → Errors, con `alertId` encadenado.
7. Logs con `trace_id` del header `traceparent`.

> El despliegue en kind como **Knative Serving** está detallado en
> [`PLAN-KNATIVE.md`](PLAN-KNATIVE.md) (2 variantes jvm/native, net-istio, scale-to-zero).

## Cambio a request-driven (PoC Knative Serving)

Para desplegar el servicio como Knative Service con scale-to-zero se retiró el
acoplamiento a Kafka:

- Se eliminó `infrastructure/input/kafka/` (consumidor, deserializador/serializer y extractor de traza).
- Se añadió `infrastructure/input/rest/TransactionEvaluationResource`:
  `POST /transactions/evaluate` → **201** con alertas nuevas, **200** con `data: []`.
- Se quitó `quarkus-messaging-kafka` y toda la configuración `mp.messaging.*` / `kafka.*`.
- Manifiestos: sin `wait-for-kafka` ni `KAFKA_BOOTSTRAP_SERVERS`; overlays sin env de tópico/grupo/DLQ.
- Postman: la carpeta `01 - Evaluate` (HTTP) reemplaza a `03 - Kafka events`.
- **No se tocó** `k8s/kafka/*`, `k8s/db/*`, `k8s/namespace.yaml` ni `scripts/infra/deploy.sh`
  (posteriormente el deploy de Kafka se separó en `scripts/infra/deploy-kafka.sh`).

Validación local (sin desplegar en kind): `port-forward-local.sh` (solo Postgres) +
`./mvnw quarkus:dev` + verificaciones manuales con curl/Postman.
