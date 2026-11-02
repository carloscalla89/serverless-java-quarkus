# k8s/kafka — tópicos del servicio

> Kafka y sus tópicos se despliegan con `bash scripts/infra/deploy-kafka.sh`
> (condicional: reusa el broker si ya existe; si no, aplica `standalone/`; luego crea
> los tópicos). Está separado de `scripts/infra/deploy.sh`.

El cluster kind (`k8s-demos-cluster`) **ya tiene un Kafka no efímero** en el
namespace `kafka` (apache/kafka:3.8.0, KRaft, PVC `data-kafka-0`, listeners
interno `9092` y externo `9094`, más un Kafka UI propio). Este servicio lo reusa.

| Archivo | Qué hace |
|---|---|
| `kafka-topics-job.yaml` | Crea los tópicos por variante en el broker existente, de forma idempotente: `fraud.transactions.v1.jvm` (3 particiones) y `fraud.transactions.v1.jvm.dlq` (1); `fraud.transactions.v1.native` (3) y `fraud.transactions.v1.native.dlq` (1) |
| `standalone/` | Manifiestos completos (Service, StatefulSet KRaft + PVC, Kafka UI e Ingress) para montar un Kafka propio en un cluster nuevo. **No se aplican en este cluster.** |

El broker responde en `kafka.kafka.svc.cluster.local:9092` (Service headless
existente). El Kafka UI existente muestra los tópicos nuevos en cuanto el Job
termina.
