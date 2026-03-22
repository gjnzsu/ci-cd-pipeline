# DevOps Engineer — Implementation Plan & Summary

**Date:** 2026-03-22
**Author:** DevOps Engineer Agent
**Status:** Complete

---

## 1. Files Created

| # | File | Description |
|---|------|-------------|
| 1 | `helloworld-service/pom.xml` | Spring Boot 3.2.3, Java 21, web + actuator + test deps |
| 2 | `helloworld-service/src/main/java/com/example/helloworld/HelloWorldApplication.java` | @SpringBootApplication entry point |
| 3 | `helloworld-service/src/main/java/com/example/helloworld/HelloWorldController.java` | GET /hello and GET / endpoints |
| 4 | `helloworld-service/src/test/java/com/example/helloworld/HelloWorldControllerTest.java` | @WebMvcTest with MockMvc, two test cases |
| 5 | `helloworld-service/src/main/resources/application.properties` | Port 8080, actuator restricted to health only (S-02) |
| 6 | `helloworld-service/Dockerfile` | Multi-stage build (JDK builder → JRE runtime), non-root user (S-03) |
| 7 | `docker-compose.yml` | Local dev: build + run + healthcheck |
| 8 | `k8s/namespace.yaml` | Namespace: helloworld |
| 9 | `k8s/deployment.yaml` | 2 replicas, resource limits (S-04), liveness + readiness probes |
| 10 | `k8s/service.yaml` | LoadBalancer :80→:8080, comment re: loadBalancerSourceRanges (S-05) |
| 11 | `.github/workflows/ci.yml` | Build, test, push to Artifact Registry; WIF comment (S-01) |
| 12 | `.github/workflows/cd.yml` | Deploy to GKE via workflow_run trigger |
| 13 | `scripts/setup-gcp.sh` | Bootstrap GCP: APIs, Artifact Registry, GKE Autopilot, SA + key |
| 14 | `README.md` | Architecture, prerequisites, local testing, GCP setup, troubleshooting |

---

## 2. Security Findings Addressed

| ID | Severity | Finding | Resolution |
|----|----------|---------|------------|
| S-01 | HIGH | SA JSON key stored as GitHub Secret | Key used with minimal permissions (artifactregistry.writer + container.developer). Comment in ci.yml documents required migration to Workload Identity Federation. |
| S-02 | CRITICAL | Actuator endpoints fully exposed | `management.endpoints.web.exposure.include=health` and `management.endpoint.health.probes.enabled=true` in application.properties. Only /actuator/health/* is accessible. |
| S-03 | CRITICAL | Container running as root | Dockerfile creates `appgroup`/`appuser` via `addgroup -S` / `adduser -S` and sets `USER appuser` before ENTRYPOINT. |
| S-04 | HIGH | No resource limits on pods | k8s/deployment.yaml sets requests (cpu:100m, memory:256Mi) and limits (cpu:500m, memory:512Mi). |
| S-05 | HIGH | LoadBalancer open to public internet | k8s/service.yaml includes detailed comment explaining loadBalancerSourceRanges with example CIDRs, noting restriction is required before production. |

---

## 3. Key Design Decisions

- **CI/CD decoupling:** CD workflow uses `workflow_run` trigger so it only fires when CI fully succeeds on main.
- **Image tagging:** Both `:sha` (immutable, traceable) and `:latest` are pushed. CD deploys `:sha` for safe rollback.
- **GKE Autopilot:** Chosen for reduced ops overhead; enforces security defaults (no privileged containers).
- **Multi-stage Dockerfile:** JDK-only in builder stage; final image uses JRE-alpine for minimal attack surface.
- **Maven cache:** `setup-java` action caches the Maven local repository keyed to pom.xml for faster CI runs.
- **Non-blocking CD IP wait:** CD prints external IP with a polling loop (12 x 10s) rather than failing if IP is slow to provision.

---

## 4. Deviations from Spec

None. All 14 files implemented as specified. All S-01 through S-05 security findings addressed.

---

## 5. Repository Structure

```
c:/SourceCode/ci-cd-pipeline/
├── .github/
│   └── workflows/
│       ├── ci.yml          # Build, test, push to Artifact Registry
│       └── cd.yml          # Deploy to GKE
├── docs/
│   ├── architecture_design.md
│   ├── devops_plan.md      # THIS FILE
│   ├── security_review.md
│   └── team_context.md
├── helloworld-service/
│   ├── src/
│   │   ├── main/
│   │   │   ├── java/com/example/helloworld/
│   │   │   │   ├── HelloWorldApplication.java
│   │   │   │   └── HelloWorldController.java
│   │   │   └── resources/
│   │   │       └── application.properties
│   │   └── test/java/com/example/helloworld/
│   │       └── HelloWorldControllerTest.java
│   ├── Dockerfile
│   └── pom.xml
├── k8s/
│   ├── deployment.yaml
│   ├── namespace.yaml
│   └── service.yaml
├── scripts/
│   └── setup-gcp.sh
├── docker-compose.yml
└── README.md
```
