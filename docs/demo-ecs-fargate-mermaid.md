# Demo — Arquitectura AWS ECS Fargate con Floci (local)

Diagramas Mermaid del despliegue local del microservicio `system-fraud-detector-service`
como **servicios ECS Fargate** sobre [Floci](https://floci.io/floci/) (emulador de AWS en
Docker Desktop), con **ECR** y **Secrets Manager** emulados y la base **Neon**
(PostgreSQL serverless) real. Las variantes `native` (GraalVM/Mandrel) y `jvm` coexisten
como dos services independientes que publican en `localhost:8080` y `localhost:8081`
respectivamente. Detalle operativo: [`../aws/README.md`](../aws/README.md).

## Versión simplificada (para slide 16:9)

```mermaid
flowchart LR
    DEV["💻 Host (Docker Desktop + AWS CLI)"]

    subgraph FLOCI["☁️ Floci — AWS emulado (localhost:4566)"]
        direction LR
        ECR["📦 ECR emulado<br/>system-fraud-detector-service<br/>(:native · :jvm)"]
        SM["🔐 Secrets Manager emulado<br/>fraud-detector/db-user<br/>fraud-detector/db-password"]
        subgraph ECS["ECS Fargate emulado (cluster fraud-detector-local)"]
            direction LR
            NAT["system-fraud-detector-service-native<br/>localhost:8080 · 0.5 vCPU / 1 GiB"]
            JVM["system-fraud-detector-service-jvm<br/>localhost:8081 · 1 vCPU / 2 GiB"]
        end
        LOGS["📝 CloudWatch Logs emulado<br/>/ecs/system-fraud-detector-service"]
    end

    DB[("☁️ Neon PostgreSQL serverless<br/>fraud-detector-db · fraud_alert")]
    MIG["Flyway externo<br/>scripts/db/migrate-neon.sh"]
    CLIENT["🧪 curl / Postman / smoke-test.sh"]

    DEV -->|"build-and-push-image.sh"| ECR
    DEV -->|"deploy-ecs.sh"| ECS
    ECR -->|"pull al lanzar la tarea"| NAT
    ECR -->|"pull al lanzar la tarea"| JVM
    SM -.->|"secrets valueFrom"| NAT
    SM -.->|"secrets valueFrom"| JVM
    NAT -->|"JDBC + SSL"| DB
    JVM -->|"JDBC + SSL"| DB
    MIG -.->|"aplica esquema V1"| DB
    NAT --> LOGS
    JVM --> LOGS
    CLIENT -->|":8080"| NAT
    CLIENT -->|":8081"| JVM

    classDef host fill:#24292e,color:#ffffff,stroke:#000000,stroke-width:2px;
    classDef action fill:#007689,color:#ffffff,stroke:#00505d,stroke-width:1px;
    classDef aws fill:#FF9900,color:#ffffff,stroke:#b36b00,stroke-width:1.5px;
    classDef ext fill:#eef6f7,color:#1e1e1e,stroke:#007689,stroke-dasharray:5 5;

    class DEV,CLIENT host;
    class MIG action;
    class ECR,SM,NAT,JVM,LOGS aws;
    class DB ext;
```

## Versión completa (scripts, task definitions, coexistencia de variantes y Neon)

```mermaid
flowchart TB
    %% ================= HOST / SCRIPTS =================
    subgraph HOST["💻 Host — Docker Desktop + AWS CLI"]
        direction TB
        S1["1) build-and-push-image.sh [jvm|native]"]
        S2["2) deploy-ecs.sh [jvm|native]"]
        S3["3) smoke-test.sh [jvm|native]"]
        REQ["curl / Postman<br/>localhost:8080 (native) · localhost:8081 (jvm)"]
    end

    subgraph BUILD["Build de imágenes (linux/amd64)"]
        direction LR
        D1["docker build -f docker/Dockerfile.variante<br/>native: Mandrel 25 · jvm: UBI9 + run-java.sh"]
    end

    %% ================= FLOCI (AWS EMULADO) =================
    subgraph FLOCI["☁️ Floci — AWS emulado (localhost:4566, ECR path style)"]
        direction TB

        subgraph ECRBOX["ECR emulado (registry:2)"]
            REPO["📦 system-fraud-detector-service<br/>:native · :jvm"]
        end

        subgraph DEPLOY["Deploy ECS Fargate"]
            direction LR
            SEC["🔐 Secrets Manager<br/>fraud-detector/db-user<br/>fraud-detector/db-password"]
            TPL["Plantilla aws/ecs/task-definition-variante.json<br/>placeholders: __IMAGE_URI__ · __DB_URL__<br/>__DB_USER_SECRET_ARN__ · __DB_PASSWORD_SECRET_ARN__"]
            REG["register-task-definition<br/>+ create/update-service (FARGATE, awsvpc)<br/>subnet/SG por defecto · minimumHealthyPercent=0"]
        end

        subgraph CLUSTER["Cluster ECS fraud-detector-local (2 services coexisten)"]
            direction LR
            subgraph SN["system-fraud-detector-service-native (hostPort 8080)"]
                CN["Contenedor native<br/>cpu=512 · memory=1024 MiB<br/>containerPort 8080 · hostPort 8080"]
            end
            subgraph SJ["system-fraud-detector-service-jvm (hostPort 8081)"]
                CJ["Contenedor jvm<br/>cpu=1024 · memory=2048 MiB<br/>containerPort 8080 · hostPort 8081"]
            end
        end

        subgraph OBS["Observabilidad emulada"]
            LOGS["📝 CloudWatch Logs<br/>grupo /ecs/system-fraud-detector-service<br/>prefijo ecs · contenedor · task-id"]
        end
    end

    %% ================= BASE DE DATOS =================
    subgraph DBBOX["☁️ Neon PostgreSQL serverless (externo)"]
        DB[("fraud-detector-db<br/>tabla fraud_alert")]
    end

    FLYWAY["Flyway externo<br/>scripts/db/migrate-neon.sh"]

    %% ================= FLUJO =================
    S1 --> D1
    D1 -->|"docker login + push :variante"| REPO

    S2 -->|"ensure_secret (create/put)"| SEC
    S2 -->|"render plantilla -> JSON temporal"| TPL
    TPL --> REG
    SEC -.->|"ARN en secrets[].valueFrom"| REG
    REG -->|"lanza tarea (pull de imagen)"| CLUSTER
    REPO -->|"pull :native / :jvm"| CLUSTER

    SEC -.->|"DB_USER / DB_PASSWORD"| CN
    SEC -.->|"DB_USER / DB_PASSWORD"| CJ
    CN -->|"JDBC + SSL (pool perezoso)<br/>DB_URL como env"| DB
    CJ -->|"JDBC + SSL (pool perezoso)<br/>DB_URL como env"| DB
    CN -->|"awslogs"| LOGS
    CJ -->|"awslogs"| LOGS
    FLYWAY -.->|"aplica esquema V1"| DB

    S3 --> REQ
    REQ -->|"GET /q/health/ready<br/>POST /transactions/evaluate"| CN
    REQ -->|"GET /q/health/ready<br/>POST /transactions/evaluate"| CJ

    %% ================= ESTILOS =================
    classDef trigger fill:#24292e,color:#ffffff,stroke:#000000,stroke-width:2px;
    classDef action fill:#007689,color:#ffffff,stroke:#00505d,stroke-width:1px;
    classDef aws fill:#FF9900,color:#ffffff,stroke:#b36b00,stroke-width:1.5px;
    classDef container fill:#FFF3E0,color:#1e1e1e,stroke:#FF9900,stroke-width:1.2px;
    classDef ext fill:#eef6f7,color:#1e1e1e,stroke:#007689,stroke-dasharray:5 5;

    class S1,S2,S3,REQ,D1 trigger;
    class TPL,REG,FLYWAY action;
    class REPO,SEC,LOGS aws;
    class CN,CJ container;
    class DB ext;
```
