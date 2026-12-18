# Despliegue local en AWS (Floci) — `system-fraud-detector-service` native

Despliegue del microservicio compilado con **GraalVM/Mandrel** (`docker/Dockerfile.native`)
como servicio **ECS Fargate** sobre [Floci](https://floci.io/floci/), el emulador local de
AWS en Docker Desktop. La imagen se publica en el **ECR emulado**, las credenciales de
base de datos viven en el **Secrets Manager emulado** y la app se conecta a la misma
**base de datos Neon** (PostgreSQL serverless) usada en Cloud Run.

```
docker build (Dockerfile.native, linux/amd64) ──push──► ECR emulado (localhost:4566)
                                                             │ pull al lanzar la tarea
                                                             ▼
                                        ECS Fargate emulado (awsvpc, 0.5 vCPU / 1 GiB)
                                                             │
                          DB_URL (env) ──┐                   │
                       DB_USER / DB_PASSWORD │                 ▼
                  (Secrets Manager → secrets valueFrom) ──► Neon PostgreSQL (real)
                                                             ▲
   curl/Postman ──► http://localhost:8080/... ────────────────┘
                    (puerto 8080 de la tarea publicado por Floci)
```

## Prerrequisitos

- **Docker Desktop** con **Floci** en ejecución en `http://localhost:4566`.
  El compose de Floci debe publicar el puerto de las tareas `awsvpc` en el host para
  poder llamar al servicio por HTTP desde `localhost:8080`:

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
        # Publica en el host el puerto de las tareas ECS awsvpc (localhost:8080).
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
- Docker (build de la imagen nativa).

## Flujo end-to-end

```bash
# 0. (Una vez) aplicar el esquema en Neon con Flyway externo
DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="<password>" \
bash scripts/db/migrate-neon.sh

# 1. Construir la imagen native y publicarla en el ECR emulado
#    (la primera compilación nativa tarda varios minutos; tag :native)
bash scripts/aws/build-and-push-native.sh

# 2. Desplegar en ECS Fargate emulado (secretos en Secrets Manager emulado)
export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
export DB_USER="neondb_owner"
export DB_PASSWORD="<password>"
bash scripts/aws/deploy-ecs.sh

# 3. Probar por HTTP: health, 201 con alerta, 200 idempotente y 400 inválido
bash scripts/aws/smoke-test.sh
```

## Scripts

| Script | Qué hace |
|---|---|
| `scripts/aws/build-and-push-native.sh` | Crea (si falta) el repositorio ECR `system-fraud-detector-service`, hace `docker login` contra el registry emulado, construye `docker/Dockerfile.native` para `linux/amd64` con tag `:native` y lo sube con `docker push` al ECR emulado. |
| `scripts/aws/deploy-ecs.sh` | Crea/actualiza los secretos `fraud-detector/db-user` y `fraud-detector/db-password` en Secrets Manager, renderiza `aws/ecs/task-definition-native.json`, registra una nueva revisión del task definition y crea/actualiza el service ECS (idempotente) esperando a que la tarea quede `RUNNING`. |
| `scripts/aws/smoke-test.sh` | Contra `http://localhost:8080/...`: `GET /q/health/ready` (UP), `POST /transactions/evaluate` con un `eventId` nuevo (`201` + alerta `HIGH_AMOUNT`), reenvío del mismo evento (`200` con `alerts` vacío) y `event-invalid.json` (`400`). |

Ejemplos con el body de alto monto:

```bash
curl -X POST http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate \
  -H "Content-Type: application/json" \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json
```

En Postman, el entorno `jconfGuate26-env` ya apunta por defecto a
`http://localhost:8080/api/v1/system/fraud-detector-service`; sirve sin cambios para este
flujo.

## Recursos emulados que crea el despliegue

| Recurso | Nombre | Notas |
|---|---|---|
| Cluster ECS | `fraud-detector-local` | `create-cluster` idempotente |
| Task definition | familia `system-fraud-detector-service-native` | Fargate, `networkMode=awsvpc`, `cpu=512` (0.5 vCPU), `memory=1024` MiB, `runtimePlatform` `X86_64/LINUX`, contenedor `system-fraud-detector-service` escuchando en `8080`, `logConfiguration=awslogs` |
| Service ECS | `system-fraud-detector-service-native` | `desiredCount=1`, `launchType=FARGATE`, `minimumHealthyPercent=0` para liberar el puerto estable `8080` en cada redespliegue |
| Repositorio ECR | `system-fraud-detector-service` | Imagen `:native` |
| Secretos Secrets Manager | `fraud-detector/db-user`, `fraud-detector/db-password` | Se referencian como `secrets[DB_USER]` y `secrets[DB_PASSWORD]` (`valueFrom` con ARN) |
| Log group (awslogs) | `/ecs/system-fraud-detector-service` | Flujo `<prefijo>/<contenedor>/<task-id>` (`ecs/...`) |

La tarea usa el VPC/subnet/security group por defecto del EC2 emulado
(`subnet-default-us-east-1-a`, `sg-default-us-east-1`) y la URL de Neon viaja como
variable `DB_URL`; las credenciales solo vía `secrets`.

El task definition (`aws/ecs/task-definition-native.json`) es una plantilla con
placeholders (`__IMAGE_URI__`, `__DB_URL__`, `__DB_USER_SECRET_ARN__`,
`__DB_PASSWORD_SECRET_ARN__`, `__AWS_REGION__`) que `deploy-ecs.sh` rellena en un
archivo temporal: ni la URL ni los ARN de secretos se versionan.

## Diagnóstico y troubleshooting

```bash
# Estado del service y de la tarea
aws ecs describe-services --cluster fraud-detector-local --services system-fraud-detector-service-native \
  --query 'services[0].[status,runningCount,desiredCount]' --output text
aws ecs list-tasks --cluster fraud-detector-local --service-name system-fraud-detector-service-native \
  --desired-status RUNNING --query 'taskArns' --output text

# Logs: Floci crea el grupo /ecs/system-fraud-detector-service y streamea la salida de
# la tarea; en Floci 2.5.0 la API de lectura emulada (DescribeLogStreams/FilterLogEvents)
# no resuelve esos streams, así que revisa el stdout del contenedor de Floci:
docker logs floci-floci-1 2>&1 | grep "\[ecs:system-fraud-detector-service-native"
```

> Ajusta el nombre `floci-floci-1` al de tu contenedor (`docker ps | grep floci`).

- **`curl http://localhost:8080` no responde pero la tarea está `RUNNING`**: falta
  `FLOCI_SERVICES_ECS_PUBLISH_AWSVPC_PORTS_TO_HOST=true` en el compose de Floci (o no se
  reinició Floci tras añadirlo). El puerto publicado queda en `127.0.0.1:8080`.
- **La tarea pasa a `STOPPED`**: revisa `stoppedReason` con
  `aws ecs describe-tasks --cluster fraud-detector-local --tasks <arn> --query 'tasks[0].[stopCode,stoppedReason,containers[0].reason]' --output text`
  y los logs; suele ser `DB_URL`/credenciales mal definidas o esquema no migrado.
- **Health `DOWN`**: la app abre la conexión a Neon de forma perezosa; verifica que
  `DB_URL` apunte a Neon con `sslmode=require` y que `DB_USER`/`DB_PASSWORD` sean válidos.
- **Cambios de código**: vuelve a ejecutar `build-and-push-native.sh` y luego
  `deploy-ecs.sh`. El segundo registra una revisión nueva del task definition y hace
  `update-service --force-new-deployment`; con `minimumHealthyPercent=0` Floci detiene la
  tarea anterior antes de lanzar la nueva para reutilizar el puerto estable `8080`.
- **Limpieza**:

  ```bash
  aws ecs update-service --cluster fraud-detector-local --service system-fraud-detector-service-native --desired-count 0
  aws ecs delete-service --cluster fraud-detector-local --service system-fraud-detector-service-native --force
  aws ecr delete-repository --repository-name system-fraud-detector-service --force
  ```

> Este flujo es solo para el emulador local (Floci). En AWS real necesitarías, además,
> roles IAM de ejecución/tarea, un VPC con subnets/security groups propios y el
> endpoint real de ECR; no forma parte de este plan.
