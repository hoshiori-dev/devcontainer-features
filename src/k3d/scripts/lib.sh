# shellcheck shell=sh
# Shared POSIX sh library for /usr/local/share/k3d-feature/start.sh and /usr/local/bin/k3d-reset.

readonly K3D_BIN="/usr/local/bin/k3d"
readonly SHARE_DIR="/usr/local/share/k3d-feature"
readonly CONFIG_FILE="${SHARE_DIR}/config"
readonly START_HOOK="${SHARE_DIR}/start.sh"
readonly STATE_DIR="/var/lib/k3d"
readonly CLUSTER_ID_FILE="/var/lib/k3d/cluster-id"
readonly KUBECONFIG_FILE="/var/lib/k3d/kubeconfig.yaml"
readonly DOCKER_READY_TIMEOUT=60
readonly API_READY_TIMEOUT=30
readonly DOCKER_GUIDANCE="add ghcr.io/devcontainers/features/docker-in-docker:4 or \
ghcr.io/devcontainers/features/docker-outside-of-docker:1 to devcontainer.json"

cfg_cluster_mode=""
cfg_cluster_name=""
cfg_k3s_image=""
cfg_servers=""
cfg_agents=""
cfg_disable_components=""
cfg_ports=""
cfg_local_registry=""
cfg_dood_networking=""

custom_config=""
config_metadata_name=""
config_network=""
config_kubeapi_host=""

cluster_id=""
cluster_name=""
docker_available="false"
runtime_topology=""
self_container_id=""
dood_shared_network=""
ca_tmp_file=""

log() {
  printf 'k3d: %s\n' "$*"
}

fail() {
  printf 'k3d: error: %s\n' "$*" >&2
  exit 1
}

# Removes temporary files created by runtime verification on exit.
cleanup_runtime() {
  if [ -n "${ca_tmp_file}" ]; then rm -f "${ca_tmp_file}"; fi
}

# Reads root-owned build-time option key=value pairs from CONFIG_FILE without sourcing or eval.
load_config() {
  if [ ! -f "${CONFIG_FILE}" ] || [ -L "${CONFIG_FILE}" ] || [ ! -r "${CONFIG_FILE}" ]; then
    fail "missing or unreadable feature configuration ${CONFIG_FILE}"
  fi
  if [ "$(stat -c '%u' "${CONFIG_FILE}")" != "0" ]; then
    fail "${CONFIG_FILE} is not owned by root; reinstall the k3d feature"
  fi
  while IFS='=' read -r load_config_key load_config_val || [ -n "${load_config_key}" ]; do
    case "${load_config_key}" in
      '' | '#'*) continue ;;
      clusterMode) cfg_cluster_mode="${load_config_val}" ;;
      clusterName) cfg_cluster_name="${load_config_val}" ;;
      k3sImage) cfg_k3s_image="${load_config_val}" ;;
      servers) cfg_servers="${load_config_val}" ;;
      agents) cfg_agents="${load_config_val}" ;;
      disableComponents) cfg_disable_components="${load_config_val}" ;;
      ports) cfg_ports="${load_config_val}" ;;
      localRegistry) cfg_local_registry="${load_config_val}" ;;
      doodNetworking) cfg_dood_networking="${load_config_val}" ;;
      *) fail "unexpected configuration key \"${load_config_key}\" in ${CONFIG_FILE}" ;;
    esac
  done <"${CONFIG_FILE}"
  if [ -z "${cfg_cluster_mode}" ] || [ -z "${cfg_servers}" ] || [ -z "${cfg_agents}" ] \
    || [ -z "${cfg_local_registry}" ] || [ -z "${cfg_dood_networking}" ]; then
    fail "incomplete configuration in ${CONFIG_FILE}; reinstall the k3d feature"
  fi
}

# Succeeds when the configured clusterMode is off.
is_cluster_mode_off() {
  [ "${cfg_cluster_mode}" = "off" ]
}

# Succeeds when Docker was found and became ready.
is_docker_available() {
  [ "${docker_available}" = "true" ]
}

# Repairs ownership and 0700/0600 permissions inside STATE_DIR. Must only run as root with numeric uid/gid.
repair_state_dir() {
  repair_state_dir_uid="$1"
  repair_state_dir_gid="$2"
  [ "$(id -u)" = "0" ] || fail "state repair requires root privileges"
  case "${repair_state_dir_uid}" in '' | *[!0-9]*) fail "invalid UID \"${repair_state_dir_uid}\"" ;; esac
  case "${repair_state_dir_gid}" in '' | *[!0-9]*) fail "invalid GID \"${repair_state_dir_gid}\"" ;; esac
  if [ -n "${SUDO_UID-}" ]; then
    if [ "${repair_state_dir_uid}" != "${SUDO_UID}" ] || [ "${repair_state_dir_gid}" != "${SUDO_GID-}" ]; then
      fail "state repair UID/GID must match invoking sudo caller"
    fi
  fi
  if [ -L "${STATE_DIR}" ]; then fail "${STATE_DIR} is a symlink; resolve state directory manually"; fi
  if [ -e "${STATE_DIR}" ] && [ ! -d "${STATE_DIR}" ]; then
    fail "${STATE_DIR} exists and is not a directory"
  fi
  # Lock directory ownership to root first so a non-root process cannot swap entries during file repair.
  mkdir -p "${STATE_DIR}"
  chown -h 0:0 "${STATE_DIR}"
  chmod 0700 "${STATE_DIR}"
  for repair_state_dir_file in "${CLUSTER_ID_FILE}" "${KUBECONFIG_FILE}"; do
    if [ -L "${repair_state_dir_file}" ]; then
      fail "${repair_state_dir_file} is a symlink; resolve it manually"
    fi
    if [ -f "${repair_state_dir_file}" ]; then
      chown -h "${repair_state_dir_uid}:${repair_state_dir_gid}" "${repair_state_dir_file}"
      chmod 0600 "${repair_state_dir_file}"
    fi
  done
  chown -h "${repair_state_dir_uid}:${repair_state_dir_gid}" "${STATE_DIR}"
  chmod 0700 "${STATE_DIR}"
}

# Ensures STATE_DIR belongs to the invoking user with mode 0700 (using sudo -n only when repair is needed) and
# initializes persistent 8-hex-char CLUSTER_ID_FILE once when absent.
ensure_state_dir() {
  ensure_state_dir_uid="$(id -u)"
  ensure_state_dir_gid="$(id -g)"
  ensure_state_dir_need_root="false"
  ensure_state_dir_need_chmod="false"

  for ensure_state_dir_link in "${STATE_DIR}" "${CLUSTER_ID_FILE}" "${KUBECONFIG_FILE}"; do
    if [ -L "${ensure_state_dir_link}" ]; then
      fail "${ensure_state_dir_link} is a symlink; remove it and retry"
    fi
  done

  if [ ! -e "${STATE_DIR}" ]; then
    ensure_state_dir_need_root="true"
  elif [ ! -d "${STATE_DIR}" ]; then
    fail "${STATE_DIR} exists and is not a directory"
  else
    if [ "$(stat -c '%u' "${STATE_DIR}")" != "${ensure_state_dir_uid}" ]; then
      ensure_state_dir_need_root="true"
    elif [ "$(stat -c '%a' "${STATE_DIR}")" != "700" ]; then
      ensure_state_dir_need_chmod="true"
    fi
    for ensure_state_dir_file in "${CLUSTER_ID_FILE}" "${KUBECONFIG_FILE}"; do
      if [ -e "${ensure_state_dir_file}" ]; then
        if [ ! -f "${ensure_state_dir_file}" ]; then
          fail "${ensure_state_dir_file} exists and is not a regular file"
        fi
        if [ "$(stat -c '%u' "${ensure_state_dir_file}")" != "${ensure_state_dir_uid}" ]; then
          ensure_state_dir_need_root="true"
        fi
      fi
    done
  fi

  if [ "${ensure_state_dir_need_root}" = "true" ]; then
    if [ "${ensure_state_dir_uid}" = "0" ]; then
      repair_state_dir "${ensure_state_dir_uid}" "${ensure_state_dir_gid}"
    else
      command -v sudo >/dev/null 2>&1 \
        || fail "cannot repair ${STATE_DIR} ownership without sudo; grant passwordless sudo or chown ${STATE_DIR}"
      log "repairing ownership of ${STATE_DIR} for UID ${ensure_state_dir_uid}"
      sudo -n "${START_HOOK}" --repair-state "${ensure_state_dir_uid}" "${ensure_state_dir_gid}" \
        || fail "failed to repair ${STATE_DIR} ownership with sudo -n; fix permissions on ${STATE_DIR}"
    fi
  elif [ "${ensure_state_dir_need_chmod}" = "true" ]; then
    chmod 0700 "${STATE_DIR}"
  fi

  if [ -f "${CLUSTER_ID_FILE}" ]; then
    cluster_id="$(tr -d ' \t\r\n' <"${CLUSTER_ID_FILE}")"
    case "${cluster_id}" in
      [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
      *)
        fail "${CLUSTER_ID_FILE} contains invalid cluster ID \"${cluster_id}\"; remove it to regenerate"
        ;;
    esac
  else
    cluster_id="$(dd if=/dev/urandom bs=4 count=1 2>/dev/null | od -An -tx1 | tr -d ' \t\r\n')"
    case "${cluster_id}" in
      [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
      *) fail "failed to generate 8-hex-character cluster ID in ${CLUSTER_ID_FILE}" ;;
    esac
    ensure_state_dir_tmp="$(mktemp "${STATE_DIR}/.cluster-id.XXXXXX")"
    printf '%s\n' "${cluster_id}" >"${ensure_state_dir_tmp}"
    chmod 0600 "${ensure_state_dir_tmp}"
    mv -f "${ensure_state_dir_tmp}" "${CLUSTER_ID_FILE}"
  fi
}

# Validates DEVCONTAINER_K3D_CONFIG_FILE when set and reads metadata.name, network, and kubeAPI.host from it.
resolve_custom_config() {
  resolve_custom_config_raw="${DEVCONTAINER_K3D_CONFIG_FILE-}"
  [ -n "${resolve_custom_config_raw}" ] || return 0

  case "${resolve_custom_config_raw}" in
    /*) custom_config="${resolve_custom_config_raw}" ;;
    *) custom_config="$(pwd)/${resolve_custom_config_raw}" ;;
  esac

  if [ ! -e "${custom_config}" ]; then
    fail "DEVCONTAINER_K3D_CONFIG_FILE \"${custom_config}\" does not exist"
  fi
  if [ ! -f "${custom_config}" ] || [ -L "${custom_config}" ]; then
    fail "DEVCONTAINER_K3D_CONFIG_FILE \"${custom_config}\" is not a regular file"
  fi
  if [ ! -r "${custom_config}" ]; then
    fail "DEVCONTAINER_K3D_CONFIG_FILE \"${custom_config}\" is not readable"
  fi
  case "${custom_config}" in
    *.yaml | *.yml) ;;
    *) fail "DEVCONTAINER_K3D_CONFIG_FILE \"${custom_config}\" must have a .yaml or .yml extension" ;;
  esac

  resolve_custom_config_parsed="$(awk '
    function expand_env(s,    out, pos, rest, ch, name, end_idx) {
      out = ""
      while ((pos = index(s, "$")) > 0) {
        out = out substr(s, 1, pos - 1)
        rest = substr(s, pos + 1)
        ch = substr(rest, 1, 1)
        if (ch == "$") {
          out = out "$"
          s = substr(rest, 2)
        } else if (ch == "{") {
          end_idx = index(rest, "}")
          if (end_idx > 2) {
            name = substr(rest, 2, end_idx - 2)
            if (name in ENVIRON) out = out ENVIRON[name]
            s = substr(rest, end_idx + 1)
          } else {
            out = out "${"
            s = substr(rest, 2)
          }
        } else if (match(rest, /^[A-Za-z_][A-Za-z0-9_]*/)) {
          name = substr(rest, 1, RLENGTH)
          if (name in ENVIRON) out = out ENVIRON[name]
          s = substr(rest, RLENGTH + 1)
        } else {
          out = out "$"
          s = rest
        }
      }
      return out s
    }
    function clean(s) {
      sub(/\r$/, "", s)
      sub(/^[ \t]+/, "", s)
      if (s ~ /^"/) {
        sub(/^"/, "", s)
        sub(/".*$/, "", s)
        return s
      }
      if (s ~ /^'\''/) {
        sub(/^'\''/, "", s)
        sub(/'\''.*$/, "", s)
        return s
      }
      sub(/^#.*$/, "", s)
      sub(/[ \t]+#.*$/, "", s)
      sub(/[ \t]+$/, "", s)
      return s
    }
    {
      line = expand_env($0)
      sub(/\r$/, "", line)
      if (line ~ /^[ \t]*$/ || line ~ /^[ \t]*#/) next
      match(line, /^[ ]*/)
      indent = RLENGTH
      trimmed = substr(line, indent + 1)
      if (indent == 0) {
        section = ""
        if (trimmed ~ /^metadata:[ \t]*(#.*)?$/) { section = "metadata"; next }
        if (trimmed ~ /^kubeAPI:[ \t]*(#.*)?$/) { section = "kubeAPI"; next }
        if (trimmed ~ /^network:[ \t]*/) {
          val = substr(trimmed, index(trimmed, ":") + 1)
          network = clean(val)
          next
        }
      } else if (section == "metadata" && trimmed ~ /^name:[ \t]*/) {
        val = substr(trimmed, index(trimmed, ":") + 1)
        meta_name = clean(val)
      } else if (section == "kubeAPI" && trimmed ~ /^host:[ \t]*/) {
        val = substr(trimmed, index(trimmed, ":") + 1)
        kubeapi_host = clean(val)
      }
    }
    END {
      printf "name=%s\nnetwork=%s\nkubeapi_host=%s\n", meta_name, network, kubeapi_host
    }
  ' "${custom_config}")"

  while IFS='=' read -r resolve_custom_config_k resolve_custom_config_v; do
    case "${resolve_custom_config_k}" in
      name) config_metadata_name="${resolve_custom_config_v}" ;;
      network) config_network="${resolve_custom_config_v}" ;;
      kubeapi_host) config_kubeapi_host="${resolve_custom_config_v}" ;;
    esac
  done <<EOF
${resolve_custom_config_parsed}
EOF
}

# Waits up to DOCKER_READY_TIMEOUT seconds for a reachable Docker Engine when configured. Sets ${docker_available}.
# Optional $1 overrides cfg_cluster_mode (e.g. "required").
wait_for_docker() {
  wait_for_docker_mode="${1:-${cfg_cluster_mode}}"
  docker_available="false"

  if ! command -v docker >/dev/null 2>&1; then
    if [ "${wait_for_docker_mode}" = "auto" ]; then
      log "docker CLI not found; skipping cluster startup (${DOCKER_GUIDANCE})"
      return 0
    fi
    fail "docker CLI not found; ${DOCKER_GUIDANCE}"
  fi

  if docker info >/dev/null 2>&1; then
    docker_available="true"
    return 0
  fi

  wait_for_docker_configured="false"
  if [ -n "${DOCKER_HOST:-}" ] || [ -e /var/run/docker.sock ] || [ -S /var/run/docker-host.sock ] \
    || [ -x /usr/local/share/docker-init.sh ]; then
    wait_for_docker_configured="true"
  fi

  if [ "${wait_for_docker_configured}" = "false" ]; then
    if [ "${wait_for_docker_mode}" = "auto" ]; then
      log "no Docker socket or DOCKER_HOST configured; skipping cluster startup (${DOCKER_GUIDANCE})"
      return 0
    fi
    fail "no reachable Docker Engine found; ${DOCKER_GUIDANCE}"
  fi

  log "waiting up to ${DOCKER_READY_TIMEOUT}s for the Docker Engine to become ready"
  wait_for_docker_elapsed=0
  while [ "${wait_for_docker_elapsed}" -lt "${DOCKER_READY_TIMEOUT}" ]; do
    if docker info >/dev/null 2>&1; then
      docker_available="true"
      return 0
    fi
    sleep 1
    wait_for_docker_elapsed=$((wait_for_docker_elapsed + 1))
  done

  docker info >&2 || true
  fail "Docker Engine did not become ready within ${DOCKER_READY_TIMEOUT}s;" \
    "check docker-in-docker or socket permissions"
}

# Detects DinD, DooD (host vs bridge, plus any user-defined network), or remote DOCKER_HOST.
detect_docker_topology() {
  detect_docker_topology_candidates=""
  if [ -r /proc/self/mountinfo ]; then
    detect_docker_topology_cid="$(awk '
      {
        for (i = 1; i <= NF; i++) {
          if (match($i, /\/containers\/[0-9a-f]+\//)) {
            cid = substr($i, RSTART + 12, RLENGTH - 13)
            if (length(cid) == 64) {
              print cid
              exit
            }
          }
        }
      }
    ' /proc/self/mountinfo)"
    if [ -n "${detect_docker_topology_cid}" ]; then
      detect_docker_topology_candidates="${detect_docker_topology_cid}"
    fi
  fi
  if [ -r /proc/self/cgroup ]; then
    detect_docker_topology_cg="$(awk '
      {
        line = $0
        while (match(line, /[0-9a-f]+/)) {
          tok = substr(line, RSTART, RLENGTH)
          if (length(tok) == 64) {
            print tok
            exit
          }
          line = substr(line, RSTART + RLENGTH)
        }
      }
    ' /proc/self/cgroup)"
    if [ -n "${detect_docker_topology_cg}" ]; then
      detect_docker_topology_candidates="${detect_docker_topology_candidates} ${detect_docker_topology_cg}"
    fi
  fi
  if [ -n "${HOSTNAME:-}" ]; then
    detect_docker_topology_candidates="${detect_docker_topology_candidates} ${HOSTNAME}"
  fi
  detect_docker_topology_uname_n="$(uname -n 2>/dev/null || true)"
  if [ -n "${detect_docker_topology_uname_n}" ]; then
    detect_docker_topology_candidates="${detect_docker_topology_candidates} ${detect_docker_topology_uname_n}"
  fi

  self_container_id=""
  set -f
  for detect_docker_topology_cand in ${detect_docker_topology_candidates}; do
    if detect_docker_topology_found="$(
      docker inspect --type container --format '{{.Id}}' "${detect_docker_topology_cand}" 2>/dev/null
    )"; then
      self_container_id="${detect_docker_topology_found}"
      break
    fi
  done
  set +f

  if [ -n "${self_container_id}" ]; then
    detect_docker_topology_net_mode="$(
      docker inspect --type container --format '{{.HostConfig.NetworkMode}}' "${self_container_id}"
    )"
    if [ "${detect_docker_topology_net_mode}" = "host" ]; then
      runtime_topology="dood-host"
    else
      runtime_topology="dood-bridge"
      detect_docker_topology_nets="$(
        docker inspect --type container \
          --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' "${self_container_id}"
      )"
      dood_shared_network=""
      set -f
      for detect_docker_topology_net in ${detect_docker_topology_nets}; do
        case "${detect_docker_topology_net}" in
          bridge | host | none | k3d-*) continue ;;
        esac
        detect_docker_topology_driver="$(
          docker network inspect --format '{{.Driver}}' "${detect_docker_topology_net}" 2>/dev/null || true
        )"
        case "${detect_docker_topology_driver}" in
          bridge | overlay)
            dood_shared_network="${detect_docker_topology_net}"
            break
            ;;
        esac
      done
      set +f
    fi
    return 0
  fi

  case "${DOCKER_HOST:-}" in
    "" | unix://*)
      runtime_topology="dind"
      ;;
    *)
      runtime_topology="remote"
      ;;
  esac
}

# Resolves ${cluster_name} from option, custom config metadata.name, or topology default (dev vs dev-<cluster_id>).
resolve_cluster_name() {
  if [ -n "${cfg_cluster_name}" ]; then
    cluster_name="${cfg_cluster_name}"
  elif [ -n "${custom_config}" ] && [ -n "${config_metadata_name}" ]; then
    cluster_name="${config_metadata_name}"
  elif [ "${runtime_topology}" = "dood-bridge" ] || [ "${runtime_topology}" = "dood-host" ]; then
    cluster_name="dev-${cluster_id}"
  else
    cluster_name="dev"
  fi
}

# Succeeds when host.docker.internal resolves in DNS or /etc/hosts.
host_docker_internal_resolves() {
  if command -v getent >/dev/null 2>&1 && getent hosts host.docker.internal >/dev/null 2>&1; then
    return 0
  fi
  if command -v nslookup >/dev/null 2>&1 && nslookup host.docker.internal >/dev/null 2>&1; then
    return 0
  fi
  awk '
    /^[ \t]*#/ || /^[ \t]*$/ { next }
    {
      for (i = 2; i <= NF; i++) {
        if ($i == "host.docker.internal") found = 1
      }
    }
    END { exit !found }
  ' /etc/hosts 2>/dev/null
}

# Succeeds when host-gateway TLS SAN and kubeconfig rewriting apply (DooD bridge, or remote without kubeAPI.host).
uses_host_gateway() {
  [ "${cfg_dood_networking}" = "host-gateway" ] || return 1
  if [ "${runtime_topology}" = "dood-bridge" ]; then return 0; fi
  [ "${runtime_topology}" = "remote" ] && [ -z "${config_kubeapi_host}" ]
}

# Checks DooD and remote DOCKER_HOST preconditions before creating or modifying any cluster.
check_dood_preconditions() {
  if uses_host_gateway; then
    host_docker_internal_resolves \
      || fail "doodNetworking is host-gateway but host.docker.internal does not resolve;" \
        "add \"runArgs\": [\"--add-host=host.docker.internal:host-gateway\"] to devcontainer.json"
  fi
  if [ "${runtime_topology}" = "remote" ] && [ "${cfg_dood_networking}" != "host-gateway" ]; then
    if [ -z "${custom_config}" ] || [ -z "${config_kubeapi_host}" ]; then
      fail "DOCKER_HOST targets a remote daemon where this container is absent;" \
        "set DEVCONTAINER_K3D_CONFIG_FILE with a reachable kubeAPI.host"
    fi
  fi
}

# Creates or starts the managed k3d cluster, preserving workloads when already running.
ensure_cluster() {
  ensure_cluster_list="$(KUBECONFIG="${KUBECONFIG_FILE}" "${K3D_BIN}" cluster list --no-headers)" \
    || fail "failed to list k3d clusters"
  ensure_cluster_line="$(printf '%s\n' "${ensure_cluster_list}" \
    | awk -v target="${cluster_name}" '$1 == target { print $1 " " $2 " " $3 " " $4; exit }')"

  if [ -n "${ensure_cluster_line}" ]; then
    ensure_cluster_servers="$(printf '%s\n' "${ensure_cluster_line}" | awk '{ print $2 }')"
    ensure_cluster_agents="$(printf '%s\n' "${ensure_cluster_line}" | awk '{ print $3 }')"
    ensure_cluster_lb="$(printf '%s\n' "${ensure_cluster_line}" | awk '{ print $4 }')"
    ensure_cluster_needs_start="false"
    if [ "${ensure_cluster_servers%/*}" != "${ensure_cluster_servers#*/}" ] \
      || [ "${ensure_cluster_agents%/*}" != "${ensure_cluster_agents#*/}" ]; then
      ensure_cluster_needs_start="true"
    elif [ "${ensure_cluster_lb}" = "true" ]; then
      ensure_cluster_lb_running="$(
        docker inspect --type container --format '{{.State.Running}}' \
          "k3d-${cluster_name}-serverlb" 2>/dev/null || true
      )"
      if [ "${ensure_cluster_lb_running}" != "true" ]; then
        ensure_cluster_needs_start="true"
      fi
    fi
    if [ "${ensure_cluster_needs_start}" = "true" ]; then
      log "starting stopped k3d cluster \"${cluster_name}\""
      KUBECONFIG="${KUBECONFIG_FILE}" "${K3D_BIN}" cluster start "${cluster_name}" --wait \
        || fail "failed to start k3d cluster \"${cluster_name}\""
    else
      log "k3d cluster \"${cluster_name}\" is already running; preserving workloads"
    fi
    return 0
  fi

  set --
  if [ -n "${custom_config}" ]; then
    if [ -n "${cfg_cluster_name}" ] || [ -z "${config_metadata_name}" ]; then
      set -- "$@" "${cluster_name}"
    fi
    set -- "$@" --config "${custom_config}" --wait --kubeconfig-update-default=false \
      --kubeconfig-switch-context=false
    if [ "${runtime_topology}" = "dood-bridge" ] && [ "${cfg_dood_networking}" != "host-gateway" ] \
      && [ -n "${dood_shared_network}" ] && [ -z "${config_network}" ]; then
      set -- "$@" --network "${dood_shared_network}"
    fi
  else
    set -- "$@" "${cluster_name}" --servers "${cfg_servers}" --agents "${cfg_agents}" \
      --wait --kubeconfig-update-default=false --kubeconfig-switch-context=false
    if [ -n "${cfg_k3s_image}" ]; then
      set -- "$@" --image "${cfg_k3s_image}"
    fi
    if [ -n "${cfg_disable_components}" ]; then
      ensure_cluster_old_ifs="${IFS}"
      IFS=','
      set -f
      for ensure_cluster_comp in ${cfg_disable_components}; do
        set -- "$@" --k3s-arg "--disable=${ensure_cluster_comp}@server:*"
      done
      set +f
      IFS="${ensure_cluster_old_ifs}"
    fi
    if [ -n "${cfg_ports}" ]; then
      ensure_cluster_old_ifs="${IFS}"
      IFS=','
      set -f
      for ensure_cluster_port in ${cfg_ports}; do
        set -- "$@" --port "${ensure_cluster_port}"
      done
      set +f
      IFS="${ensure_cluster_old_ifs}"
    fi
    if [ "${cfg_local_registry}" = "true" ]; then
      set -- "$@" --registry-create "k3d-${cluster_name}-registry"
    fi
    if [ "${runtime_topology}" = "dood-bridge" ] && [ "${cfg_dood_networking}" != "host-gateway" ] \
      && [ -n "${dood_shared_network}" ]; then
      set -- "$@" --network "${dood_shared_network}"
    fi
  fi

  if uses_host_gateway; then
    set -- "$@" --k3s-arg "--tls-san=host.docker.internal@server:*"
  fi

  log "creating k3d cluster \"${cluster_name}\" (${runtime_topology})"
  KUBECONFIG="${KUBECONFIG_FILE}" "${K3D_BIN}" cluster create "$@" \
    || fail "failed to create k3d cluster \"${cluster_name}\""
}

# Connects the dev container to the cluster's Docker network in DooD auto/network mode when not already attached.
connect_dood_network() {
  if [ "${runtime_topology}" != "dood-bridge" ] || [ "${cfg_dood_networking}" = "host-gateway" ]; then
    return 0
  fi

  connect_dood_network_cluster_net="$(
    docker inspect --type container \
      --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' \
      "k3d-${cluster_name}-server-0" 2>/dev/null | awk '{ print $1 }'
  )"
  [ -n "${connect_dood_network_cluster_net}" ] \
    || fail "cannot determine Docker network for cluster \"${cluster_name}\""

  connect_dood_network_self_nets="$(
    docker inspect --type container \
      --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' \
      "${self_container_id}" 2>/dev/null || true
  )"
  set -f
  for connect_dood_network_net in ${connect_dood_network_self_nets}; do
    if [ "${connect_dood_network_net}" = "${connect_dood_network_cluster_net}" ]; then
      set +f
      return 0
    fi
  done
  set +f

  log "connecting container to Docker network \"${connect_dood_network_cluster_net}\""
  docker network connect "${connect_dood_network_cluster_net}" "${self_container_id}" \
    || fail "failed to connect container to Docker network \"${connect_dood_network_cluster_net}\""
}

# Writes KUBECONFIG_FILE atomically (mode 0600) with the topology-appropriate endpoint and verifies /readyz over TLS.
write_and_verify_kubeconfig() {
  write_and_verify_kubeconfig_raw="$(KUBECONFIG="${KUBECONFIG_FILE}" "${K3D_BIN}" kubeconfig get "${cluster_name}")" \
    || fail "failed to export kubeconfig for cluster \"${cluster_name}\""

  write_and_verify_kubeconfig_server="$(printf '%s\n' "${write_and_verify_kubeconfig_raw}" \
    | awk '/^[ \t]*server:[ \t]*/ { print $2; exit }' | tr -d '\r"'\''')"
  [ -n "${write_and_verify_kubeconfig_server}" ] \
    || fail "exported kubeconfig for cluster \"${cluster_name}\" has no server URL"

  write_and_verify_kubeconfig_new_server="${write_and_verify_kubeconfig_server}"
  if [ "${runtime_topology}" = "dind" ] || [ "${runtime_topology}" = "dood-host" ]; then
    case "${write_and_verify_kubeconfig_server}" in
      https://0.0.0.0:* | https://localhost:*)
        write_and_verify_kubeconfig_port="${write_and_verify_kubeconfig_server##*:}"
        write_and_verify_kubeconfig_new_server="https://127.0.0.1:${write_and_verify_kubeconfig_port}"
        ;;
    esac
  elif uses_host_gateway; then
    write_and_verify_kubeconfig_port="${write_and_verify_kubeconfig_server##*:}"
    write_and_verify_kubeconfig_port="${write_and_verify_kubeconfig_port%%/*}"
    case "${write_and_verify_kubeconfig_port}" in
      '' | *[!0-9]*)
        fail "cannot determine host API port from kubeconfig server \"${write_and_verify_kubeconfig_server}\""
        ;;
    esac
    write_and_verify_kubeconfig_new_server="https://host.docker.internal:${write_and_verify_kubeconfig_port}"
  elif [ "${runtime_topology}" = "dood-bridge" ]; then
    if docker inspect --type container "k3d-${cluster_name}-serverlb" >/dev/null 2>&1; then
      write_and_verify_kubeconfig_new_server="https://k3d-${cluster_name}-serverlb:6443"
    else
      write_and_verify_kubeconfig_new_server="https://k3d-${cluster_name}-server-0:6443"
    fi
  fi

  write_and_verify_kubeconfig_tmp="$(mktemp "${STATE_DIR}/.kubeconfig.XXXXXX")"
  printf '%s\n' "${write_and_verify_kubeconfig_raw}" \
    | awk -v new_server="${write_and_verify_kubeconfig_new_server}" '
        !done && /^[ \t]*server:[ \t]*/ {
          match($0, /^[ \t]*/)
          indent = substr($0, 1, RLENGTH)
          print indent "server: " new_server
          done = 1
          next
        }
        { print }
      ' >"${write_and_verify_kubeconfig_tmp}"
  chmod 0600 "${write_and_verify_kubeconfig_tmp}"
  mv -f "${write_and_verify_kubeconfig_tmp}" "${KUBECONFIG_FILE}"

  write_and_verify_kubeconfig_ca="$(awk '/^[ \t]*certificate-authority-data:[ \t]*/ { print $2; exit }' \
    "${KUBECONFIG_FILE}" | tr -d '\r"'\''')"
  [ -n "${write_and_verify_kubeconfig_ca}" ] \
    || fail "${KUBECONFIG_FILE} lacks certificate-authority-data"

  ca_tmp_file="$(mktemp "${STATE_DIR}/.ca.XXXXXX")"
  chmod 0600 "${ca_tmp_file}"
  printf '%s\n' "${write_and_verify_kubeconfig_ca}" | base64 -d >"${ca_tmp_file}" \
    || fail "failed to decode certificate-authority-data from ${KUBECONFIG_FILE}"

  write_and_verify_kubeconfig_elapsed=0
  write_and_verify_kubeconfig_code=""
  while [ "${write_and_verify_kubeconfig_elapsed}" -lt "${API_READY_TIMEOUT}" ]; do
    if write_and_verify_kubeconfig_code="$(
      curl --proto '=https' --proto-redir '=https' --silent --show-error \
        --cacert "${ca_tmp_file}" --output /dev/null --write-out '%{http_code}' \
        --max-time 5 "${write_and_verify_kubeconfig_new_server}/readyz" 2>/dev/null
    )"; then
      case "${write_and_verify_kubeconfig_code}" in
        200 | 401 | 403)
          rm -f "${ca_tmp_file}"
          ca_tmp_file=""
          log "cluster \"${cluster_name}\" ready" \
            "(KUBECONFIG=${KUBECONFIG_FILE}, endpoint=${write_and_verify_kubeconfig_new_server})"
          return 0
          ;;
      esac
    fi
    sleep 1
    write_and_verify_kubeconfig_elapsed=$((write_and_verify_kubeconfig_elapsed + 1))
  done

  fail "Kubernetes API at ${write_and_verify_kubeconfig_new_server} failed HTTPS CA reachability check" \
    "(HTTP ${write_and_verify_kubeconfig_code:-none})"
}

# Disconnects this container from k3d-${cluster_name} in DooD mode (never a shared network), deletes the cluster
# and any orphaned registry container, and removes KUBECONFIG_FILE.
teardown_cluster() {
  if [ "${runtime_topology}" = "dood-bridge" ] \
    && docker network inspect "k3d-${cluster_name}" >/dev/null 2>&1; then
    teardown_cluster_nets="$(
      docker inspect --type container \
        --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' \
        "${self_container_id}" 2>/dev/null || true
    )"
    set -f
    for teardown_cluster_net in ${teardown_cluster_nets}; do
      if [ "${teardown_cluster_net}" = "k3d-${cluster_name}" ]; then
        log "disconnecting container from k3d network \"k3d-${cluster_name}\""
        docker network disconnect "k3d-${cluster_name}" "${self_container_id}" \
          || fail "failed to disconnect container from \"k3d-${cluster_name}\""
        break
      fi
    done
    set +f
  fi

  teardown_cluster_list="$(KUBECONFIG="${KUBECONFIG_FILE}" "${K3D_BIN}" cluster list --no-headers)" \
    || fail "failed to list k3d clusters"
  if printf '%s\n' "${teardown_cluster_list}" \
    | awk -v target="${cluster_name}" '$1 == target { found=1 } END { exit !found }'; then
    log "deleting k3d cluster \"${cluster_name}\""
    # Pin KUBECONFIG so k3d cluster delete never modifies ~/.kube/config or a remoteEnv override.
    KUBECONFIG="${KUBECONFIG_FILE}" "${K3D_BIN}" cluster delete "${cluster_name}" \
      || fail "failed to delete k3d cluster \"${cluster_name}\""
  else
    log "k3d cluster \"${cluster_name}\" does not exist; nothing to delete"
  fi

  teardown_cluster_reg="k3d-${cluster_name}-registry"
  if teardown_cluster_reg_nets="$(
    docker inspect --type container \
      --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' \
      "${teardown_cluster_reg}" 2>/dev/null
  )"; then
    teardown_cluster_reg_in_use="false"
    set -f
    for teardown_cluster_reg_net in ${teardown_cluster_reg_nets}; do
      case "${teardown_cluster_reg_net}" in
        "k3d-${cluster_name}" | bridge | host | none) ;;
        *)
          teardown_cluster_reg_in_use="true"
          break
          ;;
      esac
    done
    set +f
    if [ "${teardown_cluster_reg_in_use}" = "true" ]; then
      log "preserving shared registry container \"${teardown_cluster_reg}\" (still attached to other networks)"
    else
      log "removing orphaned registry container \"${teardown_cluster_reg}\""
      docker rm -f "${teardown_cluster_reg}" >/dev/null \
        || fail "failed to remove orphaned container \"${teardown_cluster_reg}\""
    fi
  fi

  rm -f "${KUBECONFIG_FILE}"
  log "removed cluster \"${cluster_name}\" state and ${KUBECONFIG_FILE}"
}
