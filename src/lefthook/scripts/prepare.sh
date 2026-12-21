#!/bin/sh
# Prepares workspace Git hooks with lefthook at container creation (postCreateCommand) according to the build-time
# installHooks setting in /usr/local/share/lefthook-feature/config. Never creates a blank lefthook.yml, never passes
# --force or --reset-hooks-path, and never modifies global Git configuration.
# POSIX sh, because Alpine images ship no bash.
set -eu

readonly CONFIG_FILE="/usr/local/share/lefthook-feature/config"

install_hooks=""
repo_root=""
err_file=""

log() {
  printf 'lefthook: %s\n' "$*"
}

warn() {
  printf 'lefthook: warning: %s\n' "$*" >&2
}

fail() {
  printf 'lefthook: error: %s\n' "$*" >&2
  exit 1
}

# Removes any temporary stderr capture file on exit or signal.
cleanup() {
  if [ -n "${err_file}" ]; then rm -f "${err_file}"; fi
}

# Logs and exits 0 in auto mode, or fails with exit 1 in on mode.
skip_or_fail() {
  if [ "${install_hooks}" = "on" ]; then fail "$*"; fi
  log "$*"
  exit 0
}

# Warns to stderr and exits 0 in auto mode, or fails with exit 1 in on mode.
warn_or_fail() {
  if [ "${install_hooks}" = "on" ]; then fail "$*"; fi
  warn "$*"
  exit 0
}

# Parses installHooks=<auto|on|off> from CONFIG_FILE without executing it as shell code.
read_config() {
  if [ ! -f "${CONFIG_FILE}" ] || [ -L "${CONFIG_FILE}" ] || [ ! -r "${CONFIG_FILE}" ]; then
    fail "cannot read ${CONFIG_FILE}"
  fi
  read_config_found="false"
  while IFS= read -r read_config_line || [ -n "${read_config_line}" ]; do
    case "${read_config_line}" in
      installHooks=*)
        if [ "${read_config_found}" = "true" ]; then
          fail "duplicate installHooks entry in ${CONFIG_FILE}"
        fi
        install_hooks="${read_config_line#installHooks=}"
        read_config_found="true"
        ;;
      '') ;;
      *) fail "unexpected entry in ${CONFIG_FILE}" ;;
    esac
  done <"${CONFIG_FILE}"
  [ "${read_config_found}" = "true" ] || fail "missing installHooks in ${CONFIG_FILE}"
  case "${install_hooks}" in
    auto | on | off) ;;
    *) fail "invalid installHooks value \"${install_hooks}\" in ${CONFIG_FILE}; expected auto, on, or off" ;;
  esac
}

# Detects the enclosing Git repository root, distinguishing dubious ownership errors from non-Git directories.
detect_repo() {
  if ! command -v git >/dev/null 2>&1; then
    skip_or_fail "git is not available; skipping hook setup"
  fi
  err_file="$(mktemp "${TMPDIR:-/tmp}/lefthook-prepare.XXXXXX")"
  if ! repo_root="$(git rev-parse --show-toplevel 2>"${err_file}")"; then
    detect_repo_err="$(cat "${err_file}")"
    rm -f "${err_file}"
    err_file=""
    case "${detect_repo_err}" in
      *'dubious ownership'* | *'safe.directory'*)
        warn_or_fail "git rejected repository ownership (dubious ownership);" \
          "run 'git config --global --add safe.directory <path>' to trust this repository"
        ;;
      *)
        skip_or_fail "current directory is not inside a Git repository; skipping hook setup"
        ;;
    esac
  fi
  rm -f "${err_file}"
  err_file=""
  if [ -z "${repo_root}" ] || [ ! -d "${repo_root}" ]; then
    skip_or_fail "could not determine Git repository root; skipping hook setup"
  fi
}

# Succeeds if a primary Lefthook configuration file exists, matching upstream install's findMainConfig rules so
# lefthook install never creates a blank lefthook.yml.
config_exists() {
  if [ -n "${LEFTHOOK_CONFIG-}" ]; then
    case "${LEFTHOOK_CONFIG}" in
      /*) config_exists_path="${LEFTHOOK_CONFIG}" ;;
      *) config_exists_path="${repo_root}/${LEFTHOOK_CONFIG}" ;;
    esac
    if [ -f "${config_exists_path}" ]; then return 0; fi
    return 1
  fi
  for config_exists_base in lefthook .lefthook .config/lefthook; do
    for config_exists_ext in .yml .yaml .json .jsonc .toml; do
      if [ -f "${repo_root}/${config_exists_base}${config_exists_ext}" ]; then
        return 0
      fi
    done
  done
  return 1
}

# Checks for a configuration file, skips when hooks are already synchronized, and otherwise runs lefthook install.
sync_hooks() {
  if ! config_exists; then
    if [ -n "${LEFTHOOK_CONFIG-}" ]; then
      skip_or_fail "LEFTHOOK_CONFIG path \"${LEFTHOOK_CONFIG}\" does not exist; skipping hook setup without fallback"
    fi
    skip_or_fail "no Lefthook configuration found in ${repo_root}; skipping hook setup"
  fi
  if ! command -v lefthook >/dev/null 2>&1; then
    warn_or_fail "lefthook is not available on PATH; cannot install Git hooks"
  fi
  if (cd "${repo_root}" && lefthook check-install >/dev/null 2>&1); then
    log "Git hooks are already synchronized"
    return 0
  fi
  log "installing Git hooks in ${repo_root}"
  if ! (cd "${repo_root}" && lefthook install); then
    warn_or_fail "lefthook install failed; check core.hooksPath or run 'lefthook install' manually in ${repo_root}"
  fi
}

main() {
  trap cleanup EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  read_config
  if [ "${install_hooks}" = "off" ]; then exit 0; fi
  detect_repo
  sync_hooks
}

main "$@"
