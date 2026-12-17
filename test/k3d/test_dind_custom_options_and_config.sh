#!/usr/bin/env bash
# Scenario test_dind_custom_options_and_config: ubuntu24.04 (remoteUser vscode) with docker-in-docker:4,
# kubectl-helm-minikube:1, clusterName=custom-dev, disableComponents=traefik,servicelb, localRegistry=true, and
# ports=18080:80@loadbalancer. Also checks DEVCONTAINER_K3D_CONFIG_FILE validation and override behavior.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib

custom_cluster_running() {
  k3d cluster list --no-headers | awk '$1 == "custom-dev" { found=1 } END { exit !found }'
}
check "cluster custom-dev is running" custom_cluster_running

registry_running() {
  [[ "$(docker inspect --type container --format '{{.State.Running}}' k3d-custom-dev-registry)" == "true" ]]
}
check "k3d-custom-dev-registry container is running" registry_running

disable_components_applied() {
  local args
  args="$(docker inspect --type container --format '{{json .Args}}' k3d-custom-dev-server-0)"
  [[ "${args}" == *"--disable=traefik"* && "${args}" == *"--disable=servicelb"* ]]
}
check "disableComponents passes --disable=traefik and --disable=servicelb" disable_components_applied

check "ports maps host port 18080 on serverlb" \
  bash -c 'docker port k3d-custom-dev-serverlb 80/tcp | grep -q ":18080"'

check "kubectl get nodes succeeds against custom-dev" \
  kubectl wait --for=condition=Ready node --all --timeout=120s

missing_config_keeps_cluster() {
  local out rc
  set +e
  out="$(DEVCONTAINER_K3D_CONFIG_FILE="/tmp/does-not-exist.yaml" /usr/local/share/k3d-feature/start.sh 2>&1)"
  rc="$?"
  set -e
  [[ "${rc}" -ne 0 ]] \
    && [[ "${out}" == *"does-not-exist.yaml"* ]] \
    && custom_cluster_running
}
check "missing DEVCONTAINER_K3D_CONFIG_FILE fails without disturbing custom-dev" missing_config_keeps_cluster

delete_only_cleans_registry() {
  k3d-reset --delete-only \
    && ! docker inspect --type container k3d-custom-dev-registry >/dev/null 2>&1
}
check "k3d-reset --delete-only cleans up custom-dev and registry" delete_only_cleans_registry

custom_config_overrides_options() {
  local cfg_dir
  cfg_dir="$(mktemp -d)"
  cat >"${cfg_dir}/k3d.yaml" <<'YAML'
apiVersion: k3d.io/v1alpha5
kind: Simple
servers: 1
agents: 0
YAML
  DEVCONTAINER_K3D_CONFIG_FILE="${cfg_dir}/k3d.yaml" /usr/local/share/k3d-feature/start.sh
  kubectl wait --for=condition=Ready node --all --timeout=120s
  if docker inspect --type container k3d-custom-dev-registry >/dev/null 2>&1; then
    rm -rf "${cfg_dir}"
    return 1
  fi
  k3d-reset --delete-only
  rm -rf "${cfg_dir}"
}
check "DEVCONTAINER_K3D_CONFIG_FILE uses --config instead of synthesizing option flags" custom_config_overrides_options

custom_config_expands_env_and_comments() {
  local cfg_dir installer installed_ver
  installer="$(cd "$(dirname "$0")" && pwd)/_feature/install.sh"
  installed_ver="$(k3d --version | sed -n '1s/^k3d version v//p')"
  sudo -n env VERSION="${installed_ver}" CLUSTERNAME="" "${installer}" >/dev/null
  cfg_dir="$(mktemp -d)"
  cat >"${cfg_dir}/k3d-env.yaml" <<'YAML'
apiVersion: k3d.io/v1alpha5
kind: Simple
metadata: # cluster metadata comment
  name: ${TEST_K3D_CLUSTER} # inline comment
network: # comment-only empty value
servers: 1
agents: 0
YAML
  TEST_K3D_CLUSTER="env-dev" DEVCONTAINER_K3D_CONFIG_FILE="${cfg_dir}/k3d-env.yaml" \
    /usr/local/share/k3d-feature/start.sh
  k3d cluster list --no-headers | awk '$1 == "env-dev" { found=1 } END { exit !found }'
  kubectl wait --for=condition=Ready node --all --timeout=120s
  TEST_K3D_CLUSTER="env-dev" DEVCONTAINER_K3D_CONFIG_FILE="${cfg_dir}/k3d-env.yaml" k3d-reset --delete-only
  rm -rf "${cfg_dir}"
  if k3d cluster list --no-headers | awk '$1 == "env-dev" { found=1 } END { exit !found }'; then
    return 1
  fi
}
check "DEVCONTAINER_K3D_CONFIG_FILE expands env vars and handles inline YAML comments" \
  custom_config_expands_env_and_comments

reportResults
