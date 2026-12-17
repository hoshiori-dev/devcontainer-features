#!/bin/sh
# Prepares the mise volume at /var/lib/mise on container creation for the remote user: repairs foreign ownership via
# passwordless sudo bounded to the volume mount when needed, creates data/shims/cache/state subdirectories, and warns on
# stderr without failing startup if permissions or sudo stop it.
# POSIX sh without set -eu because non-fatal permission issues must warn and exit 0, and Alpine images ship no bash.

readonly VOLUME_DIR="/var/lib/mise"
readonly GROUP="mise"

warn() {
  printf 'mise: warning: %s\n' "$*" >&2
}

# Succeeds when VOLUME_DIR is a writable directory and every entry inside it (without following symlinks) belongs to UID
# $1. Falls back to ls when find is absent (for example on openSUSE Leap).
volume_fits() {
  volume_fits_uid="$1"
  [ ! -L "${VOLUME_DIR}" ] && [ -d "${VOLUME_DIR}" ] && [ -w "${VOLUME_DIR}" ] || return 1
  if command -v find >/dev/null 2>&1; then
    volume_fits_foreign="$(find -P "${VOLUME_DIR}" -mindepth 1 ! -user "${volume_fits_uid}" 2>/dev/null)" || return 1
    [ -z "${volume_fits_foreign}" ]
    return $?
  fi
  volume_fits_listing="$(LC_ALL=C ls -lnARb "${VOLUME_DIR}" 2>/dev/null)" || return 1
  # Deliberate deviation from shell-style.md (pipeline status): awk is the deciding command and reads all input;
  # returning its status directly fails closed (triggers repair) if awk itself fails.
  printf '%s\n' "${volume_fits_listing}" \
    | awk -v uid="${volume_fits_uid}" '
      /^[-bcdlps]/ && $3 != uid { found = 1; exit }
      END { exit(found ? 1 : 0) }
    '
}

# Repairs ownership inside VOLUME_DIR for non-root UID $1 when volume_fits fails, using passwordless sudo without
# following symlinks or changing mode bits. Warns to stderr and returns 0 when repair cannot run.
repair_volume() {
  repair_volume_uid="$1"
  if [ -L "${VOLUME_DIR}" ] || [ ! -d "${VOLUME_DIR}" ]; then
    warn "${VOLUME_DIR} is missing or not a directory; skipping ownership repair"
    return 0
  fi
  if volume_fits "${repair_volume_uid}"; then
    return 0
  fi
  repair_volume_gid="$(awk -F: -v group="${GROUP}" '$1 == group {print $3; exit}' /etc/group 2>/dev/null)"
  if [ -n "${repair_volume_gid}" ]; then
    repair_volume_owner="${repair_volume_uid}:${repair_volume_gid}"
  else
    repair_volume_owner="${repair_volume_uid}"
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    warn "cannot repair ownership of ${VOLUME_DIR}: sudo is not available; run chown -hR ${repair_volume_owner}" \
      "${VOLUME_DIR} as root"
    return 0
  fi
  if ! repair_volume_err="$(sudo -n chown -hR -P "${repair_volume_owner}" "${VOLUME_DIR}" 2>&1)"; then
    warn "cannot repair ownership of ${VOLUME_DIR} (${repair_volume_err}); run chown -hR ${repair_volume_owner}" \
      "${VOLUME_DIR} as root"
    return 0
  fi
}

main() {
  main_uid="$(id -u)"
  if [ "${main_uid}" -ne 0 ]; then
    repair_volume "${main_uid}"
  fi
  if ! main_err="$(mkdir -p \
    "${VOLUME_DIR}/data" \
    "${VOLUME_DIR}/data/shims" \
    "${VOLUME_DIR}/cache" \
    "${VOLUME_DIR}/state" 2>&1)"; then
    warn "cannot prepare mise directories under ${VOLUME_DIR}: ${main_err}"
  fi
  exit 0
}

main "$@"
