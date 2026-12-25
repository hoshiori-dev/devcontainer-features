#!/usr/bin/env bash
# Installs the statically linked cloud-hypervisor VMM and ch-remote control client from
# https://github.com/cloud-hypervisor/cloud-hypervisor/releases to /usr/local/bin/, and optionally the container
# architecture's prebuilt EDK2 UEFI firmware (CLOUDHV.fd on amd64, CLOUDHV_EFI.fd on arm64) from
# https://github.com/cloud-hypervisor/edk2/releases to /usr/local/share/cloud-hypervisor/. Records the remote user in
# /usr/local/share/cloud-hypervisor/settings and installs align_kvm_group.sh (entrypoint) and check.sh
# (postStartCommand) beside it. Sets no file capabilities (setcap) and installs no companion VM packages.
# Runs as root at image build time; options arrive as environment variables:
#   version: VERSION
#   firmware: FIRMWARE
set -euo pipefail

readonly MIN_VERSION="40.0"
readonly CH_RELEASES_URL="https://github.com/cloud-hypervisor/cloud-hypervisor/releases"
readonly CH_LATEST_URL="${CH_RELEASES_URL}/latest"
readonly EDK2_RELEASES_URL="https://github.com/cloud-hypervisor/edk2/releases"
readonly EDK2_LATEST_URL="${EDK2_RELEASES_URL}/latest"
readonly CH_TARGET="/usr/local/bin/cloud-hypervisor"
readonly CH_REMOTE_TARGET="/usr/local/bin/ch-remote"
readonly SHARE_DIR="/usr/local/share/cloud-hypervisor"
readonly SETTINGS_FILE="${SHARE_DIR}/settings"
readonly ALIGN_SCRIPT="${SHARE_DIR}/align_kvm_group.sh"
readonly CHECK_SCRIPT="${SHARE_DIR}/check.sh"
readonly FW_AMD64="${SHARE_DIR}/CLOUDHV.fd"
readonly FW_ARM64="${SHARE_DIR}/CLOUDHV_EFI.fd"
readonly APT_LISTS_DIR="/var/lib/apt/lists"
readonly STAGING_PREFIX=".cloud-hypervisor-feature"

VERSION="${VERSION-latest}"
FIRMWARE="${FIRMWARE-true}"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
version=""
arch=""
ch_asset=""
ch_remote_asset=""
fw_name=""
fw_target=""
family=""
pm=""
remote_user=""
skip_bin_download=false
skip_fw_download=false
work_dir=""
stage_result=""
staged_ch=""
staged_remote=""
staged_fw=""
staged_settings=""

log() {
  printf 'cloud-hypervisor: %s\n' "$*"
}

fail() {
  printf 'cloud-hypervisor: error: %s\n' "$*" >&2
  exit 1
}

# Removes temporary files and staged targets on every exit, success or failure.
cleanup() {
  local file
  for file in "${stage_result}" "${staged_ch}" "${staged_remote}" "${staged_fw}" "${staged_settings}"; do
    if [[ -n "${file}" ]]; then rm --force "${file}"; fi
  done
  if [[ -n "${work_dir}" ]]; then rm --recursive --force "${work_dir}"; fi
}

# Runs curl over HTTPS only on both the initial request and all redirects.
fetch() {
  curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --location --retry 3 "$@"
}

# Succeeds when MAJOR.MINOR $1 is greater than or equal to MAJOR.MINOR $2.
version_at_least() {
  local a_major="${1%%.*}"
  local a_minor="${1#*.}"
  local b_major="${2%%.*}"
  local b_minor="${2#*.}"
  if ((a_major > b_major)); then return 0; fi
  if ((a_major < b_major)); then return 1; fi
  ((a_minor >= b_minor))
}

# Validates VERSION and FIRMWARE before touching packages or the network. VERSION stays mutable until after
# detect_platform reads /etc/os-release, which also assigns VERSION.
validate_options() {
  local candidate
  if [[ ! "${FIRMWARE}" =~ ^(true|false)$ ]]; then
    fail "option firmware is \"${FIRMWARE}\"; use true or false"
  fi
  if [[ "${VERSION}" == latest ]]; then
    return 0
  fi
  candidate="${VERSION#v}"
  if [[ ! "${candidate}" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    fail "option version is \"${VERSION}\";" \
      "use \"latest\" or MAJOR.MINOR without leading zeros (${MIN_VERSION} or newer, optional leading \"v\")"
  fi
  if ! version_at_least "${candidate}" "${MIN_VERSION}"; then
    fail "option version is \"${candidate}\", below the minimum ${MIN_VERSION}; set version to ${MIN_VERSION} or newer"
  fi
  version="${candidate}"
}

# Checks architecture, distribution family, package manager presence, and _REMOTE_USER before making any change.
detect_platform() {
  local machine os_id os_id_like distributions distribution
  machine="$(uname --machine)"
  case "${machine}" in
    x86_64 | amd64)
      arch="amd64"
      ch_asset="cloud-hypervisor-static"
      ch_remote_asset="ch-remote-static"
      fw_name="CLOUDHV.fd"
      fw_target="${FW_AMD64}"
      ;;
    aarch64 | arm64)
      arch="arm64"
      ch_asset="cloud-hypervisor-static-aarch64"
      ch_remote_asset="ch-remote-static-aarch64"
      fw_name="CLOUDHV_EFI.fd"
      fw_target="${FW_ARM64}"
      ;;
    *)
      fail "unsupported architecture \"${machine}\"; use an amd64 (x86_64) or arm64 (aarch64) machine"
      ;;
  esac

  if [[ ! -f /etc/os-release || ! -r /etc/os-release ]]; then
    fail "/etc/os-release is missing or unreadable; use a Debian, Ubuntu, or Fedora image"
  fi
  # Read in subshells: /etc/os-release defines VERSION, which would overwrite the option.
  # shellcheck source=/dev/null
  os_id="$(. /etc/os-release && printf '%s\n' "${ID:-}")"
  # shellcheck source=/dev/null
  os_id_like="$(. /etc/os-release && printf '%s\n' "${ID_LIKE:-}")"
  case "${os_id}" in
    debian | ubuntu)
      family="apt"
      pm="apt-get"
      ;;
    fedora)
      family="dnf"
      pm="dnf"
      ;;
  esac
  if [[ -z "${family}" ]]; then
    read -ra distributions <<<"${os_id_like}"
    for distribution in "${distributions[@]}"; do
      case "${distribution}" in
        debian | ubuntu)
          family="apt"
          pm="apt-get"
          break
          ;;
        fedora)
          family="dnf"
          pm="dnf"
          break
          ;;
      esac
    done
  fi
  if [[ -z "${family}" ]]; then
    fail "unsupported distribution \"${os_id:-unknown}\" (ID_LIKE \"${os_id_like}\");" \
      "use a Debian, Ubuntu, or Fedora image"
  fi
  command -v "${pm}" >/dev/null 2>&1 \
    || fail "package manager ${pm} is missing; use a Debian, Ubuntu, or Fedora image with ${pm}"

  remote_user="${_REMOTE_USER:-root}"
  id "${remote_user}" >/dev/null 2>&1 \
    || fail "remote user \"${remote_user}\" does not exist; create the user or set remoteUser in devcontainer.json"
}

# Rejects non-regular existing targets (directories, symlinks, sockets), a symlinked SHARE_DIR, and non-directory
# parents.
check_targets() {
  local target dir
  if [[ -L "${SHARE_DIR}" || ( -e "${SHARE_DIR}" && ! -d "${SHARE_DIR}" ) ]]; then
    fail "${SHARE_DIR} exists and is not a real directory; remove it, then install again"
  fi
  for target in "${CH_TARGET}" "${CH_REMOTE_TARGET}" "${fw_target}" \
    "${SETTINGS_FILE}" "${ALIGN_SCRIPT}" "${CHECK_SCRIPT}"; do
    if [[ -e "${target}" || -L "${target}" ]]; then
      if [[ ! -f "${target}" || -L "${target}" ]]; then
        fail "${target} exists and is not a regular file; remove it, then install again"
      fi
    fi
    dir="${target%/*}"
    if [[ ( -e "${dir}" || -L "${dir}" ) && ! -d "${dir}" ]]; then
      fail "${dir} exists and is not a directory; remove it, then install again"
    fi
  done
}

# Succeeds when a system CA certificate bundle exists and is non-empty.
has_ca_bundle() {
  local path
  for path in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem; do
    if [[ -s "${path}" ]]; then return 0; fi
  done
  return 1
}

# Installs only missing curl and ca-certificates from the image's configured repositories and cleans caches.
install_missing() {
  local packages=()
  if ! command -v curl >/dev/null 2>&1; then packages+=(curl); fi
  if ! has_ca_bundle; then packages+=(ca-certificates); fi
  if ((${#packages[@]} == 0)); then return 0; fi

  log "installing missing prerequisites with ${pm}: ${packages[*]}"
  case "${family}" in
    apt)
      export DEBIAN_FRONTEND=noninteractive
      if ! apt-get update; then
        rm --recursive --force "${APT_LISTS_DIR:?}"/*
        fail "apt-get update failed while installing prerequisites: ${packages[*]}"
      fi
      if ! apt-get install --yes --no-install-recommends "${packages[@]}"; then
        apt-get clean || true
        rm --recursive --force "${APT_LISTS_DIR:?}"/*
        fail "apt-get install failed for prerequisites: ${packages[*]}"
      fi
      apt-get clean
      rm --recursive --force "${APT_LISTS_DIR:?}"/*
      ;;
    dnf)
      if ! dnf --assumeyes --setopt=install_weak_deps=False install "${packages[@]}"; then
        dnf clean all || true
        fail "dnf install failed for prerequisites: ${packages[*]}"
      fi
      dnf clean all
      ;;
  esac
  if ! command -v curl >/dev/null 2>&1 || ! has_ca_bundle; then
    fail "prerequisites still missing after installing ${packages[*]}"
  fi
}

# Reads the Location redirect of $1 over HTTPS HEAD without following redirects.
# Relies on TLS alone because upstream publishes no checksums, signatures, or attestations.
read_redirect() {
  local url="$1"
  local location
  location="$(
    curl --proto '=https' --fail --silent --show-error --max-redirs 0 --head \
      --output /dev/null --write-out '%{redirect_url}' "${url}"
  )" || fail "cannot resolve redirect from ${url}; check network access to github.com"
  printf '%s\n' "${location%$'\r'}"
}

# Resolves VERSION="latest" from GitHub's HTTPS HEAD redirect.
resolve_ch_release() {
  local location resolved
  local ch_tag_re='^https://github\.com/cloud-hypervisor/cloud-hypervisor/releases/tag/'
  ch_tag_re+='v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
  if [[ "${VERSION}" != latest ]]; then return 0; fi
  log "resolving latest Cloud Hypervisor release from ${CH_LATEST_URL}"
  location="$(read_redirect "${CH_LATEST_URL}")"
  if [[ ! "${location}" =~ ${ch_tag_re} ]]; then
    fail "${CH_LATEST_URL} redirected to \"${location}\";" \
      "expected https://github.com/cloud-hypervisor/cloud-hypervisor/releases/tag/vMAJOR.MINOR"
  fi
  resolved="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
  if ! version_at_least "${resolved}" "${MIN_VERSION}"; then
    fail "${CH_LATEST_URL} redirected to \"${location}\", below the minimum ${MIN_VERSION}"
  fi
  version="${resolved}"
}

# Succeeds when the first line of $1 equals $2 or $2.0.
version_line_matches() {
  local first_line="${1%%$'\n'*}"
  local expected="$2"
  first_line="${first_line%$'\r'}"
  [[ "${first_line}" == "${expected}" || "${first_line}" == "${expected}.0" ]]
}

# Succeeds when $1 is a regular executable whose --version first line equals $2 or $2.0.
binary_reports_version() {
  local bin="$1"
  local expected="$2"
  local output
  if [[ ! -f "${bin}" || -L "${bin}" || ! -x "${bin}" ]]; then return 1; fi
  if ! output="$("${bin}" --version 2>/dev/null)"; then return 1; fi
  version_line_matches "${output}" "${expected}"
}

# Downloads and verifies both static binaries in ${work_dir} unless the target versions already match.
# Upstream publishes no checksums, signatures, or attestations; relies on HTTPS/TLS alone.
fetch_binaries() {
  local base_url="${CH_RELEASES_URL}/download/v${version}"
  local ch_expected="cloud-hypervisor v${version}"
  local remote_expected="ch-remote v${version}"
  local ch_out remote_out

  if binary_reports_version "${CH_TARGET}" "${ch_expected}" \
    && binary_reports_version "${CH_REMOTE_TARGET}" "${remote_expected}"; then
    log "cloud-hypervisor v${version} and ch-remote v${version} are already installed; skipping binary download"
    skip_bin_download=true
    return 0
  fi

  log "downloading ${base_url}/${ch_asset} and ${ch_remote_asset}"
  fetch --output "${work_dir}/${ch_asset}" "${base_url}/${ch_asset}" \
    || fail "cannot download ${base_url}/${ch_asset}; check that release v${version} exists"
  fetch --output "${work_dir}/${ch_remote_asset}" "${base_url}/${ch_remote_asset}" \
    || fail "cannot download ${base_url}/${ch_remote_asset}; check that release v${version} exists"
  chmod 0755 "${work_dir}/${ch_asset}" "${work_dir}/${ch_remote_asset}"

  if ! ch_out="$("${work_dir}/${ch_asset}" --version 2>&1)"; then
    fail "downloaded ${ch_asset} failed to execute --version: ${ch_out}"
  fi
  if ! version_line_matches "${ch_out}" "${ch_expected}"; then
    fail "downloaded ${ch_asset} reported \"${ch_out}\", expected \"${ch_expected}\" or \"${ch_expected}.0\" on line 1"
  fi
  if ! remote_out="$("${work_dir}/${ch_remote_asset}" --version 2>&1)"; then
    fail "downloaded ${ch_remote_asset} failed to execute --version: ${remote_out}"
  fi
  if ! version_line_matches "${remote_out}" "${remote_expected}"; then
    fail "downloaded ${ch_remote_asset} reported \"${remote_out}\"," \
      "expected \"${remote_expected}\" or \"${remote_expected}.0\" on line 1"
  fi
}

# Downloads the architecture's EDK2 UEFI firmware when FIRMWARE is true and verifies it is non-empty.
# Upstream publishes no checksums, signatures, or attestations; relies on HTTPS/TLS alone.
fetch_firmware() {
  local location edk2_tag fw_url
  if [[ "${FIRMWARE}" != true ]]; then return 0; fi
  if [[ "${skip_bin_download}" == true && -f "${fw_target}" && ! -L "${fw_target}" && -s "${fw_target}" ]]; then
    log "${fw_target} is already installed for version v${version}; skipping firmware download"
    skip_fw_download=true
    return 0
  fi

  log "resolving latest EDK2 firmware release from ${EDK2_LATEST_URL}"
  location="$(read_redirect "${EDK2_LATEST_URL}")"
  if [[ ! "${location}" =~ ^https://github\.com/cloud-hypervisor/edk2/releases/tag/(ch-[0-9a-fA-F]+)$ ]]; then
    fail "${EDK2_LATEST_URL} redirected to \"${location}\";" \
      "expected https://github.com/cloud-hypervisor/edk2/releases/tag/ch-<hex>"
  fi
  edk2_tag="${BASH_REMATCH[1]}"
  fw_url="${EDK2_RELEASES_URL}/download/${edk2_tag}/${fw_name}"

  log "downloading ${fw_url}"
  fetch --output "${work_dir}/${fw_name}" "${fw_url}" \
    || fail "cannot download ${fw_url}; check that EDK2 release ${edk2_tag} publishes ${fw_name}"
  if [[ ! -s "${work_dir}/${fw_name}" ]]; then
    fail "downloaded firmware ${fw_name} from EDK2 release ${edk2_tag} is empty"
  fi
}

# Stages $3 beside target path $1 with mode $2 and root ownership, storing the staged path in stage_result.
stage_beside() {
  local target="$1"
  local mode="$2"
  local src="$3"
  local dir="${target%/*}"
  mkdir --parents "${dir}"
  stage_result="$(mktemp "${dir}/${STAGING_PREFIX}.XXXXXX")"
  cp "${src}" "${stage_result}"
  chmod "${mode}" "${stage_result}"
  chown 0:0 "${stage_result}"
}

# Stages all updated files beside their destinations and swaps them into place atomically.
commit_install() {
  local fw_path
  printf 'remoteUser=%s\n' "${remote_user}" >"${work_dir}/settings"

  if [[ "${skip_bin_download}" != true ]]; then
    stage_beside "${CH_TARGET}" 0755 "${work_dir}/${ch_asset}"
    staged_ch="${stage_result}"
    stage_result=""
    stage_beside "${CH_REMOTE_TARGET}" 0755 "${work_dir}/${ch_remote_asset}"
    staged_remote="${stage_result}"
    stage_result=""
  fi
  if [[ "${FIRMWARE}" == true && "${skip_fw_download}" != true ]]; then
    stage_beside "${fw_target}" 0644 "${work_dir}/${fw_name}"
    staged_fw="${stage_result}"
    stage_result=""
  fi
  stage_beside "${SETTINGS_FILE}" 0644 "${work_dir}/settings"
  staged_settings="${stage_result}"
  stage_result=""

  if [[ -n "${staged_ch}" ]]; then
    log "installing cloud-hypervisor v${version} to ${CH_TARGET}"
    mv --force "${staged_ch}" "${CH_TARGET}"
    staged_ch=""
  fi
  if [[ -n "${staged_remote}" ]]; then
    log "installing ch-remote v${version} to ${CH_REMOTE_TARGET}"
    mv --force "${staged_remote}" "${CH_REMOTE_TARGET}"
    staged_remote=""
  fi
  if [[ "${FIRMWARE}" == true ]]; then
    if [[ -n "${staged_fw}" ]]; then
      log "installing EDK2 firmware to ${fw_target}"
      mv --force "${staged_fw}" "${fw_target}"
      staged_fw=""
    fi
  else
    for fw_path in "${FW_AMD64}" "${FW_ARM64}"; do
      if [[ -f "${fw_path}" || -L "${fw_path}" ]]; then
        log "removing firmware ${fw_path} because option firmware is false"
        rm --force "${fw_path}"
      fi
    done
  fi
  log "recording remote user \"${remote_user}\" in ${SETTINGS_FILE}"
  mv --force "${staged_settings}" "${SETTINGS_FILE}"
  staged_settings=""

  log "installing start scripts to ${ALIGN_SCRIPT} and ${CHECK_SCRIPT}"
  install --mode 0755 --owner 0 --group 0 "${script_dir}/scripts/align_kvm_group.sh" "${ALIGN_SCRIPT}"
  install --mode 0755 --owner 0 --group 0 "${script_dir}/scripts/check.sh" "${CHECK_SCRIPT}"
}

main() {
  umask 022
  trap cleanup EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  validate_options
  detect_platform
  readonly VERSION FIRMWARE
  check_targets
  install_missing

  work_dir="$(mktemp --directory "${TMPDIR:-/tmp}/cloud-hypervisor-feature.XXXXXX")"
  resolve_ch_release
  fetch_binaries
  fetch_firmware
  commit_install
  log "installed cloud-hypervisor v${version} for ${arch} (firmware=${FIRMWARE})"
}

main "$@"
