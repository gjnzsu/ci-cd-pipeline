# CI/CD Pipeline — Hello World Spring Boot on GCP GKE

MVP CI/CD pipeline that builds, containerizes, and deploys a Java Spring Boot microservice
to Google Kubernetes Engine (GKE) using GitHub Actions and GCP Artifact Registry.

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│  Developer                                                       │
│   git push → GitHub (main branch)                               │
└─────────────────────┬───────────────────────────────────────────┘
                      │ triggers
                      ▼
┌─────────────────────────────────────────────────────────────────┐
│  GitHub Actions — CI Workflow (ci.yml)                          │
│  1. Checkout code                                               │
│  2. Set up JDK 21 (Temurin)                                     │
│  3. mvn verify (build + unit tests)                             │
│  4. docker build (multi-stage)                                  │
│  5. docker push → Artifact Registry (:sha + :latest)           │
└─────────────────────┬───────────────────────────────────────────┘
                      │ on success, triggers
                      ▼
┌─────────────────────────────────────────────────────────────────┐
│  GitHub Actions — CD Workflow (cd.yml)                          │
│  1. kubectl apply namespace                                     │
│  2. Replace IMAGE_PLACEHOLDER with :sha image                   │
│  3. kubectl apply deployment + service                          │
│  4. kubectl rollout status (120s timeout)                       │
│  5. Print LoadBalancer external IP                              │
└─────────────────────┬───────────────────────────────────────────┘
                      │ deploys to
                      ▼
┌─────────────────────────────────────────────────────────────────┐
│  GCP — us-central1                                              │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │  Artifact Registry                                      │   │
│  │  us-central1-docker.pkg.dev/<PROJECT>/helloworld/       │   │
│  └─────────────────────────────────────────────────────────┘   │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │  GKE Autopilot — helloworld-cluster                     │   │
│  │  Namespace: helloworld                                  │   │
│  │  Deployment: helloworld-service (2 replicas)            │   │
│  │  Service: LoadBalancer :80 → :8080                      │   │
│  └─────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

---

## Prerequisites

| Tool | Version | Notes |
|------|---------|-------|
| Java | 21 (Temurin) | Local development only |
| Maven | 3.9+ | Local development only |
| Docker Desktop | Latest | Windows host |
| gcloud CLI | Latest | For GCP setup script |
| kubectl | Latest | Bundled with gcloud |
| GitHub account | — | Repository with Actions enabled |
| GCP project | — | Billing enabled |

---

## Local Testing

### Option 1: Docker Compose (recommended)

```bash
# Build and start the service
docker compose up --build

# Test the endpoint
curl http://localhost:8080/hello

# Expected response:
# {"message":"Hello, World!","service":"helloworld-service","version":"1.0.0"}

# Check health
curl http://localhost:8080/actuator/health

# Tear down
docker compose down
```

### Option 2: Maven directly

```bash
cd helloworld-service
mvn spring-boot:run
curl http://localhost:8080/hello
```

### Run unit tests

```bash
cd helloworld-service
mvn verify
```

---

## GCP Setup

### 1. Run the setup script

```bash
export PROJECT_ID=your-gcp-project-id
bash scripts/setup-gcp.sh
```

The script will:
- Enable required GCP APIs
- Create an Artifact Registry Docker repository
- Create a GKE Autopilot cluster (`helloworld-cluster` in `us-central1`)
- Create a least-privilege Service Account
- Print base64-encoded credentials for GitHub Secrets

### 2. Configure GitHub Secrets

Navigate to your GitHub repository → **Settings** → **Secrets and variables** → **Actions**, and add:

| Secret Name | Value | Description |
|-------------|-------|-------------|
| `GCP_SA_KEY` | Base64-encoded SA JSON key (from script output) | GCP authentication for GitHub Actions |
| `GCP_PROJECT_ID` | Your GCP project ID | Used to construct image paths |

> **Security note:** The SA JSON key is an MVP trade-off. Migrate to
> [Workload Identity Federation](https://github.com/google-github-actions/auth#workload-identity-federation)
> before any production deployment.

---

## CI/CD Flow

```
git push origin main
  └─► CI workflow (ci.yml)
        ├─ mvn verify          ← fails fast if tests break
        ├─ docker build
        └─ docker push :sha + :latest
              └─► CD workflow (cd.yml)  [triggers on CI success only]
                    ├─ kubectl apply namespace
                    ├─ kubectl apply deployment (image = :sha)
                    ├─ kubectl apply service
                    └─ rollout status + print IP
```

- Pull requests run build + tests only (no Docker push, no deploy).
- CD only triggers when CI succeeds on `main` — broken builds never deploy.
- Images are tagged with the Git commit SHA for full traceability and safe rollback.

---

## Verify on GKE

```bash
# Get cluster credentials
gcloud container clusters get-credentials helloworld-cluster \
  --region us-central1 --project YOUR_PROJECT_ID

# Check pods
kubectl get pods -n helloworld

# Get external IP
kubectl get service helloworld-service -n helloworld

# Test the deployed service (replace with your external IP)
curl http://EXTERNAL_IP/hello
curl http://EXTERNAL_IP/actuator/health/liveness
curl http://EXTERNAL_IP/actuator/health/readiness
```

---

## Endpoint Reference

| Endpoint | Method | Description | Expected Response |
|----------|--------|-------------|-------------------|
| `/hello` | GET | Hello World response | `{"message":"Hello, World!","service":"helloworld-service","version":"1.0.0"}` |
| `/` | GET | Root health check | `{"status":"UP"}` |
| `/actuator/health` | GET | Full health status | `{"status":"UP","components":{...}}` |
| `/actuator/health/liveness` | GET | K8s liveness probe | `{"status":"UP"}` |
| `/actuator/health/readiness` | GET | K8s readiness probe | `{"status":"UP"}` |

> Only `/actuator/health` (and sub-paths) are exposed. All other actuator
> endpoints (`/actuator/env`, `/actuator/beans`, etc.) are disabled.

---

## Troubleshooting

### Docker build fails locally

```bash
# Ensure Docker Desktop is running, then:
docker build -t helloworld-service:local ./helloworld-service
docker run -p 8080:8080 helloworld-service:local
```

### CI workflow fails at GCP auth step

- Verify `GCP_SA_KEY` and `GCP_PROJECT_ID` secrets are set in GitHub.
- Ensure the SA key is base64-encoded (the setup script does this automatically).
- Check the SA has `roles/artifactregistry.writer` and `roles/container.developer`.

### CD workflow: rollout timeout

```bash
# Check pod status
kubectl get pods -n helloworld
kubectl describe pod <pod-name> -n helloworld

# Check deployment events
kubectl describe deployment helloworld-service -n helloworld

# Check image pull errors
kubectl get events -n helloworld --sort-by=.lastTimestamp
```

### External IP stuck in `<pending>`

GKE Autopilot LoadBalancer provisioning can take 2-5 minutes. Wait and re-run:

```bash
kubectl get service helloworld-service -n helloworld --watch
```

### Port conflict on localhost:8080

```bash
# Find and stop the conflicting process, or use a different port:
docker compose up --build -e SERVER_PORT=9090
curl http://localhost:9090/hello
```
### My test case
# 1. Test the docker service deployment
# 2. Test the git commit how to trigger the CI process!
# 3. Test the GCP setup
# 4. Test the github action to trigger entire CI-CD process