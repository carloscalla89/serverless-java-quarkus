# Despliegue local en Azure (Floci-AZ) — `system-fraud-detector-service` jvm / native

Despliegue del microservicio como **Azure Container Apps** sobre
[Floci-AZ](https://floci.io/floci-az/), el emulador local de Azure en Docker Desktop. Se
pueden desplegar las dos variantes, que **coexisten** como Container Apps independientes
en el mismo managed environment y comparten el **ACR emulado**, el entorno y la misma
**base de datos Neon** (PostgreSQL serverless) usada en Cloud Run y en el flujo de Floci AWS:

| Variante | Dockerfile | Container App | Recursos | Acceso local |
|---|---|---|---|---|
| `native` | `docker/Dockerfile.native` (GraalVM/Mandrel) | `system-fraud-detector-service-native` | `cpu=0.5` / `memory=1Gi` | `Host: <fqdn-native>` por `localhost:4577` |
| `jvm` | `docker/Dockerfile.jvm` (UBI9 + run-java.sh) | `system-fraud-detector-service-jvm` | `cpu=1` / `memory=2Gi` | `Host: <fqdn-jvm>` por `localhost:4577` |

A diferencia del ECS de Floci (un puerto fijo por variante), el ingress de Container Apps
se proxya **todo por el puerto 4577** distinguiendo cada app por su FQDN: las llamadas
llevan el header `Host: <fqdn>` (o una entrada en el archivo `hosts`).

Diagramas Mermaid de la demo (versión simplificada y completa):
[`docs/demo-containerapps-mermaid.md`](../docs/demo-containerapps-mermaid.md).

```
docker build (Dockerfile.<variante>, linux/amd64) ──push──► ACR emulado (localhost:5000, anónimo)
                                                                   │ pull al arrancar la réplica
                                                                   ▼
                       Azure Container Apps emulado (managed environment fraud-detector-local)
                                   ┌───────────────────────────────┴───────────────────────────────┐
                                   ▼                                                               ▼
                     system-fraud-detector-service-native                            system-fraud-detector-service-jvm
                     minReplicas=0 (scale-to-zero) · ingress externo                 minReplicas=0 (scale-to-zero) · ingress externo
                                   └───────────────────────────────┬───────────────────────────────┘
                                                                   │ DB_URL (env) + DB_USER/DB_PASSWORD
                                                                   │ (secrets de la Container App, secretRef)
                                                                   ▼
                                                          Neon PostgreSQL (real, esquema migrado por Flyway)

  Cliente ──curl -H "Host: <fqdn>"──► localhost:4577 (ingress de Floci-AZ) ──► réplica Docker de la revisión activa
```

## Prerrequisitos

- **Docker Desktop** con **Floci-AZ** en ejecución en `http://localhost:4577`. El repo
  incluye el compose listo (`azure/docker-compose.floci-az.yml`) con lo imprescindible:
  socket de Docker montado (Container Apps y ACR levantan contenedores reales),
  `FLOCI_AZ_SERVICES_CONTAINER_APPS_MOCKED=false`, `FLOCI_AZ_SERVICES_ACR_MOCKED=false`,
  la consola web en `FLOCI_AZ_UI_PORT=4501` (el puerto por defecto `4500` lo ocupa la UI
  de floci-aws) y estado persistente (`hybrid` + `azure/data/`):

  ```bash
  docker compose -f azure/docker-compose.floci-az.yml up -d
  ```

  Tras cambiar el compose: `docker compose -f azure/docker-compose.floci-az.yml up -d` otra vez.

  Puertos de los dos emuladores conviviendo en la misma máquina: APIs AWS en `4566`,
  APIs Azure en `4577`; consolas web: floci-aws en `4500`, floci-az en `4501`. La UI de
  Floci-AZ se abre desde `http://localhost:4577/_floci/ui` (bajo demanda levanta un
  contenedor aparte que publica el `4501`; no se añade a `ports:` del compose).

- **curl** en el `PATH` (los scripts hablan con el plano ARM de Floci-AZ por curl
  directo; Floci-AZ acepta cualquier credencial, así que no hace falta `az login`).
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

# 1. Construir y publicar la(s) imagen(es) en el ACR emulado (tag :native / :jvm)
bash scripts/azure/build-and-push-image.sh native   # o: jvm
bash scripts/azure/build-and-push-image.sh jvm

# 2. Desplegar como Container Apps (secretos propios de cada app, scale-to-zero)
export DB_URL="jdbc:postgresql://<ep-...>.aws.neon.tech/fraud-detector-db?sslmode=require"
export DB_USER="neondb_owner"
export DB_PASSWORD="<password>"
bash scripts/azure/deploy-containerapps.sh native
bash scripts/azure/deploy-containerapps.sh jvm      # coexiste con native

# 3. Probar por HTTP cada variante: health, 201 con alerta, 200 idempotente y 400 inválido
bash scripts/azure/smoke-test.sh native
bash scripts/azure/smoke-test.sh jvm
```

O en un bucle, si quieres las dos a la vez:

```bash
for v in native jvm; do
  bash scripts/azure/build-and-push-image.sh "$v"
  bash scripts/azure/deploy-containerapps.sh "$v"
  bash scripts/azure/smoke-test.sh "$v"
done
```

## Scripts

Todos aceptan la variante `[jvm|native]` como primer argumento (default: `native`) y hablan
con el plano ARM por **curl directo** (`AZ_ENDPOINT_URL`, default `http://localhost:4577`;
`SUBSCRIPTION` default: la suscripción única que expone Floci-AZ, descubierta con
`GET /subscriptions`; `RESOURCE_GROUP` default `fraud-detector-local`):

| Script | Qué hace |
|---|---|
| `scripts/azure/build-and-push-image.sh [jvm\|native]` | Crea (si falta) el registro ACR `frauddetectorlocal` por ARM, lee su `localPort` (5000 por defecto), construye `docker/Dockerfile.<variante>` para `linux/amd64` y hace `docker push` **anónimo** a `localhost:<localPort>/frauddetectorlocal/system-fraud-detector-service:<variante>`. |
| `scripts/azure/deploy-containerapps.sh [jvm\|native]` | Crea el resource group y el managed environment `fraud-detector-local` (PUT idempotente), y crea/actualiza la Container App `system-fraud-detector-service-<variante>` con una revisión nueva (`revisionSuffix` con timestamp), secretos `db-user`/`db-password` vía `secretRef`, `DB_URL`/`PORT` como env, ingress externo en `targetPort 8080` y `scale` `minReplicas=0`/`maxReplicas=5`. Imprime el FQDN. |
| `scripts/azure/smoke-test.sh [jvm\|native]` | Descubre el FQDN por ARM (o usa `FQDN=...`) y contra `http://localhost:4577/...` con `Host: <fqdn>`: `GET /q/health/ready` (UP, reintentando hasta ~120 s porque el primer request despierta la réplica), `POST /transactions/evaluate` con un `eventId` nuevo (`201` + alerta `HIGH_AMOUNT`), reenvío del mismo evento (`200` con `alerts` vacío) y `event-invalid.json` (`400`). |

Ejemplos con el body de alto monto (sustituye `<fqdn>` por el que imprime el deploy):

```bash
# native
curl -X POST -H "Host: <fqdn-native>" -H "Content-Type: application/json" \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json \
  http://localhost:4577/api/v1/system/fraud-detector-service/transactions/evaluate

# jvm
curl -X POST -H "Host: <fqdn-jvm>" -H "Content-Type: application/json" \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json \
  http://localhost:4577/api/v1/system/fraud-detector-service/transactions/evaluate
```

Alternativa sin header en cada llamada: añadir los FQDN al archivo `hosts` apuntando a
`127.0.0.1` y llamar a `http://<fqdn>:4577/...`. En Postman, crea una variable de entorno
con el FQDN y un header `Host` a nivel de colección.

## Recursos emulados que crea el despliegue

| Recurso | Nombre | Notas |
|---|---|---|
| Resource group | `fraud-detector-local` | PUT idempotente por ARM |
| Registro ACR | `frauddetectorlocal` | `registry:2` compartido; data plane anónimo en `localhost:5000` (rango 5000-5099; el real está en `properties.localPort`). Nombre alfanumérico de 5-50 caracteres, sin guiones |
| Managed environment | `fraud-detector-local` | Aloja ambas Container Apps |
| Container App | `system-fraud-detector-service-native` | Imagen `:native`, `cpu=0.5`/`memory=1Gi`, ingress externo `targetPort 8080` |
| Container App | `system-fraud-detector-service-jvm` | Imagen `:jvm`, `cpu=1`/`memory=2Gi`, ingress externo `targetPort 8080` |
| Secrets (por app) | `db-user`, `db-password` | En `configuration.secrets`, referenciados por `secretRef` en el env; nunca se versionan |
| Scale | `minReplicas=0`, `maxReplicas=5` | Scale-to-zero: Floci-AZ arranca una réplica en el primer request al ingress |

La URL de Neon viaja como variable de entorno `DB_URL`; las credenciales solo como
secretos de la Container App. Cada redeploy genera una revisión nueva
(`revisionSuffix=r<timestamp>`) en modo `Single`, que pasa a ser la activa recibiendo el
100 % del tráfico.

## Diagnóstico y troubleshooting

```bash
# Estado de una Container App (sustituye native por jvm para la otra variante)
curl -s "http://localhost:4577/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/fraud-detector-local/providers/Microsoft.App/containerApps/system-fraud-detector-service-native?api-version=2025-07-01" \
  | python -m json.tool

# Revisiones y su estado
curl -s "http://localhost:4577/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/fraud-detector-local/providers/Microsoft.App/containerApps/system-fraud-detector-service-native/revisions?api-version=2025-07-01" \
  | python -m json.tool

# Réplicas levantadas por Floci-AZ (nombres derivados del app/revision)
docker ps --filter "ancestor=localhost:5000/frauddetectorlocal/system-fraud-detector-service:native"

# Logs del emulador (arranque de réplicas, pull de imágenes, ingress)
docker logs $(docker ps -qf "name=floci-az") 2>&1 | tail -50
```

- **La UI de Floci-AZ no arranca con `Host port 4500 is already in use`**: la consola web
  de floci-aws ocupa el `4500` (puerto por defecto también de la UI de Floci-AZ, que se
  levanta como contenedor aparte al abrir `http://localhost:4577/_floci/ui`). El compose
  del repo ya lo resuelve con `FLOCI_AZ_UI_PORT=4501` (no hay que publicarlo en `ports:`);
  si usas tu propio compose, añade esa variable y recrea el contenedor. La API (`4577`)
  no se ve afectada: solo la consola web.
- **La consola web no lista las Container Apps (ni el ACR) aunque existan y respondan**:
  la UI lee la suscripción única que expone Floci-AZ (`GET /subscriptions` →
  `00000000-0000-0000-0000-000000000001`). Si los recursos se crearon bajo otra
  suscripción (p. ej. `dev`, el literal del ejemplo de la doc de Floci), la consola los
  ve como vacíos. Los scripts del repo descubren la suscripción del emulador por defecto
  (overridable con `SUBSCRIPTION=...`). Para recursos creados antes del fix: bórralos y
  redespliega bajo la suscripción correcta; el nombre del registro ACR es DNS global en
  Floci-AZ, así que hay que borrar el antiguo antes de recrearlo.
- **`curl -H "Host: <fqdn>" http://localhost:4577/...` no responde o da 404**: verifica
  que el FQDN sea exactamente el de la app (lo imprime `deploy-containerapps.sh`), que
  Floci-AZ esté en 4577 y que `FLOCI_AZ_SERVICES_CONTAINER_APPS_MOCKED=false`. En modo
  `mocked` el estado ARM existe pero **no se lanza ningún contenedor**.
- **El primer request tarda o el health falla al inicio**: con `minReplicas=0` Floci-AZ
  arranca la réplica bajo demanda (scale-to-zero). El `smoke-test.sh` ya reintenta hasta
  ~120 s; a mano, vuelve a intentar el `curl`.
- **La réplica no arranca (pull failed)**: el daemon de Docker debe poder hacer pull
  desde `localhost:<localPort>` (el registry emulado publica el puerto en el host).
  Comprueba con `docker pull localhost:5000/frauddetectorlocal/system-fraud-detector-service:native`.
  Si tu Docker no resuelve `localhost:5000`, usa `127.0.0.1:5000` al pushear y redespliega.
- **El build native falla con `./mvnw: /bin/sh^M: bad interpreter`**: el checkout de
  Windows (`core.autocrlf=true`) convirtió `mvnw` a CRLF y el contenedor Linux no puede
  ejecutarlo. El repo ya incluye `.gitattributes` (`mvnw`/`*.sh` con `eol=lf`); si tu
  copia sigue en CRLF, re-normaliza con `rm microservices/system-fraud-detector-service/mvnw
  && git checkout -- microservices/system-fraud-detector-service/mvnw`. La variante jvm
  no lo sufre porque su Dockerfile usa el `mvn` de la imagen base, no el wrapper.
- **La app arranca pero el health da `DOWN`**: la app abre la conexión a Neon de forma
  perezosa; verifica que `DB_URL` apunte a Neon con `sslmode=require` y que los secretos
  `db-user`/`db-password` sean válidos (`POST .../containerApps/<app>/listSecrets`).
- **Cambios de código**: vuelve a ejecutar `build-and-push-image.sh <variante>` y luego
  `deploy-containerapps.sh <variante>`; el segundo crea una revisión nueva que sustituye
  a la anterior como activa.
- **Limpieza** (por variante; repite para `jvm` si aplica):

  ```bash
  curl -X DELETE "http://localhost:4577/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/fraud-detector-local/providers/Microsoft.App/containerApps/system-fraud-detector-service-native?api-version=2025-07-01"
  curl -X DELETE "http://localhost:4577/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/fraud-detector-local/providers/Microsoft.App/managedEnvironments/fraud-detector-local?api-version=2025-07-01"
  curl -X DELETE "http://localhost:4577/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/fraud-detector-local/providers/Microsoft.ContainerRegistry/registries/frauddetectorlocal?api-version=2023-07-01"
  ```

> Este flujo es solo para el emulador local (Floci-AZ). En Azure real necesitarías,
> además, `az login`, un resource group real, un ACR con autenticación
> (`az acr create` + `az acr login` o managed identity) y un Log Analytics workspace
> para el managed environment; no forma parte de este plan.
