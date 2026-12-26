# shellcheck shell=bash
# Shared by the pipeline scripts. Source it; do not run it.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
CHART=$ROOT/deploy/helm/online-boutique
# Used by the scripts that source this file.
# shellcheck disable=SC2034
TRIVY_IMAGE=docker.io/aquasec/trivy@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36

services() { python3 "$ROOT/deploy/ci/images.py" list "$CHART/images-dev.yaml"; }

# Folder that holds the Dockerfile of a service.
build_context() {
  if [[ $1 == cartservice ]]; then echo "$ROOT/src/cartservice/src"; else echo "$ROOT/src/$1"; fi
}

# Image name without a tag. ACR_NAME comes from the Jenkins VM.
repository() { echo "${ACR_NAME:-local}.azurecr.io/online-boutique/$1"; }

# Toolchain image from the first FROM line of a Dockerfile, so tests and builds use the same version.
builder_image() {
  sed -nE 's/^FROM (--platform=[^ ]+ )?([^ ]+) AS builder$/\2/p' "$(build_context "$1")/Dockerfile" | head -1
}

azure_login() { az login --identity --client-id "$AZURE_CLIENT_ID" --output none; }

# Gives git and curl the GitHub token without putting it in a URL, a file or the log.
github_login() {
  { set +x; } 2>/dev/null
  GITHUB_TOKEN=$(az keyvault secret show --vault-name "$KEY_VAULT_NAME" --name github-credentials --query value --output tsv)
  export GITHUB_TOKEN GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=$ROOT/deploy/ci/askpass.sh
  git config user.name "boutique-jenkins"
  git config user.email "jenkins@localhost"
}
