#!/bin/sh
# Scenario test_cluster_mode_on_without_docker: debian:13 without Docker. Verifies k3d-reset --help/invalid args,
# k3d-reset failing without Docker when clusterMode=off, start.sh failing without Docker when clusterMode=on,
# missing DEVCONTAINER_K3D_CONFIG_FILE failing clearly, and remote DOCKER_HOST without kubeAPI.host failing clearly.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

test_dir="$(cd "$(dirname "$0")" && pwd)"
installer="${test_dir}/_feature/install.sh"
installed_ver="$(k3d --version | sed -n '1s/^k3d version v//p')"

check "k3d-reset --help exits 0" k3d-reset --help

invalid_reset_flag_fails() {
  set +e
  k3d-reset --unknown-flag >/dev/null 2>&1
  rc="$?"
  set -e
  [ "${rc}" -ne 0 ]
}
check "k3d-reset rejects unknown flags non-zero" invalid_reset_flag_fails

reset_requires_docker_even_when_off() {
  set +e
  k3d-reset >/dev/null 2>&1
  rc="$?"
  set -e
  [ "${rc}" -ne 0 ]
}
check "k3d-reset exits non-zero without Docker even when clusterMode is off" reset_requires_docker_even_when_off

cluster_mode_on_fails_without_docker() {
  env VERSION="${installed_ver}" CLUSTERMODE="on" "${installer}" >/dev/null
  set +e
  out="$("${K3D_START}" 2>&1)"
  rc="$?"
  set -e
  printf '%s\n' "${out}"
  [ "${rc}" -ne 0 ]
}
check "start.sh exits non-zero without Docker when clusterMode is on" cluster_mode_on_fails_without_docker

missing_config_file_fails() {
  set +e
  out="$(DEVCONTAINER_K3D_CONFIG_FILE="/nonexistent/k3d-missing.yaml" "${K3D_START}" 2>&1)"
  rc="$?"
  set -e
  printf '%s\n' "${out}"
  [ "${rc}" -ne 0 ] && printf '%s\n' "${out}" | grep -q 'k3d-missing.yaml'
}
check "missing DEVCONTAINER_K3D_CONFIG_FILE fails naming the path" missing_config_file_fails

remote_docker_host_fails_without_kubeapi_host() {
  stub_dir="$(mktemp -d)"
  cat >"${stub_dir}/docker" <<'STUB'
#!/bin/sh
case "${1-}" in
  info) exit 0 ;;
  inspect) exit 1 ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "${stub_dir}/docker"
  set +e
  out="$(env PATH="${stub_dir}:${PATH}" DOCKER_HOST="tcp://198.51.100.10:2376" "${K3D_START}" 2>&1)"
  rc="$?"
  set -e
  rm -rf "${stub_dir}"
  printf '%s\n' "${out}"
  [ "${rc}" -ne 0 ] && printf '%s\n' "${out}" | grep -q 'DOCKER_HOST'
}
check "remote DOCKER_HOST fails clearly without kubeAPI.host" remote_docker_host_fails_without_kubeapi_host

reportResults
