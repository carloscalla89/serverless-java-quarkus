# system-fraud-detector — scripts de despliegue

Scripts para desplegar el microservicio `system-fraud-detector-service` como **Knative
Service** en el cluster kind `k8s-demos-cluster`. La infraestructura base (namespace +
Postgres), Kafka + tópicos y Knative Serving se despliegan aparte con
[`../../infra/deploy.sh`](../../infra/deploy.sh),
[`../../infra/deploy-kafka.sh`](../../infra/deploy-kafka.sh) e
[`../../infra/install-knative.sh`](../../infra/install-knative.sh).

Todos se ejecutan **desde la raíz** del repositorio y requieren `kubectl`, Docker y
`kind` instalados.

## Resumen

| Script | Uso | Qué hace |
|---|---|---|
| `build-and-load-image.sh` | `bash scripts/apps/system-fraud-detector/build-and-load-image.sh [jvm\|native]` | Compila y construye la imagen de la variante, la carga en kind y fuerza una nueva revisión Knative. Default: `jvm`. |
| `deploy-kind.sh` | `bash scripts/apps/system-fraud-detector/deploy-kind.sh [jvm\|native]` | Aplica `shared/` (ConfigMap+Secret) y el overlay de la variante; espera `ksvc` Ready. Default: `jvm`. |
| `port-forward.sh` | `bash scripts/apps/system-fraud-detector/port-forward.sh [jvm\|native] [puerto]` | Expone el gateway Istio en `http://localhost:<puerto>` e imprime el `curl` con header `Host`. Default: `jvm 8080`. |

## build-and-load-image.sh

Construye la imagen del servicio y la deja disponible en el nodo de kind (no hay
registry en este cluster, por eso el `kind load`).

```bash
bash scripts/apps/system-fraud-detector/build-and-load-image.sh        # JVM (default)
bash scripts/apps/system-fraud-detector/build-and-load-image.sh native # nativa (Mandrel 25, tarda varios minutos)
```

- **jvm**: `./mvnw package -DskipTests` + `docker build -f docker/Dockerfile.jvm`.
- **native**: solo `docker build -f docker/Dockerfile.native` (el builder multi-stage
  compila `-Pnative` dentro de la imagen).
- Ambas terminan con `kind load docker-image kind.local/system-fraud-detector-service:<variante>`
  y un patch de anotación (`demo/restartedAt`) para forzar una nueva revisión
  Knative (el tag es fijo y Knative no detecta el rebuild).

## deploy-kind.sh

Aplica `shared/` (ConfigMap + Secret compartidos) y **solo la app**:

1. `kubectl apply -k k8s/apps/system-fraud-detector/shared`.
2. `kubectl apply -k k8s/apps/system-fraud-detector/overlays/<variante>`.
3. `kubectl -n apps wait --for=condition=Ready ksvc/system-fraud-detector-service-<variante>`.

```bash
bash scripts/apps/system-fraud-detector/deploy-kind.sh        # overlay jvm
bash scripts/apps/system-fraud-detector/deploy-kind.sh native # overlay native
```

jvm y native **coexisten** (Knative Services con sufijo `-jvm`/`-native`), así que aplicar
una variante no reemplaza a la otra: pueden correr a la vez compartiendo la BD.

> Si vienes del despliegue clásico (Deployment), limpia una vez los recursos previos:
> `kubectl -n apps delete deployment,service,ingress -l app=system-fraud-detector-service --ignore-not-found`

## port-forward.sh

Este cluster no tiene ingress-nginx ni MetalLB, así que el acceso es por port-forward al
**gateway Istio** más el header `Host` (Knative enruta por Host):

```bash
bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8080    # jvm
bash scripts/apps/system-fraud-detector/port-forward.sh native 8084 # native en otra terminal
```

Base URL: `http://localhost:<puerto>/api/v1/system/fraud-detector-service`
con `Host: system-fraud-detector-service-<variante>.apps.127.0.0.1.nip.io`.

## Flujo típico end-to-end

```bash
bash scripts/infra/deploy.sh                                          # infra (una vez)
bash scripts/infra/install-knative.sh                                 # Knative Serving (una vez)
bash scripts/apps/system-fraud-detector/build-and-load-image.sh jvm   # o: native
bash scripts/apps/system-fraud-detector/deploy-kind.sh jvm            # o: native (pueden coexistir)
bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8080      # deja esta terminal abierta
# en otra terminal: evaluar una transacción por HTTP
curl -X POST \
  -H 'Host: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io' \
  -H 'Content-Type: application/json' \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json \
  http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate
```

## Scripts del propio servicio

Ubicados en `microservices/system-fraud-detector-service/script/` (se ejecutan desde la
raíz del módulo, no desde la raíz del repo):

| Script | Qué hace |
|---|---|
| `port-forward-local.sh` | Expone Postgres (`localhost:5432`) del cluster para `quarkus:dev`. |
| `port-forward-local-down.sh` | Apaga ese port-forward local (libera 5432). |
| `send-sample-events.sh` | **Legado**: publicaba eventos en un tópico de Kafka. La infra Kafka se conserva, pero el microservicio ya no la consume. |

Detalle de despliegue, DNS entre namespaces y troubleshooting: [`../../../k8s/README.md`](../../../k8s/README.md).
