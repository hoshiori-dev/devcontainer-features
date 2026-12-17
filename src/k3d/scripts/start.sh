#!/bin/sh
# Container start hook for the k3d feature (postStartCommand). Reads build options from
# /usr/local/share/k3d-feature/config, prepares /var/lib/k3d, creates or resumes the managed k3d cluster when
# Docker is available, configures DinD/DooD networking, and writes a verified /var/lib/k3d/kubeconfig.yaml.
# POSIX sh, because Alpine images ship no bash.
set -eu

# shellcheck source=/dev/null
. /usr/local/share/k3d-feature/lib.sh

main() {
  trap cleanup_runtime EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  if [ "$#" -eq 3 ] && [ "$1" = "--repair-state" ]; then
    repair_state_dir "$2" "$3"
    return 0
  fi
  [ "$#" -eq 0 ] || fail "unexpected arguments to start.sh"

  load_config
  if is_cluster_mode_off; then
    log "clusterMode is off; skipping cluster startup"
    return 0
  fi

  ensure_state_dir
  resolve_custom_config
  wait_for_docker
  if ! is_docker_available; then return 0; fi

  detect_docker_topology
  resolve_cluster_name
  check_dood_preconditions
  ensure_cluster
  connect_dood_network
  write_and_verify_kubeconfig
}

main "$@"
