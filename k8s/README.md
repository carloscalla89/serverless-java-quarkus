# k8s — manifiestos de system-fraud-detector-service

Despliegue en el cluster kind `k8s-demos-cluster`.

## Layout

| Carpeta | Namespace | Contenido |
|---|---|---|
| `namespace.yaml` | — | Reusa el namespace `apps` existente (app) |
| `apps/` | `apps` | ConfigMap, Secret, Deployment, Service e Ingress de la app |
| `db/` | `databases` (existente) | Secret, Services y StatefulSet `postgres-fraud` (PVC, no efímero) |
| `kafka/` | `kafka` (existente) | Job `fraud-topics` contra el broker que ya corre en el cluster |
| `kafka/standalone/` | — | Stack completo de Kafka (Service, StatefulSet KRaft + PVC, UI, Ingress) para clusters nuevos. **No se aplica aquí.** |

## Recursos existentes que se reusan

- **Kafka**: namespace `kafka`, Service headless `kafka` (`kafka.kafka.svc.cluster.local:9092`), broker `kafka-0` con PVC, Kafka UI ya desplegado.
- **Namespace `databases`**: convive con `postgres`, `postgres-app` y `cloudnative-db`.
- **Namespace `apps`**: convive con los otros microservicios (order-service, tracking-service, etc.).

## DNS entre namespaces

| Origen | Destino | DNS |
|---|---|---|
| app (`apps`) | Postgres | `postgres-fraud.databases.svc.cluster.local:5432` |
| app (`apps`) | Kafka | `kafka.kafka.svc.cluster.local:9092` |

> El Secret `postgres-credentials` existe duplicado en `databases` y `apps`
> porque los Secrets no cruzan namespaces. Mantener ambos sincronizados.

## Orden de apply

```bash
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/db/
kubectl apply -f k8s/kafka/kafka-topics-job.yaml
kubectl apply -f k8s/apps/
```

O simplemente: `bash script/deploy-kind.sh` desde la raíz del repo.

## Acceso desde el host

Este cluster no tiene ingress-nginx ni puertos 80/443 mapeados al host, así que el
acceso es por port-forward (los manifiestos Ingress quedan listos para un cluster
con nginx):

```bash
bash script/port-forward.sh            # app en http://localhost:8082
kubectl -n kafka port-forward svc/kafka-ui 8083:8080   # Kafka UI en http://localhost:8083
```

Base URL de la app: `http://localhost:8082/mitocode/api/v1/system/fraud-detector-service`

## Persistencia

El PVC `data-postgres-fraud-0` (y el ya existente `data-kafka-0`) sobreviven a
reinicios y redeploys de los pods, pero no a `kind delete cluster`.

## Troubleshooting

| Síntoma | Causa probable | Fix |
|---|---|---|
| App no arranca | Postgres o Kafka no responden | Los initContainers esperan; `kubectl -n apps describe pod -l app=system-fraud-detector-service` |
| DLQ vacía con evento inválido | El job `fraud-topics` no terminó | `kubectl -n kafka logs job/fraud-topics` |
| `psql` no conecta | Namespace equivocado | Postgres de este servicio está en `databases`, no en `database` |
| 8082 ocupado | Otro port-forward activo | `bash script/port-forward.sh 8090` |
