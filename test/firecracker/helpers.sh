# shellcheck shell=bash
# Assertions shared by the firecracker tests. Sourced by test.sh, duplicate.sh, and the scenario scripts after
# dev-container-features-test-lib; each function returns non-zero on failure.

readonly FC_LATEST_URL="https://github.com/firecracker-microvm/firecracker/releases/latest"
readonly FC_BIN_DIR="/usr/local/bin"
readonly FC_SHARE_DIR="/usr/local/share/firecracker"
readonly FC_SETTINGS="/usr/local/share/firecracker/settings"
readonly FC_EXTRA_TOOLS_FILE="/usr/local/share/firecracker/extra-tools"
readonly FC_START="/usr/local/share/firecracker/start.sh"
readonly FC_CHECK="/usr/local/share/firecracker/check.sh"
readonly FC_RECORD="/run/firecracker/status"
readonly FC_JAILER_DIR="/srv/jailer"
readonly FC_DATA_DIR="/var/lib/firecracker"
readonly FC_KNOWN_EXTRA_TOOLS=(cpu-template-helper snapshot-editor seccompiler-bin rebase-snap)

# Runs a command as root: tests run as the image's remote user, which may be a sudoer.
as_root() {
  local uid
  uid="$(id -u)"
  if ((uid == 0)); then
    "$@"
  else
    sudo "$@"
  fi
}

# Runs the installer of this checkout as root with only the given NAME=value options in its environment; prints its
# combined output and returns its status.
run_installer() {
  local script_path
  script_path="$(dirname "$0")/_feature/install.sh"
  as_root env -i PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" HOME=/root "$@" \
    bash "${script_path}" 2>&1
}

# Prints the release version the upstream latest redirect points to (without leading v).
latest_release_version() {
  local location tag
  location="$(curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --retry 3 \
    --head --output /dev/null --write-out '%{redirect_url}' "${FC_LATEST_URL}")"
  if [[ -z "${location}" ]]; then
    printf '%s did not redirect to a release\n' "${FC_LATEST_URL}" >&2
    return 1
  fi
  tag="${location%%[?#]*}"
  tag="${tag%/}"
  tag="${tag##*/}"
  printf '%s\n' "${tag#v}"
}

# Prints the value of the first "$1=value" line of the start record.
record_field() {
  local line
  if [[ ! -r "${FC_RECORD}" ]]; then return 0; fi
  while IFS= read -r line; do
    if [[ "${line}" == "$1="* ]]; then
      printf '%s\n' "${line#*=}"
      return 0
    fi
  done <"${FC_RECORD}"
}

# Prints the value of the first "$1=value" line of the root-owned settings file.
settings_field() {
  local line
  if [[ ! -r "${FC_SETTINGS}" ]]; then return 0; fi
  while IFS= read -r line; do
    if [[ "${line}" == "$1="* ]]; then
      printf '%s\n' "${line#*=}"
      return 0
    fi
  done <"${FC_SETTINGS}"
}

# Prints the start time of PID 1 (field 22 of /proc/1/stat).
pid1_start_time() {
  local stat fields
  stat="$(</proc/1/stat)"
  read -ra fields <<<"${stat##*) }"
  printf '%s\n' "${fields[19]}"
}

# Succeeds when binary $1 ("firecracker" or "jailer") reports version $2 (with or without leading v) on its first line.
binary_reports_version() {
  local bin="$1"
  local expected="${2#v}"
  local prefix output first_line
  case "${bin}" in
    firecracker) prefix="Firecracker" ;;
    jailer) prefix="Jailer" ;;
    *) return 1 ;;
  esac
  output="$("${bin}" --version)" || return 1
  first_line="${output%%$'\n'*}"
  if [[ "${first_line}" == "${prefix} v${expected}" || "${first_line}" == "${prefix} ${expected}" ]]; then
    return 0
  fi
  printf '  expected %s %s (with or without v), got: %s\n' "${prefix}" "${expected}" "${first_line}" >&2
  return 1
}

# Succeeds when firecracker and jailer are regular executable files at /usr/local/bin/ with mode 755.
core_binaries_mode_ok() {
  local bin path mode
  for bin in firecracker jailer; do
    path="${FC_BIN_DIR}/${bin}"
    [[ -f "${path}" && ! -L "${path}" && -x "${path}" ]] || return 1
    mode="$(stat -c '%a' "${path}")"
    [[ "${mode}" == 755 ]] || return 1
  done
}

# Succeeds when no *.debug file exists under /usr/local/bin/.
no_debug_files() {
  local found
  found="$(find "${FC_BIN_DIR}" -maxdepth 1 -name '*.debug')"
  if [[ -n "${found}" ]]; then
    printf '  unexpected debug files:\n%s\n' "${found}" >&2
    return 1
  fi
}

# Succeeds when none of the known bundled extra tools exist in /usr/local/bin/ and extra-tools record is empty.
no_extra_tools_installed() {
  local tool
  for tool in "${FC_KNOWN_EXTRA_TOOLS[@]}"; do
    if [[ -e "${FC_BIN_DIR}/${tool}" ]]; then
      printf '  unexpected extra tool: %s/%s\n' "${FC_BIN_DIR}" "${tool}" >&2
      return 1
    fi
  done
  [[ -f "${FC_EXTRA_TOOLS_FILE}" && ! -s "${FC_EXTRA_TOOLS_FILE}" ]]
}

# Succeeds when the container is privileged (PID 1 holds CAP_SYS_ADMIN, bit 21 of CapEff).
container_is_privileged() {
  local caps
  caps="$(sed -n 's/^CapEff:[[:space:]]*//p' /proc/1/status)"
  (((16#${caps} >> 21) & 1))
}

# Succeeds when PID 1 is an init process that reaps ended children.
container_has_init() {
  [[ "$(cat /proc/1/comm)" =~ ^(docker-init|tini)$ ]]
}

# Succeeds when group kvm exists, and when non-root remote user is a member of kvm.
kvm_group_ok() {
  local uid user
  getent group kvm >/dev/null || return 1
  uid="$(id -u)"
  if ((uid == 0)); then return 0; fi
  user="$(id -un)"
  id -nG "${user}" | tr ' ' '\n' | grep -qx 'kvm'
}

# Succeeds when no temporary download or staging directory remains.
no_install_leftovers() {
  local leftovers
  leftovers="$(as_root find /tmp -maxdepth 1 -name 'firecracker-feature.*' 2>/dev/null || true)"
  if [[ -n "${leftovers}" ]]; then
    printf '  leftover temp directories:\n%s\n' "${leftovers}" >&2
    return 1
  fi
  leftovers="$(as_root find "${FC_BIN_DIR}" -maxdepth 1 -name '.firecracker-stage.*' 2>/dev/null || true)"
  if [[ -n "${leftovers}" ]]; then
    printf '  leftover staging directories:\n%s\n' "${leftovers}" >&2
    return 1
  fi
}

# Succeeds when apt lists and dnf cache directories (whichever exist) hold no regular files.
package_caches_empty() {
  local dir files
  for dir in /var/lib/apt/lists /var/cache/libdnf5 /var/cache/dnf; do
    if [[ ! -d "${dir}" ]]; then continue; fi
    files="$(as_root find "${dir}" -type f)" || return 1
    if [[ -n "${files}" ]]; then
      printf '  files remain under %s:\n%s\n' "${dir}" "${files}" >&2
      return 1
    fi
  done
}

# Succeeds when check.sh exits 0 and prints a matching status summary or warning.
check_script_reports_status() {
  local output kvm
  output="$("${FC_CHECK}" 2>&1)" || return 1
  printf '%s\n' "${output}"
  kvm="$(record_field kvm)"
  case "${kvm}" in
    available) grep -q 'KVM available' <<<"${output}" ;;
    absent) grep -q 'warning:' <<<"${output}" && grep -qi 'requires KVM' <<<"${output}" ;;
    *) return 1 ;;
  esac
}

# Exported for checks invoked inside `bash -c` strings.
export -f as_root record_field settings_field pid1_start_time binary_reports_version
export FC_BIN_DIR FC_SHARE_DIR FC_SETTINGS FC_EXTRA_TOOLS_FILE FC_START FC_CHECK FC_RECORD FC_JAILER_DIR FC_DATA_DIR
