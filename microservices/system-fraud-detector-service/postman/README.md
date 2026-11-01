# Postman — system-fraud-detector-service

## Contenido

| Archivo | Uso |
|---|---|
| `system-fraud-detector-service.postman_collection.json` | Colección con Health, Alerts y Errors |
| `system-fraud-detector-service-mitocode-env.postman_environment.json` | Entorno con `baseUrl` del Ingress de kind |
| `bodies/` | Payloads de eventos Kafka y de cambios de estado (fuente única también para `script/send-sample-events.sh`) |

## Uso

1. Importar la colección y el entorno en Postman.
2. Seleccionar el entorno `system-fraud-detector-service-mitocode-env`.
3. Ejecutar las carpetas en orden: `00 - Health`, `01 - Alerts`, `02 - Errors`.
   - El request **Listar alertas** guarda el primer `id` en la variable `alertId`,
     que usan el detalle y los cambios de estado.
4. Cada request envía un header `traceparent` generado en el pre-request script;
   el mismo `trace_id` aparece en los logs `[START]` / `[END]` del servicio.

## Eventos Kafka

Postman no publica en Kafka. Para inyectar eventos:

```bash
bash script/send-sample-events.sh
```

| Body | Resultado esperado |
|---|---|
| `event-high-amount.json` | Alerta `HIGH_AMOUNT` (6500 USD > 5000) |
| `event-international-transfer.json` | Alerta `INTERNATIONAL_TRANSFER` (GT → US) |
| `event-normal-transaction.json` | Sin alerta |
| `event-invalid.json` | Mensaje en la DLQ `fraud.transactions.v1.dlq` |

## Entornos

| Escenario | baseUrl |
|---|---|
| kind (port-forward: `bash script/port-forward.sh`) | `http://localhost:8082/mitocode/api/v1/system/fraud-detector-service` (default) |
| `./mvnw quarkus:dev` | `http://localhost:8080/mitocode/api/v1/system/fraud-detector-service` |

## Newman (opcional)

```bash
npx newman run postman/system-fraud-detector-service.postman_collection.json \
  -e postman/system-fraud-detector-service-mitocode-env.postman_environment.json
```
