#!/usr/bin/env bash
# Reports the installed cloud-hypervisor version and /dev/kvm usability: the postStartCommand of the cloud-hypervisor
# feature, run as the remote user without privilege. When /dev/kvm is absent or not a character device, it prints the
# installed version and runArgs guidance and exits zero. When /dev/kvm is present, it waits at most 30 seconds for the
# record align_kvm_group.sh writes for the current start (skipping the wait when PID 1 is not root), verifies
# read/write open access (using sg when the group was added after this process started), and exits zero with a
# one-line summary or non-zero with the failure reason and start record. It changes nothing.
set -euo pipefail

readonly RECORD_FILE="/run/cloud-hypervisor/status"
readonly DEVICE_PATH="/dev/kvm"
readonly RUN_ARGS_LINE='"runArgs": ["--device=/dev/kvm"]'
readonly WAIT_SECONDS=30
# Command passed to sg; contains no external input.
readonly OPEN_COMMAND=": <>/dev/kvm"

log() {
  printf 'cloud-hypervisor: %s\n' "$*"
}

fail() {
  printf 'cloud-hypervisor: error: %s\n' "$*" >&2
  exit 1
}

# Prints the value of the first "$1=value" line in the start record, or nothing when missing.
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

# Prints PID 1's start time (field 22 of /proc/1/stat), matching align_kvm_group.sh.
start_time() {
  local stat fields
  stat="$(</proc/1/stat)"
  read -ra fields <<<"${stat##*) }"
  printf '%s\n' "${fields[19]}"
}

# Waits until the start record belongs to the current start; skips waiting immediately when PID 1 is not root.
wait_for_record() {
  local start recorded waited owner
  start="$(start_time)"
  owner="$(stat --format '%u' /proc/1)"
  for ((waited = 0; waited < WAIT_SECONDS; waited++)); do
    recorded="$(field start)"
    if [[ "${recorded}" == "${start}" ]]; then return 0; fi
    if [[ "${owner}" != 0 ]]; then return 1; fi
    sleep 1
  done
  return 1
}

# Succeeds when the start record names a group present in the user's database entry but absent from this process.
group_added_after_start() {
  local group="$1"
  local mine database name
  [[ -n "${group}" ]] || return 1
  # An unmapped UID has no group database entry either.
  name="$(id --user --name 2>/dev/null)" || return 1
  mine="$(id --groups --name)"
  database="$(id --groups --name "${name}")"
  [[ " ${mine} " != *" ${group} "* && " ${database} " == *" ${group} "* ]]
}

# Prints the first line of the installed cloud-hypervisor version string.
ch_version() {
  local version
  if command -v cloud-hypervisor >/dev/null 2>&1; then
    if version="$(cloud-hypervisor --version 2>/dev/null)"; then
      version="${version%%$'\n'*}"
      version="${version%$'\r'}"
      printf '%s\n' "${version}"
      return 0
    fi
  fi
  printf '%s\n' "cloud-hypervisor (version unknown)"
}

main() {
  local version alignment output user uid
  local group=""
  local late=""
  local accessible=false
  version="$(ch_version)"

  if [[ -L "${DEVICE_PATH}" || ! -c "${DEVICE_PATH}" ]]; then
    log "${version}; ${DEVICE_PATH} is unavailable; to run virtual machines, add to devcontainer.json: ${RUN_ARGS_LINE}"
    exit 0
  fi

  if wait_for_record; then
    alignment="group alignment at this start: $(field result): $(field reason) (record: ${RECORD_FILE})"
    group="$(field group)"
  else
    alignment="${RECORD_FILE} holds no record of this start, so the entrypoint did not run as root or did not"
    alignment+=" finish within ${WAIT_SECONDS} seconds, and no group was aligned"
  fi

  if group_added_after_start "${group}" && command -v sg >/dev/null 2>&1; then
    late=" (as a member of ${group}, which this process, started before the group alignment, does not have yet)"
    if output="$(timeout 10 sg "${group}" -c "${OPEN_COMMAND}" </dev/null 2>&1)"; then
      accessible=true
    fi
  elif output="$(timeout 10 bash -c "${OPEN_COMMAND}" 2>&1)"; then
    accessible=true
  fi

  if [[ "${accessible}" != true ]]; then
    if [[ -n "${output}" ]]; then printf '%s\n' "${output}" >&2; fi
    if [[ -r "${RECORD_FILE}" ]]; then
      printf '%s\n' "start record ${RECORD_FILE}:" >&2
      cat "${RECORD_FILE}" >&2
    fi
    uid="$(id --user)"
    user="$(id --user --name 2>/dev/null)" || user="${uid}"
    fail "cannot open ${DEVICE_PATH} for reading and writing as ${user} (UID ${uid}); ${alignment};" \
      "check host permissions and container runArgs"
  fi

  log "${version}; ${DEVICE_PATH} is available and read/writable${late}"
}

main "$@"
