# CI/CD Pipeline Project — Team Context Document

> **Generated:** 2026-03-22
> **Audience:** All specialist agents (SRE/Architect, Security Engineer, Business Analyst, DevOps Engineer, QA Expert)
> **Purpose:** Single source of truth so no agent needs to read source files to understand the project.

---

## 1. Project Overview

### Purpose
Build an MVP CI/CD pipeline that automatically builds, containerizes, and deploys Java microservices to Google Kubernetes Engine (GKE) on GCP. A "Hello World" Spring Boot microservice serves as the PoC to validate the full pipeline end-to-end.

### Tech Stack

| Layer | Technology | Version / Notes |
|---|---|---|
| Language | Java | 21 (LTS) |
| Framework | Spring Boot | 3.x |
| Build Tool | Maven | 3.9+ (multi-module capable) |
| Containerization | Docker | Multi-stage Dockerfile |
| Local Runtime | Docker Desktop | Windows host |
| CI/CD | GitHub Actions | Workflows in `.github/workflows/` |
| Container Registry | GCP Artifact Registry | Replaces legacy Container Registry |
| Orchestration | GKE (Google Kubernetes Engine) | Autopilot or Standard cluster |
| Deploy Tool | kubectl | Applied via GitHub Actions |
| IaC (optional/future) | Terraform or gcloud CLI | Not required for MVP |

---

## 2. Current Repository State

### What Exists
```
c:/SourceCode/ci-cd-pipeline/
├── .claude/
│   └── settings.local.json   # Claude Code IDE settings (ignore)
├── .git/                      # Fresh git repo, zero commits
└── docs/
    └── team_context.md        # THIS FILE
```

### What Is Missing (Everything)
The repository has no source code, no CI/CD workflows, no Dockerfiles, no Kubernetes manifests, and no configuration files. The **entire project must be built from scratch**.

---

## 3. PoC Evaluation Criteria

All four criteria must be satisfied for the PoC to be considered complete:

| # | Criterion | How It Is Met |
|---|---|---|
| 1 | Build and deploy Docker image for Windows local env testing | Multi-stage Dockerfile + `docker build` / `docker run` runnable on Windows Docker Desktop |
| 2 | First target cloud environment is GCP (GKE) | GitHub Actions CD workflow pushes image to Artifact Registry, then deploys to GKE via `kubectl` |
| 3 | Target microservices are Java microservices | Spring Boot 3 / Java 21 application packaged as a JAR inside a Docker image |
| 4 | Create a Hello World microservice for testing | `hello-world-service` Spring Boot app with a `/hello` GET endpoint returning a plain-text greeting |

---

## 4. What Needs to Be Built (Full List)

### 4.1 Hello World Microservice
- `hello-world-service/pom.xml` — Maven project descriptor (Spring Boot 3, Java 21)
- `hello-world-service/src/main/java/.../HelloWorldApplication.java` — Spring Boot entry point
- `hello-world-service/src/main/java/.../HelloController.java` — REST controller, `GET /hello`
- `hello-world-service/src/main/resources/application.properties` — app config (port 8080)
- `hello-world-service/src/test/java/.../HelloControllerTest.java` — unit/integration test

### 4.2 Docker
- `hello-world-service/Dockerfile` — multi-stage build (Maven build stage → JRE runtime stage)

### 4.3 Kubernetes Manifests
- `k8s/hello-world-deployment.yaml` — Deployment (1 replica for MVP)
- `k8s/hello-world-service.yaml` — Service (LoadBalancer or ClusterIP + Ingress)

### 4.4 GitHub Actions Workflows
- `.github/workflows/ci.yml` — CI: triggered on push/PR, runs Maven build + tests, builds Docker image, pushes to Artifact Registry
- `.github/workflows/cd.yml` — CD: triggered on CI success on `main`, authenticates to GKE, applies k8s manifests via `kubectl`

### 4.5 Root Project Files
- `pom.xml` (root, optional) — parent Maven POM if multi-module structure is used
- `.gitignore` — ignore `target/`, `.env`, credentials
- `README.md` — project overview and local dev setup instructions

### 4.6 GCP Configuration (manual/IaC, outside repo)
- GCP Project with billing enabled
- Artifact Registry repository created (`docker` format)
- GKE cluster created (Autopilot recommended for MVP)
- GitHub Actions service account with roles: `roles/artifactregistry.writer`, `roles/container.developer`
- Workload Identity Federation or JSON key stored as GitHub Actions secret

---

## 5. Proposed Directory Structure

```
c:/SourceCode/ci-cd-pipeline/
├── .github/
│   └── workflows/
│       ├── ci.yml                          # CI workflow
│       └── cd.yml                          # CD workflow
├── hello-world-service/
│   ├── Dockerfile                          # Multi-stage Docker build
│   ├── pom.xml                             # Maven build descriptor
│   └── src/
│       ├── main/
│       │   ├── java/
│       │   │   └── com/example/helloworld/
│       │   │       ├── HelloWorldApplication.java
│       │   │       └── HelloController.java
│       │   └── resources/
│       │       └── application.properties
│       └── test/
│           └── java/
│               └── com/example/helloworld/
│                   └── HelloControllerTest.java
├── k8s/
│   ├── hello-world-deployment.yaml         # K8s Deployment manifest
│   └── hello-world-service.yaml            # K8s Service manifest
├── docs/
│   └── team_context.md                     # This document
├── .gitignore
└── README.md
```

---

## 6. Component Interactions

### CI/CD Flow (end-to-end)

```
Developer pushes to GitHub (main or PR branch)
         │
         ▼
  GitHub Actions: ci.yml
  ├─ Checkout code
  ├─ Set up Java 21 + Maven
  ├─ mvn verify  (compile + unit tests)
  ├─ Authenticate to GCP (Workload Identity or service account key)
  ├─ docker build -t <REGION>-docker.pkg.dev/<PROJECT>/<REPO>/hello-world:<SHA> .
  └─ docker push → GCP Artifact Registry
         │
         │  (only on push to main, after CI passes)
         ▼
  GitHub Actions: cd.yml
  ├─ Authenticate to GKE (gcloud container clusters get-credentials)
  ├─ kubectl apply -f k8s/hello-world-deployment.yaml
  └─ kubectl apply -f k8s/hello-world-service.yaml
         │
         ▼
  GKE pulls image from Artifact Registry
  └─ Pod runs hello-world-service container
         │
         ▼
  External LoadBalancer IP → GET /hello → "Hello, World!"
```

### Local Windows Testing Flow

```
Windows Developer Machine (Docker Desktop installed)
  ├─ docker build -t hello-world:local ./hello-world-service/
  ├─ docker run -p 8080:8080 hello-world:local
  └─ curl http://localhost:8080/hello  →  "Hello, World!"
```

---

## 7. Key Constraints & Decisions

### Windows Local Testing
- Developers run Docker Desktop on Windows.
- The Dockerfile must use Linux base images (standard for JVM workloads on GKE).
- Docker Desktop transparently runs Linux containers on Windows via WSL2 or Hyper-V — no special changes needed to the Dockerfile.
- Local test command: `docker build` then `docker run -p 8080:8080`.

### Multi-Stage Dockerfile
- **Stage 1 (build):** Uses `maven:3.9-eclipse-temurin-21` to compile and package the JAR. This avoids needing Maven/JDK installed on the host.
- **Stage 2 (runtime):** Uses `eclipse-temurin:21-jre-alpine` (small, secure) to run the JAR. Only the JRE and the fat JAR are included.
- Result: a small, production-ready image (~200–300 MB) with no build tools.

### GitHub Actions for CI/CD
- CI triggers on: `push` to any branch, `pull_request` to `main`.
- CD triggers on: successful CI run on the `main` branch only.
- Secrets required in GitHub repository settings:
  - `GCP_PROJECT_ID`
  - `GCP_REGION` (e.g., `us-central1`)
  - `GKE_CLUSTER_NAME`
  - `GCP_SA_KEY` (JSON key) **OR** Workload Identity configuration
  - `ARTIFACT_REGISTRY_REPO` (e.g., `ci-cd-pipeline`)

### GCP Artifact Registry
- Docker images are stored in Artifact Registry (not the deprecated Container Registry).
- Image naming convention: `<REGION>-docker.pkg.dev/<PROJECT_ID>/<REPO_NAME>/hello-world:<GIT_SHA>`
- The `latest` tag is also pushed for convenience.

### GKE Deployment
- Kubernetes manifests use the full image path including SHA tag for reproducibility.
- The Deployment spec sets `imagePullPolicy: Always` for MVP (ensures latest image is pulled).
- Resource requests/limits should be set conservatively for MVP (e.g., 256Mi memory, 0.25 CPU).
- Liveness and readiness probes point to Spring Boot Actuator's `/actuator/health` endpoint (requires `spring-boot-starter-actuator` dependency).

---

## 8. Specialist Agent Guidance

### SRE / Architect
- Design the GKE cluster (Autopilot vs Standard), namespace strategy, resource quotas.
- Define liveness/readiness probe config for the K8s Deployment.
- Decide on LoadBalancer vs Ingress for external access.
- Consider GKE Autopilot for MVP to reduce node management overhead.

### Security Engineer
- Define IAM roles for the GitHub Actions service account (least privilege).
- Recommend Workload Identity Federation over long-lived JSON keys.
- Ensure Dockerfile does not run as root (add `USER` directive in runtime stage).
- Scan Docker image for CVEs (e.g., Trivy step in CI workflow).
- Ensure `.gitignore` excludes any credential files.

### Business Analyst
- The Hello World endpoint (`GET /hello`) is the acceptance test proxy for pipeline validation.
- Success = external HTTP request to the GKE LoadBalancer IP returns HTTP 200 with body `Hello, World!`.
- Pipeline must complete within a reasonable time (target: under 10 minutes from push to deployed).
- MVP scope: single microservice, single environment (GCP), no staging/prod split yet.

### DevOps Engineer
- Implement `.github/workflows/ci.yml` and `.github/workflows/cd.yml`.
- Write the multi-stage `Dockerfile` for `hello-world-service`.
- Write K8s manifests in `k8s/`.
- Configure GitHub repository secrets.
- Validate local Docker build works on Windows Docker Desktop.

### QA Expert
- Write `HelloControllerTest.java` using Spring Boot Test (`@WebMvcTest` or `@SpringBootTest`).
- Verify `GET /hello` returns HTTP 200 and body `Hello, World!`.
- CI must fail (block merge) if tests fail.
- Add a smoke test step in the CD workflow: after `kubectl apply`, `curl` the LoadBalancer IP to confirm liveness.

---

## 9. Open Questions / Assumptions

| # | Question / Assumption | Default for MVP |
|---|---|---|
| 1 | GCP region? | `us-central1` |
| 2 | GKE cluster type? | Autopilot (simpler for MVP) |
| 3 | Authentication method for GitHub Actions → GCP? | Service account JSON key (simplest MVP); migrate to Workload Identity later |
| 4 | External access method? | LoadBalancer Service (simplest); Ingress optional |
| 5 | Image tag strategy? | `<git-sha>` + `latest` |
| 6 | Spring Boot Actuator included? | Yes — required for K8s health probes |
| 7 | Multi-module Maven? | Single module for MVP; root