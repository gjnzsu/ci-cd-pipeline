# Code Review Checklist — CI/CD Pipeline (Hello World Spring Boot on GCP GKE)

**Author:** QA Expert
**Date:** 2026-03-22
**Scope:** MVP CI/CD pipeline — Spring Boot 3 / Java 21 / GitHub Actions / GKE Autopilot
**How to use:** Work through each section during PR review. Every item marked **[BLOCK]** must pass before merge. Items marked **[WARN]** are strongly recommended but non-blocking for MVP.

---

## Section 1: Java / Spring Boot Application Code

### 1.1 Project Structure

| # | Item | Severity | Check |
|---|------|----------|-------|
| J-01 | `HelloWorldApplication.java` is annotated with `@SpringBootApplication` | BLOCK | Verify annotation present; verify `main` method calls `SpringApplication.run(...)` |
| J-02 | Controller class is annotated with `@RestController` (not `@Controller`) | BLOCK | `@RestController` required so responses serialize to JSON automatically |
| J-03 | `GET /hello` mapping uses `@GetMapping("/hello")` or `@RequestMapping(value="/hello", method=GET)` | BLOCK | Verify path matches test expectations and team_context spec |
| J-04 | `GET /` (root health check) mapping present | WARN | Returns `{"status": "UP"}` for basic liveness check |
| J-05 | Response model is a POJO or `Map` with fields: `message`, `service`, `version` | BLOCK | Ensures API contract is stable; no raw `String` response |
| J-06 | No `System.out.println` or raw `System.err` calls — use SLF4J `Logger` | WARN | `private static final Logger log = LoggerFactory.getLogger(...)` |
| J-07 | No hardcoded credentials, passwords, or API keys anywhere in `src/main/` | BLOCK | Security finding S-09; grep for `password`, `secret`, `key`, `token` literals |
| J-08 | Java version in `pom.xml` `<java.version>` property is `21` | BLOCK | Must match Docker base image and CI JDK setup |

### 1.2 `pom.xml`

| # | Item | Severity | Check |
|---|------|----------|-------|
| J-09 | Parent is `spring-boot-starter-parent` at version `3.x` | BLOCK | Correct Spring Boot 3 / Java 21 BOM |
| J-10 | `spring-boot-starter-web` dependency present | BLOCK | Required for REST endpoint |
| J-11 | `spring-boot-starter-actuator` dependency present | BLOCK | Required for K8s liveness/readiness probes |
| J-12 | `spring-boot-starter-test` in `test` scope only | BLOCK | Must not be in `compile` scope |
| J-13 | `<packaging>jar</packaging>` (not `war`) | BLOCK | Container deployment requires executable JAR |
| J-14 | `maven-failsafe-plugin` configured if integration tests exist | WARN | Required for `mvn verify` to run `*IT.java` tests |
| J-15 | No snapshot dependencies in production code | WARN | Snapshots are mutable; use release versions for reproducibility |
| J-16 | No unused dependencies | WARN | Keep image and classpath lean |

### 1.3 `application.properties`

| # | Item | Severity | Check |
|---|------|----------|-------|
| J-17 | `server.port=8080` | BLOCK | Must match Dockerfile `EXPOSE`, K8s containerPort, and Service targetPort |
| J-18 | `management.endpoints.web.exposure.include=health,info` | **CRITICAL BLOCK** | Security finding S-02: only `health` and `info` exposed; no `env`, `beans`, `heapdump`, etc. |
| J-19 | `management.endpoint.health.show-details=never` or `when-authorized` | BLOCK | Prevents leaking internal health details to unauthenticated callers |
| J-20 | No secrets or passwords in `application.properties` | BLOCK | All secrets injected at runtime via K8s env vars or Secrets |
| J-21 | `spring.application.name` set | WARN | Used in Actuator `info` endpoint and log correlation |

---

## Section 2: Unit and Integration Tests

| # | Item | Severity | Check |
|---|------|----------|-------|
| T-01 | `HelloWorldControllerTest.java` exists under `src/test/java/` | BLOCK | Required by team_context §4.1 |
| T-02 | `@WebMvcTest` used for controller unit tests (not `@SpringBootTest`) | WARN | Faster test startup; isolates controller layer |
| T-03 | `GET /hello` test asserts HTTP 200 | BLOCK | Core acceptance criterion |
| T-04 | `GET /hello` test asserts `Content-Type: application/json` | BLOCK | API contract validation |
| T-05 | `GET /hello` test asserts `$.message`, `$.service`, `$.version` fields | BLOCK | Full JSON contract verification |
| T-06 | `GET /actuator/health` test asserts `$.status == "UP"` | BLOCK | Required for K8s probe validation |
| T-07 | Test asserts `GET /actuator/env` returns non-200 | **CRITICAL BLOCK** | Security finding S-02; actuator exposure must be tested |
| T-08 | No `Thread.sleep()` in tests | WARN | Use `MockMvc` or `Awaitility` for async; sleep makes tests flaky |
| T-09 | No test that calls external services or real GCP APIs | BLOCK | Unit/integration tests must be hermetic; no network calls outside JVM |
| T-10 | Test class names end in `Test` (unit) or `IT` (integration via failsafe) | WARN | Ensures correct Maven plugin picks up each test class |
| T-11 | All tests pass with `mvn verify` from a clean checkout | BLOCK | Verified in CI; reviewer must confirm locally if changing test code |
| T-12 | Test coverage: at least one test per public controller method | WARN | Not enforced by JaCoCo for MVP, but reviewer should spot-check |

---

## Section 3: Dockerfile

| # | Item | Severity | Check |
|---|------|----------|-------|
| D-01 | Multi-stage build: distinct `build` and `runtime` stages | BLOCK | Keeps runtime image lean; no Maven/JDK in final image |
| D-02 | Build stage uses `eclipse-temurin:21-jdk` (or equivalent JDK 21 image) | BLOCK | Must match Java version in `pom.xml` and CI JDK setup |
| D-03 | Runtime stage uses `eclipse-temurin:21-jre` or `eclipse-temurin:21-jre-alpine` | BLOCK | JRE only — no compiler in production image |
| D-04 | `USER appuser` (or equivalent non-root user) in runtime stage | **CRITICAL BLOCK** | Security finding S-03: running as root is unacceptable |
| D-05 | Non-root user created before `USER` directive: `RUN addgroup ... && adduser ...` | BLOCK | User must exist before being switched to |
| D-06 | `EXPOSE 8080` present | WARN | Documents the port; required for some tooling |
| D-07 | `COPY --from=build` copies only the executable JAR, not entire `target/` | BLOCK | Prevents build artifacts, test reports, and source maps leaking into image |
| D-08 | `ENTRYPOINT ["java", "-jar", "/app/app.jar"]` (exec form, not shell form) | BLOCK | Exec form ensures signals (SIGTERM) reach the JVM for graceful shutdown |
| D-09 | No secrets, API keys, or passwords in `ENV` or `ARG` directives | BLOCK | Security finding S-09 |
| D-10 | No `apk add` or `apt-get install` of unnecessary packages in runtime stage | WARN | Security finding S-07: minimize attack surface |
| D-11 | `.dockerignore` file present and excludes `target/`, `.git/`, `*.md`, IDE files | WARN | Reduces build context size and prevents accidental secret inclusion |
| D-12 | Base image tag is not `latest` — uses specific version tag | WARN | Security finding S-07: `latest` is mutable; pin to digest or version |

---

## Section 4: Kubernetes Manifests (`k8s/`)

### 4.1 Deployment Manifest (`k8s/deployment.yaml`)

| # | Item | Severity | Check |
|---|------|----------|-------|
| K-01 | `spec.replicas: 2` | BLOCK | Architecture design §8: 2 replicas for zero-downtime rolling updates |
| K-02 | Image reference uses Git SHA tag, not `latest` | BLOCK | Architecture design §2: immutable tags only in CD; `latest` breaks rollback |
| K-03 | `resources.requests.cpu` and `resources.requests.memory` set | BLOCK | Security finding S-04; required by GKE Autopilot |
| K-04 | `resources.limits.cpu` and `resources.limits.memory` set | BLOCK | Security finding S-04: prevents noisy-neighbor / DoS |
| K-05 | `livenessProbe` configured to `GET /actuator/health/liveness` | BLOCK | Architecture design §7; required for GKE pod restart on hang |
| K-06 | `readinessProbe` configured to `GET /actuator/health/readiness` | BLOCK | Architecture design §7; prevents routing to unready pods |
| K-07 | `securityContext.runAsNonRoot: true` at pod or container level | **CRITICAL BLOCK** | Security finding S-03 |
| K-08 | `securityContext.allowPrivilegeEscalation: false` | BLOCK | Prevents container from gaining more privileges than parent process |
| K-09 | `containerPort: 8080` matches `server.port` in `application.properties` | BLOCK | Port mismatch causes 502/503 errors |
| K-10 | Rolling update strategy configured: `maxUnavailable: 0`, `maxSurge: 1` | WARN | Architecture design §8: zero-downtime deployments |
| K-11 | No hardcoded secrets in `env` — use `secretKeyRef` for sensitive values | BLOCK | Secrets must come from K8s Secrets, not plaintext YAML |
| K-12 | `imagePullPolicy: Always` when using mutable tags; `IfNotPresent` for SHA tags | WARN | SHA tags are immutable so `IfNotPresent` is safe and faster |

### 4.2 Service Manifest (`k8s/service.yaml`)

| # | Item | Severity | Check |
|---|------|----------|-------|
| K-13 | `spec.type: LoadBalancer` | BLOCK | Architecture design §11: external access via GCP L4 LB |
| K-14 | `selector` matches Deployment `spec.template.metadata.labels` exactly | BLOCK | Selector mismatch = service routes to no pods |
| K-15 | `targetPort: 8080` matches container port | BLOCK | Port mismatch = connection refused |
| K-16 | `loadBalancerSourceRanges` restricted to known CIDRs (if applicable) | WARN | Security finding S-05: limits public internet exposure |

---

## Section 5: GitHub Actions Workflows

### 5.1 CI Workflow (`.github/workflows/ci.yml`)

| # | Item | Severity | Check |
|---|------|----------|-------|
| GH-01 | Triggers on `push` to `main` AND `pull_request` to `main` | BLOCK | Architecture design §12 trigger strategy |
| GH-02 | Uses `actions/checkout@v4` (not v1/v2/v3) | WARN | Security finding S-08: use recent, maintained action versions |
| GH-03 | Uses `actions/setup-java@v4` with `distribution: temurin` and `java-version: '21'` | BLOCK | Must match pom.xml Java version |
| GH-04 | Maven cache step present: `actions/cache@v4` keyed on `pom.xml` hash | WARN | Significantly reduces CI run time |
| GH-05 | `mvn verify` used (not `mvn package`) — runs all tests including failsafe IT tests | BLOCK | `package` skips tests; `verify` runs full test lifecycle |
| GH-06 | Docker build step tags image with Git SHA: `${{ github.sha }}` | BLOCK | Architecture design §2: immutable, traceable image tags |
| GH-07 | Docker push only runs on `push` to `main` (not on PRs or feature branches) | BLOCK | Architecture design §12: no image push from non-main branches |
| GH-08 | GCP authentication uses Workload Identity Federation (preferred) or Service Account key stored as GitHub Secret | BLOCK | Security finding S-01: key must never be hardcoded in YAML |
| GH-09 | Trivy scan step present and fails build on CRITICAL or HIGH CVEs | WARN | Security finding S-06/S-07: scan before push |
| GH-10 | `kubectl apply --dry-run=client` step validates manifests before deploy step | WARN | Catches manifest errors before they reach CD |
| GH-11 | No `echo $SECRET_VALUE` or equivalent that would leak secrets to logs | **CRITICAL BLOCK** | Security finding S-11: GitHub Actions masks secrets, but derived values may not be masked |
| GH-12 | Workflow uses `permissions:` block to restrict default GITHUB_TOKEN scope | WARN | Principle of least privilege for workflow token |

### 5.2 CD Workflow (`.github/workflows/cd.yml`)

| # | Item | Severity | Check |
|---|------|----------|-------|
| GH-13 | Triggered via `workflow_run` on `ci.yml` completion with `branches: [main]` | BLOCK | Architecture design §12: CD decoupled from CI; only triggers on CI success |
| GH-14 | `workflow_run` trigger checks `github.event.workflow_run.conclusion == 'success'` | BLOCK | Prevents deploy on CI failure |
| GH-15 | `gcloud container clusters get-credentials` fetches correct cluster (`helloworld-cluster`) and region (`us-central1`) | BLOCK | Wrong cluster = deploy to wrong environment |
| GH-16 | Image tag used in `kubectl set image` or manifest substitution matches the SHA from the triggering CI run | BLOCK | Tag mismatch deploys wrong image version |
| GH-17 | `kubectl rollout status` step present with reasonable timeout | BLOCK | Architecture design §9: verify rollout completes; fail CD if pods do not become Ready |
| GH-18 | Smoke test step runs after rollout confirmation | BLOCK | team_context §4.1 QA requirement: curl LoadBalancer IP and assert HTTP 200 |
| GH-19 | No secrets logged in CD workflow | **CRITICAL BLOCK** | Same as GH-11 |

---

## Section 6: Repository Hygiene

| # | Item | Severity | Check |
|---|------|----------|-------|
| R-01 | `.gitignore` excludes `target/`, `*.class`, `*.jar`, `*.env`, `.env*`, `credentials*.json` | BLOCK | Prevents accidental commit of build artifacts and secrets |
| R-02 | No secrets or credentials committed in any file in the repository | **CRITICAL BLOCK** | Run `git log --all --full-diff -p | grep -i 'password\|secret\|key\|token'` to verify |
| R-03 | README or docs explain how to set up GitHub Secrets for GCP authentication | WARN | Onboarding requirement |
| R-04 | Branch protection on `main`: require PR, require CI to pass before merge | BLOCK | CI must fail-fast; direct pushes to `main` should be blocked |
| R-05 | No large binary files committed (images, JARs, ZIP archives) | WARN | Use `.gitignore` and CI build artefacts instead |

---

## Section 7: Security Checklist (Cross-Reference to security_review.md)

| Finding ID | Description | Reviewer Action |
|-----------|-------------|----------------|
| S-01 | SA JSON key as GitHub Secret | Verify secret name matches workflow reference; confirm key has minimal IAM roles (`artifactregistry.writer`, `container.developer`) |
| S-02 | Actuator endpoints over-exposed | Verify `application.properties` `management.endpoints.web.exposure.include=health,info` ONLY; verify test T-07 passes |
| S-03 | Container running as root | Verify Dockerfile `USER` directive (D-04); verify K8s `runAsNonRoot: true` (K-07) |
| S-04 | No resource limits | Verify K-03 and K-04 both set |
| S-05 | LoadBalancer public exposure | Note for MVP: acceptable; verify `loadBalancerSourceRanges` is set if office IP is known |
| S-06 | Maven deps not scanned | Verify Trivy step in CI (GH-09) |
| S-07 | Base image CVEs | Verify Trivy scan runs; verify base image version is pinned (D-12) |
| S-08 | Unpinned GitHub Actions | Verify action versions are recent (GH-02, GH-03); SHA pinning is post-MVP |
| S-09 | No `readOnlyRootFilesystem` | Acceptable for MVP; log as tech debt |
| S-10 | GCP_PROJECT_ID in logs | Verify project ID is not a secret but confirm SA key is masked |

---

## Section 8: Review Outcome

### Approval Criteria

A PR may be merged when:
- All **CRITICAL BLOCK** items pass
- All **BLOCK** items pass
- Any **WARN** items that are deferred are captured as follow-up issues

### Review Sign-off Template

```
PR: #<number>
Reviewer: <name>
Date: <date>

CRITICAL BLOCKs: PASS / FAIL
BLOCKs: PASS / FAIL (list any failures)
WARNs deferred: <list items or "none">

Decision: APPROVE / REQUEST CHANGES
Notes: <optional>
```

---

## Section 9: Automated Review Aids

The following tools should be run locally before submitting a PR and will also run in CI:

| Tool | Command | Purpose |
|------|---------|--------|
| Maven test | `mvn verify` | Runs all unit and integration tests |
| Checkstyle (optional) | `mvn checkstyle:check` | Java code style enforcement |
| Trivy (local) | `trivy image helloworld-service:local` | CVE scan before push |
| kubectl dry-run | `kubectl apply --dry-run=client -f k8s/` | Validates K8s manifests without cluster access |
| Docker build test | `docker build -t helloworld-service:local .` | Verifies Dockerfile builds successfully |
| Secret scan (optional) | `git secrets --scan` or `trufflehog` | Detects accidentally committed secrets |

---

## Section 10: Known Risks to Flag During Review

These are failure modes that are easy to miss but cause silent or hard-to-debug failures in production. Reviewers must explicitly check for each.

### Risk R-01 — IMAGE_PLACEHOLDER sed replacement fails silently in CD workflow

**Description:** The CD workflow (`cd.yml`) uses `sed` to replace `IMAGE_PLACEHOLDER` in `k8s/deployment.yaml` with the actual image URI. If the placeholder string is absent (typo, prior replacement committed by accident), `sed` exits with code 0 and the manifest deploys the old or invalid image — silently.

**Review check:**
- Confirm `k8s/deployment.yaml` contains the literal string `IMAGE_PLACEHOLDER` (not an actual image URI) committed to the repository.
- Confirm the `sed` command in `cd.yml` uses a pattern that would fail if unmatched, or add an explicit `grep IMAGE_PLACEHOLDER k8s/deployment.yaml` step before the `sed` that exits non-zero if not found.
- Confirm the rollout status step (`kubectl rollout status`) follows the `kubectl apply` so a bad image is caught before the workflow succeeds.

**Severity:** BLOCK

---

### Risk R-02 — Maven wrapper (mvnw) missing — ensure mvn is available in CI

**Description:** If `mvnw` (Maven wrapper) is not committed to the repository, CI steps that call `./mvnw` will fail with `permission denied` or `file not found`. Alternatively, if `mvnw` is present but not executable (`chmod +x` not set), the same failure occurs on Linux CI runners.

**Review check:**
- Confirm `mvnw` exists in the repository root (or in the `hello-world-service/` subdirectory if multi-module).
- Confirm `mvnw` has executable permission: `git ls-files --stage mvnw` should show mode `100755`, not `100644`.
- If `mvnw` is absent, confirm the CI workflow explicitly installs Maven via `actions/setup-java` with `maven` distribution, or uses `mvn` directly.

**Severity:** BLOCK

---

### Risk R-03 — Health probe paths don't match application.properties exposure config

**Description:** The K8s Deployment manifest configures liveness and readiness probes pointing to `/actuator/health/liveness` and `/actuator/health/readiness`. If `application.properties` does not expose the `health` actuator endpoint (or restricts the `liveness`/`readiness` sub-paths), the probes return 404, the pod is repeatedly restarted, and the deployment fails.

**Review check:**
- Confirm `application.properties` contains:
  ```properties
  management.endpoints.web.exposure.include=health
  management.endpoint.health.probes.enabled=true
  management.health.livenessState.enabled=true
  management.health.readinessState.enabled=true
  ```
- Confirm `k8s/deployment.yaml` liveness probe path is `/actuator/health/liveness` (not `/actuator/health`).
- Confirm `k8s/deployment.yaml` readiness probe path is `/actuator/health/readiness`.
- Cross-check probe port (`8080`) matches `server.port` in `application.properties`.

**Severity:** CRITICAL BLOCK — mismatch causes pod crash loop; deployment will never become healthy.
