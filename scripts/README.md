# scripts/ — scripts de apoyo

El despliegue del microservicio es **Google Cloud Run** (la imagen se construye con los
Dockerfiles de `microservices/system-fraud-detector-service/docker/`); en este repo solo
queda un script de apoyo para la base de datos.

## Estructura

```
scripts/
├── db/
│   └── migrate-neon.sh                 # Flyway independiente contra Neon
└── README.md
```

## Esquema (Flyway independiente)

### `scripts/db/migrate-neon.sh`

Aplica `flyway/sql/` contra Neon con la imagen oficial de Flyway, **fuera** del
microservicio (la app no migra al arrancar). Necesita `DB_URL`, `DB_USER` y
`DB_PASSWORD` (conexión directa de Neon, sin `-pooler`):

```bash
DB_URL="jdbc:postgresql://<ep>...aws.neon.tech/fraud-detector-db?sslmode=require" \
DB_USER="neondb_owner" DB_PASSWORD="..." \
bash scripts/db/migrate-neon.sh
```

## Imágenes del servicio

Las imágenes (jvm y native) se construyen desde la carpeta del microservicio:

```bash
cd microservices/system-fraud-detector-service
docker build -f docker/Dockerfile.jvm    -t system-fraud-detector-service:jvm .
docker build -f docker/Dockerfile.native -t system-fraud-detector-service:native .
```
