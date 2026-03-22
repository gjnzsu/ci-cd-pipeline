# QA Test Plan — CI/CD Pipeline (Hello World Spring Boot on GCP GKE)

**Author:** QA Expert
**Date:** 2026-03-22
**Scope:** MVP CI/CD pipeline — Spring Boot 3 / Java 21 / GitHub Actions / GKE Autopilot

---

## Section 1: Unit Test Coverage Requirements

### 1.1 HelloWorldController — `GET /hello`

| Test ID | Test Name | Assertion | Expected Result |
|---------|-----------|-----------|----------------|
| UT-01 | `getHello_returns200` | HTTP status code | `200 OK` |
| UT-02 | `getHello_responseBodyContainsMessage` | JSON field `message` exists and is non-empty | `"message": "Hello, World!"` (or equivalent) |
| UT-03 | `getHello_responseBodyContainsService` | JSON field `service` exists and is non-empty | e.g. `"service": "hello-world-service"` |
| UT-04 | `getHello_responseBodyContainsVersion` | JSON field `version` exists and is non-empty | e.g. `"version": "1.0.0"` |
| UT-05 | `getHello_contentTypeIsJson` | `Content-Type` header | `application/json` |
| UT-06 | `getHello_noUnexpectedFields` | Response body shape | Only `message`, `service`, `version` fields present (no leaking internals) |

**Implementation notes:**
- Use `@WebMvcTest(HelloWorldController.class)` to isolate the controller layer.
- Use `MockMvc` with `perform(get("/hello")).andExpect(...)` assertions.
- Verify JSON structure with `jsonPath("$.message")`, `jsonPath("$.service")`, `jsonPath("$.version")`.

```java
// Example skeleton
@WebMvcTest(HelloWorldController.class)
class HelloWorldControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @Test
    void getHello_returns200WithCorrectFields() throws Exception {
        mockMvc.perform(get("/hello"))
            .andExpect(status().isOk())
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.message").value("Hello, World!"))
            .andExpect(jsonPath("$.service").isNotEmpty())
            .andExpect(jsonPath("$.version").isNotEmpty());
    }
}
```

---

### 1.2 HelloWorldController — `GET /`

| Test ID | Test Name | Assertion | Expected Result |
|---------|-----------|-----------|----------------|
| UT-07 | `getRoot_returns200` | HTTP status code | `200 OK` |
| UT-08 | `getRoot_statusFieldIsUp` | JSON field `status` | `"status": "UP"` |
| UT-09 | `getRoot_contentTypeIsJson` | `Content-Type` header | `application/json` |

---

### 1.3 Spring Boot Actuator Endpoints

| Test ID | Test Name | Endpoint | Assertion | Expected Result |
|---------|-----------|----------|-----------|----------------|
| UT-10 | `actuatorHealth_returns200` | `GET /actuator/health` | HTTP status | `200 OK` |
| UT-11 | `actuatorHealth_statusIsUp` | `GET /actuator/health` | JSON `$.status` | `"UP"` |
| UT-12 | `actuatorLiveness_returns200` | `GET /actuator/health/liveness` | HTTP status | `200 OK` |
| UT-13 | `actuatorReadiness_returns200` | `GET /actuator/health/readiness` | HTTP status | `200 OK` |
| UT-14 | `actuatorEnv_notExposed` | `GET /actuator/env` | HTTP status | `404 Not Found` or `401 Unauthorized` (must NOT return `200`) |
| UT-15 | `actuatorBeans_notExposed` | `GET /actuator/beans` | HTTP status | `404 Not Found` or `401 Unauthorized` |
| UT-16 | `actuatorInfo_returnsOk` | `GET /actuator/info` | HTTP status | `200 OK` |

**Implementation notes:**
- UT-14 and UT-15 are security-critical (maps to S-02 from security review).
- Test actuator configuration by asserting `management.endpoints.web.exposure.include=health,info` in `application.properties` and verifying all other endpoints 404.
- Use `@SpringBootTest(webEnvironment = RANDOM_PORT)` + `TestRestTemplate` for actuator endpoint tests.

---

### 1.4 Application Context Load

| Test ID | Test Name | Assertion | Expected Result |
|---------|-----------|-----------|----------------|
| UT-17 | `applicationContext_loadsSuccessfully` | Spring context starts without errors | No exceptions on startup |
| UT-18 | `helloWorldController_beanPresent` | `HelloWorldController` bean exists in context | Bean is not null |

**Implementation note:** Use `@SpringBootTest` (no `webEnvironment`) for context load tests.

---

## Section 2: Integration Test Coverage Requirements

### 2.1 Full HTTP Integration Tests

| Test ID | Test Name | Endpoint | Assertion | Expected Result |
|---------|-----------|----------|-----------|----------------|
| IT-01 | `helloEndpoint_fullStack_returns200` | `GET /hello` | HTTP status (full stack, real port) | `200 OK` |
| IT-02 | `helloEndpoint_fullStack_correctPayload` | `GET /hello` | Response body JSON | All three fields: `message`, `service`, `version` |
| IT-03 | `rootEndpoint_fullStack_returns200` | `GET /` | HTTP status | `200 OK` |
| IT-04 | `actuatorHealth_fullStack_up` | `GET /actuator/health` | JSON `$.status` | `"UP"` |
| IT-05 | `unknownEndpoint_returns404` | `GET /notexist` | HTTP status | `404 Not Found` |

**Implementation notes:**
- Use `@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)`.
- Inject `@LocalServerPort` and use `TestRestTemplate` or `WebTestClient`.
- These tests run as part of `mvn verify` (failsafe plugin) and are included in CI `mvn verify` step.

---

### 2.2 Maven Build Integration

| Test ID | Test Name | Assertion | Expected Result |
|---------|-----------|-----------|----------------|
| IT-06 | `mvnVerify_succeeds` | `mvn verify` exit code | `0` (build success) |
| IT-07 | `mvnVerify_jarProduced` | `target/*.jar` exists after build | JAR file present in `target/` |
| IT-08 | `mvnVerify_jarIsExecutable` | JAR runs with `java -jar` | Application starts, port 8080 binds |

---

## Section 3: CI Pipeline Tests (GitHub Actions — `ci.yml`)

### 3.1 Workflow Trigger Validation

| Test ID | Scenario | Expected Behavior |
|---------|----------|------------------|
| CI-01 | Push to `main` branch | CI workflow triggers, all stages run, Docker image pushed to Artifact Registry |
| CI-02 | Push to feature branch (non-`main`) | CI workflow triggers, build + test run, Docker build runs but image is NOT pushed |
| CI-03 | Pull request targeting `main` | CI workflow triggers, build + test run, no Docker push |
| CI-04 | Unit test failure on push to `main` | CI workflow fails at `mvn verify` step; Docker build and push steps are skipped; CD workflow does NOT trigger |
| CI-05 | Unit test failure on PR | CI check fails; PR merge is blocked |

### 3.2 CI Stage Correctness

| Test ID | Stage | Assertion | Expected Result |
|---------|-------|-----------|----------------|
| CI-06 | Checkout | Source code checked out | `hello-world-service/` directory present |
| CI-07 | JDK Setup | Java 21 (Temurin) configured | `java -version` reports `21` |
| CI-08 | Maven cache | Cache hit on repeat runs | `actions/cache` reports cache restored |
| CI-09 | Maven Build + Test | `mvn verify` succeeds | Exit code `0`, test report generated |
| CI-10 | GCP Auth | Authentication to GCP succeeds | No auth error; subsequent GCP steps succeed |
| CI-11 | Docker Build | Image builds without error | Exit code `0`, image tagged with `<git-sha>` |
| CI-12 | Docker Push (main only) | Image pushed to Artifact Registry | Image visible at `us-central1-docker.pkg.dev/<PROJECT_ID>/helloworld/helloworld-service:<sha>` |
| CI-13 | Trivy Scan | CVE scan runs | Scan report produced; HIGH/CRITICAL CVEs cause build failure |

### 3.3 CI Failure Gates

| Test ID | Gate | Expected Behavior |
|---------|------|------------------|
| CI-14 | Test failure blocks Docker push | If `mvn verify` fails, subsequent steps do not execute |
| CI-15 | Trivy HIGH/CRITICAL CVE blocks push | If Trivy finds HIGH or CRITICAL CVEs, image is not pushed |
| CI-16 | Build failure blocks CD | `cd.yml` does not trigger if `ci.yml` fails on `main` |

---

## Section 4: CD Pipeline Tests (GitHub Actions — `cd.yml`)

### 4.1 Workflow Trigger Validation

| Test ID | Scenario | Expected Behavior |
|---------|----------|------------------|
| CD-01 | CI workflow succeeds on `main` | CD workflow triggers via `workflow_run` event |
| CD-02 | CI workflow fails on `main` | CD workflow does NOT trigger |
| CD-03 | CI succeeds on non-`main` branch | CD workflow does NOT trigger |

### 4.2 CD Stage Correctness

| Test ID | Stage | Assertion | Expected Result |
|---------|-------|-----------|----------------|
| CD-04 | GCP Auth | Authentication succeeds | No auth error |
| CD-05 | GKE credential acquisition | `gcloud container clusters get-credentials` succeeds | `kubectl` context set to `helloworld-cluster` |
| CD-06 | Image tag substitution | Deployment manifest updated with correct SHA tag | `kubectl get deployment` shows correct image tag |
| CD-07 | `kubectl apply` | Manifests applied without error | Exit code `0` |
| CD-08 | Rollout wait | `kubectl rollout status` completes within timeout | All pods reach `Running` state |
| CD-09 | Smoke test | `curl` to LoadBalancer IP returns `200 OK` | `GET /hello` returns HTTP 200 and correct JSON |

### 4.3 CD Failure Scenarios

| Test ID | Scenario | Expected Behavior |
|---------|----------|------------------|
| CD-10 | Invalid K8s manifest | `kubectl apply` fails; workflow step fails; deployment not updated |
| CD-11 | Image not found in Artifact Registry | Pod fails to pull image; rollout status times out; CD step fails |
| CD-12 | Smoke test fails after deploy | Smoke test curl returns non-200; CD workflow fails; alert visible in GitHub Actions UI |

---

## Section 5: Docker Image Tests

### 5.1 Local Docker Build and Run

| Test ID | Test Name | Command | Expected Result |
|---------|-----------|---------|----------------|
| DK-01 | `docker_build_succeeds` | `docker build -t helloworld-service:test .` | Exit code `0`, image created |
| DK-02 | `docker_run_healthEndpoint` | `docker run -p 8080:8080 helloworld-service:test` then `curl localhost:8080/actuator/health` | `{"status":"UP"}` |
| DK-03 | `docker_run_helloEndpoint` | `curl localhost:8080/hello` | HTTP 200, JSON with `message`, `service`, `version` |
| DK-04 | `docker_nonRoot_user` | `docker run --rm --entrypoint whoami helloworld-service:test` | Returns non-root user (e.g. `appuser`), NOT `root` |
| DK-05 | `docker_image_size` | `docker image inspect helloworld-service:test --format '{{.Size}}'` | Image size is reasonable (target: under 200MB) |
| DK-06 | `docker_no_secrets_in_layers` | `docker history helloworld-service:test` + `docker inspect` | No credentials, API keys, or connection strings in image layers or ENV vars |
| DK-07 | `docker_multistage_build` | Inspect Dockerfile | Runtime stage does not contain Maven, JDK source, or build artifacts beyond the JAR |

---

## Section 6: Kubernetes Manifest Tests

### 6.1 Manifest Validation

| Test ID | Test Name | Tool | Assertion | Expected Result |
|---------|-----------|------|-----------|----------------|
| K8S-01 | `kubectl_dryRun_deployment` | `kubectl apply --dry-run=client -f k8s/deployment.yaml` | Exit code | `0` (valid manifest) |
| K8S-02 | `kubectl_dryRun_service` | `kubectl apply --dry-run=client -f k8s/service.yaml` | Exit code | `0` (valid manifest) |
| K8S-03 | `manifest_hasResourceLimits` | Inspect `k8s/deployment.yaml` | `resources.limits.cpu` and `resources.limits.memory` set | Present and non-empty |
| K8S-04 | `manifest_hasResourceRequests` | Inspect `k8s/deployment.yaml` | `resources.requests.cpu` and `resources.requests.memory` set | Present and non-empty |
| K8S-05 | `manifest_hasLivenessProbe` | Inspect `k8s/deployment.yaml` | `livenessProbe` configured | Path: `/actuator/health/liveness` |
| K8S-06 | `manifest_hasReadinessProbe` | Inspect `k8s/deployment.yaml` | `readinessProbe` configured | Path: `/actuator/health/readiness` |
| K8S-07 | `manifest_replicaCount` | Inspect `k8s/deployment.yaml` | `spec.replicas` | `2` |
| K8S-08 | `manifest_hasSecurityContext` | Inspect `k8s/deployment.yaml` | `securityContext.runAsNonRoot: true` | Present |
| K8S-09 | `manifest_serviceType` | Inspect `k8s/service.yaml` | `spec.type` | `LoadBalancer` |
| K8S-10 | `manifest_servicePort` | Inspect `k8s/service.yaml` | `spec.ports[0].port` | `80` or `8080` |

### 6.2 Runtime Kubernetes Validation (post-deploy)

| Test ID | Test Name | Command | Expected Result |
|---------|-----------|---------|----------------|
| K8S-11 | `pods_running` | `kubectl get pods -n default` | All pods in `Running` state |
| K8S-12 | `no_pods_crashlooping` | `kubectl get pods -n default` | No pod in `CrashLoopBackOff` or `Error` state |
| K8S-13 | `deployment_image_tag` | `kubectl get deployment helloworld-service -o jsonpath='{.spec.template.spec.containers[0].image}'` | Image tag matches deployed Git SHA |
| K8S-14 | `service_externalIP_assigned` | `kubectl get svc helloworld-service` | `EXTERNAL-IP` is not `<pending>` |
| K8S-15 | `rollout_completes` | `kubectl rollout status deployment/helloworld-service` | `successfully rolled out` within 5 minutes |

---

## Section 7: Security Validation Tests

### 7.1 Container Security (maps to security_review.md findings)

| Test ID | Finding Ref | Test Name | Assertion | Expected Result |
|---------|-------------|-----------|-----------|----------------|
| SEC-01 | S-03 | `container_runsAsNonRoot` | `docker run --rm --entrypoint id helloworld-service:test` | UID is not `0`; user is not `root` |
| SEC-02 | S-02 | `actuatorEnv_blocked` | `curl http://<host>/actuator/env` | HTTP `404` or `401`; must NOT return `200` |
| SEC-03 | S-02 | `actuatorBeans_blocked` | `curl http://<host>/actuator/beans` | HTTP `404` or `401` |
| SEC-04 | S-02 | `actuatorHeapdump_blocked` | `curl http://<host>/actuator/heapdump` | HTTP `404` or `401` |
| SEC-05 | S-02 | `actuatorShutdown_blocked` | `POST http://<host>/actuator/shutdown` | HTTP `404` or `401` |
| SEC-06 | S-06 | `trivy_scan_noCritical` | Trivy scan output | Zero CRITICAL CVEs in final image |
| SEC-07 | S-06 | `trivy_scan_noHigh` | Trivy scan output | Zero HIGH CVEs in final image (or documented exception) |
| SEC-08 | S-03 | `k8s_runAsNonRoot` | `kubectl get pod <pod> -o jsonpath='{.spec.securityContext}'` | `runAsNonRoot: true` |
| SEC-09 | S-01 | `no_secrets_in_image` | `docker history` + `docker inspect` env vars | No `GCP_SA_KEY`, passwords, or tokens in image |
| SEC-10 | S-04 | `resource_limits_enforced` | `kubectl get pod <pod> -o jsonpath='{.spec.containers[0].resources}'` | `limits.cpu` and `limits.memory` present |

### 7.2 GitHub Actions Secret Hygiene

| Test ID | Test Name | Assertion | Expected Result |
|---------|-----------|-----------|----------------|
| SEC-11 | `sa_key_not_in_logs` | GitHub Actions run logs | `GCP_SA_KEY` value does not appear in any log line |
| SEC-12 | `env_vars_not_in_logs` | GitHub Actions run logs | No raw secret values echoed to stdout |
| SEC-13 | `gitignore_excludes_credentials` | `.gitignore` contents | Patterns for `*.json`, `*.env`, `.env*`, `credentials*` present |

---

## Section 8: Smoke Test (Post-Deployment Acceptance)

The smoke test runs as the final step in `cd.yml` after `kubectl rollout status` confirms all pods are `Running`.

### 8.1 Smoke Test Steps

```bash
# 1. Get the LoadBalancer external IP
EXTERNAL_IP=$(kubectl get svc helloworld-service \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}')

# 2. Wait for IP to be assigned (retry up to 5 minutes)
for i in $(seq 1 30); do
  [ -n "$EXTERNAL_IP" ] && break
  sleep 10
  EXTERNAL_IP=$(kubectl get svc helloworld-service \
    -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
done

# 3. Smoke test /hello
HTTP_STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
  http://$EXTERNAL_IP/hello)
[ "$HTTP_STATUS" == "200" ] || (echo "Smoke test FAILED: /hello returned $HTTP_STATUS" && exit 1)

# 4. Smoke test /actuator/health
HTTP_STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
  http://$EXTERNAL_IP/actuator/health)
[ "$HTTP_STATUS" == "200" ] || (echo "Smoke test FAILED: /actuator/health returned $HTTP_STATUS" && exit 1)

echo "Smoke tests PASSED"
```

### 8.2 Smoke Test Acceptance Criteria

| Test ID | Endpoint | Assertion | Pass Condition |
|---------|----------|-----------|---------------|
| SMK-01 | `GET /hello` | HTTP status | `200 OK` |
| SMK-02 | `GET /hello` | Response body | Contains `message` field with greeting text |
| SMK-03 | `GET /actuator/health` | HTTP status | `200 OK` |
| SMK-04 | `GET /actuator/health` | JSON `$.status` | `"UP"` |
| SMK-05 | Response time | End-to-end latency | Under 2 seconds for first request |

---

## Section 9: Test Execution Matrix

| Test Suite | Runs In | Trigger | Blocks Merge? | Blocks Deploy? |
|-----------|---------|---------|--------------|---------------|
| Unit Tests (UT-*) | GitHub Actions `ci.yml` | Every push / PR | Yes | Yes (indirectly) |
| Integration Tests (IT-*) | GitHub Actions `ci.yml` | Every push / PR | Yes | Yes (indirectly) |
| CI Pipeline Tests (CI-*) | Validated by observing GitHub Actions runs | Manual / PR review | Yes (manual gate) | Yes |
| CD Pipeline Tests (CD-*) | Validated by observing GitHub Actions runs | Post-merge to `main` | N/A | Yes |
| Docker Tests (DK-*) | Local developer machine + CI | Pre-commit (local) / CI | No (local), Yes (CI) | Yes |
| K8s Manifest Tests (K8S-01..10) | CI `kubectl --dry-run` step | Every push | Yes | Yes |
| K8s Runtime Tests (K8S-11..15) | Post-deploy in CD | CD workflow | N/A | Yes |
| Security Tests (SEC-*) | CI (Trivy) + Post-deploy (manual) | CI + CD | Yes (Trivy) | Yes (Trivy) |
| Smoke Tests (SMK-*) | GitHub Actions `cd.yml` | Post-deploy | N/A | Yes |

---

## Section 10: Definition of Done (MVP Acceptance Criteria)

All of the following must be true for the MVP to be considered complete:

- [ ] All UT-* and IT-* tests pass in `mvn verify` with zero failures
- [ ] `ci.yml` workflow runs green on a push to `main` (all stages pass)
- [ ] Docker image builds successfully and runs locally on Windows Docker Desktop
- [ ] Container does NOT run as root (DK-04, SEC-01 pass)
- [ ] Actuator `env`, `beans`, `heapdump`, `shutdown` endpoints return non-200 (SEC-02 through SEC-05 pass)
- [ ] Trivy scan reports zero CRITICAL CVEs (SEC-06 pass)
- [ ] `kubectl apply --dry-run` succeeds for all manifests (K8S-01, K8S-02 pass)
- [ ] K8s Deployment manifest has resource limits, liveness probe, readiness probe, and `runAsNonRoot: true`
- [ ] `cd.yml` deploys to GKE and all pods reach `Running` state
- [ ] Smoke tests SMK-01 through SMK-04 pass against the live GKE LoadBalancer IP
- [ ] End-to-end pipeline (push to `main` → deployed to GKE) completes within 10 minutes

---

## Section 11: Test File Locations

| Artifact | Path |
|---------|------|
| Unit + Integration Tests | `hello-world-service/src/test/java/.../HelloWorldControllerTest.java` |
| Integration Tests (failsafe) | `hello-world-service/src/test/java/.../HelloWorldIntegrationTest.java` |
| K8s dry-run step | `.github/workflows/ci.yml` (kubectl dry-run stage) |
| Trivy scan step | `.github/workflows/ci.yml` (trivy step) |
| Smoke test step | `.github/workflows/cd.yml` (final step) |
| Docker local test script | `hello-world-service/scripts/local-test.sh` (optional) |

---

## Section 12: Security Test Cases (from security_review.md)

These test cases map directly to findings in `docs/security_review.md`.

### S-02 — Actuator /env, /beans, /mappings NOT exposed over public IP

| Test ID | Endpoint | Method | Expected HTTP Status | Pass Condition |
|---------|----------|--------|---------------------|----------------|
| SEC-S02-01 | `/actuator/env` | GET (via public LoadBalancer IP) | `404` | Response code is 404 |
| SEC-S02-02 | `/actuator/beans` | GET (via public LoadBalancer IP) | `404` | Response code is 404 |
| SEC-S02-03 | `/actuator/mappings` | GET (via public LoadBalancer IP) | `404` | Response code is 404 |
| SEC-S02-04 | `/actuator/heapdump` | GET (via public LoadBalancer IP) | `404` | Response code is 404 |

**Verification commands (replace `$EXTERNAL_IP` with actual LoadBalancer IP):**

```bash
for endpoint in env beans mappings heapdump shutdown; do
  code=$(curl -s -o /dev/null -w "%{http_code}" http://$EXTERNAL_IP/actuator/$endpoint)
  echo "/actuator/$endpoint → $code (expect 404)"
done
```

**Fail condition:** Any endpoint returns 200 — environment variables or internal app data are publicly accessible. Fix: restrict `management.endpoints.web.exposure.include` in `application.properties`.

---

### S-03 — Container runs as non-root (whoami = appuser)

| Test ID | Test Name | Command | Expected Output |
|---------|-----------|---------|----------------|
| SEC-S03-01 | `container_nonRoot_local` | `docker exec <container> whoami` | `appuser` (not `root`) |
| SEC-S03-02 | `container_nonRoot_gke` | `kubectl exec -n helloworld <pod> -- whoami` | `appuser` (not `root`) |
| SEC-S03-03 | `pod_runAsNonRoot_spec` | `kubectl get pod <pod> -n helloworld -o jsonpath='{.spec.securityContext.runAsNonRoot}'` | `true` |

**Fail condition:** Output is `root` at any level — Dockerfile `USER` directive is missing or pod `securityContext` is not configured. Security violation; must be fixed before production.

---

### S-04 — Resource limits present in pod spec

| Test ID | Test Name | Command | Expected Result |
|---------|-----------|---------|----------------|
| SEC-S04-01 | `pod_cpu_limit` | `kubectl get pod <pod> -n helloworld -o jsonpath='{.spec.containers[0].resources.limits.cpu}'` | Non-empty value (e.g. `500m`) |
| SEC-S04-02 | `pod_memory_limit` | `kubectl get pod <pod> -n helloworld -o jsonpath='{.spec.containers[0].resources.limits.memory}'` | Non-empty value (e.g. `512Mi`) |
| SEC-S04-03 | `pod_cpu_request` | `kubectl get pod <pod> -n helloworld -o jsonpath='{.spec.containers[0].resources.requests.cpu}'` | Non-empty value (e.g. `100m`) |
| SEC-S04-04 | `pod_memory_request` | `kubectl get pod <pod> -n helloworld -o jsonpath='{.spec.containers[0].resources.requests.memory}'` | Non-empty value (e.g. `256Mi`) |

**Fail condition:** Any field is empty — the pod has no resource ceiling and can cause noisy-neighbor issues or DoS on the cluster node.

---

### S-05 — Manual CIDR Restriction Test Procedure

This is a manual test to verify `loadBalancerSourceRanges` in `k8s/service.yaml` restricts public access to known CIDRs.

**Procedure:**

1. Identify the CIDR range configured in `k8s/service.yaml` under `spec.loadBalancerSourceRanges`.
2. From an IP **within** the allowed CIDR:
   ```bash
   curl -s -o /dev/null -w "%{http_code}" http://$EXTERNAL_IP/hello
   ```
   Expected: `200`
3. From an IP **outside** the allowed CIDR (e.g., a mobile hotspot or external VM):
   ```bash
   curl -s -o /dev/null -w "%{http_code}" http://$EXTERNAL_IP/hello
   ```
   Expected: Connection timeout or `000` (blocked at firewall level).
4. Document the CIDR in use and the tester's IP for the test record.

**Note for MVP:** If `loadBalancerSourceRanges` is not configured (fully public PoC), document this as an accepted risk with a ticket to add CIDR restriction before any production use.

---

## Section 13: Acceptance Criteria Matrix

Maps each of the 4 PoC evaluation criteria (from `docs/team_context.md`) to specific test cases.

| # | PoC Criterion | Linked Test Cases | Pass Condition | Fail Condition |
|---|--------------|------------------|----------------|----------------|
| 1 | **Build and deploy Docker image for Windows local env testing** | DK-01, DK-02, DK-03, DK-04, DK-07 (Section 5) | `docker compose up --build` succeeds; `/hello` and `/actuator/health` return 200 locally; container runs as `appuser` not `root`; multi-stage build confirmed | Docker build fails, or container runs as root, or local endpoints unreachable |
| 2 | **Automated CI pipeline that builds, tests, and pushes Docker image on every commit to main** | TC-CI-01 through TC-CI-06 (Section 3); UT-01 through UT-18 (Section 1); CD-01 through CD-12 (Section 4) | CI triggers on push/PR; Maven build green; all unit tests pass; Docker image pushed to Artifact Registry with SHA + latest tags; no secrets in logs | CI does not trigger; build or tests fail; image not pushed; secrets visible in logs |
| 3 | **Automated CD pipeline that deploys to GKE after CI succeeds** | TC-GKE-01 through TC-GKE-06 (Section 4); K8S-11 through K8S-15 (Section 6.2) | CD triggers via `workflow_run` on CI success; 2 pods Running; LoadBalancer IP assigned; `/hello` returns correct JSON; rolling update completes with zero downtime | CD does not trigger; pods crash or stay Pending; external IP not assigned; rollout fails |
| 4 | **Security baseline: non-root container, restricted actuator, resource limits** | SEC-S02-01 through SEC-S02-04; SEC-S03-01 through SEC-S03-03; SEC-S04-01 through SEC-S04-04 (Section 12) | All actuator sensitive endpoints return 404 publicly; container user is `appuser`; all resource limits and requests are set in pod spec | Any actuator sensitive endpoint returns 200 publicly; container runs as root; resource limits absent |
