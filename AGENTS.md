# AGENTS.md — jconfGuate26 (repo raíz)

Repo demo de un único microservicio Quarkus (`system-fraud-detector-service`). Todo el
código de aplicación vive en `microservices/system-fraud-detector-service/`; el resto
(`scripts/`, `docs/`, `PLAN.md`, `README.md`) es el envoltorio de build/despliegue.

> **Nota:** el microservicio es **request-driven**: recibe la transacción por HTTP
> (`POST /transactions/evaluate`); no consume Kafka. El destino de despliegue es
> **Google Cloud Run** (scale-to-zero); la arquitectura de la demo está en
> `docs/demo2-cloudrun-mermaid.md`.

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

## Entorno

- **La base de datos es Neon** (PostgreSQL serverless); sus credenciales no están en el
  repo y llegan por variables de entorno (`DB_URL`, `DB_USER`, `DB_PASSWORD`).
- **La app no consume Kafka.**
- El esquema lo aplica **Flyway externo**: `bash scripts/db/migrate-neon.sh`
  (la app arranca con `schema-management.strategy=none`).
- Imágenes: `docker/Dockerfile.jvm` y `docker/Dockerfile.native` en el módulo del
  servicio (build multi-stage; el native compila con Mandrel dentro del builder).

## Despliegue (Cloud Run)

- Despliegue como servicios Cloud Run independientes por variante (`-jvm`/`-native`),
  compartiendo la misma BD de Neon. La app escucha en `$PORT`
  (`quarkus.http.port=${PORT:8080}`).
- **Credenciales de la BD fuera del repo**: en Cloud Run van por Secret Manager
  (`--set-secrets`) o variables de entorno; la URL sin credenciales puede ir como
  env var (`QUARKUS_DATASOURCE_JDBC_URL`).
- **Cold start mínimo (sin instancias calientes)**: pool perezoso
  (`quarkus.datasource.jdbc.initial-size=0` / `min-size=0`, `max-size=5`) para no
  abrir la BD en el boot, y en Cloud Run `--cpu-boost` (CPU extra solo durante el
  arranque) con `--startup-probe` sobre `/q/health/live`. Sin `min-instances`.
- **Persistencia**: la BD vive en Neon, así que sobrevive a reinicios/redeploys.
- Para inspeccionar la BD usa el dashboard de Neon o `psql` con la `DB_URL` del proyecto.

## Despliegue local en AWS (Floci)

- Emulador **Floci** en Docker Desktop (`http://localhost:4566`); solo variante **native**
  (`docker/Dockerfile.native`, GraalVM/Mandrel) como **ECS Fargate** con ECR y Secrets
  Manager emulados, conectada a la misma BD de Neon.
- El compose de Floci debe definir
  `FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true` (expone la tarea en
  `localhost:8080`) y `FLOCI_SERVICES_ECR_URI_STYLE=path` (registry en
  `localhost:4566/...`, evita `*.localhost`).
- Scripts (requieren AWS CLI en el `PATH`; fijan por defecto endpoint/región/credenciales
  dummy de Floci):
  ```bash
  bash scripts/aws/build-and-push-native.sh                       # build + push al ECR emulado
  DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/aws/deploy-ecs.sh  # task def + service ECS
  bash scripts/aws/smoke-test.sh                                  # health, 201, 200, 400
  ```
- `aws/ecs/task-definition-native.json` es plantilla con placeholders; `deploy-ecs.sh` la
  renderiza en temporal (no se versionan `DB_URL` ni ARN de secretos). El task definition
  es Fargate `awsvpc` (`512` CPU / `1024` MiB), `awslogs` en
  `/ecs/system-fraud-detector-service`; `DB_URL` va como env y `DB_USER`/`DB_PASSWORD`
  como `secrets` desde Secrets Manager emulado.
- Guía completa y troubleshooting: `aws/README.md`.

## Tests / verificación

- **No hay suite de tests automatizados.** La verificación es manual (Postman + curl + SQL).
  El build de imágenes usa `-DskipTests`.
- Colección Postman **`jconfGuate26`** en `microservices/system-fraud-detector-service/postman/`
  (carpeta `system-fraud-detector-service`: Health → Evaluate → Alerts → Errors,
  encadenando `alertId`; entorno `jconfGuate26-env`).
- Verificar alertas evaluando una transacción por HTTP:
  ```bash
  curl -X POST https://<servicio>-<hash>.<region>.run.app/api/v1/system/fraud-detector-service/transactions/evaluate \
    -H "Content-Type: application/json" \
    --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json
  ```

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
Dev Services no se levanta.
