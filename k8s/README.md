# k8s — manifiestos de system-fraud-detector-service

Despliegue en el cluster kind `k8s-demos-cluster` como **Knative Serving**
(request-driven, scale-to-zero). El plan de la migración está en
[`PLAN-KNATIVE.md`](../PLAN-KNATIVE.md).

## Layout

| Carpeta | Namespace | Contenido |
|---|---|---|
| `namespace.yaml` | — | Reusa el namespace `apps` existente |
| `apps/system-fraud-detector/shared/` | `apps` | ConfigMap + Secret **compartidos** por las variantes jvm/native (sin sufijo) |
| `apps/system-fraud-detector/base/` | `apps` | `kservice.yaml` (`serving.knative.dev/v1 Service`) |
| `apps/system-fraud-detector/overlays/{jvm,native}` | `apps` | Kustomize: `nameSuffix`, imagen y patch de resources/probes |
| `db/` | `databases` (existente) | Secret, Services y StatefulSet `postgres-fraud` (PVC, no efímero) |
| `kafka/` | `kafka` (existente) | Job `fraud-topics` contra el broker que ya corre en el cluster |
| `kafka/standalone/` | — | Stack completo de Kafka para clusters nuevos. **No se aplica aquí.** |

Knative crea por su cuenta el `Service`, la `Route` y el `VirtualService` de cada
variante; por eso ya no hay `Deployment`, `Service` ClusterIP ni `Ingress` propios.

## Recursos existentes que se reusan

- **Kafka**: namespace `kafka`, Service `kafka.kafka.svc.cluster.local:9092`, broker
  `kafka-0` con PVC. Se conserva como infraestructura; la app **no** lo consume.
- **Namespace `databases`**: convive con `postgres`, `postgres-app` y `cloudnative-db`.
- **Namespace `apps`**: convive con los otros microservicios.
- **Istio 1.31.1**: `istiod` + `istio-ingressgateway` (NodePort `80:31366`) en
  `istio-system`; Knative net-istio se engancha a ese gateway.

## Prerrequisitos

1. Infra base: `bash scripts/infra/deploy.sh` (namespace + Postgres).
2. Kafka y tópicos: `bash scripts/infra/deploy-kafka.sh`.
3. Knative Serving + net-istio: `bash scripts/infra/install-knative.sh`.

## Orden de apply

```bash
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/db/
kubectl apply -f k8s/kafka/kafka-topics-job.yaml                    # o: scripts/infra/deploy-kafka.sh
kubectl apply -k k8s/apps/system-fraud-detector/shared             # ConfigMap + Secret
kubectl apply -k k8s/apps/system-fraud-detector/overlays/jvm       # o: overlays/native
kubectl -n apps wait --for=condition=Ready ksvc/system-fraud-detector-service-jvm
```

O simplemente, desde la raíz del repo:

```bash
bash scripts/infra/deploy.sh
bash scripts/infra/install-knative.sh
bash scripts/apps/system-fraud-detector/deploy-kind.sh [jvm|native]
```

> Si vienes del despliegue clásico, borra una vez los recursos antiguos para no
> duplicar pods:
> `kubectl -n apps delete deployment,service,ingress -l app=system-fraud-detector-service --ignore-not-found`

## Variantes jvm / native

Cada overlay usa `nameSuffix` (`-jvm` / `-native`) y un label `variant`, de modo que
**las dos variantes coexisten** en el namespace `apps` sin pisarse (cada una con su
Knative Service y su Route). Comparten ConfigMap, Secret y Base de datos.

| Variante | Knative Service | Imagen |
|---|---|---|
| `overlays/jvm` | `system-fraud-detector-service-jvm` | `kind.local/system-fraud-detector-service:jvm` |
| `overlays/native` | `system-fraud-detector-service-native` | `kind.local/system-fraud-detector-service:native` |

La variante `native` baja `resources` (10m/32Mi → 250m/128Mi) y endurece los probes por
su arranque en milisegundos (mejor cold start para scale-to-zero).

```bash
kubectl apply -k k8s/apps/system-fraud-detector/overlays/jvm
kubectl apply -k k8s/apps/system-fraud-detector/overlays/native
```

Antes de aplicar un overlay, la imagen correspondiente debe estar cargada en kind
(`bash scripts/apps/system-fraud-detector/build-and-load-image.sh [jvm|native]`).

## Acceso desde el host

Este cluster no tiene ingress-nginx ni MetalLB (los `LoadBalancer` quedan en
`<pending>`), así que el acceso es por **port-forward al gateway Istio** con el header
`Host` del Knative Service:

```bash
bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8080
# Knative Service: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io
curl -H 'Host: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io' \
  http://localhost:8080/api/v1/system/fraud-detector-service/q/health/ready
```

Alternativa sin port-forward: NodePort del gateway
(`http://127.0.0.1:31366` con el mismo header `Host`).

## Observar scale-to-zero

```bash
kubectl -n apps get ksvc
kubectl -n apps get pods -l serving.knative.dev/service=system-fraud-detector-service-jvm -w
```

Tras la ventana de gracia (30s sin tráfico) los pods bajan a 0; el siguiente `POST`
provoca un cold start (el activator retiene la petición).

## Persistencia

El PVC `data-postgres-fraud-0` (y el ya existente `data-kafka-0`) sobreviven a
reinicios y redeploys de los pods, pero no a `kind delete cluster`.

## Troubleshooting

| Síntoma | Causa probable | Fix |
|---|---|---|
| `ksvc` no llega a `READY` | Imagen no cargada en kind o Postgres no responde | `kubectl -n apps describe ksvc ...` y `kubectl -n apps get pods` |
| No hay revisiones nuevas tras rebuild | Tag fijo `:jvm`/`:native` | `build-and-load-image.sh` fuerza una revisión con un patch de anotación |
| El POST no crea alertas | Evento inválido (400) o ya procesado (200 con `data: []`) | Revisar body e idempotencia `UNIQUE (event_id, rule_code)` |
| 404 en el gateway | Falta el header `Host` o dominio distinto | Usar `-H 'Host: <ksvc>.apps.127.0.0.1.nip.io'` |
| `psql` no conecta | Namespace equivocado | Postgres de este servicio está en `databases` |
| 8080 ocupado | Otro port-forward activo | `bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8090` |
| `RevisionFailed` con `401 Unauthorized` al resolver imagen | Imagen local sin registry (`kind load`) | Usar prefijo `kind.local/` en build y overlays (`registries-skipping-tag-resolving`) |
| `startup probe ... parsing "http1": invalid syntax` | Knative renombra el puerto a `user-port` | Usar `port: 8080` (numérico) en los probes, no el nombre |
