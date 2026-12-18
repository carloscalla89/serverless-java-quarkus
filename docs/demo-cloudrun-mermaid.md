# Demo — Arquitectura Google Cloud Run y GitHub Actions

Diagrama Mermaid de la Demo 2 del microservicio `system-fraud-detector-service`
desplegado en **Google Cloud Run** mediante el pipeline CI/CD de **GitHub Actions** (`.github/workflows/cloud-run.yml`).

## Versión simplificada (para slide 16:9)

```mermaid
flowchart LR
    GH["🐙 GitHub Push / Manual<br/>(main branch)"]

    subgraph GA["GitHub Actions (.github/workflows/cloud-run.yml)"]
        direction LR
        MIG["Flyway Migrate<br/>(Neon DB)"]
        BLD["Build & Push Matrix<br/>(Docker + GCR)"]
    end

    subgraph GCR["☁️ Google Cloud Run (Managed)"]
        direction LR
        JVM["system-fraud-detector-service-jvm<br/>(Arranque en segundos)"]
        NAT["system-fraud-detector-service-native<br/>(Arranque en ms)"]
    end

    DB[("☁️ Neon<br/>PostgreSQL serverless")]

    GH --> GA
    GA --> MIG
    GA --> BLD
    MIG -.->|"aplica esquema V1"| DB
    BLD -->|"gcloud run deploy<br/>--min-instances=0 --cpu-boost"| JVM
    BLD -->|"gcloud run deploy<br/>--min-instances=0 --cpu-boost"| NAT
    JVM -->|"JDBC + SSL"| DB
    NAT -->|"JDBC + SSL"| DB

    classDef gh fill:#24292e,color:#ffffff,stroke:#000000,stroke-width:2px;
    classDef action fill:#007689,color:#ffffff,stroke:#00505d,stroke-width:1px;
    classDef cloudrun fill:#F39200,color:#ffffff,stroke:#b36b00,stroke-width:1.5px;
    classDef ext fill:#eef6f7,color:#1e1e1e,stroke:#007689,stroke-dasharray:5 5;

    class GH gh;
    class MIG,BLD action;
    class JVM,NAT cloudrun;
    class DB ext;
```

## Versión completa (pipeline detallado + variantes + Neon)

```mermaid
flowchart TB
    %% ================= TRIGGER =================
    Push["🐙 GitHub Push / Workflow Dispatch<br/>paths: microservices/system-fraud-detector-service/**"]

    %% ================= GITHUB ACTIONS WORKFLOW =================
    subgraph GA["GitHub Actions CI/CD (.github/workflows/cloud-run.yml)"]
        direction TB

        subgraph JOB1["Job 1: migrate (Flyway)"]
            F1["Checkout code"]
            F2["docker run redgate/flyway<br/>(flyway/sql/V1__create_fraud_alert.sql)"]
        end

        subgraph JOB2["Job 2: build-and-deploy (Matrix: jvm | native)"]
            direction LR
            B1["Authenticate to GCP<br/>(Secret: GCP_SA_KEY)"]
            B2["Configure Docker Artifact Registry"]
            B3["Docker Buildx + Build-Push<br/>(Dockerfile.jvm / Dockerfile.native)"]
            B4["gcloud run deploy<br/>--min-instances=0 --max-instances=5<br/>--cpu-boost --execution-environment=gen2<br/>--set-env-vars DB_URL/USER/PASSWORD<br/>--startup-probe /q/health/live"]
        end
    end

    %% ================= GCP SERVICES =================
    subgraph GCP["☁️ Google Cloud Platform (Region: us-central1)"]
        direction LR
        AR["📦 Artifact Registry<br/>system-fraud-detector/system-fraud-detector-service"]
        
        subgraph CR["Google Cloud Run (Managed)"]
            direction LR
            SRV_J["system-fraud-detector-service-jvm<br/>(:jvm)"]
            SRV_N["system-fraud-detector-service-native<br/>(:native)"]
        end
    end

    %% ================= DATABASE =================
    subgraph NEON["☁️ Neon PostgreSQL serverless (Externo)"]
        DB[("fraud-detector-db<br/>tabla fraud_alert")]
    end

    %% ================= FLUENCIAS =================
    Push --> JOB1
    JOB1 --> JOB2
    
    F1 --> F2
    F2 -.->|"aplica esquema DDL"| DB

    B1 --> B2 --> B3
    B3 -->|"push imagen OCI"| AR
    AR -->|"pull image"| B4
    B4 --> SRV_J
    B4 --> SRV_N

    SRV_J -->|"JDBC + SSL (pool perezoso)"| DB
    SRV_N -->|"JDBC + SSL (pool perezoso)"| DB

    %% ================= ESTILOS =================
    classDef trigger fill:#24292e,color:#ffffff,stroke:#000000,stroke-width:2px;
    classDef action fill:#007689,color:#ffffff,stroke:#00505d,stroke-width:1px;
    classDef gcp fill:#F39200,color:#ffffff,stroke:#b36b00,stroke-width:1.5px;
    classDef ext fill:#eef6f7,color:#1e1e1e,stroke:#007689,stroke-dasharray:5 5;

    class Push trigger;
    class F1,F2,B1,B2,B3,B4 action;
    class AR,SRV_J,SRV_N gcp;
    class DB ext;
```
