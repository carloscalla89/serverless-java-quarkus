# system-fraud-detector-service

Microservicio Quarkus 3.40.1.1 (Java 21) que escucha el tópico de Kafka
`fraud.transactions.v1`, evalúa reglas de fraude y registra alertas en PostgreSQL.

## Reglas de negocio

| Código | Condición | Severidad |
|---|---|---|
| `HIGH_AMOUNT` | `amount > fraud.rules.high-amount.threshold` (default 5000 USD) | HIGH |
| `INTERNATIONAL_TRANSFER` | `TRANSFER` con `originCountry != destinationCountry` | MEDIUM |
| `RAPID_SUCCESSION` (opcional) | ≥ N alertas de la misma cuenta en X minutos | HIGH |

## Desarrollo local

```bash
./mvnw quarkus:dev
```

Dev Services levanta PostgreSQL y Kafka automáticamente; Flyway aplica la
migración `V1__create_fraud_alert.sql` al arranque.

API: `http://localhost:8080/mitocode/api/v1/system/fraud-detector-service`

### Probar contra el cluster kind (sin Dev Services)

Expone Kafka y Postgres del cluster en el host, y arranca el servicio apuntando
a ellos:

```bash
bash script/port-forward-local.sh   # Kafka localhost:9094 + Postgres localhost:5432
bash script/port-forward-local-down.sh   # apaga esos port-forwards (libera 9094 y 5432)
```

En otra terminal:

```bash
./mvnw quarkus:dev \
  -Dkafka.bootstrap.servers=localhost:9094 \
  -Dmp.messaging.incoming.transactions-in.group.id=system-fraud-detector-service-local \
  -Dquarkus.datasource.jdbc.url=jdbc:postgresql://localhost:5432/fraud-detector-db \
  -Dquarkus.datasource.username=fraud \
  -Dquarkus.datasource.password=fraud-local-2026
```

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
  "destinationCountry": "GT",
  "channel": "ONLINE",
  "description": "Pago a proveedor nacional"
}
```

Eventos inválidos terminan en la DLQ `fraud.transactions.v1.dlq`.

## API REST

| Método | Ruta | Descripción |
|---|---|---|
| GET | `/alerts?page=1&size=10&status=OPEN&accountId=` | Listado paginado |
| GET | `/alerts/{id}` | Detalle |
| PATCH | `/alerts/{id}/status` | Cambiar a `ACKNOWLEDGED` o `DISMISSED` |

Colección y entorno en `postman/` (ver `postman/README.md`).

## Imágenes

```bash
bash script/build-jvm-image.sh      # docker/Dockerfile.jvm
bash script/build-native-image.sh   # docker/Dockerfile.native (Mandrel 25)
```

## Despliegue en kind

Ver el README de la raíz del repositorio y `../../k8s/README.md`.
