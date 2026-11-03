# AGENTS.md — jconfGuate26 (repo raíz)

Repo demo de un único microservicio Quarkus (`system-fraud-detector-service`) más su
despliegue en Kubernetes (kind). Todo el código de aplicación vive en
`microservices/system-fraud-detector-service/`; el resto (`k8s/`, `scripts/`,
`PLAN.md`, `PLAN-KNATIVE.md`, `README.md`) es el envoltorio de despliegue.

> **Nota (PoC Knative Serving):** el microservicio es **request-driven**: recibe la
> transacción por HTTP (`POST /transactions/evaluate`) y ya no consume Kafka. La
> infraestructura Kafka del cluster se **conserva**, pero ninguna app la usa.

**Antes de tocar código del servicio, lee su propio AGENTS.md**
(`microservices/system-fraud-detector-service/AGENTS.md`), que documenta la
arquitectura Clean/Hexagonal, decisiones cerradas y comandos Maven.

## Convención

- Docs, commits y comentarios en **español**.

## Commits

- **Un commit por cada cambio**, de forma automática: tras terminar una modificación se
  commitea sin esperar a que el usuario lo pida.
- **Nunca se hace `push`**: el push lo indica el usuario explícitamente (al cerrar un
  bloque de trabajo o al preparar el agent build). Sin esa indicación, el commit se queda
  en local.
- Mensajes en **Conventional Commits** y en español (`feat:`, `fix:`, `refactor:`,
  `docs:`, `chore:`, `ci:`), con alcance entre paréntesis cuando aplique
  (`refactor(k8s): ...`). Los cambios incompatibles llevan `!` y `BREAKING CHANGE:`.
- Cada commit incluye **solo los archivos del cambio en curso**; no se arrastran
  cambios ajenos que ya estuvieran en el índice.

## Entorno y cluster

- Despliegue en el cluster kind **`k8s-demos-cluster`** (sobreescrito con `KIND_CLUSTER_NAME`).
- Se **reusan** recursos ya existentes del cluster; no se aprovisionan desde cero:
  - Kafka ya corre en el namespace `kafka` (broker `kafka-0`, service `kafka.kafka.svc.cluster.local:9092`, Kafka UI). **La app ya no lo consume.**
  - La app va al namespace `apps` y Postgres al namespace `databases` (ambos ya existen y conviven con otros servicios).
- `k8s/kafka/standalone/` es un stack Kafka completo **de referencia, nunca se aplica**.
- **No hay ingress-nginx ni MetalLB** en este cluster: el acceso desde el host es por
  port-forward o NodePort al **gateway Istio** (`istio-ingressgateway`, `80:31366`) con
  el header `Host` del Knative Service. La app se despliega como **Knative Serving**
  (net-istio sobre el Istio 1.31 ya instalado); Knative crea el Service/Route/VirtualService.

## Flujo de despliegue (desde la raíz)

La infraestructura base (namespace + Postgres), Kafka + tópicos y Knative Serving se
despliegan aparte del microservicio:

```bash
bash scripts/infra/deploy.sh                                            # namespace + Postgres (una vez)
bash scripts/infra/deploy-kafka.sh                                      # Kafka (si falta) + tópicos (una vez)
bash scripts/infra/install-knative.sh                                   # Knative Serving + net-istio (una vez)
bash scripts/apps/system-fraud-detector/build-and-load-image.sh jvm     # mvn/docker build + kind load + nueva revisión; o: native
bash scripts/apps/system-fraud-detector/deploy-kind.sh jvm              # Knative Service (jvm|native); pueden coexistir
bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8080        # gateway Istio en http://localhost:8080
```

- `port-forward.sh [jvm|native] [puerto]` toma variante y puerto opcionales; default
  **jvm 8080** (si 8080 está ocupado, pasa otro puerto, p. ej. 8090). Expone el
  `istio-ingressgateway`; el acceso se hace con el header `Host` del Knative Service.
- Verificar alertas evaluando una transacción por HTTP:
  ```bash
  curl -X POST http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate \
    -H "Host: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io" \
    -H "Content-Type: application/json" \
    --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json
  ```

## Gotchas del despliegue

- **Secret duplicado entre namespaces**: `postgres-credentials` existe en `databases`;
  en `apps` hay **una sola copia compartida** por jvm y native (`k8s/apps/system-fraud-detector/shared/`)
  porque los Secrets no cruzan namespaces. Mantener los valores sincronizados con
  `k8s/db/postgres-secret.yaml`.
- **Variantes coexistentes**: jvm y native son 2 Knative Services con sufijo
  (`-jvm`/`-native`), así que pueden correr a la vez compartiendo la BD (`fraud-detector-db`).
- **Knative + Kustomize**: `nameSuffix` no reescribe `envFrom`/`secretKeyRef` dentro de un
  `serving.knative.dev/v1 Service`; por eso el ConfigMap/Secret son compartidos y se
  aplican aparte (`shared/`).
- **Imagen local sin registry**: el tag es fijo (`:jvm`/`:native`); tras rebuildear hay
  que forzar una nueva revisión (`build-and-load-image.sh` parchea `demo/restartedAt`).
- **Sin `initContainers`**: Knative no los soporta por defecto; se retiró
  `wait-for-postgres` (Postgres es un StatefulSet siempre activo).
- **Cold start + Flyway**: cada scale-from-zero ejecuta Flyway (idempotente); el nativo
  arranca en ms y la JVM en segundos.
- **Imágenes locales + Knative**: Knative resuelve tag→digest contra el registry; con
  `kind load` y sin registry da `401` (`RevisionFailed`) ⇒ usar el prefijo
  **`kind.local/`** (incluido en `registries-skipping-tag-resolving`).
- **Puertos/probes en Knative 1.23**: el `name` del puerto del contenedor debe ser vacío,
  `http1` o `h2c`; los probes deben usar el puerto **numérico 8080** (Knative renombra el
  puerto a `user-port` y no reescribe el `startupProbe` con nombre).
- **Credenciales de la BD fuera del repo**: el ConfigMap lleva la URL de Neon (sin
  credenciales) y el Secret `postgres-credentials` se aplica aparte con
  `scripts/apps/system-fraud-detector/apply-secrets.sh` (lee `NEON_DB_USER` y
  `NEON_DB_PASSWORD`). `shared/secret.yaml` es solo plantilla y kustomize no lo aplica.
- **Persistencia**: los PVC `data-postgres-fraud-0` y `data-kafka-0` sobreviven a
  reinicios/redeploys de pods, pero no a `kind delete cluster`.
- Postgres de este servicio está en el namespace **`databases`** (no `database`):
  `kubectl -n databases exec postgres-fraud-0 -- psql -U fraud -d fraud-detector-db`.
- Bajo Git Bash, los `kubectl exec` con scripts requieren `MSYS_NO_PATHCONV=1`.

## Tests / verificación

- **No hay suite de tests automatizados.** La verificación es manual (Postman + curl + SQL).
  El build oficial usa `-DskipTests` (`scripts/apps/system-fraud-detector/build-and-load-image.sh`).
- Colección Postman **`jconfGuate26`** en `microservices/system-fraud-detector-service/postman/`
  (carpeta `system-fraud-detector-service`: Health → Evaluate → Alerts → Errors,
  encadenando `alertId`; entorno `jconfGuate26-env`).

## Desarrollo local (datasource en Neon)

El perfil `dev` apunta al PostgreSQL serverless de **Neon** leyendo las credenciales
del entorno (no están en el repo):

```bash
cd microservices/system-fraud-detector-service
export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
export DB_USER="neondb_owner"
export DB_PASSWORD="<password>"
./mvnw quarkus:dev
```

`quarkus:dev` aplica el perfil `dev` solo, sin flags `-D`. Con `jdbc.url` definido,
Dev Services no se levanta. El Postgres local de kind queda como referencia:
`bash microservices/system-fraud-detector-service/script/port-forward-local.sh`.
