#!/usr/bin/env bash
# Prepares Firecracker runtime directories and /dev/kvm group ownership at every container start. Runs as root as the
# feature's entrypoint, ignores option environment variables, does nothing when non-root, is safe to re-run, and
# always exits 0 so the container's command runs. Writes the outcome atomically to /run/firecracker/status.
set -euo pipefail

readonly RUN_DIR="/run/firecracker"
readonly RECORD_FILE="/run/firecracker/status"
readonly JAILER_DIR="/srv/jailer"
readonly DATA_DIR="/var/lib/firecracker"
readonly KVM_GROUP="kvm"
readonly KVM_DEVICE="/dev/kvm"
readonly TUN_DEVICE="/dev/net/tun"

export PATH="/usr/sbin:/usr/bin:/sbin:/bin"
export LC_ALL="C"

result=""
reason=""
kvm="absent"
tun="absent"
step="starting"

log() {
  printf 'firecracker: %s\n' "$*"
}

# Prints the start time of PID 1 (field 22 of /proc/1/stat) to distinguish this container start from earlier ones.
start_time() {
  local stat fields
  local IFS=' '
  stat="$(</proc/1/stat)"
  read -ra fields <<<"${stat##*) }"
  printf '%s\n' "${fields[19]}"
}

# Atomically writes the start record readable by every user and writable by root alone.
write_record() {
  local start tmp_file
  if [[ -L "${RUN_DIR}" ]]; then
    log "error: ${RUN_DIR} is a symbolic link; cannot write start record"
    return 1
  fi
  if [[ -e "${RUN_DIR}" && ! -d "${RUN_DIR}" ]]; then
    log "error: ${RUN_DIR} exists and is not a directory; cannot write start record"
    return 1
  fi
  start="$(start_time)" || return 1
  mkdir --parents -- "${RUN_DIR}" || return 1
  [[ ! -L "${RUN_DIR}" && -d "${RUN_DIR}" ]] || return 1
  tmp_file="$(mktemp "${RUN_DIR}/status.XXXXXX")" || return 1
  if ! {
    printf 'start=%s\n' "${start}"
    printf 'result=%s\n' "${result}"
    printf 'reason=%s\n' "${reason}"
    printf 'kvm=%s\n' "${kvm}"
    printf 'tun=%s\n' "${tun}"
  } >"${tmp_file}" \
    || ! chown root:root "${tmp_file}" \
    || ! chmod 0644 "${tmp_file}" \
    || ! mv --force -- "${tmp_file}" "${RECORD_FILE}"; then
    rm --force -- "${tmp_file}"
    return 1
  fi
}

# Ends the script with result $1, reason from the remaining arguments, writes the record, and exits 0.
finish() {
  step="writing ${RECORD_FILE}"
  result="$1"
  reason="${*:2}"
  write_record || log "error: cannot write start record ${RECORD_FILE}"
  log "${result}: ${reason} (kvm=${kvm}, tun=${tun})"
  exit 0
}

# Records an unexpected failure and exits 0 so the container's command still starts.
# The EXIT trap calls this function, which shellcheck cannot see.
# shellcheck disable=SC2317
handle_exit() {
  if [[ -z "${result}" ]]; then
    result="failed"
    reason="start script stopped while ${step}"
    log "error: ${reason}"
    write_record || true
  fi
  exit 0
}

ensure_directories() {
  step="ensuring ${JAILER_DIR} and ${DATA_DIR}"
  if [[ -L "${JAILER_DIR}" ]]; then
    finish failed "${JAILER_DIR} is a symbolic link; remove it and restart"
  fi
  if [[ ! -d "${JAILER_DIR}" ]]; then
    install --directory --mode 0755 "${JAILER_DIR}"
  fi
  if [[ -L "${DATA_DIR}" ]]; then
    finish failed "${DATA_DIR} is a symbolic link; remove it and restart"
  fi
  if [[ ! -d "${DATA_DIR}" ]]; then
    install --directory --owner root --group "${KVM_GROUP}" --mode 02775 "${DATA_DIR}"
  elif [[ "$(stat --format '%u' "${DATA_DIR}")" == 0 ]]; then
    chown "root:${KVM_GROUP}" "${DATA_DIR}"
    chmod 02775 "${DATA_DIR}"
  fi
}

prepare_kvm() {
  step="inspecting ${KVM_DEVICE}"
  if [[ -L "${KVM_DEVICE}" ]]; then
    kvm="unusable"
    finish failed "${KVM_DEVICE} is a symbolic link"
  fi
  if [[ ! -e "${KVM_DEVICE}" ]]; then
    kvm="absent"
    return 0
  fi
  if [[ ! -c "${KVM_DEVICE}" ]]; then
    kvm="unusable"
    finish failed "${KVM_DEVICE} is not a character device"
  fi
  if ! getent group "${KVM_GROUP}" >/dev/null; then
    kvm="unusable"
    result="failed"
    reason="group ${KVM_GROUP} does not exist; rebuild the container"
    return 0
  fi
  # Aligns only the container's tmpfs /dev/kvm node; outer host device ownership stays unchanged.
  if ! chgrp "${KVM_GROUP}" "${KVM_DEVICE}" || ! chmod 0660 "${KVM_DEVICE}"; then
    kvm="unusable"
    result="failed"
    reason="cannot set ${KVM_DEVICE} to group ${KVM_GROUP} mode 0660"
    return 0
  fi
  if (: <>"${KVM_DEVICE}") 2>/dev/null; then
    kvm="available"
  else
    kvm="unusable"
    result="failed"
    reason="${KVM_DEVICE} exists but could not be opened for reading and writing"
  fi
}

detect_tun() {
  step="inspecting ${TUN_DEVICE}"
  if [[ -c "${TUN_DEVICE}" ]]; then
    tun="available"
  else
    tun="absent"
  fi
}

main() {
  local uid
  umask 022
  uid="$(id --user)"
  if ((uid != 0)); then
    log "entrypoint does not run as root (UID ${uid}); skipping setup and start record"
    exit 0
  fi
  trap handle_exit EXIT
  ensure_directories
  prepare_kvm
  detect_tun
  if [[ -z "${result}" ]]; then
    if [[ "${kvm}" == available ]]; then
      finish started "prepared directories and ${KVM_DEVICE}"
    fi
    finish started "prepared directories; ${KVM_DEVICE} is absent"
  fi
  finish "${result}" "${reason}"
}

main "$@"
