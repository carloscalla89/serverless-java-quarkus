# jconfGuate26 — system-fraud-detector-service

Backend request-driven que evalúa transacciones de fraude por HTTP
(`POST /transactions/evaluate`) y registra alertas en PostgreSQL. Arquitectura Clean
Architecture + Hexagonal. Se despliega como **Knative Serving** (scale-to-zero) en el
cluster kind `k8s-demos-cluster`.

> La ingesta por Kafka se retiró del microservicio para el PoC de Knative Serving y la
> base de datos es **Neon** (PostgreSQL serverless). La infraestructura Kafka/Postgres de
> kind se movió al repo del curso `2026_IV_QRK_INSTRUCTOR`.

El plan del proyecto está en [PLAN.md](PLAN.md) y el de la migración a Knative en
[PLAN-KNATIVE.md](PLAN-KNATIVE.md).

## Layout

```
├── microservices/
│   └── system-fraud-detector-service/   # servicio Quarkus (ver su README.md y AGENTS.md)
├── k8s/
│   ├── namespace.yaml                   # apps (app, reusa el namespace existente)
│   └── apps/
│       └── system-fraud-detector/
│           ├── shared/                  # ConfigMap + Secret compartidos (jvm/native)
│           ├── base/                    # kservice.yaml (Knative Service)
│           └── overlays/
│               ├── jvm/                 # imagen :jvm
│               └── native/              # imagen :native + resources/probes tuneados
├── scripts/
│   ├── README.md                        # convención de scripts (infra/ + apps/<servicio>/)
│   ├── infra/
│   │   ├── deploy.sh                    # namespace apps
│   │   └── install-knative.sh           # Knative Serving + net-istio + dominio
│   └── apps/
│       └── system-fraud-detector/
│           ├── build-and-load-image.sh  # compila, construye imagen (jvm|native) y la carga en kind
│           ├── deploy-kind.sh           # aplica el Knative Service (jvm|native)
│           └── port-forward.sh          # expone el gateway Istio (jvm|native) en localhost
├── PLAN.md
├── PLAN-KNATIVE.md
└── README.md
```

## Documentación por carpeta

| Documento | Qué cubre |
|---|---|
| [`microservices/system-fraud-detector-service/README.md`](microservices/system-fraud-detector-service/README.md) | Arquitectura, endpoints, contrato del evento y build JVM/native del servicio |
| [`microservices/system-fraud-detector-service/AGENTS.md`](microservices/system-fraud-detector-service/AGENTS.md) | Convenciones y decisiones cerradas del código |
| [`k8s/README.md`](k8s/README.md) | Manifiestos Knative, layout, DNS entre namespaces, acceso y troubleshooting |
| [`scripts/README.md`](scripts/README.md) | Ejecución de los scripts de despliegue (variantes `jvm`/`native`) |
| [`microservices/system-fraud-detector-service/postman/README.md`](microservices/system-fraud-detector-service/postman/README.md) | Colección y entorno Postman |
| [`PLAN.md`](PLAN.md) | Plan completo del proyecto |
| [`PLAN-KNATIVE.md`](PLAN-KNATIVE.md) | Plan de la migración a Knative Serving |
| [`AGENTS.md`](AGENTS.md) | Convenciones del repo y entorno kind |

## Recursos del cluster que se reusan

- **Base de datos**: Neon (PostgreSQL serverless), configurada por `DB_URL`/`DB_USER`/
  `DB_PASSWORD` (Cloud Run) o por el Secret `postgres-credentials` (kind).
- **Namespace `apps`**: convive con los otros microservicios del cluster.
- **Istio 1.31.1**: `istiod` + `istio-ingressgateway` en `istio-system`; Knative
  net-istio se engancha a ese gateway.

## Prerrequisitos

- Java 21 y Maven 3.9.x
- Docker
- kubectl apuntando al cluster `k8s-demos-cluster`
- Knative Serving instalado (`bash scripts/infra/install-knative.sh`)

## Puesta en marcha end-to-end

```bash
# 1. Namespace de la app (una sola vez)
bash scripts/infra/deploy.sh

# 2. Knative Serving + net-istio (una sola vez)
bash scripts/infra/install-knative.sh

# 3. Compilar, construir la imagen y cargarla en kind (jvm por defecto; o: native)
bash scripts/apps/system-fraud-detector/build-and-load-image.sh jvm

# 4. Desplegar la variante como Knative Service (jvm por defecto; o: native)
bash scripts/apps/system-fraud-detector/deploy-kind.sh jvm

# 5. Exponer el gateway Istio (este cluster no tiene ingress-nginx ni MetalLB)
bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8080   # http://localhost:8080

# 6. Verificar salud (con header Host del Knative Service)
curl -H 'Host: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io' \
  http://localhost:8080/api/v1/system/fraud-detector-service/q/health/ready

# 7. Evaluar una transacción de ejemplo (201 con alerta)
curl -X POST \
  -H 'Host: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io' \
  -H 'Content-Type: application/json' \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json \
  http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate

# 8. Ver las alertas generadas (Neon)
psql "postgresql://<usuario>:<password>@<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
  -c "SELECT rule_code, account_id, amount, status FROM fraud_alert ORDER BY detected_at DESC;"

# 9. (Opcional) Ejecutar la colección de Postman `jconfGuate26` (carpeta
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

Reenviar el mismo `eventId` no duplica alertas (`UNIQUE (event_id, rule_code)): responde
**200** con `data.alerts: []`. En ambos casos `data` trae `{ eventId, transactionId, alerts }`.

## Variantes jvm / native

Las dos variantes comparten la misma BD y difieren en la imagen y en resources/probes:

| Variante | Knative Service | Imagen | Recursos / probes |
|---|---|---|---|
| jvm | `system-fraud-detector-service-jvm` | `kind.local/system-fraud-detector-service:jvm` | los de `base/` |
| native | `system-fraud-detector-service-native` | `kind.local/system-fraud-detector-service:native` | CPU/memoria reducidos y probes endurecidos |

Cada overlay usa `nameSuffix` + label `variant`, así que **coexisten** en `apps` sin
pisarse (cada una con su Knative Service y su Route). Detalle en
[k8s/README.md](k8s/README.md).

## Scale-to-zero

Con `min-scale: 0`, Knative apaga los pods tras ~30s sin tráfico y los reactiva en la
siguiente petición (cold start). El activator retiene la request mientras arranca la
revisión. Observa el efecto con:

```bash
kubectl -n apps get ksvc
kubectl -n apps get pods -l serving.knative.dev/service=system-fraud-detector-service-jvm -w
```

## Persistencia

La BD vive en Neon, así que sobrevive a reinicios, redeploys y a `kind delete cluster`.
