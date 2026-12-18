# AGENTS.md — serverless-java-quarkus (repo raíz)

Repo demo de un único microservicio Quarkus (`system-fraud-detector-service`) desplegado en
**tres demos** que comparten la misma BD de Neon: Cloud Run (nube real, guía `CLOUDRUN.md`),
AWS local emulada con Floci (guía `aws/README.md`) y Azure local emulada con Floci-AZ
(guía `azure/README.md`). Todo el código de aplicación vive en
`microservices/system-fraud-detector-service/`; el resto (`scripts/`, `aws/`, `azure/`,
`docs/`, `CLOUDRUN.md`, `PLAN.md`, `README.md`) es el envoltorio de build/despliegue.

> **Nota:** el microservicio es **request-driven**: recibe la transacción por HTTP
> (`POST /transactions/evaluate`); no consume Kafka. La demo de referencia es
> **Google Cloud Run** (scale-to-zero); la arquitectura de cada demo está en
> `docs/demo-cloudrun-mermaid.md`, `docs/demo-ecs-fargate-mermaid.md` y
> `docs/demo-containerapps-mermaid.md`.

**Antes de tocar código del servicio, lee su README**
(`microservices/system-fraud-detector-service/README.md`), que documenta la
arquitectura Clean/Hexagonal, los endpoints, el contrato del evento y los comandos Maven.

## Convención

- Docs, commits y comentarios en **español**.
- **Finales de línea LF** para `mvnw` y los `*.sh` (fijado en `.gitattributes`): se
  ejecutan dentro de contenedores Linux y con `core.autocrlf=true` un checkout los
  convertiría a CRLF, rompiendo el build native (`./mvnw: /bin/sh^M: bad interpreter`).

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

- Guía completa y pipeline: `CLOUDRUN.md` y `.github/workflows/cloud-run.yml` (build+push
  al Artifact Registry, Flyway externo y deploy por matrix `jvm|native`).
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

- Emulador **Floci** en Docker Desktop (`http://localhost:4566`); variantes **native**
  (`docker/Dockerfile.native`, GraalVM/Mandrel) y **jvm** (`docker/Dockerfile.jvm`) como
  **ECS Fargate** con ECR y Secrets Manager emulados, conectadas a la misma BD de Neon.
  Cada variante es un service independiente que coexiste con la otra: native publica en
  `localhost:8080` y jvm en `localhost:8081`.
- El compose de Floci debe definir
  `FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true` (expone las tareas en
  `localhost:8080`/`8081`) y `FLOCI_SERVICES_ECR_URI_STYLE=path` (registry en
  `localhost:4566/...`, evita `*.localhost`).
- Scripts (requieren AWS CLI en el `PATH`; fijan por defecto endpoint/región/credenciales
  dummy de Floci). El primer argumento es la variante `[jvm|native]` (default `native`):
  ```bash
  bash scripts/aws/build-and-push-image.sh [jvm|native]          # build + push al ECR emulado
  DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/aws/deploy-ecs.sh [jvm|native]
  bash scripts/aws/smoke-test.sh [jvm|native]                    # health, 201, 200, 400
  ```
- `aws/ecs/task-definition-<variante>.json` son plantillas con placeholders;
  `deploy-ecs.sh` las renderiza en temporal (no se versionan `DB_URL` ni ARN de secretos).
  Ambas son Fargate `awsvpc` con `awslogs` en `/ecs/system-fraud-detector-service` y
  comparten secretos `DB_USER`/`DB_PASSWORD` (Secrets Manager emulado) y `DB_URL` (env);
  native usa `512` CPU / `1024` MiB (hostPort 8080 implícito) y jvm `1024` / `2048` MiB
  con `hostPort=8081`.
- Guía completa y troubleshooting: `aws/README.md`.

## Despliegue local en Azure (Floci-AZ)

- Emulador **Floci-AZ** en Docker Desktop (`http://localhost:4577`); las mismas
  variantes **native** y **jvm** como **Azure Container Apps** con ACR emulado,
  conectadas a la misma BD de Neon. Cada variante es una Container App independiente
  (`system-fraud-detector-service-<variante>`) en el managed environment
  `fraud-detector-local`; el ingress no publica puertos fijos: se llama por el puerto
  `4577` con el header `Host: <fqdn de la app>`.
- El compose del repo es `azure/docker-compose.floci-az.yml`: socket de Docker montado,
  `FLOCI_AZ_SERVICES_CONTAINER_APPS_MOCKED=false` y `FLOCI_AZ_SERVICES_ACR_MOCKED=false`
  (modo real; en modo mocked no se lanzan contenedores) y estado `hybrid` en `azure/data/`
  (gitignore). La consola web usa `FLOCI_AZ_UI_PORT=4501` porque el `4500` por defecto lo
  ocupa la UI de floci-aws; la UI se abre desde `http://localhost:4577/_floci/ui` (contenedor
  aparte, no va en `ports:` del compose).
- Scripts (requieren solo `curl`; el plano ARM se llama por curl directo, Floci-AZ
  acepta cualquier credencial y no hace falta `az login`). El primer argumento es la
  variante `[jvm|native]` (default `native`):
  ```bash
  bash scripts/azure/build-and-push-image.sh [jvm|native]        # build + push al ACR emulado (localhost:5000, anónimo)
  DB_URL=... DB_USER=... DB_PASSWORD=... bash scripts/azure/deploy-containerapps.sh [jvm|native]
  bash scripts/azure/smoke-test.sh [jvm|native]                  # health, 201, 200, 400
  ```
- El JSON de la Container App se construye en `deploy-containerapps.sh` (heredoc con
  escape; no se versionan `DB_URL` ni credenciales): secretos `db-user`/`db-password` en
  `configuration.secrets` referenciados por `secretRef`, `DB_URL`/`PORT` como env,
  ingress externo `targetPort 8080`, `scale` `minReplicas=0`/`maxReplicas=5`
  (scale-to-zero: el primer request despierta la réplica) y `revisionSuffix` con
  timestamp en cada redeploy (modo `Single`).
- Guía completa y troubleshooting: `azure/README.md`.

## Tests / verificación

- **No hay suite de tests automatizados.** La verificación es manual (Postman + curl + SQL).
  El build de imágenes usa `-DskipTests`.
- Verificación de las demos locales: `bash scripts/aws/smoke-test.sh [jvm|native]` y
  `bash scripts/azure/smoke-test.sh [jvm|native]` (health UP, 201 con alerta `HIGH_AMOUNT`,
  200 idempotente y 400 inválido contra la BD de Neon real).
- Colección Postman **`serverless-java-quarkus`** en `microservices/system-fraud-detector-service/postman/`
  (carpeta `system-fraud-detector-service`: Health → Evaluate → Alerts → Errors,
  encadenando `alertId`; entorno `serverless-java-quarkus-env`).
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
