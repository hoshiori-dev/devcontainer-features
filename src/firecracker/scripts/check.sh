#!/usr/bin/env bash
# Verifies Firecracker readiness for the current container start: the postStartCommand of the firecracker feature,
# run read-only as the remote user. Waits a bounded time for /run/firecracker/status matching the current PID 1 start
# time, checks that firecracker and jailer run, warns and exits 0 when /dev/kvm is absent, and exits non-zero when
# startup failed, the record is missing or stale, the binaries fail, or /dev/kvm exists but is inaccessible.
set -euo pipefail

readonly RECORD_FILE="/run/firecracker/status"
readonly KVM_DEVICE="/dev/kvm"
readonly START_SCRIPT="/usr/local/share/firecracker/start.sh"
readonly WAIT_SECONDS=60

export PATH="/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export LC_ALL="C"

log() {
  printf 'firecracker: %s\n' "$*"
}

fail() {
  printf 'firecracker: error: %s\n' "$*" >&2
  exit 1
}

# Prints the value of the first "$1=value" line of the start record, or nothing if absent.
field() {
  local line
  if [[ ! -r "${RECORD_FILE}" ]]; then return 0; fi
  while IFS= read -r line; do
    if [[ "${line}" == "$1="* ]]; then
      printf '%s\n' "${line#*=}"
      return 0
    fi
  done <"${RECORD_FILE}"
}

# Prints the start time of PID 1 (field 22 of /proc/1/stat), matching start.sh.
start_time() {
  local stat fields
  local IFS=' '
  stat="$(</proc/1/stat)"
  read -ra fields <<<"${stat##*) }"
  printf '%s\n' "${fields[19]}"
}

# Waits until /run/firecracker/status matches the current PID 1 start time; fails fast when PID 1 is not root.
wait_for_record() {
  local start recorded waited owner
  start="$(start_time)"
  owner="$(stat --format '%u' /proc/1)"
  for ((waited = 0; waited < WAIT_SECONDS; waited++)); do
    recorded="$(field start)"
    if [[ "${recorded}" == "${start}" ]]; then return 0; fi
    if [[ "${owner}" != 0 ]]; then
      fail "${RECORD_FILE} holds no record for the current container start, and PID 1 is not root (UID ${owner});" \
        "run the container as root with remoteUser, or run sudo ${START_SCRIPT}"
    fi
    sleep 1
  done
  fail "${RECORD_FILE} holds no record for the current container start after ${WAIT_SECONDS} seconds;" \
    "run sudo ${START_SCRIPT} and check the container log"
}

main() {
  local result reason fc_out jl_out fc_version jl_version tun user
  wait_for_record
  result="$(field result)"
  reason="$(field reason)"
  if [[ "${result}" != started ]]; then
    fail "start record reports ${result:-no result}: ${reason}; record: ${RECORD_FILE};" \
      "run sudo ${START_SCRIPT} after resolving the issue"
  fi

  if ! fc_out="$(firecracker --version 2>&1)"; then
    printf '%s\n' "${fc_out}" >&2
    fail "firecracker --version failed; rebuild the container"
  fi
  if ! jl_out="$(jailer --version 2>&1)"; then
    printf '%s\n' "${jl_out}" >&2
    fail "jailer --version failed; rebuild the container"
  fi
  fc_version="${fc_out%%$'\n'*}"
  jl_version="${jl_out%%$'\n'*}"
  tun="$(field tun)"

  if [[ -L "${KVM_DEVICE}" ]]; then
    fail "${KVM_DEVICE} is a symbolic link; record: ${RECORD_FILE}"
  fi
  if [[ -e "${KVM_DEVICE}" ]]; then
    if [[ ! -c "${KVM_DEVICE}" ]]; then
      fail "${KVM_DEVICE} exists but is not a character device; record: ${RECORD_FILE}"
    fi
    if [[ ! -r "${KVM_DEVICE}" || ! -w "${KVM_DEVICE}" ]]; then
      user="$(id --user --name 2>/dev/null)" || user="$(id --user)"
      fail "${KVM_DEVICE} exists but user \"${user}\" lacks read/write access;" \
        "ensure \"${user}\" is in group kvm and run sudo ${START_SCRIPT}"
    fi
    log "${fc_version}, ${jl_version}; KVM available; /dev/net/tun: ${tun:-unknown}; record: ${RECORD_FILE}"
  else
    log "warning: ${fc_version}, ${jl_version}; Firecracker requires KVM (${KVM_DEVICE} is absent)" \
      "with no software fallback; microVMs cannot boot on this host; /dev/net/tun: ${tun:-unknown};" \
      "record: ${RECORD_FILE}"
  fi
}

main "$@"
