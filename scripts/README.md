# scripts/ — scripts de despliegue

Scripts del envoltorio de despliegue, organizados por capa:

- `infra/`: **namespace** de la app y la **instalación de Knative Serving**.
  (El PostgreSQL y el Kafka de kind se movieron al repo del curso
  `2026_IV_QRK_INSTRUCTOR`; este repo usa Neon y no consume Kafka.)
- `apps/<microservicio>/`: build de imagen, despliegue del Knative Service y acceso.

Todos se ejecutan **desde la raíz** del repositorio y requieren `kubectl` apuntando al
cluster kind `k8s-demos-cluster`, Docker y `kind` instalados.

## Estructura

```
scripts/
├── infra/
│   ├── deploy.sh                       # namespace apps
│   └── install-knative.sh              # Knative Serving + net-istio + dominio
├── db/
│   └── migrate-neon.sh                 # Flyway independiente contra Neon
├── apps/
│   └── system-fraud-detector/
│       ├── build-and-load-image.sh     # [jvm|native]
│       ├── deploy-kind.sh              # [jvm|native] (Knative Service)
│       └── port-forward.sh             # [jvm|native] [puerto] (gateway Istio)
└── README.md
```

## Esquema (Flyway independiente)

### `scripts/db/migrate-neon.sh`

Aplica `flyway/sql/` contra Neon con la imagen oficial de Flyway, **fuera** del
microservicio (la app ya no migra al arrancar). Necesita `DB_URL`, `DB_USER` y
`DB_PASSWORD` (conexión directa de Neon, sin `-pooler`):

```bash
DB_URL="jdbc:postgresql://<ep>...aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="..." \
bash scripts/db/migrate-neon.sh
```

## Infraestructura compartida

### `scripts/infra/deploy.sh`

Crea el namespace de la app:

1. `k8s/namespace.yaml` (namespace `apps`).

```bash
bash scripts/infra/deploy.sh
```

> El PostgreSQL y el Kafka de kind se movieron al repo del curso
> (`2026_IV_QRK_INSTRUCTOR`): este servicio usa Neon y no consume Kafka.

### `scripts/infra/install-knative.sh`

Instala **Knative Serving v1.23.0 + net-istio v1.23.0** sobre el Istio ya presente, y
configura el dominio `127.0.0.1.nip.io`. Es idempotente.

```bash
bash scripts/infra/install-knative.sh
kubectl get pods -n knative-serving
```

Variables opcionales: `KNATIVE_SERVING_VERSION`, `KNATIVE_NET_ISTIO_VERSION`,
`KNATIVE_DOMAIN`.

## Microservicios

Cada microservicio tiene su carpeta en `scripts/apps/<servicio>/`:

| Script | Uso | Qué hace |
|---|---|---|
| `build-and-load-image.sh` | `bash .../build-and-load-image.sh [jvm\|native]` | Compila/construye la imagen, la carga en kind y fuerza una nueva revisión Knative. Default: `jvm`. |
| `deploy-kind.sh` | `bash .../deploy-kind.sh [jvm\|native]` | Aplica `shared/` (ConfigMap+Secret) y el overlay de la variante; espera `ksvc` Ready. Default: `jvm`. |
| `port-forward.sh` | `bash .../port-forward.sh [jvm\|native] [puerto]` | Expone el gateway Istio e imprime el `curl` con header `Host`. Default: `jvm 8080`. |

Detalle de `system-fraud-detector-service`: [`apps/system-fraud-detector/README.md`](apps/system-fraud-detector/README.md).

## Flujo típico end-to-end

```bash
bash scripts/infra/deploy.sh                                          # 1) namespace apps
bash scripts/infra/install-knative.sh                                 # 2) Knative Serving
bash scripts/apps/system-fraud-detector/build-and-load-image.sh jvm   # 3) imagen (o: native)
bash scripts/apps/system-fraud-detector/deploy-kind.sh jvm            # 4) Knative Service
bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8080      # 5) acceso al gateway
# en otra terminal: evaluar una transacción por HTTP
curl -X POST \
  -H 'Host: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io' \
  -H 'Content-Type: application/json' \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json \
  http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate
```

## Añadir un nuevo microservicio

1. Crea `scripts/apps/<nuevo-servicio>/` con `build-and-load-image.sh`, `deploy-kind.sh`
   y `port-forward.sh`.
2. Si necesita infra propia, añádela a `scripts/infra/deploy.sh` (o a un script de infra
   del servicio).
3. Documenta el servicio en `scripts/apps/<nuevo-servicio>/README.md`.
