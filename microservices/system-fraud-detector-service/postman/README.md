# Postman — serverless-java-quarkus

## Contenido

| Archivo | Uso |
|---|---|
| `system-fraud-detector-service.postman_collection.json` | Colección `serverless-java-quarkus` con la carpeta `system-fraud-detector-service` (Health, Evaluate, Alerts, Errors) |
| `system-fraud-detector-service-env.postman_environment.json` | Entorno `serverless-java-quarkus-env` con `baseUrl` (API del servicio en local o Cloud Run) |
| `bodies/` | Payloads de transacciones usados por `01 - Evaluate` (y fuente de los JSON de ejemplo) |

## Uso

1. Importar la colección `serverless-java-quarkus` y el entorno en Postman.
2. Seleccionar el entorno `serverless-java-quarkus-env`.
3. Ejecutar las carpetas en orden, dentro de `system-fraud-detector-service`:
   `00 - Health`, `01 - Evaluate`, `02 - Alerts`, `03 - Errors`.
   - `01 - Evaluate` ejecuta `POST /transactions/evaluate`; un pre-request de carpeta
     setea las variables de entorno `eventId` y `transactionId` con UUID aleatorios en
     cada ejecución (así evita la idempotencia y siempre crea alertas nuevas) y guarda
     el primer `id` de la alerta creada en la variable `alertId`, que usan el detalle y
     los cambios de estado de `02 - Alerts`.
4. Cada request envía un header `traceparent` generado en el pre-request script;
   el mismo `trace_id` aparece en los logs `[START]` / `[END]` del servicio.
5. Ajusta `baseUrl` según el escenario (ver tabla de entornos): en local apunta a
   `http://localhost:8080/...` (`./mvnw quarkus:dev`) y en Cloud Run a la URL
   `https://<servicio>-<hash>.<region>.run.app/...` del servicio desplegado.

## Ingesta por HTTP (`POST /transactions/evaluate`)

La ingesta ya no pasa por Kafka: el endpoint evalúa la transacción y responde
**201** cuando crea alertas nuevas y **200** cuando no dispara reglas. En ambos casos
`data` es `{ eventId, transactionId, alerts: [...] }` (en el 200, `alerts` va vacío).
Cada alerta es una vista delgada con `id, eventId, transactionId, ruleCode, ruleName,
severity, transactionType, description, status, eventOccurredAt, detectedAt, traceId,
createdAt`.

Los bodies de `01 - Evaluate` referencian `{{eventId}}` y `{{transactionId}}`; el
pre-request de la carpeta los setea en el environment con UUID aleatorios por ejecución:

| Body | Resultado esperado |
|---|---|
| `event-high-amount.json` | **201** + alerta `HIGH_AMOUNT` (6500 USD > 5000) |
| `event-international-transfer.json` | **201** + alerta `INTERNATIONAL_TRANSFER` (GT → US) |
| `event-normal-transaction.json` | **200** con `data.alerts: []` (sin alerta) |
| `event-invalid.json` | **400** con `ErrorResponseDto` (falta `eventId` y `amount` negativo) |

Como el pre-request genera un `eventId` nuevo en cada ejecución, reenviar el mismo body
crea una alerta nueva (201). Para probar la idempotencia hay que repetir el `eventId`:
`UNIQUE (event_id, rule_code)` hace que el segundo `POST` responda **200** con
`data.alerts: []`.

## Entornos

| Escenario | baseUrl |
|---|---|
| `./mvnw quarkus:dev` | `http://localhost:8080/api/v1/system/fraud-detector-service` |
| AWS local (Floci ECS native, puerto publicado 8080) | `http://localhost:8080/api/v1/system/fraud-detector-service` |
| AWS local (Floci ECS jvm, puerto publicado 8081) | `http://localhost:8081/api/v1/system/fraud-detector-service` |
| Cloud Run jvm (`*.run.app`) | `https://system-fraud-detector-service-jvm-<hash>.<region>.run.app/api/v1/system/fraud-detector-service` |
| Cloud Run native (`*.run.app`) | `https://system-fraud-detector-service-native-<hash>.<region>.run.app/api/v1/system/fraud-detector-service` |

## Newman (opcional)

```bash
npx newman run postman/system-fraud-detector-service.postman_collection.json \
  -e postman/system-fraud-detector-service-env.postman_environment.json
```
