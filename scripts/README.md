# scripts/ — scripts de despliegue

Scripts del envoltorio de despliegue, organizados por capa:

- `infra/`: aprovisionamiento de la **infraestructura compartida** (namespace, Postgres,
  tópicos de Kafka) y la **instalación de Knative Serving**.
- `apps/<microservicio>/`: build de imagen, despliegue del Knative Service y acceso.

Todos se ejecutan **desde la raíz** del repositorio y requieren `kubectl` apuntando al
cluster kind `k8s-demos-cluster`, Docker y `kind` instalados.

## Estructura

```
scripts/
├── infra/
│   ├── deploy.sh                       # namespace + Postgres
│   ├── deploy-kafka.sh                 # Kafka (si falta) + tópicos
│   └── install-knative.sh              # Knative Serving + net-istio + dominio
├── apps/
│   └── system-fraud-detector/
│       ├── build-and-load-image.sh     # [jvm|native]
│       ├── deploy-kind.sh              # [jvm|native] (Knative Service)
│       └── port-forward.sh             # [jvm|native] [puerto] (gateway Istio)
└── README.md
```

## Infraestructura compartida

### `scripts/infra/deploy.sh`

Aplica solo la base compartida:

1. `k8s/namespace.yaml` (namespace `apps`).
2. `k8s/db/` (Postgres `postgres-fraud` en `databases`) y espera el rollout.

```bash
bash scripts/infra/deploy.sh
```

### `scripts/infra/deploy-kafka.sh`

Despliega Kafka y sus tópicos, fuera del deploy base. Es **condicional e idempotente**:

1. Si el broker ya existe (`statefulset/kafka` en `kafka`), se **reusa**.
2. Si no existe, crea el namespace y aplica `k8s/kafka/standalone/` (KRaft + PVC + UI).
3. Siempre (re)crea los tópicos del servicio con el Job `fraud-topics`.

```bash
bash scripts/infra/deploy-kafka.sh
```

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
bash scripts/infra/deploy.sh                                          # 1) namespace + Postgres
bash scripts/infra/deploy-kafka.sh                                    # 2) Kafka + tópicos
bash scripts/infra/install-knative.sh                                 # 3) Knative Serving
bash scripts/apps/system-fraud-detector/build-and-load-image.sh jvm   # 4) imagen (o: native)
bash scripts/apps/system-fraud-detector/deploy-kind.sh jvm            # 5) Knative Service
bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8080      # 6) acceso al gateway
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
