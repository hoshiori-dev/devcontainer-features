#!/bin/sh
# Resets (deletes and recreates, or deletes only with --delete-only) the k3d cluster managed by the k3d feature.
# Installed at /usr/local/bin/k3d-reset. POSIX sh, because Alpine images ship no bash.
set -eu

# shellcheck source=/dev/null
. /usr/local/share/k3d-feature/lib.sh

usage() {
  cat <<'EOF'
Usage: k3d-reset [--delete-only] [--help]

Delete and recreate the dev container's managed k3d cluster and isolated kubeconfig (/var/lib/k3d/kubeconfig.yaml).

Options:
  --delete-only  Delete the managed cluster and kubeconfig without recreating a new cluster
  --help         Show this help message and exit
EOF
}

main() {
  main_delete_only="false"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --help)
        usage
        return 0
        ;;
      --delete-only)
        main_delete_only="true"
        shift
        ;;
      *)
        fail "unknown argument \"$1\"; run k3d-reset --help for usage"
        ;;
    esac
  done

  trap cleanup_runtime EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  load_config
  ensure_state_dir
  resolve_custom_config
  wait_for_docker "required"
  detect_docker_topology
  resolve_cluster_name
  if [ "${main_delete_only}" != "true" ]; then
    check_dood_preconditions
  fi

  teardown_cluster
  if [ "${main_delete_only}" = "true" ]; then
    return 0
  fi

  ensure_cluster
  connect_dood_network
  write_and_verify_kubeconfig
}

main "$@"
