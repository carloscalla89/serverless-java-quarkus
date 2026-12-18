# Demo — Arquitectura Azure Container Apps con Floci-AZ (local)

Diagramas Mermaid del despliegue local del microservicio `system-fraud-detector-service`
como **Azure Container Apps** sobre [Floci-AZ](https://floci.io/floci-az/) (emulador de
Azure en Docker Desktop), con **ACR** emulado y la base **Neon** (PostgreSQL serverless)
real. Las variantes `native` (GraalVM/Mandrel) y `jvm` coexisten como dos Container Apps
independientes en el mismo managed environment; el ingress de ambas se llama por el
puerto `4577` con el header `Host: <fqdn>` (scale-to-zero con `minReplicas=0`).
Detalle operativo: [`../azure/README.md`](../azure/README.md).

## Versión simplificada (para slide 16:9)

```mermaid
flowchart LR
    DEV["💻 Host (Docker Desktop + curl)"]

    subgraph FLOCI["☁️ Floci-AZ — Azure emulado (localhost:4577)"]
        direction LR
        ACR["📦 ACR emulado<br/>frauddetectorlocal<br/>(:native · :jvm)<br/>push anónimo localhost:5000"]
        ING["🌐 Ingress Container Apps<br/>puerto 4577 · Host: &lt;fqdn&gt;"]
        subgraph ACA["Container Apps (environment fraud-detector-local)"]
            direction LR
            NAT["system-fraud-detector-service-native<br/>0.5 vCPU / 1 GiB · minReplicas=0"]
            JVM["system-fraud-detector-service-jvm<br/>1 vCPU / 2 GiB · minReplicas=0"]
        end
        SEC["🔐 Secrets de la app<br/>db-user · db-password<br/>(secretRef en env)"]
    end

    DB[("☁️ Neon PostgreSQL serverless<br/>fraud-detector-db · fraud_alert")]
    MIG["Flyway externo<br/>scripts/db/migrate-neon.sh"]
    CLIENT["🧪 curl -H Host / smoke-test.sh"]

    DEV -->|"build-and-push-image.sh"| ACR
    DEV -->|"deploy-containerapps.sh"| ACA
    ACR -->|"pull al arrancar la réplica"| NAT
    ACR -->|"pull al arrancar la réplica"| JVM
    SEC -.->|"DB_USER / DB_PASSWORD"| NAT
    SEC -.->|"DB_USER / DB_PASSWORD"| JVM
    ING --> NAT
    ING --> JVM
    NAT -->|"JDBC + SSL"| DB
    JVM -->|"JDBC + SSL"| DB
    MIG -.->|"aplica esquema V1"| DB
    CLIENT -->|":4577 + Host: fqdn"| ING

    classDef host fill:#24292e,color:#ffffff,stroke:#000000,stroke-width:2px;
    classDef action fill:#007689,color:#ffffff,stroke:#00505d,stroke-width:1px;
    classDef azure fill:#0078D4,color:#ffffff,stroke:#005a9e,stroke-width:1.5px;
    classDef ext fill:#eef6f7,color:#1e1e1e,stroke:#007689,stroke-dasharray:5 5;

    class DEV,CLIENT host;
    class MIG action;
    class ACR,ING,NAT,JVM,SEC azure;
    class DB ext;
```

## Versión completa (scripts, ARM por curl, revisiones y Neon)

```mermaid
flowchart TB
    %% ================= HOST / SCRIPTS =================
    subgraph HOST["💻 Host — Docker Desktop + curl (ARM directo, sin az login)"]
        direction TB
        S1["1) build-and-push-image.sh [jvm|native]"]
        S2["2) deploy-containerapps.sh [jvm|native]"]
        S3["3) smoke-test.sh [jvm|native]"]
        REQ["curl -H 'Host: <fqdn>'<br/>localhost:4577/api/v1/system/fraud-detector-service"]
    end

    subgraph BUILD["Build de imágenes (linux/amd64)"]
        direction LR
        D1["docker build -f docker/Dockerfile.variante<br/>native: Mandrel 25 · jvm: UBI9 + run-java.sh"]
    end

    %% ================= FLOCI-AZ (AZURE EMULADO) =================
    subgraph FLOCI["☁️ Floci-AZ — Azure emulado (localhost:4577 · ARM Microsoft.App / Microsoft.ContainerRegistry)"]
        direction TB

        subgraph ACRBOX["ACR emulado (registry:2 compartido)"]
            REPO["📦 frauddetectorlocal/system-fraud-detector-service<br/>:native · :jvm · data plane anónimo localhost:5000"]
        end

        subgraph DEPLOY["Deploy Container Apps (PUT ARM idempotente por curl)"]
            direction LR
            RG["Resource group<br/>fraud-detector-local"]
            ENV["Managed environment<br/>fraud-detector-local"]
            APP["Container App system-fraud-detector-service-variante<br/>revisión r<timestamp> · activeRevisionsMode Single"]
        end

        subgraph APPS["Container Apps (2 apps coexisten, scale minReplicas=0 / maxReplicas=5)"]
            direction LR
            subgraph AN["system-fraud-detector-service-native"]
                CN["Réplica Docker native<br/>cpu=0.5 · memory=1Gi<br/>PORT=8080 · targetPort 8080"]
            end
            subgraph AJ["system-fraud-detector-service-jvm"]
                CJ["Réplica Docker jvm<br/>cpu=1 · memory=2Gi<br/>PORT=8080 · targetPort 8080"]
            end
        end

        SEC["🔐 configuration.secrets<br/>db-user · db-password<br/>(secretRef en el env del contenedor)"]
        ING["🌐 Ingress externo<br/>fqdn por app · proxy en :4577 con Host"]
    end

    %% ================= BASE DE DATOS =================
    subgraph DBBOX["☁️ Neon PostgreSQL serverless (externo)"]
        DB[("fraud-detector-db<br/>tabla fraud_alert")]
    end

    FLYWAY["Flyway externo<br/>scripts/db/migrate-neon.sh"]

    %% ================= FLUJO =================
    S1 --> D1
    D1 -->|"docker push anónimo :variante"| REPO
    S1 -.->|"PUT registries/frauddetectorlocal"| RG

    S2 -->|"PUT resourceGroups + managedEnvironments"| RG
    RG --> ENV
    S2 -->|"PUT containerApps (nueva revisión)"| APP
    ENV --> APP
    APP -->|"lanza réplica al primer request<br/>(pull de imagen)"| APPS
    REPO -->|"pull :native / :jvm"| APPS
    APP -.->|"secrets db-user/db-password"| SEC

    SEC -.->|"DB_USER / DB_PASSWORD"| CN
    SEC -.->|"DB_USER / DB_PASSWORD"| CJ
    CN -->|"JDBC + SSL (pool perezoso)<br/>DB_URL como env"| DB
    CJ -->|"JDBC + SSL (pool perezoso)<br/>DB_URL como env"| DB
    FLYWAY -.->|"aplica esquema V1"| DB

    S3 --> REQ
    REQ --> ING
    ING -->|"Host: fqdn-native"| CN
    ING -->|"Host: fqdn-jvm"| CJ

    %% ================= ESTILOS =================
    classDef trigger fill:#24292e,color:#ffffff,stroke:#000000,stroke-width:2px;
    classDef action fill:#007689,color:#ffffff,stroke:#00505d,stroke-width:1px;
    classDef azure fill:#0078D4,color:#ffffff,stroke:#005a9e,stroke-width:1.5px;
    classDef container fill:#E6F2FB,color:#1e1e1e,stroke:#0078D4,stroke-width:1.2px;
    classDef ext fill:#eef6f7,color:#1e1e1e,stroke:#007689,stroke-dasharray:5 5;

    class S1,S2,S3,REQ,D1 trigger;
    class RG,ENV,APP,FLYWAY action;
    class REPO,SEC,ING azure;
    class CN,CJ container;
    class DB ext;
```
