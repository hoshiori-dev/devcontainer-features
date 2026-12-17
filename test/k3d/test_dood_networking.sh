#!/usr/bin/env bash
# Scenario test_dood_networking: ubuntu24.04 (remoteUser vscode) with docker-outside-of-docker:1 and
# kubectl-helm-minikube:1. Built with clusterMode=off so the EXIT cleanup trap is armed before any sibling
# container or network is created on the host Docker daemon.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib

test_dir="$(cd "$(dirname "$0")" && pwd)"
installer="${test_dir}/_feature/install.sh"
installed_ver="$(k3d --version | sed -n '1s/^k3d version v//p')"

cleanup_dood() {
  k3d-reset --delete-only >/dev/null 2>&1 || true
}
trap cleanup_dood EXIT

# Arm cleanup first, then switch clusterMode to auto and run the start hook.
sudo -n env VERSION="${installed_ver}" CLUSTERMODE="auto" "${installer}" >/dev/null
/usr/local/share/k3d-feature/start.sh

cluster_id="$(cat /var/lib/k3d/cluster-id)"
expected_cluster="dev-${cluster_id}"

dood_cluster_listed() {
  k3d cluster list --no-headers | awk -v name="${expected_cluster}" '$1 == name { found=1 } END { exit !found }'
}
check "DooD cluster uses dev-<8-char-id> default naming" dood_cluster_listed

kubeconfig_uses_serverlb() {
  grep -Eq "^[[:space:]]*server:[[:space:]]*https://k3d-${expected_cluster}-serverlb:6443[[:space:]]*$" \
    /var/lib/k3d/kubeconfig.yaml
}
check "kubeconfig points to k3d-<cluster>-serverlb:6443 over Docker network" kubeconfig_uses_serverlb

dood_nodes_ready() {
  kubectl wait --for=condition=Ready node --all --timeout=120s && kubectl get nodes
}
check "kubectl get nodes succeeds over DooD Docker network" dood_nodes_ready

dood_reset_reconnects() {
  k3d-reset \
    && kubectl wait --for=condition=Ready node --all --timeout=120s \
    && dood_cluster_listed
}
check "k3d-reset disconnects DooD network cleanly and recreates cluster" dood_reset_reconnects

dood_delete_only_removes_network() {
  k3d-reset --delete-only \
    && ! docker network inspect "k3d-${expected_cluster}" >/dev/null 2>&1
}
check "k3d-reset --delete-only removes cluster and k3d-managed network" dood_delete_only_removes_network

host_gateway_fails_when_missing() {
  local out rc
  if getent hosts host.docker.internal >/dev/null 2>&1; then
    echo 'host.docker.internal resolves in this environment; skipping absence check'
    return 0
  fi
  sudo -n env VERSION="${installed_ver}" DOODNETWORKING="host-gateway" "${installer}" >/dev/null
  set +e
  out="$(/usr/local/share/k3d-feature/start.sh 2>&1)"
  rc="$?"
  set -e
  printf '%s\n' "${out}"
  [[ "${rc}" -ne 0 ]] \
    && [[ "${out}" == *"host.docker.internal"* ]] \
    && [[ "${out}" == *"--add-host=host.docker.internal:host-gateway"* ]] \
    && ! dood_cluster_listed
}
check "host-gateway mode fails before cluster creation when host.docker.internal is absent" \
  host_gateway_fails_when_missing

reportResults
