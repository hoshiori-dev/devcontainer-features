#!/usr/bin/env bash
# Gives the remote user group access to /dev/kvm without modifying the device node: the entrypoint of the
# cloud-hypervisor feature, run at every container start before the container's command. When it runs as root, it
# reads only /usr/local/share/cloud-hypervisor/settings and inspects /dev/kvm. If /dev/kvm is a character device with
# group read/write (060), not world read/write (006), and a non-zero GID, it adds the non-root remote user to a group
# holding that GID (creating or renumbering kvm-host if none does). It never modifies /dev/kvm or any other group,
# atomically records the outcome in /run/cloud-hypervisor/status, and always exits zero.
set -euo pipefail

readonly SETTINGS_FILE="/usr/local/share/cloud-hypervisor/settings"
readonly RUN_DIR="/run/cloud-hypervisor"
readonly RECORD_FILE="/run/cloud-hypervisor/status"
readonly DEVICE_PATH="/dev/kvm"
readonly HOST_GROUP="kvm-host"

# Run only system tools regardless of the container's PATH.
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"

remote_user=""
kvm_state="unavailable"
device_gid=""
device_mode=""
result=""
reason=""
group=""
step="starting"
record_tmp_file=""

log() {
  printf 'cloud-hypervisor: %s\n' "$*"
}

# Prints PID 1's start time (field 22 of /proc/1/stat) to distinguish this container start from an earlier one.
# Field 2 (comm) is in parentheses and may contain spaces, so count fields after the closing parenthesis.
start_time() {
  local stat fields
  stat="$(</proc/1/stat)" || return 1
  read -ra fields <<<"${stat##*) }"
  printf '%s\n' "${fields[19]}"
}

# Atomically writes the start record readable by all users and writable only by root.
write_record() {
  local start owner
  start="$(start_time)" || return 1
  if [[ -L "${RUN_DIR}" ]]; then
    log "error: ${RUN_DIR} is a symlink; refusing to write the start record"
    return 1
  fi
  mkdir --parents "${RUN_DIR}" || return 1
  owner="$(stat --format '%u' "${RUN_DIR}")" || return 1
  if [[ ! -d "${RUN_DIR}" || -L "${RUN_DIR}" || "${owner}" != 0 ]]; then
    log "error: ${RUN_DIR} is not a root-owned directory; refusing to write the start record"
    return 1
  fi
  chmod 0755 "${RUN_DIR}" || return 1
  record_tmp_file="$(mktemp "${RUN_DIR}/status.XXXXXX")" || return 1
  printf \
    'start=%s\nresult=%s\nreason=%s\nremoteUser=%s\nkvm=%s\ndeviceGid=%s\ndeviceMode=%s\ngroup=%s\n' \
    "${start}" "${result}" "${reason}" "${remote_user}" "${kvm_state}" \
    "${device_gid}" "${device_mode}" "${group}" >"${record_tmp_file}" || return 1
  chown 0:0 "${record_tmp_file}" || return 1
  chmod 0644 "${record_tmp_file}" || return 1
  mv --force "${record_tmp_file}" "${RECORD_FILE}" || return 1
  record_tmp_file=""
}

# Records unexpected failures and still exits 0 so the container's command always runs.
# The EXIT trap calls this function, which shellcheck cannot see.
# shellcheck disable=SC2317
handle_exit() {
  if [[ -n "${record_tmp_file}" ]]; then
    rm --force "${record_tmp_file}" || true
    record_tmp_file=""
  fi
  if [[ -z "${result}" ]]; then
    result="failed"
    reason="the entrypoint stopped while ${step}"
    log "error: ${reason}"
    write_record || {
      if [[ -n "${record_tmp_file}" ]]; then
        rm --force "${record_tmp_file}" || true
        record_tmp_file=""
      fi
    }
  fi
  exit 0
}

# Finishes with result $1 and reason $2 in the start record.
finish() {
  step="writing the start record"
  reason="$2"
  result="$1"
  write_record || {
    if [[ -n "${record_tmp_file}" ]]; then
      rm --force "${record_tmp_file}" || true
      record_tmp_file=""
    fi
    log "error: cannot write the start record ${RECORD_FILE}, so the start check will report no record"
  }
  log "${result}: ${reason}"
  exit 0
}

read_remote_user() {
  local line
  step="reading ${SETTINGS_FILE}"
  while IFS= read -r line; do
    if [[ "${line}" == remoteUser=* ]]; then remote_user="${line#remoteUser=}"; fi
  done <"${SETTINGS_FILE}"
}

inspect_device() {
  step="inspecting ${DEVICE_PATH}"
  if [[ -L "${DEVICE_PATH}" || ! -c "${DEVICE_PATH}" ]]; then
    kvm_state="unavailable"
    return 0
  fi
  kvm_state="available"
  device_gid="$(stat --format '%g' "${DEVICE_PATH}")"
  device_mode="$(stat --format '%a' "${DEVICE_PATH}")"
}

add_remote_user() {
  local groups
  step="adding ${remote_user} to the group ${group}"
  groups="$(id --groups --name "${remote_user}")"
  if [[ " ${groups} " == *" ${group} "* ]]; then return 0; fi
  usermod --append --groups "${group}" "${remote_user}"
}

align() {
  local entry
  step="looking up the group with GID ${device_gid}"
  # getent exits 2 when no group owns the GID.
  entry="$(getent group "${device_gid}" || true)"
  if [[ -n "${entry}" ]]; then
    group="${entry%%:*}"
    add_remote_user
    finish aligned "${remote_user} is a member of the existing group ${group} (GID ${device_gid}) of ${DEVICE_PATH}"
  fi
  group="${HOST_GROUP}"
  if getent group "${HOST_GROUP}" >/dev/null; then
    step="giving the group ${HOST_GROUP} the GID ${device_gid}"
    groupmod --gid "${device_gid}" "${HOST_GROUP}"
  else
    step="creating the group ${HOST_GROUP} with the GID ${device_gid}"
    groupadd --gid "${device_gid}" "${HOST_GROUP}"
  fi
  add_remote_user
  finish aligned "${remote_user} is a member of ${HOST_GROUP} (GID ${device_gid}) of ${DEVICE_PATH}"
}

main() {
  local uid
  umask 022
  uid="$(id --user)"
  if ((uid != 0)); then
    log "the entrypoint does not run as root (UID ${uid}): no group is changed and no start record is written"
    exit 0
  fi
  trap handle_exit EXIT
  read_remote_user
  inspect_device
  if [[ "${kvm_state}" != available ]]; then
    finish unchanged "${DEVICE_PATH} is absent or not a character device"
  fi
  if [[ -z "${remote_user}" || "${remote_user}" == root ]]; then
    finish unchanged "the remote user is root, which needs no group"
  fi
  if ! id "${remote_user}" >/dev/null 2>&1; then
    finish unchanged "the remote user \"${remote_user}\" recorded at build time does not exist in the container"
  fi
  if (((8#${device_mode} & 8#006) == 8#006)); then
    finish unchanged "${DEVICE_PATH} is world read/writable (mode ${device_mode}); no group change is needed"
  fi
  if [[ "${device_gid}" == 0 ]]; then
    finish unchanged "the group of ${DEVICE_PATH} is root (GID 0), and the remote user is never added to the root group"
  fi
  if (((8#${device_mode} & 8#060) != 8#060)); then
    finish unchanged \
      "the group of ${DEVICE_PATH} lacks read/write permission (mode ${device_mode}), so membership would not help"
  fi
  align
}

main "$@"
