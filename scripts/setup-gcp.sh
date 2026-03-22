#!/usr/bin/env bash
# setup-gcp.sh — Bootstrap GCP resources for the CI/CD pipeline PoC.
# Usage: PROJECT_ID=my-project bash scripts/setup-gcp.sh

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration — override via environment variables if needed
# ---------------------------------------------------------------------------
PROJECT_ID="${PROJECT_ID:-}"
REGION="${REGION:-us-central1}"
CLUSTER_NAME="${CLUSTER_NAME:-helloworld-cluster}"
REGISTRY_REPO="${REGISTRY_REPO:-helloworld}"
SA_NAME="${SA_NAME:-github-actions-sa}"
KEY_FILE="/tmp/github-actions-sa-key.json"

if [ -z "$PROJECT_ID" ]; then
  echo "ERROR: PROJECT_ID environment variable must be set."
  echo "Usage: PROJECT_ID=my-gcp-project bash scripts/setup-gcp.sh"
  exit 1
fi

echo "==> Using project: ${PROJECT_ID}"
echo "==> Region:        ${REGION}"
gcloud config set project "${PROJECT_ID}"

# ---------------------------------------------------------------------------
# 1. Enable required GCP APIs
# ---------------------------------------------------------------------------
echo "==> Enabling GCP APIs..."
gcloud services enable \
  container.googleapis.com \
  artifactregistry.googleapis.com \
  iam.googleapis.com \
  --project="${PROJECT_ID}"

# ---------------------------------------------------------------------------
# 2. Create Artifact Registry repository
# ---------------------------------------------------------------------------
echo "==> Creating Artifact Registry repository '${REGISTRY_REPO}'..."
if gcloud artifacts repositories describe "${REGISTRY_REPO}" \
    --location="${REGION}" --project="${PROJECT_ID}" &>/dev/null; then
  echo "    Repository already exists, skipping."
else
  gcloud artifacts repositories create "${REGISTRY_REPO}" \
    --repository-format=docker \
    --location="${REGION}" \
    --description="Docker images for helloworld-service CI/CD pipeline" \
    --project="${PROJECT_ID}"
fi

# ---------------------------------------------------------------------------
# 3. Create GKE Autopilot cluster
# ---------------------------------------------------------------------------
echo "==> Creating GKE Autopilot cluster '${CLUSTER_NAME}' in ${REGION}..."
if gcloud container clusters describe "${CLUSTER_NAME}" \
    --region="${REGION}" --project="${PROJECT_ID}" &>/dev/null; then
  echo "    Cluster already exists, skipping."
else
  gcloud container clusters create-auto "${CLUSTER_NAME}" \
    --region="${REGION}" \
    --project="${PROJECT_ID}" \
    --release-channel=regular
fi

# ---------------------------------------------------------------------------
# 4. Create Service Account with least-privilege roles
# ---------------------------------------------------------------------------
SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

echo "==> Creating Service Account '${SA_NAME}'..."
if gcloud iam service-accounts describe "${SA_EMAIL}" \
    --project="${PROJECT_ID}" &>/dev/null; then
  echo "    Service account already exists, skipping creation."
else
  gcloud iam service-accounts create "${SA_NAME}" \
    --display-name="GitHub Actions CI/CD SA" \
    --description="Least-privilege SA for GitHub Actions: push images and deploy to GKE" \
    --project="${PROJECT_ID}"
fi

echo "==> Binding IAM roles to service account..."
# roles/artifactregistry.writer — push Docker images to Artifact Registry
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/artifactregistry.writer" \
  --condition=None

# roles/container.developer — deploy workloads to GKE (no cluster admin)
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/container.developer" \
  --condition=None

# ---------------------------------------------------------------------------
# 5. Export SA key, base64-encode, and print GitHub Secrets instructions
# ---------------------------------------------------------------------------
echo "==> Exporting service account key..."
gcloud iam service-accounts keys create "${KEY_FILE}" \
  --iam-account="${SA_EMAIL}" \
  --project="${PROJECT_ID}"

B64_KEY=$(base64 -w 0 < "${KEY_FILE}")

echo ""
echo "================================================================"
echo " GitHub Repository Secrets to configure:"
echo "================================================================"
echo ""
echo "  Secret name : GCP_SA_KEY"
echo "  Secret value: (base64-encoded key printed below)"
echo ""
echo "${B64_KEY}"
echo ""
echo "  Secret name : GCP_PROJECT_ID"
echo "  Secret value: ${PROJECT_ID}"
echo ""
echo "  GCP_REGION is hardcoded to '${REGION}' in the workflow env."
echo "  Update .github/workflows/ci.yml if you use a different region."
echo ""
echo "================================================================"
echo " Next steps:"
echo "================================================================"
echo "  1. Copy the GCP_SA_KEY value above and add it to GitHub Secrets."
echo "  2. Add GCP_PROJECT_ID to GitHub Secrets."
echo "  3. Push to main to trigger the CI/CD pipeline."
echo "  4. After verifying the pipeline works, consider rotating or"
echo "     deleting this key and migrating to Workload Identity Federation."
echo ""

# ---------------------------------------------------------------------------
# 6. Delete the local key file (do not leave credentials on disk)
# ---------------------------------------------------------------------------
rm -f "${KEY_FILE}"
echo "==> Local key file deleted. Credentials exist only in GitHub Secrets."
echo "==> Setup complete."
