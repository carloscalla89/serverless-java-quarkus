# jconfGuate26 — system-fraud-detector-service

Backend que escucha eventos de transacciones desde Apache Kafka, evalúa reglas de
fraude y registra alertas en PostgreSQL. Arquitectura Clean Architecture +
Hexagonal. Despliegue en el cluster kind `k8s-demos-cluster`.

El plan completo está en [PLAN.md](PLAN.md).

## Layout

```
├── microservices/
│   └── system-fraud-detector-service/   # servicio Quarkus (ver su AGENTS.md)
├── k8s/
│   ├── namespace.yaml                   # apps (app, reusa el namespace existente)
│   ├── apps/                            # Deployment, Service, Ingress, ConfigMap, Secret
│   ├── db/                              # postgres-fraud en namespace "databases" (PVC, no efímero)
│   └── kafka/                           # Job de tópicos sobre el Kafka existente + standalone/ de referencia
├── script/
│   ├── build-and-load-image.sh          # compila, construye imagen y la carga en kind
│   ├── deploy-kind.sh                   # aplica los manifiestos en orden
│   └── port-forward.sh                  # expone la app en localhost:8082
└── PLAN.md
```

## Recursos del cluster que se reusan

- **Kafka** (namespace `kafka`): broker KRaft `kafka-0` con PVC, Service
  `kafka.kafka.svc.cluster.local:9092` y Kafka UI ya desplegado.
- **Namespace `databases`**: ahí se crea `postgres-fraud` (StatefulSet + PVC).

## Prerrequisitos

- Java 21 y Maven 3.9.x
- Docker
- kubectl apuntando al cluster `k8s-demos-cluster`

## Puesta en marcha end-to-end

```bash
# 1. Compilar, construir la imagen JVM y cargarla en kind
bash script/build-and-load-image.sh

# 2. Desplegar Postgres, tópicos y la app
bash script/deploy-kind.sh

# 3. Exponer la app (este cluster no tiene ingress-nginx ni puertos 80/443)
bash script/port-forward.sh          # http://localhost:8082

# 4. Verificar salud
curl http://localhost:8082/mitocode/api/v1/system/fraud-detector-service/q/health/ready

# 5. Publicar eventos de ejemplo
bash microservices/system-fraud-detector-service/script/send-sample-events.sh

# 6. Ver las alertas generadas
kubectl -n databases exec postgres-fraud-0 -- psql -U fraud -d fraud-detector-db \
  -c "SELECT rule_code, account_id, amount, status FROM fraud_alert ORDER BY detected_at DESC;"

# 7. Ejecutar la colección de Postman
#    microservices/system-fraud-detector-service/postman/ (Health -> Alerts -> Errors)

# 8. Inspeccionar tópicos, consumer group y DLQ
kubectl -n kafka port-forward svc/kafka-ui 8083:8080   # http://localhost:8083
```

## Resultado esperado de los eventos de ejemplo

| Evento | Resultado |
|---|---|
| `event-high-amount.json` (6500 USD, GT→GT) | Alerta `HIGH_AMOUNT` |
| `event-international-transfer.json` (1200 USD, GT→US) | Alerta `INTERNATIONAL_TRANSFER` |
| `event-normal-transaction.json` (250 USD, PAYMENT) | Sin alerta |
| `event-invalid.json` (sin eventId, amount negativo) | Va a la DLQ tras los reintentos |

Reenviar el mismo evento no duplica alertas (`UNIQUE (event_id, rule_code)`).

## Persistencia

Los PVC sobreviven a reinicios y redeploys de pods, pero no a
`kind delete cluster`. Detalles en [k8s/README.md](k8s/README.md).
