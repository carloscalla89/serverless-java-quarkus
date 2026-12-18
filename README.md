# jconfGuate26 — system-fraud-detector-service

Backend request-driven que evalúa transacciones de fraude por HTTP
(`POST /transactions/evaluate`) y registra alertas en PostgreSQL. Arquitectura Clean
Architecture + Hexagonal. Se despliega en **Google Cloud Run** (scale-to-zero) y usa
**Neon** (PostgreSQL serverless) como base de datos.

> La ingesta por Kafka se retiró del microservicio: el servicio es puramente
> request-driven. El esquema de la BD lo aplica Flyway de forma externa
> (`scripts/db/migrate-neon.sh`); la app no migra al arrancar.

El plan del proyecto está en [PLAN.md](PLAN.md) y la arquitectura de la demo en
[docs/demo2-cloudrun-mermaid.md](docs/demo2-cloudrun-mermaid.md).

## Layout

```
├── microservices/
│   └── system-fraud-detector-service/   # servicio Quarkus (ver su README.md y AGENTS.md)
│       └── docker/                      # Dockerfile.jvm y Dockerfile.native
├── scripts/
│   ├── README.md                        # scripts de apoyo
│   └── db/
│       └── migrate-neon.sh              # Flyway independiente contra Neon
├── docs/
│   └── demo2-cloudrun-mermaid.md        # diagramas de la demo en Cloud Run
├── PLAN.md
└── README.md
```

## Documentación por carpeta

| Documento | Qué cubre |
|---|---|
| [`microservices/system-fraud-detector-service/README.md`](microservices/system-fraud-detector-service/README.md) | Arquitectura, endpoints, contrato del evento y build JVM/native del servicio |
| [`microservices/system-fraud-detector-service/AGENTS.md`](microservices/system-fraud-detector-service/AGENTS.md) | Convenciones y decisiones cerradas del código |
| [`scripts/README.md`](scripts/README.md) | Flyway externo contra Neon y build de imágenes |
| [`microservices/system-fraud-detector-service/postman/README.md`](microservices/system-fraud-detector-service/postman/README.md) | Colección y entorno Postman |
| [`PLAN.md`](PLAN.md) | Plan completo del proyecto |
| [`AGENTS.md`](AGENTS.md) | Convenciones del repo y entorno |

## Recursos externos

- **Base de datos**: Neon (PostgreSQL serverless), configurada por `DB_URL`/`DB_USER`/
  `DB_PASSWORD` (las credenciales no están en el repo).
- **Despliegue**: Google Cloud Run; la app escucha en `$PORT`
  (`quarkus.http.port=${PORT:8080}`).

## Prerrequisitos

- Java 21 y Maven 3.9.x (o el `mvnw` del módulo)
- Docker (build de imágenes)
- `gcloud` CLI (despliegue en Cloud Run)
- Credenciales de Neon en el entorno (`DB_URL`, `DB_USER`, `DB_PASSWORD`)

## Puesta en marcha end-to-end

```bash
# 1. Aplicar el esquema en Neon (Flyway externo; la app no migra al arrancar)
DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="..." \
bash scripts/db/migrate-neon.sh

# 2. Construir la imagen (jvm por defecto; o: native)
cd microservices/system-fraud-detector-service
docker build -f docker/Dockerfile.jvm -t system-fraud-detector-service:jvm .

# 3. Desarrollo local contra Neon
export DB_URL=... DB_USER=... DB_PASSWORD=...
./mvnw quarkus:dev          # http://localhost:8080

# 4. Verificar salud
curl http://localhost:8080/api/v1/system/fraud-detector-service/q/health/ready

# 5. Evaluar una transacción de ejemplo (201 con alerta)
curl -X POST \
  -H 'Content-Type: application/json' \
  --data @postman/bodies/event-high-amount.json \
  http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate

# 6. Ver las alertas generadas (Neon)
psql "postgresql://<usuario>:<password>@<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
  -c "SELECT rule_code, account_id, amount, status FROM fraud_alert ORDER BY detected_at DESC;"

# 7. (Opcional) Ejecutar la colección de Postman `jconfGuate26` (carpeta
#    `system-fraud-detector-service`, entorno `jconfGuate26-env`): Health -> Evaluate ->
#    Alerts -> Errors  (microservices/system-fraud-detector-service/postman/)
```

## Resultado esperado de los eventos de ejemplo

| POST `event-*.json` | Resultado |
|---|---|
| `event-high-amount.json` (6500 USD, GT→GT) | **201** + alerta `HIGH_AMOUNT` |
| `event-international-transfer.json` (1200 USD, GT→US) | **201** + alerta `INTERNATIONAL_TRANSFER` |
| `event-normal-transaction.json` (250 USD, PAYMENT) | **200** con `data.alerts: []` (sin alerta) |
| `event-invalid.json` (sin eventId, amount negativo) | **400** con `ErrorResponseDto` |

Reenviar el mismo `eventId` no duplica alertas (`UNIQUE (event_id, rule_code)`): responde
**200** con `data.alerts: []`. En ambos casos `data` trae `{ eventId, transactionId, alerts }`.

## Variantes jvm / native

Las dos variantes comparten la misma BD (Neon) y difieren solo en la imagen y en los
recursos recomendados:

| Variante | Imagen | Cold start | Recursos sugeridos (Cloud Run) |
|---|---|---|---|
| jvm | `docker/Dockerfile.jvm` (UBI9 + run-java.sh) | segundos | 1 vCPU / 1 Gi |
| native | `docker/Dockerfile.native` (Mandrel 25) | milisegundos | 1 vCPU / 512 Mi |

## Scale-to-zero

En Cloud Run el servicio escala a 0 sin tráfico y se reactiva en la siguiente petición
(cold start). Para minimizarlo: pool de BD perezoso (`initial-size=0`/`min-size=0`),
`--cpu-boost` y startup probe sobre `/q/health/live`.

## Persistencia

La BD vive en Neon, así que sobrevive a reinicios y redeploys.
