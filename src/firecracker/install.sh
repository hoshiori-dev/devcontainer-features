#!/usr/bin/env bash
# Installs Firecracker and jailer (and optionally the other non-debug helper binaries bundled in the same release
# archive) from official GitHub releases, verified against the release's .tgz.sha256.txt file, to /usr/local/bin/.
# Also installs minimal networking prerequisites (iproute2/iproute and nftables, plus curl, ca-certificates, tar, and
# gzip when missing) from the image's configured repositories, ensures a kvm system group exists with the non-root
# remote user as a member, creates /srv/jailer and /var/lib/firecracker, records settings under
# /usr/local/share/firecracker/, and installs start.sh (entrypoint) and check.sh (postStartCommand) beside them.
# Runs as root at image build time; options arrive as environment variables:
#   version: VERSION
#   extraTools: EXTRATOOLS
set -euo pipefail

readonly MIN_VERSION="1.5.0"
readonly LATEST_URL="https://github.com/firecracker-microvm/firecracker/releases/latest"
readonly RELEASE_TAG_URL_PREFIX="https://github.com/firecracker-microvm/firecracker/releases/tag/"
readonly RELEASES_URL="https://github.com/firecracker-microvm/firecracker/releases/download"
readonly BIN_DIR="/usr/local/bin"
readonly SHARE_DIR="/usr/local/share/firecracker"
readonly SETTINGS_FILE="/usr/local/share/firecracker/settings"
readonly EXTRA_TOOLS_FILE="/usr/local/share/firecracker/extra-tools"
readonly START_SCRIPT="/usr/local/share/firecracker/start.sh"
readonly CHECK_SCRIPT="/usr/local/share/firecracker/check.sh"
readonly JAILER_DIR="/srv/jailer"
readonly DATA_DIR="/var/lib/firecracker"
readonly KVM_GROUP="kvm"
readonly APT_LISTS_DIR="/var/lib/apt/lists"
readonly FAMILIES="the Debian, Ubuntu, or Fedora family"

VERSION="${VERSION-latest}"
EXTRATOOLS="${EXTRATOOLS-false}"
readonly REMOTE_USER_NAME="${_REMOTE_USER:-root}"

arch=""
pm=""
resolved_version=""
recorded_extra_tools=""
archive=""
work_dir=""
staging_dir=""
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log() {
  printf 'firecracker: %s\n' "$*"
}

fail() {
  printf 'firecracker: error: %s\n' "$*" >&2
  exit 1
}

# Removes temporary download and staging directories on every exit, success or failure.
cleanup() {
  if [[ -n "${staging_dir}" ]]; then rm --recursive --force "${staging_dir}"; fi
  if [[ -n "${work_dir}" ]]; then rm --recursive --force "${work_dir}"; fi
}

# Runs curl over HTTPS only on every hop, with retries for transient network errors.
fetch() {
  curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --retry 3 "$@"
}

# Prints $1 without a single leading "v" when it is v?MAJOR.MINOR.PATCH of decimal numbers; returns 1 otherwise.
normalize_version() {
  local value="${1#v}"
  if [[ ! "${value}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    return 1
  fi
  printf '%s\n' "${value}"
}

# Succeeds when normalized version $1 is at or above normalized version $2.
version_at_least() {
  local version_a="$1"
  local version_b="$2"
  local part_a part_b
  for _ in 1 2 3; do
    part_a="${version_a%%.*}"
    part_b="${version_b%%.*}"
    # Base 10 prevents leading zeros (e.g. 08) from being parsed as octal.
    if ((10#${part_a} > 10#${part_b})); then return 0; fi
    if ((10#${part_a} < 10#${part_b})); then return 1; fi
    version_a="${version_a#*.}"
    version_b="${version_b#*.}"
  done
  return 0
}

# Fails unless architecture, /etc/os-release family, and package manager are supported.
# Sources /etc/os-release inside subshells so it does not overwrite VERSION.
detect_platform() {
  local machine os_id os_id_like candidate candidates
  local IFS=' '
  machine="$(uname --machine)"
  case "${machine}" in
    x86_64 | aarch64) arch="${machine}" ;;
    *) fail "unsupported architecture \"${machine}\"; use an x86_64 or aarch64 machine" ;;
  esac

  [[ -r /etc/os-release ]] \
    || fail "/etc/os-release is missing, so the distribution cannot be identified; use an image of ${FAMILIES}"
  # shellcheck source=/dev/null
  os_id="$(. /etc/os-release && printf '%s\n' "${ID:-}")"
  # shellcheck source=/dev/null
  os_id_like="$(. /etc/os-release && printf '%s\n' "${ID_LIKE:-}")"

  read -ra candidates <<<"${os_id} ${os_id_like}"
  for candidate in "${candidates[@]}"; do
    case "${candidate}" in
      debian | ubuntu)
        pm="apt-get"
        break
        ;;
      fedora)
        pm="dnf"
        break
        ;;
    esac
  done
  [[ -n "${pm}" ]] \
    || fail "unsupported distribution \"${os_id:-unknown}\" (ID_LIKE \"${os_id_like}\"); use an image of ${FAMILIES}"
  command -v "${pm}" >/dev/null 2>&1 \
    || fail "distribution \"${os_id:-unknown}\" is in a supported family, but its package manager ${pm} is missing"
}

# Validates VERSION and EXTRATOOLS before anything is downloaded or modified.
validate_options() {
  if [[ "${VERSION}" != latest ]]; then
    resolved_version="$(normalize_version "${VERSION}")" \
      || fail "option version is \"${VERSION}\";" \
        "use \"latest\" or a release version MAJOR.MINOR.PATCH such as 1.19.0, with or without a leading \"v\""
    version_at_least "${resolved_version}" "${MIN_VERSION}" \
      || fail "option version is ${resolved_version}, below the minimum ${MIN_VERSION};" \
        "set version to ${MIN_VERSION} or later"
  fi
  if [[ ! "${EXTRATOOLS}" =~ ^(true|false)$ ]]; then
    fail "option extraTools is \"${EXTRATOOLS}\"; use true or false"
  fi
}

# Fails before anything changes when _REMOTE_USER is malformed or does not exist in the image.
check_remote_user() {
  if [[ ! "${REMOTE_USER_NAME}" =~ ^[A-Za-z_][A-Za-z0-9_.-]*\$?$ ]]; then
    fail "remote user \"${REMOTE_USER_NAME}\" is not a valid user name"
  fi
  id -- "${REMOTE_USER_NAME}" >/dev/null 2>&1 \
    || fail "remote user \"${REMOTE_USER_NAME}\" does not exist in the image; create the user before this feature"
}

# Succeeds when package $1 is installed according to the image's package database.
package_installed() {
  local pkg="$1"
  local status
  case "${pm}" in
    apt-get)
      # dpkg-query exits 1 for unknown packages; treat any failure as not installed.
      status="$(dpkg-query --show --showformat '${Status}' "${pkg}" 2>/dev/null || true)"
      [[ "${status}" == *'install ok installed'* ]]
      ;;
    dnf) rpm --query "${pkg}" >/dev/null 2>&1 ;;
  esac
}

# Installs minimal networking prerequisites and missing download/extraction tools from configured repositories, then
# cleans package-manager caches.
install_prerequisites() {
  local packages=()
  local cmd
  case "${pm}" in
    apt-get)
      if ! package_installed iproute2; then packages+=(iproute2); fi
      ;;
    dnf)
      if ! package_installed iproute; then packages+=(iproute); fi
      ;;
  esac
  if ! package_installed nftables; then packages+=(nftables); fi
  for cmd in curl tar gzip; do
    if ! command -v "${cmd}" >/dev/null 2>&1; then packages+=("${cmd}"); fi
  done
  if ! package_installed ca-certificates; then packages+=(ca-certificates); fi
  if ((${#packages[@]} == 0)); then return 0; fi

  log "installing prerequisites with ${pm}: ${packages[*]}"
  case "${pm}" in
    apt-get)
      DEBIAN_FRONTEND=noninteractive apt-get update \
        || fail "apt-get update failed; check the image's apt sources and network access"
      DEBIAN_FRONTEND=noninteractive apt-get install --yes --no-install-recommends "${packages[@]}" \
        || fail "apt-get install failed for ${packages[*]}; check the messages above"
      apt-get clean
      rm --recursive --force "${APT_LISTS_DIR:?}"/*
      ;;
    dnf)
      dnf --assumeyes --setopt=install_weak_deps=False install "${packages[@]}" \
        || fail "dnf install failed for ${packages[*]}; check the messages above"
      dnf clean all
      ;;
  esac
}

# Reads the latest release tag from the GitHub redirect without following it, and validates it.
resolve_latest() {
  local location tag
  location="$(fetch --head --output /dev/null --write-out '%{redirect_url}' "${LATEST_URL}")" \
    || fail "cannot read ${LATEST_URL}; check network access to github.com, or set version to a release"
  [[ -n "${location}" ]] \
    || fail "${LATEST_URL} did not redirect to a release; set version to a release"
  log "read latest release pointer from ${LATEST_URL}: ${location}"
  if [[ "${location}" != "${RELEASE_TAG_URL_PREFIX}"* ]]; then
    fail "${LATEST_URL} redirected to unexpected URL \"${location}\"; set version to a release"
  fi
  tag="${location#"${RELEASE_TAG_URL_PREFIX}"}"
  tag="${tag%%[?#]*}"
  tag="${tag%/}"
  resolved_version="$(normalize_version "${tag}")" \
    || fail "the latest release tag is \"${tag}\", which is not a release version MAJOR.MINOR.PATCH;" \
      "set version to a release"
  version_at_least "${resolved_version}" "${MIN_VERSION}" \
    || fail "the latest release tag is \"${tag}\", below the minimum ${MIN_VERSION}; set version to a release"
}

# Succeeds when $1 is a regular non-symlink file owned by root and not group- or world-writable.
is_trusted_root_file() {
  local path="$1"
  local owner mode
  [[ -f "${path}" && ! -L "${path}" ]] || return 1
  owner="$(stat --format '%u' "${path}")"
  mode="$(stat --format '%a' "${path}")"
  [[ "${owner}" == 0 ]] && (((8#${mode} & 8#022) == 0))
}

# Reads extraTools=<true|false> from the root-owned settings file if present.
read_recorded_extra_tools() {
  local line
  recorded_extra_tools=""
  if [[ ! -e "${SETTINGS_FILE}" && ! -L "${SETTINGS_FILE}" ]]; then return 0; fi
  is_trusted_root_file "${SETTINGS_FILE}" \
    || fail "${SETTINGS_FILE} is not a root-owned non-writable regular file"
  while IFS= read -r line; do
    case "${line}" in
      extraTools=*) recorded_extra_tools="${line#extraTools=}" ;;
    esac
  done <"${SETTINGS_FILE}"
}

# Succeeds when firecracker and jailer already exist as regular executables reporting resolved_version.
binaries_match_version() {
  local fc_out fc_line jl_out jl_line
  [[ -f "${BIN_DIR}/firecracker" && ! -L "${BIN_DIR}/firecracker" && -x "${BIN_DIR}/firecracker" ]] || return 1
  [[ -f "${BIN_DIR}/jailer" && ! -L "${BIN_DIR}/jailer" && -x "${BIN_DIR}/jailer" ]] || return 1
  fc_out="$("${BIN_DIR}/firecracker" --version 2>/dev/null)" || return 1
  jl_out="$("${BIN_DIR}/jailer" --version 2>/dev/null)" || return 1
  fc_line="${fc_out%%$'\n'*}"
  jl_line="${jl_out%%$'\n'*}"
  case "${fc_line}" in
    "Firecracker v${resolved_version}" | "Firecracker ${resolved_version}") ;;
    *) return 1 ;;
  esac
  case "${jl_line}" in
    "Jailer v${resolved_version}" | "Jailer ${resolved_version}") ;;
    *) return 1 ;;
  esac
}

# Validates EXTRA_TOOLS_FILE (if present or a symlink) as a trusted root-owned file with safe tool names.
validate_recorded_tools() {
  local line
  if [[ ! -e "${EXTRA_TOOLS_FILE}" && ! -L "${EXTRA_TOOLS_FILE}" ]]; then return 0; fi
  is_trusted_root_file "${EXTRA_TOOLS_FILE}" \
    || fail "${EXTRA_TOOLS_FILE} is not a root-owned non-writable regular file"
  while IFS= read -r line; do
    if [[ -z "${line}" ]]; then continue; fi
    if [[ ! "${line}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ \
      || "${line}" == firecracker || "${line}" == jailer ]]; then
      fail "refusing to use invalid tool name \"${line}\" recorded in ${EXTRA_TOOLS_FILE}"
    fi
  done <"${EXTRA_TOOLS_FILE}"
}

# Removes recorded extra tool binaries from BIN_DIR except any names passed as arguments, and checks each name has no
# path separator and is not firecracker or jailer.
remove_stale_extra_tools() {
  local keep_list=("$@")
  local old_tools=()
  local line tool keep skip
  validate_recorded_tools
  if [[ -r "${EXTRA_TOOLS_FILE}" ]]; then
    while IFS= read -r line; do
      if [[ -n "${line}" ]]; then old_tools+=("${line}"); fi
    done <"${EXTRA_TOOLS_FILE}"
  fi
  for tool in "${old_tools[@]}"; do
    skip=false
    for keep in "${keep_list[@]}"; do
      if [[ "${tool}" == "${keep}" ]]; then
        skip=true
        break
      fi
    done
    if [[ "${skip}" == false && (-e "${BIN_DIR}/${tool}" || -L "${BIN_DIR}/${tool}") ]]; then
      log "removing extra tool ${BIN_DIR}/${tool}"
      rm --force -- "${BIN_DIR}/${tool}"
    fi
  done
}

# Atomically writes root-owned file $1 (mode 0644) with content from standard input.
write_root_file() {
  local target="$1"
  local tmp_file
  mkdir --parents "${target%/*}"
  tmp_file="$(mktemp "${target}.XXXXXX")"
  if ! cat >"${tmp_file}" \
    || ! chown root:root "${tmp_file}" \
    || ! chmod 0644 "${tmp_file}" \
    || ! mv --force -- "${tmp_file}" "${target}"; then
    rm --force -- "${tmp_file}"
    fail "failed to write ${target}"
  fi
}

# Downloads the checksum file and archive into work_dir and verifies the single matching SHA-256 entry.
download_and_verify() {
  local base_url checksum_file final_url
  archive="firecracker-v${resolved_version}-${arch}.tgz"
  checksum_file="${archive}.sha256.txt"
  base_url="${RELEASES_URL}/v${resolved_version}"

  final_url="$(fetch --location --output "${work_dir}/${checksum_file}" --write-out '%{url_effective}' \
    "${base_url}/${checksum_file}")" \
    || fail "verification failed: cannot download ${base_url}/${checksum_file};" \
      "check that release v${resolved_version} exists and github.com is reachable"
  log "downloaded ${checksum_file} from ${final_url}"

  [[ -s "${work_dir}/${checksum_file}" ]] \
    || fail "verification failed: ${checksum_file} for release v${resolved_version} is empty"

  awk -v name="${archive}" '
    /^[[:space:]]*$/ { next }
    { total++ }
    NF == 2 && $1 ~ /^[0-9a-fA-F]{64}$/ && ($2 == name || $2 == "*" name) {
      matches++
      print
    }
    END {
      if (total != 1 || matches != 1) {
        exit 1
      }
    }
  ' "${work_dir}/${checksum_file}" >"${work_dir}/archive.sha256" \
    || fail "verification failed: ${checksum_file} for release v${resolved_version}" \
      "must contain exactly one SHA-256 entry for ${archive}"

  final_url="$(fetch --location --output "${work_dir}/${archive}" --write-out '%{url_effective}' \
    "${base_url}/${archive}")" \
    || fail "cannot download ${base_url}/${archive};" \
      "check that release v${resolved_version} provides an archive for ${arch}"
  log "downloaded ${archive} from ${final_url}"

  (cd "${work_dir}" && sha256sum --check --strict archive.sha256) \
    || fail "verification failed: ${archive} does not match ${checksum_file} for release v${resolved_version}"
}

# Extracts, stages, smoke-checks, and atomically installs firecracker, jailer, and (when extraTools is true) the
# remaining non-debug executables from the release directory.
install_binaries() {
  local extract_dir="${work_dir}/extract"
  local release_dir="${extract_dir}/release-v${resolved_version}-${arch}"
  local suffix="-v${resolved_version}-${arch}"
  local entry base tool_name
  local new_extra_tools=()
  local staged_tools=(firecracker jailer)

  mkdir --parents "${extract_dir}"
  tar --extract --gzip --file "${work_dir}/${archive}" --directory "${extract_dir}" \
    || fail "cannot extract ${archive}; set version to another release"
  [[ -d "${release_dir}" && ! -L "${release_dir}" ]] \
    || fail "${archive} does not contain expected directory release-v${resolved_version}-${arch}"
  for tool_name in firecracker jailer; do
    entry="${release_dir}/${tool_name}${suffix}"
    if [[ ! -f "${entry}" || -L "${entry}" || ! -x "${entry}" ]]; then
      fail "${archive} does not contain executable regular file ${tool_name}${suffix}"
    fi
  done

  mkdir --parents "${BIN_DIR}"
  # Stage beside BIN_DIR so mv replaces each binary atomically on the same filesystem.
  staging_dir="$(mktemp --directory "${BIN_DIR}/.firecracker-stage.XXXXXX")"
  install --mode 0755 "${release_dir}/firecracker${suffix}" "${staging_dir}/firecracker"
  install --mode 0755 "${release_dir}/jailer${suffix}" "${staging_dir}/jailer"

  "${staging_dir}/firecracker" --version >/dev/null \
    || fail "staged firecracker ${resolved_version} failed to run; leaving existing binaries untouched"
  "${staging_dir}/jailer" --version >/dev/null \
    || fail "staged jailer ${resolved_version} failed to run; leaving existing binaries untouched"

  if [[ "${EXTRATOOLS}" == true ]]; then
    for entry in "${release_dir}"/*; do
      if [[ ! -f "${entry}" || -L "${entry}" || ! -x "${entry}" ]]; then continue; fi
      base="${entry##*/}"
      if [[ "${base}" == *.debug ]]; then continue; fi
      if [[ "${base}" != *"${suffix}" ]]; then continue; fi
      tool_name="${base%"${suffix}"}"
      if [[ "${tool_name}" == firecracker || "${tool_name}" == jailer ]]; then continue; fi
      if [[ ! "${tool_name}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
        fail "release archive contains invalid extra tool name \"${tool_name}\""
      fi
      install --mode 0755 "${entry}" "${staging_dir}/${tool_name}"
      new_extra_tools+=("${tool_name}")
      staged_tools+=("${tool_name}")
    done
  fi

  validate_recorded_tools
  log "installing ${staged_tools[*]} (${resolved_version}) to ${BIN_DIR}"
  for tool_name in "${staged_tools[@]}"; do
    mv --force "${staging_dir}/${tool_name}" "${BIN_DIR}/${tool_name}"
  done
  rm --recursive --force "${staging_dir}"
  staging_dir=""

  remove_stale_extra_tools "${new_extra_tools[@]}"
  mkdir --parents "${SHARE_DIR}"
  if ((${#new_extra_tools[@]} > 0)); then
    printf '%s\n' "${new_extra_tools[@]}" | LC_ALL=C sort | write_root_file "${EXTRA_TOOLS_FILE}"
  else
    write_root_file "${EXTRA_TOOLS_FILE}" </dev/null
  fi
}

# Ensures the kvm system group exists, adds the non-root remote user to it, and creates /srv/jailer and
# /var/lib/firecracker without recursively changing existing contents.
configure_group_and_dirs() {
  if ! getent group "${KVM_GROUP}" >/dev/null; then
    log "creating system group ${KVM_GROUP}"
    groupadd --system "${KVM_GROUP}"
  fi
  if [[ "${REMOTE_USER_NAME}" == root ]]; then
    log "remote user is root; no extra group membership required"
  else
    log "adding remote user \"${REMOTE_USER_NAME}\" to group ${KVM_GROUP}"
    usermod --append --groups "${KVM_GROUP}" -- "${REMOTE_USER_NAME}"
  fi
  if [[ -L "${JAILER_DIR}" ]]; then
    fail "${JAILER_DIR} is a symbolic link; remove it before installing this feature"
  fi
  if [[ ! -d "${JAILER_DIR}" ]]; then
    log "creating ${JAILER_DIR}"
    install --directory --mode 0755 "${JAILER_DIR}"
  fi
  if [[ -L "${DATA_DIR}" ]]; then
    fail "${DATA_DIR} is a symbolic link; remove it before installing this feature"
  fi
  if [[ ! -d "${DATA_DIR}" ]]; then
    log "creating ${DATA_DIR} owned by root:${KVM_GROUP} with mode 02775"
    install --directory --owner root --group "${KVM_GROUP}" --mode 02775 "${DATA_DIR}"
  elif [[ "$(stat --format '%u' "${DATA_DIR}")" == 0 ]]; then
    chown "root:${KVM_GROUP}" "${DATA_DIR}"
    chmod 02775 "${DATA_DIR}"
  fi
}

# Records resolved settings and installs start.sh and check.sh under SHARE_DIR.
install_runtime_files() {
  mkdir --parents "${SHARE_DIR}"
  log "recording version=${resolved_version} and extraTools=${EXTRATOOLS} in ${SETTINGS_FILE}"
  write_root_file "${SETTINGS_FILE}" <<EOF
version=${resolved_version}
extraTools=${EXTRATOOLS}
EOF
  if [[ ! -e "${EXTRA_TOOLS_FILE}" && ! -L "${EXTRA_TOOLS_FILE}" ]]; then
    write_root_file "${EXTRA_TOOLS_FILE}" </dev/null
  else
    validate_recorded_tools
  fi
  log "installing ${START_SCRIPT} and ${CHECK_SCRIPT}"
  install --mode 0755 "${script_dir}/scripts/start.sh" "${START_SCRIPT}"
  install --mode 0755 "${script_dir}/scripts/check.sh" "${CHECK_SCRIPT}"
}

main() {
  umask 022
  export LC_ALL="C"
  detect_platform
  validate_options
  readonly VERSION EXTRATOOLS
  check_remote_user

  trap cleanup EXIT
  install_prerequisites
  work_dir="$(mktemp --directory "${TMPDIR:-/tmp}/firecracker-feature.XXXXXX")"

  if [[ "${VERSION}" == latest ]]; then resolve_latest; fi
  read_recorded_extra_tools

  if binaries_match_version && [[ "${recorded_extra_tools}" == "${EXTRATOOLS}" ]]; then
    log "firecracker ${resolved_version} (extraTools=${EXTRATOOLS}) is already installed; skipping download"
  elif binaries_match_version && [[ "${EXTRATOOLS}" == false ]]; then
    log "firecracker ${resolved_version} is already installed; removing recorded extra tools"
    remove_stale_extra_tools
    write_root_file "${EXTRA_TOOLS_FILE}" </dev/null
  else
    download_and_verify
    install_binaries
  fi

  configure_group_and_dirs
  install_runtime_files
  log "done"
}

main "$@"
