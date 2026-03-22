# CI/CD Pipeline Architecture Design

**Project:** Hello World Spring Boot on GCP GKE
**Author:** SRE/Architect Agent
**Date:** 2026-03-22
**Status:** MVP / PoC

---

## 1. GKE Cluster Topology

### Cluster Mode: Autopilot

**Recommendation:** GKE Autopilot (not Standard)

**Justification:**
- PoC/MVP scope does not require custom node pool tuning
- Autopilot manages node provisioning, scaling, and OS patching automatically
- Billing is per-Pod resource request (no idle node cost for low-traffic PoC)
- Built-in security hardening: workload identity enforced, privileged containers blocked by default
- Reduces operational overhead for a small team

### Region: `us-central1`

**Justification:**
- GCP's largest, most feature-complete region
- Lowest latency to most GCP services (Artifact Registry, Cloud Build, Secret Manager)
- All required APIs (GKE, Artifact Registry, IAM) are GA in this region
- Default for most GCP tutorials — simplifies onboarding

### Cluster Configuration

```
Cluster name:  helloworld-cluster
Region:        us-central1 (regional, multi-zone for HA)
Mode:          Autopilot
Release channel: Regular (stable, ~monthly updates)
Workload Identity: Enabled (required for keyless GCP auth from pods)
Private cluster: false (PoC — simplifies connectivity; revisit for prod)
```

### Node Configuration (Autopilot-managed)

Autopilot selects node machine type based on Pod resource requests. No manual node pool definition required. For the Hello World service:

- CPU request: `100m` → Autopilot provisions e2-small equivalent
- Memory request: `256Mi` → fits comfortably on provisioned node

---

## 2. Artifact Registry

### Repository Structure

```
Location:   us-central1
Format:     Docker
Repository: helloworld
Full path:  us-central1-docker.pkg.dev/<PROJECT_ID>/helloworld/
```

### Image Naming Convention

```
us-central1-docker.pkg.dev/<PROJECT_ID>/helloworld/helloworld-service:<sha>
```

- `<sha>` = full 40-character Git commit SHA (`${{ github.sha }}`)
- Immutable tags: no `latest` tag in CD pipeline — always deploy by SHA
- `latest` may be pushed as a convenience alias from CI, but CD references SHA only

**Example:**
```
us-central1-docker.pkg.dev/my-project-123/helloworld/helloworld-service:a1b2c3d4e5f6...
```

---

## 3. GitHub Actions Workflow Structure

### 3.1 CI Pipeline: `.github/workflows/ci.yml`

**Triggers:**
```yaml
on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
```

**Stages (sequential):**

| Step | Action | Details |
|------|--------|---------|
| 1 | Checkout | `actions/checkout@v4` |
| 2 | Set up JDK 21 | `actions/setup-java@v4`, distribution: `temurin` |
| 3 | Cache Maven | `actions/cache@v4`, key on `pom.xml` hash |
| 4 | Maven Build + Test | `mvn verify` — compiles, runs unit tests, packages JAR |
| 5 | Authenticate to GCP | `google-github-actions/auth@v2` via Workload Identity Federation |
| 6 | Configure Docker for Artifact Registry | `gcloud auth configure-docker us-central1-docker.pkg.dev` |
| 7 | Build Docker image | `docker build -t <image>:<sha> .` |
| 8 | Push Docker image | `docker push <image>:<sha>` |
| 9 | Output image digest | Save SHA to `$GITHUB_OUTPUT` for CD reference |

**Key environment variables:**
```yaml
env:
  PROJECT_ID: ${{ secrets.GCP_PROJECT_ID }}
  REGION: us-central1
  REPOSITORY: helloworld
  IMAGE: helloworld-service
  IMAGE_TAG: ${{ github.sha }}
```

### 3.2 CD Pipeline: `.github/workflows/cd.yml`

**Triggers:**
```yaml
on:
  workflow_run:
    workflows: ["CI"]
    types: [completed]
    branches: [main]
```

> CD only fires when CI completes successfully on `main`. PRs do not trigger deployment.

**Condition guard:**
```yaml
if: ${{ github.event.workflow_run.conclusion == 'success' }}
```

**Stages (sequential):**

| Step | Action | Details |
|------|--------|---------|
| 1 | Checkout | `actions/checkout@v4` (for k8s manifests) |
| 2 | Authenticate to GCP | `google-github-actions/auth@v2` via Workload Identity Federation |
| 3 | Get GKE Credentials | `google-github-actions/get-gke-credentials@v2` |
| 4 | Render manifests | `envsubst` or `kustomize` to inject image SHA |
| 5 | Apply namespace | `kubectl apply -f k8s/namespace.yaml` |
| 6 | Apply deployment | `kubectl apply -f k8s/deployment.yaml` |
| 7 | Apply service | `kubectl apply -f k8s/service.yaml` |
| 8 | Wait for rollout | `kubectl rollout status deployment/helloworld -n helloworld --timeout=5m` |
| 9 | Verify endpoint | Optional: `curl` the LoadBalancer IP for smoke test |

---

## 4. Kubernetes Resource Specifications

### 4.1 Namespace

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: helloworld
  labels:
    app: helloworld
    env: poc
```

### 4.2 Deployment

> **Security updates (S-02, S-03, S-04):** SecurityContext enforces non-root execution; management port 8081 is not exposed via the Service; resource limits are required.

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: helloworld
  namespace: helloworld
spec:
  replicas: 2
  selector:
    matchLabels:
      app: helloworld
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  template:
    metadata:
      labels:
        app: helloworld
    spec:
      securityContext:                  # S-03: pod-level
        runAsNonRoot: true
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: helloworld-service
          image: us-central1-docker.pkg.dev/${PROJECT_ID}/helloworld/helloworld-service:${IMAGE_TAG}
          ports:
            - containerPort: 8080      # application traffic only
            # port 8081 (management/actuator) is NOT listed — cluster-internal only
          securityContext:             # S-03: container-level
            runAsNonRoot: true
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
            readOnlyRootFilesystem: true
          resources:                   # S-04: required limits
            requests:
              cpu: "100m"
              memory: "256Mi"
            limits:
              cpu: "500m"
              memory: "512Mi"
          livenessProbe:
            httpGet:
              path: /actuator/health/liveness
              port: 8081               # probes use management port (cluster-internal)
            initialDelaySeconds: 30
            periodSeconds: 10
            failureThreshold: 3
          readinessProbe:
            httpGet:
              path: /actuator/health/readiness
              port: 8081               # probes use management port (cluster-internal)
            initialDelaySeconds: 15
            periodSeconds: 5
            failureThreshold: 3
          env:
            - name: SPRING_PROFILES_ACTIVE
              value: "kubernetes"
            - name: MANAGEMENT_SERVER_PORT
              value: "8081"            # S-02: separate management port
```

**Replica count rationale:** 2 replicas for PoC ensures zero-downtime rolling updates and basic HA without excessive cost.

### 4.3 Service

> **Security updates (S-02, S-05):** Only port 8080 (application) is exposed via LoadBalancer. Port 8081 (management/actuator) is NOT in the Service — it remains cluster-internal. `loadBalancerSourceRanges` restricts ingress to known CIDRs for MVP.

```yaml
apiVersion: v1
kind: Service
metadata:
  name: helloworld
  namespace: helloworld
spec:
  type: LoadBalancer
  selector:
    app: helloworld
  ports:
    - protocol: TCP
      port: 80
      targetPort: 8080               # application port only — 8081 not exposed
  loadBalancerSourceRanges:          # S-05: restrict to known CIDRs
    - "<YOUR_OFFICE_CIDR>/32"        # replace with actual CIDR(s) before deploying
    # Add additional CIDRs as needed
```

> **Production path (S-05):** Replace `type: LoadBalancer` with `type: ClusterIP` + GKE Ingress + Cloud Armor WAF for full production hardening.

---

## 5. Spring Boot Actuator & Observability

### Actuator Endpoints to Expose

> **Security update (S-02):** Management server runs on port 8081 (separate from application port 8080). Only `health` and `info` are exposed. The K8s Service only exposes port 8080 — port 8081 is cluster-internal only.

```yaml
# application.yml
server:
  port: 8080                          # application traffic

management:
  server:
    port: 8081                        # S-02: separate management port, not exposed via Service
  endpoints:
    web:
      exposure:
        include: health,info          # S-02: restricted — no metrics/prometheus via public port
  endpoint:
    health:
      show-details: always
      probes:
        enabled: true   # Enables /actuator/health/liveness and /actuator/health/readiness
  health:
    livenessState:
      enabled: true
    readinessState:
      enabled: true
```

### Health Check Paths

All actuator paths are on port **8081** (management port) — not reachable via the LoadBalancer Service.

| Path | Port | Used By | Purpose |
|------|------|---------|---------|
| `/actuator/health` | 8081 | General | Overall health status |
| `/actuator/health/liveness` | 8081 | Kubernetes livenessProbe | Is JVM alive? |
| `/actuator/health/readiness` | 8081 | Kubernetes readinessProbe | Ready to serve traffic? |
| `/actuator/info` | 8081 | Ops | Build metadata, git commit |

> Metrics and Prometheus endpoints excluded from MVP. Add behind internal cluster tooling in a future iteration.

### Logging

- Structured JSON logging via Logback JSON encoder
- GKE captures stdout/stderr → Cloud Logging automatically
- Log correlation: include `traceId` via Spring Sleuth or Micrometer Tracing

---

## 6. SLIs / SLOs (PoC Appropriate)

### SLIs

| SLI | Measurement Method |
|-----|-------------------|
| Availability | % of HTTP requests returning 2xx/3xx over 5-min windows |
| Deployment Frequency | Number of successful CD pipeline runs per week |
| Deployment Success Rate | % of CD runs completing without rollback |
| Latency (p95) | p95 response time for `GET /hello` |

### SLOs (PoC Targets)

| SLO | Target | Window |
|-----|--------|--------|
| Availability | ≥ 95% | Rolling 24h |
| Deployment Success Rate | ≥ 90% | Rolling 7d |
| p95 Latency | < 500ms | Rolling 1h |
| Deployment Frequency | ≥ 1/day (when actively developing) | — |

> **Note:** These are PoC targets, intentionally relaxed vs production (99.9% availability). Revisit for production.

---

## 7. HPA / Scalability (Future)

**MVP:** 2 static replicas (no HPA)

**Future HPA design (post-PoC):**

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: helloworld
  namespace: helloworld
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: helloworld
  minReplicas: 2
  maxReplicas: 10
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 60
```

GKE Autopilot supports HPA natively — no additional configuration needed on cluster side.

---

## 8. Local Testing Architecture

### docker-compose.yml

```yaml
version: "3.9"
services:
  helloworld-service:
    build:
      context: .
      dockerfile: Dockerfile
    ports:
      - "8080:8080"
    environment:
      - SPRING_PROFILES_ACTIVE=local
    healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost:8080/actuator/health"]
      interval: 10s
      timeout: 5s
      retries: 3
      start_period: 30s
```

**Port mappings:**

| Local Port | Container Port | Purpose |
|-----------|---------------|---------|
| 8080 | 8080 | Spring Boot HTTP |

**Usage:**
```bash
docker-compose up --build
curl http://localhost:8080/hello
curl http://localhost:8080/actuator/health
```

---

## 9. End-to-End Data Flow

```
Developer
  │
  │  git push / PR to main
  ▼
GitHub
  │
  │  Triggers CI workflow (ci.yml)
  ▼
GitHub Actions Runner
  ├─ Checkout code
  ├─ Set up JDK 21 (Temurin)
  ├─ mvn verify (compile + unit tests)
  ├─ Authenticate to GCP (Workload Identity Federation — no long-lived keys)
  ├─ docker build -t us-central1-docker.pkg.dev/<project>/helloworld/helloworld-service:<sha>
  └─ docker push → Artifact Registry (us-central1)
                          │
                          │  CI workflow completes successfully on main
                          ▼
                   CD workflow triggered (workflow_run event)
                          │
                   GitHub Actions Runner
                     ├─ Authenticate to GCP (Workload Identity Federation)
                     ├─ gcloud container clusters get-credentials helloworld-cluster
                     ├─ envsubst IMAGE_TAG=<sha> into k8s manifests
                     ├─ kubectl apply -f k8s/ (namespace, deployment, service)
                     ├─ kubectl rollout status deployment/helloworld -n helloworld
                     └─ Rollout complete
                                │
                         GKE Autopilot (us-central1)
                           │
                           ├─ Pods scheduled across zones (us-central1-a/b/c)
                           ├─ Image pulled from Artifact Registry
                           ├─ Rolling update: new pods start, old pods terminate
                           ├─ Readiness probe gates traffic (readinessProbe → /actuator/health/readiness)
                           └─ LoadBalancer Service routes external traffic → Pods:8080
                                      │
                                      ▼
                              External Client
                              GET http://<lb-ip>/hello
                              → HTTP 200 "Hello, World!"
```

---

## 10. IAM Design Decisions

> **Relevant to Security Engineer**

### GitHub Actions → GCP Authentication

**Recommended:** Workload Identity Federation (WIF) — no long-lived JSON keys

```
GitHub Actions OIDC token
  └─ WIF Pool: github-actions-pool
       └─ WIF Provider: github-provider
            └─ Service Account: github-actions-sa@<project>.iam.gserviceaccount.com
                 ├─ roles/artifactregistry.writer   (push images)
                 └─ roles/container.developer        (get GKE credentials, kubectl apply)
```

**WIF attribute mapping:**
```
google.subject = assertion.sub
attribute.repository = assertion.repository
attribute.ref = assertion.ref
```

**WIF attribute condition (restrict to this repo only):**
```
attribute.repository == "<github-org>/<repo-name>"
```

### Fallback (if WIF not available): JSON Key Secret

- Store `GCP_SA_KEY` as GitHub Actions encrypted secret
- Rotate every 90 days
- Apply principle of least privilege (same two roles as above)
- **Flag to Security Engineer:** JSON keys are a security risk; WIF is strongly preferred

### Pod-level IAM

- No GCP API calls from running pods in MVP
- No Workload Identity binding required on the pod service account at this time
- If future pods need GCP API access: bind `roles/...` to the Kubernetes ServiceAccount via Workload Identity

---

## 11. Network Exposure Design

### MVP: LoadBalancer Service (public IP)

- Simple, requires no Ingress controller
- GKE Autopilot provisions a GCP L4 Network Load Balancer
- Public IP assigned — accessible from internet

**Security trade-off:** Public exposure is acceptable for PoC. For production:
- Replace LoadBalancer with `ClusterIP` + GKE Ingress (L7)
- Add Google Cloud Armor WAF rules
- Consider IAP (Identity-Aware Proxy) for authenticated access

### Firewall

- GKE Autopilot manages firewall rules automatically for LoadBalancer Services
- No manual firewall rule creation required

---

## 12. GitHub Actions Trigger Strategy Summary

| Event | Workflow | Action |
|-------|----------|--------|
| `push` to any branch | `ci.yml` | Build + test + Docker build (no push on non-main) |
| `push` to `main` | `ci.yml` | Build + test + Docker build + push to Artifact Registry |
| `pull_request` to `main` | `ci.yml` | Build + test (no Docker push) |
| `workflow_run` (CI success on `main`) | `cd.yml` | Deploy to GKE |

**Key design decision:** CD is decoupled from CI via `workflow_run` event. This ensures:
1. CD never runs if CI fails
2. CD only deploys from `main` (not feature branches)
3. CI and CD workflows are independently versioned and maintained

---

## 13. Summary of Key Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| GKE mode | Autopilot | Reduces ops overhead; enforces security defaults |
| Region | us-central1 | Most feature-complete GCP region; lowest latency to GCP APIs |
| GCP Auth | Workload Identity Federation | No long-lived keys; more secure |
| Image tag | Git commit SHA | Immutable, traceable, reproducible deployments |
| Health probes | `/actuator/health/liveness` + `/actuator/health/readiness` | Spring Boot Actuator native support |
| Service type | LoadBalancer | Simplest external access for PoC |
| Replicas | 2 | Zero-downtime rolling updates; minimal HA |
| CD trigger | `workflow_run` on CI success | Decouples CI and CD; prevents broken deploys |
| Observability | Actuator + Cloud Logging (stdout) | Zero-config on GKE; no extra agents needed |
