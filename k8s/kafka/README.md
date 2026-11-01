# k8s/kafka — tópicos del servicio

El cluster kind (`k8s-demos-cluster`) **ya tiene un Kafka no efímero** en el
namespace `kafka` (apache/kafka:3.8.0, KRaft, PVC `data-kafka-0`, listeners
interno `9092` y externo `9094`, más un Kafka UI propio). Este servicio lo reusa.

| Archivo | Qué hace |
|---|---|
| `kafka-topics-job.yaml` | Crea `fraud.transactions.v1` (3 particiones) y `fraud.transactions.v1.dlq` (1) en el broker existente, de forma idempotente |
| `standalone/` | Manifiestos completos (Service, StatefulSet KRaft + PVC, Kafka UI e Ingress) para montar un Kafka propio en un cluster nuevo. **No se aplican en este cluster.** |

El broker responde en `kafka.kafka.svc.cluster.local:9092` (Service headless
existente). El Kafka UI existente muestra los tópicos nuevos en cuanto el Job
termina.
