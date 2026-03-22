# Security Review — CI/CD Pipeline (GCP GKE + Spring Boot PoC)

**Date:** 2026-03-22
**Author:** Security Engineer
**Scope:** MVP CI/CD pipeline — GitHub Actions → Artifact Registry → GKE (single cluster)

---

## 1. Threat Model — Attack Surfaces

| Attack Surface | Threat Actor Entry Points |
|---|---|
| **GitHub Actions** | Compromised workflow YAML, poisoned Actions, leaked secrets in logs |
| **GCP Service Account Key** | Key exfiltration from GitHub Secrets, overly broad SA permissions |
| **Artifact Registry** | Pushing malicious images, pulling from unverified registries, image tampering |
| **GKE Cluster** | Container breakout, over-privileged pods, unrestricted network egress |
| **Spring Boot App** | Actuator endpoint exposure, secrets baked into image, vulnerable dependencies |
| **Supply Chain** | Compromised base image, malicious Maven dependencies |

---

## 2. Risk Matrix

| ID | Finding | Component | Severity | Likelihood | Risk Score |
|----|---------|-----------|----------|------------|------------|
| S-01 | SA JSON key stored as GitHub Secret — never rotates, broad blast radius if leaked | GCP IAM / GitHub | HIGH | MEDIUM | HIGH |
| S-02 | Actuator endpoints fully exposed over public LoadBalancer IP | Spring Boot / K8s | HIGH | HIGH | **CRITICAL** |
| S-03 | Container running as root (default if no USER directive in Dockerfile) | Dockerfile / K8s | HIGH | HIGH | **CRITICAL** |
| S-04 | No resource limits on pods — noisy-neighbor / DoS risk | GKE | MEDIUM | HIGH | HIGH |
| S-05 | LoadBalancer exposes service directly to public internet with no ingress filtering | GKE / Networking | MEDIUM | HIGH | HIGH |
| S-06 | Maven dependencies not pinned or scanned — supply chain risk | Build / Maven | MEDIUM | MEDIUM | MEDIUM |
| S-07 | Base image update cadence unknown — OS-level CVEs accumulate over time | Dockerfile | MEDIUM | MEDIUM | MEDIUM |
| S-08 | Unpinned third-party GitHub Actions — SHA pinning not enforced | CI/CD | MEDIUM | LOW | MEDIUM |
| S-09 | No readOnlyRootFilesystem — writable FS enables in-container persistence | K8s SecurityContext | LOW | MEDIUM | LOW |
| S-10 | GCP_PROJECT_ID / GCP_REGION / GKE_CLUSTER_NAME visible in workflow logs | GitHub Actions | LOW | HIGH | LOW |

---

## 3. Detailed Findings & Remediations

### S-01 — GCP Service Account JSON Key in GitHub Secret
**Severity:** HIGH
**Component:** GCP IAM, GitHub Actions

**Risk:**
A long-lived JSON SA key stored in GitHub Secrets is a high-value exfiltration target. If leaked (via misconfigured fork permissions, a malicious PR, or a compromised GitHub account), an attacker gains persistent GCP access until the key is manually revoked. JSON keys do not auto-rotate.

**PoC Pragmatism:**
For this MVP, using `GCP_SA_KEY` as a GitHub Secret is acceptable *if* the SA has strictly minimal permissions (see §4). This is a deliberate MVP trade-off.

**Required SA Roles (minimum — least privilege):**
```
roles/artifactregistry.writer     # Push images to Artifact Registry only
roles/container.developer         # Deploy workloads to GKE
```
Do NOT grant `roles/editor`, `roles/owner`, `roles/iam.serviceAccountTokenCreator`, or any project-level write roles beyond the above.

**Long-term Remediation — Workload Identity Federation (keyless auth):**
```yaml
# No JSON key required — GitHub Actions OIDC token authenticates to GCP directly
- uses: google-github-actions/auth@v2
  with:
    workload_identity_provider: 'projects/PROJECT_NUM/locations/global/workloadIdentityPools/POOL/providers/PROVIDER'
    service_account: 'github-actions@PROJECT.iam.gserviceaccount.com'
```

---

### S-02 — Spring Boot Actuator Endpoints Exposed Publicly (CRITICAL)
**Severity:** CRITICAL
**Component:** Spring Boot, GKE LoadBalancer

**Risk:**
By default, Spring Boot Actuator exposes many endpoints. With a public LoadBalancer IP and no ingress filtering:
- `/actuator/env` exposes all environment variables, including any injected secrets
- `/actuator/heapdump` allows full heap memory extraction
- `/actuator/shutdown` allows remote application termination
- `/actuator/beans`, `/actuator/mappings` expose internal application structure

**Remediation — restrict actuator in `application.properties`:**
```properties
# Only expose health and info — safe for external access
management.endpoints.web.exposure.include=health,info
management.endpoint.health.show-details=never
# Bind management port internally — do NOT expose via LoadBalancer Service
management.server.port=8081
server.port=8080
```

In the K8s Service definition, only expose port 8080. Port 8081 remains container-internal, accessible only to K8s liveness/readiness probes within the cluster.

---

### S-03 — Container Running as Root (CRITICAL)
**Severity:** CRITICAL
**Component:** Dockerfile, Kubernetes SecurityContext

**Risk:**
If the JVM process runs as root inside the container, a container escape exploit grants the attacker root on the underlying GKE node. This is the most common and impactful container misconfiguration.

**Remediation — Dockerfile non-root user pattern:**
```dockerfile
FROM eclipse-temurin:21-jre-alpine AS runtime

# Create a non-root system user and group
RUN addgroup -S appgroup && adduser -S appuser -G appgroup

WORKDIR /app
COPY --from=build /app/target/*.jar app.jar

# Drop to non-root before running the JVM
USER appuser

EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
```

**Remediation — Kubernetes SecurityContext:**
```yaml
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    runAsGroup: 1000
    fsGroup: 1000
  containers:
    - name: hello-world
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
```

---

### S-04 — No Resource Limits — Noisy-Neighbor / DoS
**Severity:** MEDIUM
**Component:** GKE, Kubernetes Deployment

**Risk:**
Without CPU and memory limits, a misbehaving or attacked pod can consume all node resources, starving other workloads and potentially triggering OOM kills cluster-wide. On GKE Autopilot, missing resource requests also affect scheduling.

**Remediation:**
```yaml
resources:
  requests:
    cpu: "100m"
    memory: "256Mi"
  limits:
    cpu: "500m"
    memory: "512Mi"
```

---

### S-05 — LoadBalancer Directly Exposes Service to Public Internet
**Severity:** MEDIUM
**Component:** GKE, Networking

**Risk:**
A `type: LoadBalancer` service on GKE provisions a GCP L4 Network Load Balancer with a public IP, exposing port 8080 to all internet traffic. There is no WAF, rate limiting, or DDoS protection at this layer. Any port the pod listens on that is included in the service spec is publicly reachable.

**PoC Pragmatism:** Acceptable for MVP demo. Acceptable for internal team testing if source ranges are restricted.

**Minimum mitigation for PoC — restrict to known IPs:**
```yaml
spec:
  type: LoadBalancer
  loadBalancerSourceRanges:
    - "YOUR_OFFICE_OR_HOME_IP/32"
```

**Production remediation:**
- Replace LoadBalancer with `type: ClusterIP` + GKE Ingress (L7) backed by Google Cloud Armor
- Enables WAF rules, rate limiting, and managed TLS

---

### S-06 — Maven Dependencies Not Scanned
**Severity:** MEDIUM
**Component:** Maven, pom.xml

**Risk:**
Transitive Maven dependencies can introduce known CVEs. Spring Boot's parent POM manages many versions, but direct dependencies and their transitive graph are not automatically audited. Without a scan step, a critically vulnerable library (e.g., Log4Shell-class vulnerabilities) ships to production.

**Remediation — add OWASP Dependency Check to pom.xml:**
```xml
<plugin>
  <groupId>org.owasp</groupId>
  <artifactId>dependency-check-maven</artifactId>
  <version>9.0.9</version>
  <configuration>
    <failBuildOnCVSS>9</failBuildOnCVSS>
  </configuration>
</plugin>
```

Alternatively, enable **GitHub Dependabot** for Maven in the repository settings — this provides automated PR-based dependency updates with CVE context.

---

### S-07 — Base Image CVE Accumulation
**Severity:** MEDIUM
**Component:** Dockerfile

**Risk:**
`eclipse-temurin:21-jre-alpine` accumulates OS-level CVEs over time. Pulling `latest` without a pinned digest means different builds may use different image layers, breaking reproducibility and making CVE tracking harder.

**Supply Chain Provenance Note:**
Eclipse Temurin is the official distribution from the Eclipse Adoptium project — it is well-governed, regularly patched, and a sound choice over arbitrary DockerHub JRE images. Risk here is low relative to other base image options.

**Remediation — pin base image digest:**
```dockerfile
# Pin to a specific digest for reproducible builds
FROM eclipse-temurin:21-jre-alpine@sha256:<current-digest>
```

**Remediation — add Trivy image scanning to CI pipeline:**
```yaml
- name: Scan image for CVEs
  uses: aquasecurity/trivy-action@0.19.0  # pin to SHA in production
  with:
    image-ref: '${{ env.IMAGE_URI }}'
    severity: 'CRITICAL,HIGH'
    exit-code: '1'  # fail the build on CRITICAL/HIGH findings
```

---

### S-08 — Unpinned Third-Party GitHub Actions
**Severity:** MEDIUM
**Component:** CI/CD Workflows

**Risk:**
Using `@v2` or `@main` tags for third-party Actions (e.g., `google-github-actions/auth@v2`) means a tag can be moved to point at malicious code. A supply chain attack on a popular Action could exfiltrate `GCP_SA_KEY` or other secrets.

**Remediation — pin Actions to full commit SHA:**
```yaml
# Instead of:
- uses: google-github-actions/auth@v2
# Use:
- uses: google-github-actions/auth@71fee32a0bb7e97b4d33d548e7d957010649d8fa  # v2.1.3
```

For MVP, `@v2` is acceptable with awareness. For any pipeline handling production secrets, SHA pinning is required.

---

### S-09 — No readOnlyRootFilesystem
**Severity:** LOW
**Component:** Kubernetes SecurityContext

**Risk:**
A writable root filesystem inside a container allows an attacker who achieves code execution to write backdoors, modify binaries, or establish persistence. Combined with a non-root user (S-03 remediation), this risk is substantially reduced, but defense-in-depth favors read-only root.

**Caveat:** Spring Boot may write temp files (e.g., Tomcat work directory). A `tmpfs` emptyDir volume mount is needed:
```yaml
containers:
  - name: hello-world
    securityContext:
      readOnlyRootFilesystem: true
    volumeMounts:
      - name: tmp
        mountPath: /tmp
volumes:
  - name: tmp
    emptyDir: {}
```

---

### S-10 — Non-Secret Variables Visible in Workflow Logs
**Severity:** LOW
**Component:** GitHub Actions

**Risk:**
`GCP_PROJECT_ID`, `GCP_REGION`, and `GKE_CLUSTER_NAME` are not secrets, but their presence in public workflow logs (for public repos) provides recon information to attackers targeting the GCP project.

**Remediation:**
- Store these as **GitHub Actions Variables** (not Secrets) — they are visible in the UI but not masked in logs. This is the correct classification.
- If the repository is public, be aware that these values are readable by anyone who can view workflow run logs.
- For a private repository, this is a non-issue.

---

## 4. GitHub Actions Secrets vs Variables Classification

| Name | Type | Rationale |
|------|------|----------|
| `GCP_SA_KEY` | **Secret** | JSON key — must never appear in logs or be accessible to PRs |
| `GCP_PROJECT_ID` | Variable | Non-sensitive identifier; needed in workflow steps |
| `GCP_REGION` | Variable | Non-sensitive configuration |
| `GKE_CLUSTER_NAME` | Variable | Non-sensitive configuration |
| `IMAGE_NAME` | Variable | Registry image path — not sensitive |

**GitHub Actions PR security:** Secrets are NOT passed to workflows triggered by pull requests from forks. Variables are. This is the correct default behavior — do not change `pull_request` triggers to `pull_request_target` without understanding the security implications.

---

## 5. Dockerfile Security Checklist

| Control | Requirement | Status (to be implemented) |
|---------|-------------|---------------------------|
| Non-root user | `USER appuser` directive after `adduser` | Required |
| Multi-stage build | Build tools not present in runtime image | Required |
| Minimal base image | `eclipse-temurin:21-jre-alpine` (JRE only, not JDK) | Required |
| No secrets in image | No `ARG`/`ENV` containing credentials | Required |
| No unnecessary packages | Alpine base — do not `apk add` anything not required | Required |
| Pinned base digest | `@sha256:<digest>` | Recommended |

**No secrets baked into image:** All configuration must be injected at runtime via Kubernetes environment variables or Secrets. The Dockerfile must contain no credentials, API keys, or connection strings.

---

## 6. Summary Recommendations for MVP

### Must-Do (block deployment if not done)
1. **S-03**: Add `USER appuser` to Dockerfile runtime stage — running as root is not acceptable even for PoC
2. **S-02**: Restrict Actuator to `health,info` only in `application.properties` — `/actuator/env` must not be publicly reachable
3. **S-01**: Ensure SA has only `artifactregistry.writer` + `container.developer` roles — verify before storing the key

### Should-Do (strongly recommended for PoC)
4. **S-04**: Add resource `limits` and `requests` to K8s Deployment manifest
5. **S-05**: Add `loadBalancerSourceRanges` to restrict public IP access to known CIDRs
6. **S-07**: Add Trivy scan step to CI workflow — even a non-blocking scan provides CVE visibility

### Future (post-MVP)
7. **S-01 future**: Migrate to Workload Identity Federation — eliminate the JSON key entirely
8. **S-08**: Pin all GitHub Actions to commit SHAs
9. **S-06**: Enable GitHub Dependabot for Maven dependency updates
10. **S-09**: Enable `readOnlyRootFilesystem` with `tmpfs` emptyDir volume

---

## 7. Cross-Cutting Concerns

- **Secrets must never appear in logs.** GitHub Actions masks values stored as Secrets, but be careful with derived values (e.g., do not `echo $GCP_SA_KEY` or pass it as a CLI argument where it appears in `ps` output).
- **Image tag strategy:** Using `<git-sha>` tags is good — it provides traceability. Avoid `latest`-only tags as they break rollback capability.
- **GKE Autopilot:** Autopilot enforces some security policies automatically (e.g., it restricts privileged containers). This aligns with the security posture here.
- **No staging/prod split for MVP:** All findings above apply to a single environment. When a prod environment is added, secrets, IAM, and network policies must be strictly separated.
