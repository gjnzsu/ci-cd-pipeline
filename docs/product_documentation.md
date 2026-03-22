# Product Documentation: CI/CD Pipeline MVP for Java Microservices on GCP GKE

**Version:** 1.0
**Date:** 2026-03-22
**Status:** MVP / Phase 1

---

## Table of Contents

1. [Overview](#overview)
2. [Personas](#personas)
3. [User Stories](#user-stories)
4. [PoC Evaluation Criteria — Acceptance Criteria](#poc-evaluation-criteria--acceptance-criteria)
5. [MVP Scope Boundaries](#mvp-scope-boundaries)
6. [Developer Workflow (End-to-End)](#developer-workflow-end-to-end)
7. [Local Testing Workflow](#local-testing-workflow)
8. [helloworld-service API Reference](#helloworld-service-api-reference)
9. [GitHub Actions Secrets and Variables](#github-actions-secrets-and-variables)
10. [GCP Prerequisites](#gcp-prerequisites)
11. [GCP One-Time Setup](#gcp-one-time-setup)
12. [Roadmap](#roadmap)

---

## Overview

This document defines the business requirements, acceptance criteria, API contract, and operational prerequisites for the **MVP CI/CD Pipeline** targeting Java microservices deployed to Google Kubernetes Engine (GKE). The Proof of Concept (PoC) service is a Spring Boot **helloworld-service**.

The goal of Phase 1 is to demonstrate an automated pipeline: a developer pushes code to GitHub, the pipeline builds a Docker image, runs tests, pushes the image to Google Artifact Registry, and deploys to a GKE cluster — with the service verifiable via a public endpoint.

---

## Personas

### Persona 1: Developer

| Field | Detail |
|---|---|
| **Name** | Developer |
| **Role** | Java/Spring Boot software engineer |
| **Environment** | Windows workstation with Docker Desktop |
| **Goal** | Push code and have it automatically built, tested, and deployed to GKE without manual intervention |
| **Pain Point** | Manual deployment steps are slow, error-prone, and block iteration speed |

### Persona 2: DevOps / Ops Engineer

| Field | Detail |
|---|---|
| **Name** | Ops Engineer |
| **Role** | Site Reliability / DevOps Engineer |
| **Environment** | GCP Console, kubectl, curl |
| **Goal** | Verify the deployed service is healthy and reachable via a public endpoint after each pipeline run |
| **Pain Point** | No standardized health-check mechanism or public URL to confirm successful deployments |

---

## User Stories

### US-001 — Automated Build, Test, and Deploy (Developer)

> **As a developer,**
> **I want to** push code to the main branch and have it automatically built, tested, and deployed to GKE,
> **So that** I can iterate quickly without performing manual build or deployment steps.

**Acceptance Criteria:**
- Given a code push to the `main` branch, the GitHub Actions workflow triggers automatically within 60 seconds.
- The pipeline compiles the Java application and runs all unit tests.
- If tests pass, a Docker image is built and pushed to Google Artifact Registry.
- The image is deployed to the GKE cluster via a Kubernetes rolling update.
- The pipeline completes end-to-end without manual intervention.
- Pipeline success/failure status is visible in the GitHub Actions UI.

---

### US-002 — Service Health Verification via Public Endpoint (Ops Engineer)

> **As an ops engineer,**
> **I want to** verify the helloworld-service is healthy on GKE via a public endpoint,
> **So that** I can confirm each deployment succeeded and the service is serving traffic correctly.

**Acceptance Criteria:**
- After a successful pipeline run, the service is reachable at a public IP or DNS name via HTTP.
- `GET /hello` returns HTTP 200 with `Content-Type: text/plain` and body `Hello, World!`.
- `GET /actuator/health` returns HTTP 200, confirming Kubernetes liveness and readiness probes are satisfied.
- No authentication is required to access the public endpoint (MVP scope).
- The public endpoint is deterministic and documented (LoadBalancer IP or equivalent).

---

### US-003 — GCP One-Time Environment Setup (Ops Engineer)

> **As an ops engineer,**
> **I want to** provision the GCP project, GKE cluster, and Artifact Registry in a documented, repeatable way,
> **So that** the CI/CD pipeline has a stable target environment from day one.

**Acceptance Criteria:**
- All required GCP APIs are enabled via `gcloud` CLI commands.
- A GKE Autopilot or Standard cluster is provisioned and accessible via `kubectl`.
- A Google Artifact Registry repository is created and the CI service account has push permissions.
- All setup steps are documented and executable by any team member with GCP Owner/Editor access.

---

## PoC Evaluation Criteria — Acceptance Criteria

The PoC is evaluated against four criteria. Each criterion has explicit pass/fail test conditions.

---

### AC-001 — Automated Pipeline Trigger on Git Push

**Criterion:** A push to `main` automatically triggers the CI/CD pipeline.

| | Detail |
|---|---|
| **Pass Condition** | Within 60 seconds of `git push origin main`, a GitHub Actions workflow run is visible in the repository's Actions tab with status `in_progress` or `success`. |
| **Fail Condition** | No workflow run appears after 5 minutes, or the workflow must be triggered manually. |
| **Test Method** | Make a trivial code change (e.g., update a comment), push to `main`, observe GitHub Actions UI. |

---

### AC-002 — Docker Image Built and Pushed to Artifact Registry

**Criterion:** The pipeline produces a Docker image tagged with the Git SHA and pushes it to Google Artifact Registry.

| | Detail |
|---|---|
| **Pass Condition** | After pipeline completion, the image `<region>-docker.pkg.dev/<project>/<repo>/helloworld-service:<git-sha>` exists and is pullable. |
| **Fail Condition** | Image is absent from Artifact Registry, or the image tag does not correspond to the triggering commit SHA. |
| **Test Method** | Run `gcloud artifacts docker images list <registry-path>` and verify the expected tag is present. |

---

### AC-003 — Service Deployed and Running on GKE

**Criterion:** The new image is deployed to GKE and all pods are running with zero crash loops.

| | Detail |
|---|---|
| **Pass Condition** | `kubectl get pods -n <namespace>` shows all helloworld-service pods in `Running` state with `READY 1/1`. No `CrashLoopBackOff` or `Error` states present. |
| **Fail Condition** | Any pod is in `CrashLoopBackOff`, `Pending` (resource issue), or `Error` state after 5 minutes post-deployment. |
| **Test Method** | Run `kubectl rollout status deployment/helloworld-service -n <namespace>` — must exit 0. |

---

### AC-004 — Public Endpoint Returns Correct Response

**Criterion:** The deployed service responds correctly to HTTP requests via a public GKE LoadBalancer endpoint.

| | Detail |
|---|---|
| **Pass Condition** | `curl http://<EXTERNAL_IP>/hello` returns HTTP 200 with `Content-Type: text/plain` and body `Hello, World!`. |
| **Fail Condition** | Connection refused, HTTP 5xx, timeout, or response body is not `Hello, World!`. |
| **Test Method** | After pipeline completes, retrieve the LoadBalancer IP with `kubectl get svc -n <namespace>`, then run the curl command above. |

---

## MVP Scope Boundaries

### In Scope

| # | Item |
|---|---|
| 1 | Single Spring Boot microservice: `helloworld-service` |
| 2 | GitHub repository as source of truth |
| 3 | GitHub Actions CI/CD pipeline (build, test, push, deploy) |
| 4 | Docker image build using `Dockerfile` in the repository |
| 5 | Google Artifact Registry for image storage |
| 6 | GKE cluster (Autopilot or Standard) as deployment target |
| 7 | Kubernetes Deployment and Service manifests (plain YAML) |
| 8 | Public HTTP endpoint via GKE LoadBalancer |
| 9 | Spring Boot Actuator health endpoints for Kubernetes probes |
| 10 | Local development and testing via Docker Desktop + docker compose |
| 11 | GitHub Actions secrets for GCP credentials and configuration |

### Out of Scope (Phase 1 MVP)

| # | Item | Rationale |
|---|---|---|
| 1 | TLS / HTTPS | Requires certificate management; not needed for PoC |
| 2 | Authentication / Authorization | No auth on endpoints for simplicity |
| 3 | Custom domain / DNS | LoadBalancer IP is sufficient for PoC verification |
| 4 | Multi-environment (staging, prod) | Single environment reduces complexity |
| 5 | GitOps (Argo CD, Flux) | Direct `kubectl apply` is sufficient for MVP |
| 6 | Helm charts | Plain Kubernetes YAML is sufficient for MVP |
| 7 | Secrets management (Vault, GCP Secret Manager) | GitHub Actions secrets used directly |
| 8 | Monitoring / alerting (Prometheus, Grafana) | Out of scope for PoC |
| 9 | Horizontal Pod Autoscaler | Not needed for PoC load |
| 10 | Multi-region / HA | Single-region, single-zone for MVP |
| 11 | Database or persistent storage | Stateless hello-world service only |

---

## Developer Workflow (End-to-End)

```
┌─────────────────────────────────────────────────────────────────────┐
│                      DEVELOPER WORKFLOW                             │
├─────────────┬──────────────┬──────────────┬─────────────────────────┤
│  Local Dev  │   Git Push   │  CI (Build)  │    CD (Deploy)          │
├─────────────┼──────────────┼──────────────┼─────────────────────────┤
│             │              │              │                         │
│ 1. Edit     │ 4. git push  │ 5. Checkout  │ 9.  kubectl apply       │
│    source   │    origin    │    code      │     (Deployment YAML)   │
│    code     │    main      │              │                         │
│             │              │ 6. mvn test  │ 10. GKE rolling update  │
│ 2. Run      │              │    (unit     │     (zero-downtime)     │
│    locally: │              │    tests)    │                         │
│    docker   │              │              │ 11. Verify pods:        │
│    compose  │              │ 7. docker    │     kubectl get pods    │
│    up       │              │    build     │                         │
│             │              │              │                         │
│ 3. curl     │              │ 8. docker    │                         │
│    localhost│              │    push →    │                         │
│    :8080/   │              │    Artifact  │                         │
│    hello    │              │    Registry  │                         │
└─────────────┴──────────────┴──────────────┴─────────────────────────┘
                                                         │
                                                         ▼
                                              12. Verify endpoint:
                                              curl http://<EXTERNAL_IP>/hello
                                              → 200 {message, service, version}
```

### Step-by-Step

| Step | Actor | Action | Expected Result |
|---|---|---|---|
| 1 | Developer | Edit Java source in IDE | Code changes saved locally |
| 2 | Developer | `docker compose up` | Service starts on localhost:8080 |
| 3 | Developer | `curl localhost:8080/hello` | HTTP 200, body: `Hello, World!` |
| 4 | Developer | `git push origin main` | GitHub receives the push |
| 5 | GitHub Actions | Checkout repository | Source code available in CI runner |
| 6 | GitHub Actions | `mvn test` (or `./mvnw test`) | All unit tests pass |
| 7 | GitHub Actions | `docker build -t <image>:<sha> .` | Docker image built |
| 8 | GitHub Actions | `docker push` to Artifact Registry | Image stored in GAR |
| 9 | GitHub Actions | `kubectl apply -f k8s/` | Kubernetes manifests applied |
| 10 | GKE | Rolling update of Deployment | New pods start, old pods terminate |
| 11 | Ops Engineer | `kubectl get pods -n <namespace>` | All pods `Running 1/1` |
| 12 | Ops Engineer | `curl http://<EXTERNAL_IP>/hello` | HTTP 200, body: `Hello, World!` |

---

## Local Testing Workflow

### Prerequisites

- Windows workstation with Docker Desktop installed and running
- `docker compose` available (bundled with Docker Desktop)
- `curl` available (Windows 10+ built-in, or Git Bash)

### Steps

```bash
# 1. Start the service locally
docker compose up

# 2. Verify the hello endpoint
curl localhost:8080/hello
# Expected: HTTP 200
# Body: Hello, World!

# 3. Verify the root status endpoint
curl localhost:8080/
# Expected: HTTP 200
# Body: {"status":"UP"}

# 4. Verify actuator health
curl localhost:8080/actuator/health
# Expected: HTTP 200

# 5. Stop the service
docker compose down
```

---

## helloworld-service API Reference

Base URL (local): `http://localhost:8080`
Base URL (GKE): `http://<EXTERNAL_IP>`

---

### GET /hello

Primary business endpoint. Used as the acceptance test proxy for pipeline validation.

**Request:**
```
GET /hello
```

**Response:**

```
HTTP/1.1 200 OK
Content-Type: text/plain

Hello, World!
```

**Error Conditions:** None expected. Any non-200 response indicates a deployment failure.

---

### GET /

Root status endpoint.

**Request:**
```
GET /
```

**Response:**

```json
HTTP/1.1 200 OK
Content-Type: application/json

{
  "status": "UP"
}
```

---

### GET /actuator/health

Spring Boot Actuator aggregate health endpoint. Used by Kubernetes probes.

**Request:**
```
GET /actuator/health
```

**Response:**
```json
HTTP/1.1 200 OK

{"status":"UP"}
```

---

### GET /actuator/health/liveness

Kubernetes liveness probe endpoint. Returns UP if the application process is alive.

**Request:**
```
GET /actuator/health/liveness
```

**Response:**
```json
HTTP/1.1 200 OK

{"status":"UP"}
```

**K8s Configuration:**
```yaml
livenessProbe:
  httpGet:
    path: /actuator/health/liveness
    port: 8080
  initialDelaySeconds: 30
  periodSeconds: 10
```

---

### GET /actuator/health/readiness

Kubernetes readiness probe endpoint. Returns UP when the application is ready to serve traffic.

**Request:**
```
GET /actuator/health/readiness
```

**Response:**
```json
HTTP/1.1 200 OK

{"status":"UP"}
```

**K8s Configuration:**
```yaml
readinessProbe:
  httpGet:
    path: /actuator/health/readiness
    port: 8080
  initialDelaySeconds: 15
  periodSeconds: 5
```

---

## GitHub Actions Secrets and Variables

All secrets are configured in the GitHub repository under **Settings > Secrets and variables > Actions**.

### Required Secrets

| Secret Name | Description | Why Required |
|---|---|---|
| `GCP_PROJECT_ID` | GCP project ID (e.g., `my-project-123`) | Used to construct Artifact Registry image paths and target the correct GCP project |
| `GCP_SA_KEY` | Base64-encoded JSON key for the GitHub Actions GCP service account | Authenticates `gcloud` and `docker` commands in CI/CD against GCP APIs |
| `GKE_CLUSTER_NAME` | Name of the GKE cluster (e.g., `ci-cd-cluster`) | Used by `gcloud container clusters get-credentials` to configure `kubectl` |
| `GKE_CLUSTER_ZONE` | GCP zone of the cluster (e.g., `us-central1-a`) | Required by `get-credentials` to locate the cluster |
| `GAR_LOCATION` | Artifact Registry region (e.g., `us-central1`) | Constructs the registry URL: `<GAR_LOCATION>-docker.pkg.dev` |
| `GAR_REPOSITORY` | Artifact Registry repository name (e.g., `ci-cd-images`) | Constructs the full image path |

### Optional Variables (non-secret)

| Variable Name | Description | Default |
|---|---|---|
| `K8S_NAMESPACE` | Kubernetes namespace for deployment | `default` |
| `IMAGE_NAME` | Docker image name | `helloworld-service` |

### Secret Security Notes

- `GCP_SA_KEY` is a long-lived credential. Rotate every 90 days or migrate to Workload Identity Federation in Phase 2.
- Never log or echo secret values in workflow steps.
- The service account must have minimum required roles only (see GCP Prerequisites).

---

## GCP Prerequisites

### Required GCP APIs

| API | Service Name | Purpose |
|---|---|---|
| Kubernetes Engine API | `container.googleapis.com` | Create and manage GKE clusters |
| Artifact Registry API | `artifactregistry.googleapis.com` | Store and serve Docker images |
| Cloud Resource Manager API | `cloudresourcemanager.googleapis.com` | Project-level IAM operations |
| IAM API | `iam.googleapis.com` | Create and manage service accounts |
| Container File System API | `containerfilesystem.googleapis.com` | Streaming image pulls on GKE (recommended) |

### Required IAM Roles for GitHub Actions Service Account

| Role | Role ID | Purpose |
|---|---|---|
| Artifact Registry Writer | `roles/artifactregistry.writer` | Push Docker images to GAR |
| Kubernetes Engine Developer | `roles/container.developer` | Deploy workloads to GKE |

> **Note:** Do not grant `roles/owner` or `roles/editor`. Follow least-privilege.

### GCP Resource Summary

| Resource | Type | Notes |
|---|---|---|
| GCP Project | Project | Must have billing enabled |
| GKE Cluster | Autopilot or Standard | Single-zone, `us-central1-a` recommended |
| Artifact Registry repo | Docker format | Same region as GKE |
| Service Account | IAM | Dedicated account for GitHub Actions only |

---

## GCP One-Time Setup

### User Story

> **As an ops engineer,**
> **I want to** run a documented set of `gcloud` commands once,
> **So that** the GCP environment is ready for the CI/CD pipeline to deploy to.

### Setup Steps

```bash
# Set variables
export PROJECT_ID="your-gcp-project-id"
export REGION="us-central1"
export ZONE="us-central1-a"
export CLUSTER_NAME="ci-cd-cluster"
export GAR_REPO="ci-cd-images"
export SA_NAME="github-actions-sa"

gcloud config set project $PROJECT_ID

# Enable required APIs
gcloud services enable \
  container.googleapis.com \
  artifactregistry.googleapis.com \
  cloudresourcemanager.googleapis.com \
  iam.googleapis.com \
  containerfilesystem.googleapis.com

# Create Artifact Registry repository
gcloud artifacts repositories create $GAR_REPO \
  --repository-format=docker \
  --location=$REGION \
  --description="CI/CD pipeline Docker images"

# Create GKE Autopilot cluster
gcloud container clusters create-auto $CLUSTER_NAME \
  --location=$ZONE

# Verify kubectl access
gcloud container clusters get-credentials $CLUSTER_NAME \
  --zone=$ZONE \
  --project=$PROJECT_ID
kubectl get nodes

# Create GitHub Actions service account
gcloud iam service-accounts create $SA_NAME \
  --description="GitHub Actions CI/CD service account" \
  --display-name="GitHub Actions SA"

# Grant Artifact Registry Writer
gcloud projects add-iam-policy-binding $PROJECT_ID \
  --member="serviceAccount:${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com" \
  --role="roles/artifactregistry.writer"

# Grant Kubernetes Engine Developer
gcloud projects add-iam-policy-binding $PROJECT_ID \
  --member="serviceAccount:${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com" \
  --role="roles/container.developer"

# Create and download JSON key
gcloud iam service-accounts keys create github-actions-key.json \
  --iam-account="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

# Base64-encode for GitHub Secret GCP_SA_KEY
base64 -w 0 github-actions-key.json

# Delete local key file immediately — do NOT commit it
rm github-actions-key.json
```

> **Security:** The `github-actions-key.json` file contains a private key. Delete it immediately after copying the base64 output into the GitHub Secret `GCP_SA_KEY`. Never commit it to the repository.

---

## Roadmap

### Phase 1 — This MVP (Current)

| Item | Status |
|---|---|
| Spring Boot helloworld-service with `/hello` endpoint | In scope |
| Multi-stage Dockerfile | In scope |
| docker compose for local testing on Windows | In scope |
| GitHub Actions CI workflow (build + test) | In scope |
| GitHub Actions CD workflow (push image + deploy to GKE) | In scope |
| Kubernetes Deployment + Service manifests (plain YAML) | In scope |
| GKE Autopilot cluster | In scope |
| Google Artifact Registry | In scope |
| Public LoadBalancer endpoint verification | In scope |

### Phase 2 — Recommended Improvements

| # | Improvement | Business Value |
|---|---|---|
| 1 | **Workload Identity Federation** | Eliminates long-lived JSON service account keys; removes the primary credential-leak risk |
| 2 | **Staging environment** | Separate staging namespace or cluster enables pre-production validation before production deployments |
| 3 | **Helm charts** | Parameterized, reusable Kubernetes manifests replace error-prone raw YAML duplication |
| 4 | **Monitoring and alerting** | Google Cloud Monitoring or Prometheus/Grafana provides real-time service health visibility and SLO tracking |
| 5 | **TLS / HTTPS** | GKE Ingress with managed certificate secures public endpoints |
| 6 | **GitOps (Argo CD or Flux)** | Declarative, auditable deployments driven by Git state; replaces imperative `kubectl apply` |
| 7 | **Multi-service support** | Extend pipeline to support additional Java microservices beyond helloworld-service |
| 8 | **Image vulnerability scanning** | Trivy or GCP Container Analysis integrated into CI blocks builds with critical CVEs |
| 9 | **Custom domain** | Maps a stable DNS name to the LoadBalancer IP for human-readable, bookmark-able endpoints |
| 10 | **Horizontal Pod Autoscaler** | Auto-scales pods on CPU/memory metrics for production readiness |

---

*End of Document*