#!/usr/bin/env bash
# Scenario test_dood_networking: ubuntu24.04 (remoteUser vscode) with docker-outside-of-docker:1 and
# kubectl-helm-minikube:1. Verifies DooD cluster naming (dev-<cluster-id>), Docker network kubeconfig endpoint,
# k3d-reset network disconnect & clean removal, and host-gateway failure when host.docker.internal is absent.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib

test_dir="$(cd "$(dirname "$0")" && pwd)"
installer="${test_dir}/_feature/install.sh"
cluster_id="$(cat /var/lib/k3d/cluster-id)"
expected_cluster="dev-${cluster_id}"

cleanup_dood() {
  k3d-reset --delete-only >/dev/null 2>&1 || true
}
trap cleanup_dood EXIT

check "DooD cluster uses dev-<8-char-id> default naming" bash -c "
  k3d cluster list --no-headers | awk '\$1 == \"${expected_cluster}\" { found=1 } END { exit !found }'
"
check "kubeconfig points to k3d-<cluster>-serverlb:6443 over Docker network" bash -c "
  grep -Eq '^[[:space:]]*server:[[:space:]]*https://k3d-${expected_cluster}-serverlb:6443[[:space:]]*$' \
    /var/lib/k3d/kubeconfig.yaml
"
check "kubectl get nodes succeeds over DooD Docker network" bash -c '
  kubectl wait --for=condition=Ready node --all --timeout=120s && kubectl get nodes
'

check "k3d-reset disconnects DooD network cleanly and recreates cluster" bash -c "
  k3d-reset \
    && kubectl wait --for=condition=Ready node --all --timeout=120s \
    && k3d cluster list --no-headers | awk '\$1 == \"${expected_cluster}\" { found=1 } END { exit !found }'
"

check "k3d-reset --delete-only removes cluster and k3d-managed network" bash -c "
  k3d-reset --delete-only \
    && ! docker network inspect \"k3d-${expected_cluster}\" >/dev/null 2>&1
"

check "host-gateway mode fails before cluster creation when host.docker.internal is absent" bash -c "
  if getent hosts host.docker.internal >/dev/null 2>&1; then
    echo 'host.docker.internal resolves in this environment; skipping absence check'
    exit 0
  fi
  installed_ver=\"\$(k3d --version | sed -n '1s/^k3d version v//p')\"
  sudo -n env VERSION=\"\${installed_ver}\" DOODNETWORKING=\"host-gateway\" \"${installer}\" >/dev/null
  set +e
  out=\"\$(/usr/local/share/k3d-feature/start.sh 2>&1)\"
  rc=\"\$?\"
  set -e
  echo \"\${out}\"
  [[ \"\${rc}\" -ne 0 ]] \
    && [[ \"\${out}\" == *\"host.docker.internal\"* ]] \
    && [[ \"\${out}\" == *\"--add-host=host.docker.internal:host-gateway\"* ]] \
    && ! k3d cluster list --no-headers | awk '\$1 == \"${expected_cluster}\" { found=1 } END { exit !found }'
"

reportResults
