# Plan aparte — Knative Serving (request-driven, scale-to-zero)

> Documento independiente de [`PLAN.md`](PLAN.md). Describe el paso del despliegue
> clásico (Deployment + Service ClusterIP + Ingress nginx) a **Knative Serving** para
> `system-fraud-detector-service`, en sus **2 variantes** (`jvm` y `native`).

## 1. Objetivo

Desplegar el microservicio como **2 Knative Services** que coexisten en el namespace
`apps`, con **scale-to-zero**:

| Knative Service | Imagen |
|---|---|
| `system-fraud-detector-service-jvm` | `kind.local/system-fraud-detector-service:jvm` |
| `system-fraud-detector-service-native` | `kind.local/system-fraud-detector-service:native` |

Ambas comparten el mismo PostgreSQL (`databases`) y se enrutan con **Knative net-istio**
sobre el **Istio 1.31.1** ya instalado en el cluster kind `k8s-demos-cluster`.

## 2. Decisiones cerradas

| Tema | Decisión |
|---|---|
| Entrada | HTTP `POST /transactions/evaluate` (request-driven; ya no hay Kafka) |
| Networking | **net-istio**, reusando el `istio-ingressgateway` existente (NodePort `80:31366`) |
| Versiones | **Serving `v1.23.0` + net-istio `v1.23.0`** (par coincidente; net-istio aún no publica 1.24) |
| Compatibilidad | k8s **v1.36.1** ✓ (Serving 1.23 pide ≥1.34); Istio **1.31.1** ✓ |
| Dominio | `127.0.0.1.nip.io` (resuelve a `127.0.0.1` sin tocar `/etc/hosts`) |
| Acceso host | Sin MetalLB/ingress-nginx ⇒ port-forward/NodePort al gateway + header `Host` |
| Sidecars Istio | **No** se habilita `istio-injection` en `apps` (no se usa mTLS) |
| ConfigMap/Secret | **Compartidos** por ambas variantes (mismo namespace `apps`) |
| InitContainer | Se retira `wait-for-postgres` (Knative no soporta initContainers por defecto) |
| Escalado | `min-scale: 0`, `max-scale: 5`, `target: 1` (concurrencia), gracia 30s |

## 3. Arquitectura objetivo

```
Host (curl con Host: <ksvc>.apps.127.0.0.1.nip.io)
   │  port-forward 8080 → istio-ingressgateway:80  (o NodePort 31366)
   ▼
┌─ Istio istio-ingressgateway (istio-system) ────────┐
│  Gateway knative-ingress-gateway (port 80, host *) │  ← lo trae net-istio.yaml
└────────────────────────────────────────────────────┘
   ▼ VirtualService <ksvc>.apps.127.0.0.1.nip.io (por Route)
┌─ Knative net-istio ────────────────────────────────┐
│  activator (intercepta cuando scale=0) → queue-proxy│
└────────────────────────────────────────────────────┘
   ▼
[Revision pods] ksvc-jvm (:jvm) / ksvc-native (:native)
   ▼ Flyway (idempotente) + Panache
Postgres `postgres-fraud` (namespace `databases`)
```

## 4. Estructura de manifiestos resultante

```
k8s/apps/system-fraud-detector/
├── shared/                 # ConfigMap + Secret compartidos (una sola copia, sin sufijo)
│   ├── kustomization.yaml
│   ├── configmap.yaml
│   └── secret.yaml
├── base/
│   ├── kustomization.yaml  # solo kservice.yaml
│   └── kservice.yaml       # serving.knative.dev/v1 Service (nameSuffix por overlay)
└── overlays/
    ├── jvm/kustomization.yaml      # nameSuffix -jvm + imagen :jvm
    └── native/kustomization.yaml   # nameSuffix -native + imagen :native + resources/probes
```

Se eliminaron `base/deployment.yaml`, `base/service.yaml` y `base/ingress.yaml`: Knative
crea por su cuenta el `Service`, la `Route` y el `VirtualService`.

## 5. Cambios aplicados

### Instalación (Fase A)

- `scripts/infra/install-knative.sh` (nuevo, idempotente): aplica
  `serving-crds.yaml` + `serving-core.yaml` + `net-istio.yaml` (v1.23.0), espera los
  deployments de `knative-serving` y configura:
  - `config-network` → `ingress-class: istio.ingress.networking.knative.dev`
  - `config-domain` → `127.0.0.1.nip.io: ""`

### Manifiestos (Fase B)

- `base/kservice.yaml` (nuevo): `serving.knative.dev/v1 Service` con
  `containerPort: 8080`, `envFrom` al ConfigMap, credenciales desde el Secret,
  probes `/q/health/*`, resources y anotaciones de autoscaling.
- `base/kustomization.yaml`: solo `kservice.yaml`.
- `shared/`: ConfigMap y Secret compartidos (sin sufijo).
- `overlays/jvm` y `overlays/native`: `nameSuffix`, `labels`, `images` y (native)
  patch de `resources`/`probes` sobre `kind: Service` + `group: serving.knative.dev`.

### Scripts (Fase C)

- `deploy-kind.sh`: aplica `shared/` + overlay y espera
  `kubectl wait --for=condition=Ready ksvc/...`.
- `build-and-load-image.sh`: ya no hace `rollout restart deployment`; fuerza una nueva
  **revisión** con un patch de anotación (`demo/restartedAt`) porque el tag es
  fijo (`:jvm`/`:native`) y Knative no detecta el rebuild.
- `port-forward.sh`: expone `svc/istio-ingressgateway` e imprime el `curl` con
  `-H "Host: ..."`.

### Documentación (Fase D)

- `README.md`, `k8s/README.md`, `scripts/README.md`,
  `scripts/apps/system-fraud-detector/README.md`, `AGENTS.md` (raíz) y
  `microservices/system-fraud-detector-service/AGENTS.md`.

## 6. Gotchas y decisiones de implementación

1. **`nameSuffix` de Kustomize no reescribe `envFrom`/`secretKeyRef` dentro de un
   `serving.knative.dev/v1 Service`** (no es un kind conocido). Solución: ConfigMap y
   Secret **compartidos sin sufijo** en `shared/`, aplicados aparte.
2. **Imagen local sin registry + tag fijo**: `kind load` reemplaza el tag, pero Knative
   no crea revisión si el spec no cambia ⇒ se parchea una anotación para forzarla.
3. **`initContainer` no soportado por defecto** (flag alpha
   `kubernetes.podspec-init-containers`): se retira `wait-for-postgres`; Postgres es un
   StatefulSet siempre activo.
4. **Cold start + Flyway**: cada scale-from-zero ejecuta Flyway (idempotente). La JVM
   tarda segundos; el nativo, milisegundos. Es el punto fuerte de la demo native.
5. **Readiness**: el activator retiene la petición hasta que `/q/health/ready` da 200.
6. **Sin MetalLB/ingress-nginx**: no hay IP externa; se usa port-forward/NodePort al
   gateway + header `Host`. No hay rewrite-target: `QUARKUS_HTTP_ROOT_PATH` se mantiene.
7. **mTLS/sidecar**: no se habilita `istio-injection` (el namespace `apps` no lo tiene).
8. **Idempotencia**: `UNIQUE (event_id, rule_code)` + `ON CONFLICT DO NOTHING` cubre los
   reintentos del activator.
9. **Recursos antiguos**: al aplicar Knative, los `Deployment`/`Service`/`Ingress`
   previos no se borran solos; limpiar una vez con
   `kubectl -n apps delete deployment,service,ingress -l app=system-fraud-detector-service`.
10. **Imágenes locales + Knative**: Knative resuelve el tag a **digest** contra el
    registry antes de crear la revisión. Con `kind load` y sin registry eso da
    `401 Unauthorized` (`RevisionFailed`). Solución: usar el prefijo **`kind.local/`**
    (ya está en el default de `registries-skipping-tag-resolving`) tanto en el tag del
    build como en los overlays (`newName`).
11. **Puertos y probes en Knative 1.23**: el `name` del puerto del contenedor solo admite
    vacío, `http1` o `h2c`. Además, Knative **renombra** ese puerto a `user-port` y no
    reescribe el `startupProbe` con nombre, así que los probes deben apuntar al puerto
    **numérico 8080** (no a `http1`), o fallará con
    `strconv.Atoi: parsing "http1": invalid syntax`.

## 7. Puesta en marcha

```bash
# 0) Infra base (namespace + Postgres)
bash scripts/infra/deploy.sh
#    Kafka y tópicos (se conservan sin uso): bash scripts/infra/deploy-kafka.sh

# 1) Knative Serving + net-istio + dominio
bash scripts/infra/install-knative.sh
kubectl get pods -n knative-serving

# 2) Imagen + despliegue de cada variante
bash scripts/apps/system-fraud-detector/build-and-load-image.sh jvm
bash scripts/apps/system-fraud-detector/deploy-kind.sh jvm
bash scripts/apps/system-fraud-detector/build-and-load-image.sh native
bash scripts/apps/system-fraud-detector/deploy-kind.sh native

# 3) Acceso por el gateway Istio con header Host
bash scripts/apps/system-fraud-detector/port-forward.sh jvm 8080
curl -H 'Host: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io' \
  http://localhost:8080/api/v1/system/fraud-detector-service/q/health/ready

curl -X POST \
  -H 'Host: system-fraud-detector-service-jvm.apps.127.0.0.1.nip.io' \
  -H 'Content-Type: application/json' \
  --data @microservices/system-fraud-detector-service/postman/bodies/event-high-amount.json \
  http://localhost:8080/api/v1/system/fraud-detector-service/transactions/evaluate
```

## 8. Verificación

1. `kubectl get ksvc -n apps` → dos servicios `READY=True` con su URL.
2. `kubectl -n apps get pods -l serving.knative.dev/service=system-fraud-detector-service-jvm -w`
   → tras la gracia (30s) los pods bajan a **0**; el siguiente `POST` provoca cold start.
3. `POST /transactions/evaluate` con `event-high-amount.json` → **201** + alerta.
4. Reenvío del mismo evento → **200** con `data: []` (sin duplicados).
5. Persistencia en Postgres tras scale-to-zero (la BD no se apaga).
6. Postman: colección `jconfGuate26` apuntando al gateway con el header `Host` de cada
   variante.
