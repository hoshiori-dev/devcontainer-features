#!/usr/bin/env bash
# Scenario test_dind_cluster_lifecycle: ubuntu24.04 (remoteUser vscode) with docker-in-docker:4 and
# kubectl-helm-minikube:1 (minikube=none, helm=none). Verifies DinD cluster creation (dev), isolated
# KUBECONFIG, untouched user .kube/config, idempotent start.sh, stopped-cluster resume, k3d-reset, and --delete-only.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib

readonly KUBECONFIG_PATH="/var/lib/k3d/kubeconfig.yaml"
readonly START_SCRIPT="/usr/local/share/k3d-feature/start.sh"

check "KUBECONFIG points to /var/lib/k3d/kubeconfig.yaml" test "${KUBECONFIG:-}" = "${KUBECONFIG_PATH}"

kubeconfig_owned_0600() {
  [[ -f "${KUBECONFIG_PATH}" && ! -L "${KUBECONFIG_PATH}" ]] \
    && [[ "$(stat -c '%u:%a' "${KUBECONFIG_PATH}")" == "$(id -u):600" ]]
}
check "/var/lib/k3d/kubeconfig.yaml exists with mode 0600 owned by remote user" kubeconfig_owned_0600

check "kubeconfig server points at 127.0.0.1 in DinD mode" \
  grep -Eq '^[[:space:]]*server:[[:space:]]*https://127\.0\.0\.1:[0-9]+' "${KUBECONFIG_PATH}"

cluster_dev_listed() {
  k3d cluster list --no-headers | awk '$1 == "dev" { found=1 } END { exit !found }'
}
check "default DinD cluster is named dev" cluster_dev_listed

nodes_ready() {
  kubectl wait --for=condition=Ready node --all --timeout=120s && kubectl get nodes
}
check "kubectl get nodes reports Ready using isolated KUBECONFIG" nodes_ready
check "user .kube/config was not created by cluster startup" test ! -e "${HOME}/.kube/config"

# Create a sentinel .kube/config and a Kubernetes resource to verify idempotent restart preserves both.
mkdir -p "${HOME}/.kube"
printf 'sentinel: keep-untouched\n' >"${HOME}/.kube/config"
sentinel_sha="$(sha256sum "${HOME}/.kube/config" | awk '{ print $1 }')"
kubectl create configmap k3d-feature-keep --from-literal=state=present

sentinel_unchanged() {
  [[ "$(sha256sum "${HOME}/.kube/config" | awk '{ print $1 }')" == "${sentinel_sha}" ]]
}

repeated_start_preserves_state() {
  "${START_SCRIPT}" \
    && sentinel_unchanged \
    && [[ "$(kubectl get configmap k3d-feature-keep -o jsonpath='{.data.state}')" == "present" ]]
}
check "repeated start.sh exits 0 and preserves workload and user .kube/config" repeated_start_preserves_state

resume_stopped_cluster() {
  k3d cluster stop dev \
    && "${START_SCRIPT}" \
    && kubectl wait --for=condition=Ready node --all --timeout=120s \
    && [[ "$(kubectl get configmap k3d-feature-keep -o jsonpath='{.data.state}')" == "present" ]]
}
check "start.sh resumes a stopped cluster and keeps workloads" resume_stopped_cluster

reset_rebuilds_clean() {
  KUBECONFIG="${HOME}/.kube/config" k3d-reset \
    && kubectl wait --for=condition=Ready node --all --timeout=120s \
    && ! kubectl get configmap k3d-feature-keep >/dev/null 2>&1 \
    && sentinel_unchanged
}
check "k3d-reset rebuilds a fresh clean cluster and keeps overridden user .kube/config untouched" reset_rebuilds_clean

delete_only_removes_all() {
  env -u KUBECONFIG k3d-reset --delete-only \
    && ! cluster_dev_listed \
    && [[ ! -e "${KUBECONFIG_PATH}" ]] \
    && sentinel_unchanged
}
check "k3d-reset --delete-only deletes cluster, removes kubeconfig, and leaves unset KUBECONFIG untouched" \
  delete_only_removes_all

reportResults
