# shellcheck shell=bash
# Assertions shared by the cloud-hypervisor tests. Sourced by test.sh, duplicate.sh, and the scenario scripts
# after dev-container-features-test-lib; each function returns non-zero on failure.

readonly CH_BIN="/usr/local/bin/cloud-hypervisor"
readonly CH_REMOTE_BIN="/usr/local/bin/ch-remote"
readonly CH_SHARE="/usr/local/share/cloud-hypervisor"
readonly CH_ALIGN="${CH_SHARE}/align_kvm_group.sh"
readonly CH_CHECK="${CH_SHARE}/check.sh"
readonly CH_SETTINGS="${CH_SHARE}/settings"
readonly CH_RECORD="/run/cloud-hypervisor/status"
readonly CH_LATEST_URL="https://github.com/cloud-hypervisor/cloud-hypervisor/releases/latest"

# Runs a command as root: directly when already root, else through passwordless sudo.
as_root() {
  local uid
  uid="$(id -u)"
  if ((uid == 0)); then
    "$@"
  else
    sudo -n "$@"
  fi
}

# Runs the installer of this checkout as root with only the given NAME=value variables in its environment; prints its
# combined output and returns its exit status.
run_installer() {
  as_root env -i PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" HOME=/root "$@" \
    bash "$(dirname "$0")/_feature/install.sh" 2>&1
}

# Prints the value of the line "$1=value" of the start record.
record_field() {
  sed -n "s/^$1=//p" "${CH_RECORD}"
}

# Prints the EDK2 firmware filename for the current container architecture.
firmware_name() {
  case "$(uname -m)" in
    x86_64) printf '%s\n' "CLOUDHV.fd" ;;
    aarch64) printf '%s\n' "CLOUDHV_EFI.fd" ;;
    *)
      printf 'unsupported test architecture: %s\n' "$(uname -m)" >&2
      return 1
      ;;
  esac
}

# Prints the full EDK2 firmware path for the current container architecture.
firmware_path() {
  local name
  name="$(firmware_name)" || return 1
  printf '%s/%s\n' "${CH_SHARE}" "${name}"
}

# Returns 0 when $1 is a regular file (not a symlink) owned by root:root with octal mode $2.
is_root_file_with_mode() {
  local meta
  [[ -f "$1" && ! -L "$1" ]] || return 1
  meta="$(stat -c '%u %g %a' "$1")" || return 1
  [[ "${meta}" == "0 0 $2" ]]
}

# Returns 0 when $1 has no Linux file capabilities (skipped when getcap is not installed).
has_no_file_caps() {
  local getcap_bin caps
  getcap_bin="$(command -v getcap 2>/dev/null || true)"
  if [[ -z "${getcap_bin}" && -x /usr/sbin/getcap ]]; then
    getcap_bin="/usr/sbin/getcap"
  elif [[ -z "${getcap_bin}" && -x /sbin/getcap ]]; then
    getcap_bin="/sbin/getcap"
  fi
  [[ -n "${getcap_bin}" ]] || return 0
  caps="$("${getcap_bin}" "$1")" || return 1
  if [[ -n "${caps}" ]]; then
    printf '  unexpected file capabilities on %s: %s\n' "$1" "${caps}"
    return 1
  fi
  return 0
}

# Verifies command $1 resolves to $2 as a root-owned 0755 regular file with no file capabilities.
binary_resolves_to() {
  local name="$1"
  local expected="$2"
  local resolved target
  resolved="$(command -v "${name}")" || return 1
  target="$(readlink -f "${resolved}")" || return 1
  printf '  command -v %s: %s\n' "${name}" "${resolved}"
  [[ "${target}" == "${expected}" ]] \
    && is_root_file_with_mode "${expected}" 755 \
    && has_no_file_caps "${expected}"
}

# Verifies binary $1 prints "$2 v$3" or "$2 v$3.0" on the first line of --version (v40.0-v50.0 include .0,
# and v53.0 prints a second "Migration Protocol Versions:" line).
binary_reports_version() {
  local bin="$1"
  local name="$2"
  local expected="$3"
  local output first_line
  output="$("${bin}" --version)" || return 1
  first_line="${output%%$'\n'*}"
  printf "  got '%s', expected '%s v%s' or '%s v%s.0'\n" "${first_line}" "${name}" "${expected}" "${name}" "${expected}"
  [[ "${first_line}" == "${name} v${expected}" || "${first_line}" == "${name} v${expected}.0" ]]
}

# Prints the installed cloud-hypervisor MAJOR.MINOR version, stripping any upstream ".0" suffix and extra lines.
installed_ch_version() {
  local output first_line ver
  output="$("${CH_BIN}" --version)" || return 1
  first_line="${output%%$'\n'*}"
  ver="${first_line#cloud-hypervisor v}"
  if [[ "${ver}" =~ ^([0-9]+\.[0-9]+)\.0$ ]]; then
    ver="${BASH_REMATCH[1]}"
  fi
  printf '%s\n' "${ver}"
}

# Queries upstream's /releases/latest HTTPS redirect without following it and prints the bare MAJOR.MINOR version.
# Computed at run time: default installs track whatever release /releases/latest pointed to during the build.
latest_release() {
  local location tag
  location="$(
    curl --proto '=https' --max-redirs 0 --fail --head --silent --show-error --retry 3 \
      --output /dev/null --write-out '%{redirect_url}' "${CH_LATEST_URL}"
  )" || return 1
  location="${location%$'\r'}"
  location="${location%%[?#]*}"
  location="${location%/}"
  tag="${location##*/}"
  if [[ ! "${tag}" =~ ^v[0-9]+\.[0-9]+$ ]]; then
    printf 'unexpected latest-release redirect tag: %s\n' "${location}" >&2
    return 1
  fi
  printf '%s\n' "${tag#v}"
}

# Verifies the architecture's firmware file exists, is non-empty, regular, root-owned, and mode 0644.
firmware_installed() {
  local fw
  fw="$(firmware_path)" || return 1
  is_root_file_with_mode "${fw}" 644 && [[ -s "${fw}" ]]
}

# Verifies neither EDK2 firmware file exists under /usr/local/share/cloud-hypervisor/.
firmware_absent() {
  local fw
  for fw in "${CH_SHARE}/CLOUDHV.fd" "${CH_SHARE}/CLOUDHV_EFI.fd"; do
    if [[ -e "${fw}" || -L "${fw}" ]]; then
      printf '  unexpected firmware file: %s\n' "${fw}"
      return 1
    fi
  done
  return 0
}

# Verifies companion tools were not installed by the feature.
no_companion_tools() {
  local tool
  for tool in virtiofsd qemu-img swtpm; do
    if command -v "${tool}" >/dev/null 2>&1; then
      printf '  unexpected companion tool on PATH: %s\n' "${tool}"
      return 1
    fi
  done
  if [[ -e /usr/libexec/virtiofsd ]]; then
    printf '  unexpected companion binary: /usr/libexec/virtiofsd\n'
    return 1
  fi
  return 0
}

# Verifies the start record exists, is readable, contains required keys, and is not writable by non-root users.
start_record_valid() {
  local field uid
  [[ -r "${CH_RECORD}" ]] || return 1
  uid="$(id -u)"
  if ((uid != 0)) && [[ -w "${CH_RECORD}" ]]; then
    printf '  start record is writable by non-root uid %s\n' "${uid}"
    return 1
  fi
  for field in start result reason remoteUser kvm group; do
    if ! grep -q "^${field}=" "${CH_RECORD}"; then
      printf '  start record missing %s=\n' "${field}"
      return 1
    fi
  done
  return 0
}

# Verifies the settings file is root-owned 0644 with exactly one remoteUser= entry.
settings_file_valid() {
  local count
  is_root_file_with_mode "${CH_SETTINGS}" 644 || return 1
  count="$(grep -c '^remoteUser=' "${CH_SETTINGS}")" || return 1
  [[ "${count}" -eq 1 ]]
}

# Verifies check.sh exits 0 and prints the installed version and --device=/dev/kvm guidance when /dev/kvm is absent.
check_reports_no_kvm() {
  local output version
  version="$("${CH_BIN}" --version)" || return 1
  version="${version%%$'\n'*}"
  version="${version%$'\r'}"
  output="$("${CH_CHECK}" 2>&1)" || return 1
  printf '%s\n' "${output}"
  grep -qF "${version}" <<<"${output}" && grep -qF -- '--device=/dev/kvm' <<<"${output}"
}

# Verifies package manager caches hold no fetched package indexes or downloaded packages.
package_caches_clean() {
  local file dir found
  if command -v apt-get >/dev/null 2>&1; then
    for file in /var/lib/apt/lists/*_Packages* /var/lib/apt/lists/*_Sources* \
      /var/lib/apt/lists/*Release* /var/cache/apt/archives/*.deb; do
      if [[ -e "${file}" ]]; then
        printf '  leftover apt cache file: %s\n' "${file}"
        return 1
      fi
    done
  elif command -v dnf >/dev/null 2>&1; then
    for dir in /var/cache/dnf /var/cache/libdnf5; do
      if [[ -d "${dir}" ]]; then
        found="$(find "${dir}" -type f \( -name 'repomd.xml' -o -name '*.rpm' \) 2>/dev/null || true)"
        if [[ -n "${found}" ]]; then
          printf '  leftover dnf cache:\n%s\n' "${found}"
          return 1
        fi
      fi
    done
  fi
  return 0
}

# Verifies no temporary directories or staged files from install.sh remain.
no_install_leftovers() {
  local item
  for item in /tmp/*cloud-hypervisor* "${TMPDIR:-/tmp}"/*cloud-hypervisor* \
    /usr/local/bin/.*cloud-hypervisor* /usr/local/bin/.*ch-remote* \
    "${CH_SHARE}"/.*cloud-hypervisor* "${CH_SHARE}"/.CLOUDHV*; do
    if [[ -e "${item}" || -L "${item}" ]]; then
      printf '  leftover install artifact: %s\n' "${item}"
      return 1
    fi
  done
  return 0
}

# Verifies root also resolves both binaries under /usr/local/bin and matches expected version $1.
root_resolves_binaries() {
  local expected="$1"
  local ch_out remote_out
  # Variables expand inside the root subshell.
  # shellcheck disable=SC2016
  sudo -n bash -ec '
    [[ "$(readlink -f "$(command -v cloud-hypervisor)")" == "/usr/local/bin/cloud-hypervisor" ]] \
      && [[ "$(readlink -f "$(command -v ch-remote)")" == "/usr/local/bin/ch-remote" ]]
  ' || return 1
  ch_out="$(sudo -n cloud-hypervisor --version)" || return 1
  ch_out="${ch_out%%$'\n'*}"
  remote_out="$(sudo -n ch-remote --version)" || return 1
  remote_out="${remote_out%%$'\n'*}"
  [[ ("${ch_out}" == "cloud-hypervisor v${expected}" || "${ch_out}" == "cloud-hypervisor v${expected}.0") \
    && ("${remote_out}" == "ch-remote v${expected}" || "${remote_out}" == "ch-remote v${expected}.0") ]]
}

export -f record_field
export CH_BIN CH_REMOTE_BIN CH_SHARE CH_ALIGN CH_CHECK CH_SETTINGS CH_RECORD CH_LATEST_URL
