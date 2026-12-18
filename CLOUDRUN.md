# Despliegue de `system-fraud-detector-service` en Google Cloud Run (PoC)

Guía para desplegar el microservicio en **Cloud Run** con CI/CD en **GitHub Actions**,
usando **Neon** (PostgreSQL serverless gratis) como base de datos.

Se despliegan **dos servicios Cloud Run** que coexisten, igual que en kind:

| Servicio Cloud Run | Imagen | Notas |
|---|---|---|
| `system-fraud-detector-service-jvm` | `.../system-fraud-detector-service:jvm` | Arranque en segundos |
| `system-fraud-detector-service-native` | `.../system-fraud-detector-service:native` | Arranque en ms, cold start menor |

Ambos comparten la misma base de datos. Las migraciones se aplican **aparte**, antes
del deploy, con un Flyway independiente (el servicio ya no migra al arrancar).

---

## Arquitectura

```
push a main (o workflow_dispatch)
        │
        ▼
GitHub Actions (.github/workflows/cloud-run.yml)
  ├─ build-and-push (matrix jvm|native)
  │     Dockerfile.jvm / Dockerfile.native
  │     └─► Artifact Registry: <region>-docker.pkg.dev/<project>/system-fraud-detector/system-fraud-detector-service
  ├─ flyway migrate (flyway/sql/) ──► Neon
  └─ deploy (matrix jvm|native)
        gcloud run deploy (--min-instances 0, scale-to-zero)
        └─► Cloud Run services -jvm / -native
                 │  DB_URL / DB_USER / DB_PASSWORD
                 ▼
            Neon PostgreSQL (esquema ya aplicado por Flyway)
```

---

## 1. Prerrequisitos

- [gcloud CLI](https://cloud.google.com/sdk/docs/install) instalado y autenticado.
- Un **proyecto de GCP** con facturación activa (las cuentas nuevas suelen traer crédito
  de prueba; para esta PoC el coste esperado es ~$0, ver sección de costos).
- El repositorio en GitHub (`carloscalla89/serverless-java-quarkus`) con permisos de administración
  para configurar Secrets/Variables de Actions.

```bash
gcloud auth login
gcloud config set project <PROJECT_ID>
export PROJECT_ID="$(gcloud config get-value project)"
```

---

## 2. Habilitar APIs y crear el repositorio de imágenes

```bash
# APIs necesarias
gcloud services enable \
  run.googleapis.com \
  artifactregistry.googleapis.com

# Repositorio Docker en Artifact Registry (guarda las imágenes jvm y native)
gcloud artifacts repositories create system-fraud-detector \
  --repository-format=docker \
  --location=us-central1 \
  --description="Imágenes de system-fraud-detector-service"
```

> Si usas otra región, cámbiala aquí y en la variable `GCP_REGION` de GitHub.

---

## 3. Service Account para GitHub Actions (clave JSON)

El workflow se autentica con una Service Account cuya **clave JSON** se guarda en el
secret `GCP_SA_KEY` de GitHub.

```bash
export SA_NAME="gh-actions"
export SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

# 1. Crear la Service Account
gcloud iam service-accounts create "${SA_NAME}" \
  --display-name="GitHub Actions CI/CD"

# 2. Roles necesarios
#    - artifactregistry.writer   : subir imágenes
#    - run.admin                 : crear/actualizar servicios Cloud Run
#    - iam.serviceAccountUser    : que Cloud Run use la SA de runtime
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:${SA_EMAIL}" --role="roles/artifactregistry.writer"
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:${SA_EMAIL}" --role="roles/run.admin"
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:${SA_EMAIL}" --role="roles/iam.serviceAccountUser"

# 3. Generar la clave JSON
gcloud iam service-accounts keys create gh-actions-key.json \
  --iam-account="${SA_EMAIL}"
```

**Importante:** `gh-actions-key.json` está en `.gitignore`. No lo commitees.
Su contenido completo (incluidas las llaves `-----BEGIN PRIVATE KEY-----`) va al secret
`GCP_SA_KEY` de GitHub. Cuando termine la PoC, rota/elimina la clave:

```bash
gcloud iam service-accounts keys list --iam-account="${SA_EMAIL}"
gcloud iam service-accounts keys delete <KEY_ID> --iam-account="${SA_EMAIL}"
```

---

## 4. Base de datos: Neon (PostgreSQL gratis)

1. Crea una cuenta y un proyecto en <https://neon.tech> (plan Free).
2. Crea una base de datos (puede llamarse `fraud-detector-db` o usar `neondb`).
3. Copia el **host de conexión directa** (el que **no** lleva `-pooler`): Flyway ejecuta
   DDL transaccional y el pooler puede no ser compatible.
4. Arma la URL JDBC (guarda estos tres valores para el paso 5):

```
DB_URL  = jdbc:postgresql://<ep-xxxx-xxxx>.aws.neon.tech/<database>?sslmode=require
DB_USER = <usuario>        # p. ej. neondb_owner o fraud
DB_PASSWORD = <password>
```

**No hace falta crear tablas**: el workflow aplica `flyway/sql/` con la imagen oficial
de Flyway **antes** de desplegar. También puedes lanzarlo a mano:

```bash
DB_URL="jdbc:postgresql://<ep>...aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="..." \
bash scripts/db/migrate-neon.sh
```

> El workflow usa el delimitador multi-carácter `^~~^` en `--set-env-vars` para
> soportar comas y otros caracteres especiales en la URL/password. Solo fallaría si
> algún valor contuviera literalmente `~~` (muy improbable); en ese caso cambia el
> delimitador en el workflow por otro que no aparezca.

---

## 5. Configurar GitHub (Secrets y Variables)

En el repo: **Settings → Secrets and variables → Actions**.

### Secrets (pestaña *Secrets*)

| Nombre | Valor |
|---|---|
| `GCP_SA_KEY` | Contenido completo del `gh-actions-key.json` |
| `DB_URL` | `jdbc:postgresql://<host>/<database>?sslmode=require` |
| `DB_USER` | Usuario de Neon |
| `DB_PASSWORD` | Password de Neon |

### Variables (pestaña *Variables*)

| Nombre | Valor | Ejemplo |
|---|---|---|
| `GCP_PROJECT_ID` | ID del proyecto de GCP | `mi-proyecto-123` |
| `GCP_REGION` | Región de Cloud Run / Artifact Registry | `us-central1` |

---

## 6. Ejecutar el pipeline

El workflow se dispara automáticamente al hacer `push` a `main` cuando cambia algo bajo
`microservices/system-fraud-detector-service/` (o el propio workflow). También se puede
lanzar a mano:

```bash
git add .
git commit -m "ci: despliegue en Cloud Run con GitHub Actions"
git push origin main

# o desde la CLI de GitHub:
gh workflow run "Cloud Run CI/CD"
gh run watch
```

Qué hace:

1. **Build & push (jvm y native)** con los Dockerfiles existentes.
2. **Deploy** de `system-fraud-detector-service-jvm` y `-native` con:
   - `--port 8080`, `--min-instances 0`, `--max-instances 5`, `--allow-unauthenticated`.
   - `DB_URL` / `DB_USER` / `DB_PASSWORD` como variables de entorno.
   - Probes HTTP a `/api/v1/system/fraud-detector-service/q/health/ready|live`.

Al final del run, cada job de deploy publica la **URL del servicio** en el *Summary*.

---

## 7. Verificación

```bash
# URL del servicio (o mira el Summary del workflow)
URL="$(gcloud run services describe system-fraud-detector-service-jvm \
  --region=us-central1 --format='value(status.url)')"

# Health
curl -s "${URL}/api/v1/system/fraud-detector-service/q/health/ready"

# Evaluar una transacción de alto monto -> 201 con alerta
curl -s -X POST "${URL}/api/v1/system/fraud-detector-service/transactions/evaluate" \
  -H "Content-Type: application/json" \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json

# Reenviar el mismo body -> 200 con data:[] (idempotencia por event_id + rule_code)
# Listar alertas
curl -s "${URL}/api/v1/system/fraud-detector-service/alerts?page=1&size=10"
```

También puedes usar la colección Postman `serverless-java-quarkus`
(`microservices/system-fraud-detector-service/postman/`) apuntando la variable `baseUrl`
a la URL de Cloud Run.

---

## 8. Costos esperados (PoC)

| Recurso | Coste |
|---|---|
| Cloud Run (2 servicios, scale-to-zero, `min-instances=0`) | ~$0 (free tier: 180k vCPU-s y 2M requests/mes) |
| Artifact Registry (2 imágenes) | ~$0 (storage mínimo) |
| Neon PostgreSQL (plan Free) | $0 |
| GitHub Actions (repo público o minutos incluidos) | $0 |

**Total esperado: ≈ $0** mientras no haya tráfico sostenido.

---

## 9. Operación y troubleshooting

- **Cold start**: el servicio ya **no** migra al arrancar; el esquema se aplica antes
  del deploy con Flyway (`flyway/sql/`). La variante native arranca en ms.
- **Build native lento**: el `Dockerfile.native` compila con Mandrel dentro del contenedor
  (varios minutos). Si el runner se queda sin memoria, usa un runner más grande.
- **La revisión no arranca**: revisa logs y el probe de readiness (depende de la BD):
  ```bash
  gcloud run services logs read system-fraud-detector-service-jvm --region=us-central1 --limit=100
  ```
- **Cerrar el acceso público**: quita `--allow-unauthenticated` del workflow y usa
  `--no-allow-unauthenticated`; luego invoca con un token de identidad:
  ```bash
  curl -H "Authorization: Bearer $(gcloud auth print-identity-token)" "${URL}/..."
  ```
- **Cambiar recursos**: edita `cpu`/`memory` en la matrix del job `deploy`.
- **Solo una variante**: comenta el entry correspondiente en la matrix (o ejecuta
  `gcloud run deploy` a mano para la que quieras).

---

## 10. Archivos de esta solución

| Archivo | Descripción |
|---|---|
| `.github/workflows/cloud-run.yml` | Pipeline build+push a Artifact Registry y deploy a Cloud Run (jvm y native). |
| `CLOUDRUN.md` | Esta guía. |
| `.gitignore` | Excluye `gh-actions-key.json`. |
| `microservices/system-fraud-detector-service/src/main/resources/application.properties` | Añade `quarkus.http.port=${PORT:8080}` para cumplir el contrato de Cloud Run. |

El despliegue en **kind** (`scripts/`, `k8s/`) sigue intacto y es independiente de este.
