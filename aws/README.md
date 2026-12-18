# Despliegue local en AWS (Floci) — `system-fraud-detector-service` jvm / native

Despliegue del microservicio como servicios **ECS Fargate** sobre
[Floci](https://floci.io/floci/), el emulador local de AWS en Docker Desktop. Se pueden
desplegar las dos variantes, que **coexisten** como services independientes y comparten
el repositorio **ECR emulado**, los secretos del **Secrets Manager emulado** y la misma
**base de datos Neon** (PostgreSQL serverless) usada en Cloud Run:

| Variante | Dockerfile | Service / task definition | Recursos Fargate | Puerto local |
|---|---|---|---|---|
| `native` | `docker/Dockerfile.native` (GraalVM/Mandrel) | `system-fraud-detector-service-native` | `cpu=512` (0.5 vCPU) / `memory=1024` MiB | `localhost:8080` |
| `jvm` | `docker/Dockerfile.jvm` (UBI9 + run-java.sh) | `system-fraud-detector-service-jvm` | `cpu=1024` (1 vCPU) / `memory=2048` MiB | `localhost:8081` |

Diagramas Mermaid de la demo (versión simplificada y completa):
[`docs/demo-ecs-fargate-mermaid.md`](../docs/demo-ecs-fargate-mermaid.md).

```
docker build (Dockerfile.<variante>, linux/amd64) ──push──► ECR emulado (localhost:4566)
                                                                  │ pull al lanzar la tarea
                                                                  ▼
                                      ECS Fargate emulado (awsvpc) — 2 services que coexisten
                                  ┌───────────────────────────────┴───────────────────────────────┐
                                  ▼                                                               ▼
                    system-fraud-detector-service-native                            system-fraud-detector-service-jvm
                    localhost:8080 (containerPort 8080)                             localhost:8081 (hostPort 8081)
                                  └───────────────────────────────┬───────────────────────────────┘
                                                                  │ DB_URL (env) + DB_USER/DB_PASSWORD
                                                                  │ (Secrets Manager → secrets valueFrom)
                                                                  ▼
                                                         Neon PostgreSQL (real, esquema migrado por Flyway)
```

## Prerrequisitos

- **Docker Desktop** con **Floci** en ejecución en `http://localhost:4566`.
  El compose de Floci debe publicar el puerto de las tareas `awsvpc` en el host para
  poder llamar al servicio por HTTP desde `localhost:8080` (native) y `localhost:8081`
  (jvm):

  ```yaml
  services:
    floci:
      image: floci/floci:latest
      ports:
        - "4566:4566"
      volumes:
        - /var/run/docker.sock:/var/run/docker.sock
        - ./data:/app/data
      environment:
        - FLOCI_STORAGE_MODE=persistent
        # Publica en el host el puerto de las tareas ECS awsvpc (8080 native / 8081 jvm).
        - FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true
        # ECR en path style (localhost:4566/<cuenta>/<region>/<repo>): evita depender de
        # que *.localhost resuelva en Docker Desktop.
        - FLOCI_SERVICES_ECR_URI_STYLE=path
  ```

  Tras cambiar el compose: `docker compose up -d` en la carpeta del compose de Floci.

- **AWS CLI** (`aws`) en el `PATH`. Los scripts ya fijan los valores por defecto de
  Floci si no están definidos en el entorno:
  `AWS_ENDPOINT_URL=http://localhost:4566`, `AWS_DEFAULT_REGION=us-east-1`,
  `AWS_ACCESS_KEY_ID=test`, `AWS_SECRET_ACCESS_KEY=test` (Floci acepta credenciales dummy).
- **Credenciales de Neon** en variables de entorno (nunca en el repo): `DB_URL`, `DB_USER`
  y `DB_PASSWORD`. El esquema ya debe estar aplicado con
  `bash scripts/db/migrate-neon.sh` (la app no migra al arrancar).
- Docker (build de las imágenes). La compilación nativa tarda varios minutos la primera
  vez; la JVM es mucho más rápida.

## Flujo end-to-end

```bash
# 0. (Una vez) aplicar el esquema en Neon con Flyway externo
DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="<password>" \
bash scripts/db/migrate-neon.sh

# 1. Construir y publicar la(s) imagen(es) en el ECR emulado (tag :native / :jvm)
bash scripts/aws/build-and-push-image.sh native   # o: jvm
bash scripts/aws/build-and-push-image.sh jvm

# 2. Desplegar en ECS Fargate emulado (secretos en Secrets Manager emulado)
export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
export DB_USER="neondb_owner"
export DB_PASSWORD="<password>"
bash scripts/aws/deploy-ecs.sh native   # http://localhost:8080
bash scripts/aws/deploy-ecs.sh jvm      # http://localhost:8081 (coexiste con native)

# 3. Probar por HTTP cada variante: health, 201 con alerta, 200 idempotente y 400 inválido
bash scripts/aws/smoke-test.sh native
bash scripts/aws/smoke-test.sh jvm
```

O en un bucle, si quieres las dos a la vez:

```bash
for v in native jvm; do
  bash scripts/aws/build-and-push-image.sh "$v"
  bash scripts/aws/deploy-ecs.sh "$v"
  bash scripts/aws/smoke-test.sh "$v"
done
```

## Scripts

Todos aceptan la variante `[jvm|native]` como primer argumento (default: `native`):

| Script | Qué hace |
|---|---|
| `scripts/aws/build-and-push-image.sh [jvm\|native]` | Crea (si falta) el repositorio ECR `system-fraud-detector-service`, hace `docker login` contra el registry emulado, construye `docker/Dockerfile.<variante>` para `linux/amd64` con tag `:<variante>` y lo sube con `docker push` al ECR emulado. |
| `scripts/aws/deploy-ecs.sh [jvm\|native]` | Crea/actualiza los secretos `fraud-detector/db-user` y `fraud-detector/db-password` en Secrets Manager, renderiza `aws/ecs/task-definition-<variante>.json`, registra una nueva revisión del task definition y crea/actualiza el service ECS `system-fraud-detector-service-<variante>` (idempotente) esperando a que la tarea quede `RUNNING`. |
| `scripts/aws/smoke-test.sh [jvm\|native]` | Contra `http://localhost:<puerto>/...` (native 8080, jvm 8081): `GET /q/health/ready` (UP), `POST /transactions/evaluate` con un `eventId` nuevo (`201` + alerta `HIGH_AMOUNT`), reenvío del mismo evento (`200` con `alerts` vacío) y `event-invalid.json` (`400`). |

Ejemplos con el body de alto monto:

```bash
# native (8080)
curl -X POST http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate \
  -H "Content-Type: application/json" \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json

# jvm (8081)
curl -X POST http://localhost:8081/api/v1/system/fraud-detector-service/transactions/evaluate \
  -H "Content-Type: application/json" \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json
```

En Postman, el entorno `serverless-java-quarkus-env` apunta por defecto a
`http://localhost:8080/api/v1/system/fraud-detector-service` (native); para la variante
JVM usa `http://localhost:8081/api/v1/system/fraud-detector-service`.

## Recursos emulados que crea el despliegue

| Recurso | Nombre | Notas |
|---|---|---|
| Cluster ECS | `fraud-detector-local` | `create-cluster` idempotente; aloja ambos services |
| Task definition | familia `system-fraud-detector-service-native` | Fargate, `networkMode=awsvpc`, `cpu=512` (0.5 vCPU), `memory=1024` MiB, `runtimePlatform` `X86_64/LINUX`, puerto `8080` (host `8080`), `awslogs` |
| Task definition | familia `system-fraud-detector-service-jvm` | Fargate, `networkMode=awsvpc`, `cpu=1024` (1 vCPU), `memory=2048` MiB, `runtimePlatform` `X86_64/LINUX`, `containerPort=8080` con `hostPort=8081`, `awslogs` |
| Service ECS | `system-fraud-detector-service-native`, `system-fraud-detector-service-jvm` | `desiredCount=1`, `launchType=FARGATE`, `minimumHealthyPercent=0` para liberar su puerto estable en cada redespliegue |
| Repositorio ECR | `system-fraud-detector-service` | Imágenes `:native` y `:jvm` en el mismo repo |
| Secretos Secrets Manager | `fraud-detector/db-user`, `fraud-detector/db-password` | Compartidos por ambas variantes; se referencian como `secrets[DB_USER]` y `secrets[DB_PASSWORD]` (`valueFrom` con ARN) |
| Log group (awslogs) | `/ecs/system-fraud-detector-service` | Flujo `<prefijo>/<contenedor>/<task-id>` (`ecs/...`) |

La tarea usa el VPC/subnet/security group por defecto del EC2 emulado
(`subnet-default-us-east-1-a`, `sg-default-us-east-1`) y la URL de Neon viaja como
variable `DB_URL`; las credenciales solo vía `secrets`.

Cada variante se define en su plantilla (`aws/ecs/task-definition-native.json` y
`aws/ecs/task-definition-jvm.json`) con placeholders (`__IMAGE_URI__`, `__DB_URL__`,
`__DB_USER_SECRET_ARN__`, `__DB_PASSWORD_SECRET_ARN__`, `__AWS_REGION__`) que
`deploy-ecs.sh` rellena en un archivo temporal: ni la URL ni los ARN de secretos se
versionan.

## Diagnóstico y troubleshooting

```bash
# Estado de los services y tareas (sustituye native por jvm para la otra variante)
aws ecs describe-services --cluster fraud-detector-local --services system-fraud-detector-service-native \
  --query 'services[0].[status,runningCount,desiredCount]' --output text
aws ecs list-tasks --cluster fraud-detector-local --service-name system-fraud-detector-service-native \
  --desired-status RUNNING --query 'taskArns' --output text

# Logs: Floci crea el grupo /ecs/system-fraud-detector-service y streamea la salida de
# ambas variantes; en Floci 2.5.0 la API de lectura emulada (DescribeLogStreams/FilterLogEvents)
# no resuelve esos streams, así que revisa el stdout del contenedor de Floci:
docker logs floci-floci-1 2>&1 | grep -E "\[ecs:system-fraud-detector-service-(native|jvm)"
```

> Ajusta el nombre `floci-floci-1` al de tu contenedor (`docker ps | grep floci`).

- **`curl http://localhost:8080` u `8081` no responde pero la tarea está `RUNNING`**:
  falta `FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true` en el compose de Floci (o
  no se reinició Floci tras añadirlo). Los puertos publicados quedan en `127.0.0.1:8080`
  (native) y `127.0.0.1:8081` (jvm).
- **La segunda variante no arranca o no responde en su puerto**: cada service necesita un
  puerto de host distinto en Floci (native publica `8080`; jvm declara `hostPort: 8081`
  en su plantilla). No compartas el mismo puerto de host entre ambas tareas.
- **La tarea pasa a `STOPPED`**: revisa `stoppedReason` con
  `aws ecs describe-tasks --cluster fraud-detector-local --tasks <arn> --query 'tasks[0].[stopCode,stoppedReason,containers[0].reason]' --output text`
  y los logs; suele ser `DB_URL`/credenciales mal definidas o esquema no migrado.
- **Health `DOWN`**: la app abre la conexión a Neon de forma perezosa; verifica que
  `DB_URL` apunte a Neon con `sslmode=require` y que `DB_USER`/`DB_PASSWORD` sean válidos.
- **Cambios de código**: vuelve a ejecutar `build-and-push-image.sh <variante>` y luego
  `deploy-ecs.sh <variante>`. El segundo registra una revisión nueva del task definition y
  hace `update-service --force-new-deployment`; con `minimumHealthyPercent=0` Floci detiene
  la tarea anterior antes de lanzar la nueva para reutilizar el puerto estable de esa
  variante.
- **Limpieza** (por variante; repite para `jvm` si aplica):

  ```bash
  aws ecs update-service --cluster fraud-detector-local --service system-fraud-detector-service-native --desired-count 0
  aws ecs delete-service --cluster fraud-detector-local --service system-fraud-detector-service-native --force
  aws ecs update-service --cluster fraud-detector-local --service system-fraud-detector-service-jvm --desired-count 0
  aws ecs delete-service --cluster fraud-detector-local --service system-fraud-detector-service-jvm --force
  aws ecr delete-repository --repository-name system-fraud-detector-service --force
  ```

> Este flujo es solo para el emulador local (Floci). En AWS real necesitarías, además,
> roles IAM de ejecución/tarea, un VPC con subnets/security groups propios y el
> endpoint real de ECR; no forma parte de este plan.
