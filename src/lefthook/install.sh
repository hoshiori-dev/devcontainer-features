#!/bin/sh
# Installs the Lefthook Git hooks manager CLI from its GitHub release archive, verified against the release's
# lefthook_checksums.txt, to /usr/local/bin/lefthook, generates bash/zsh/fish shell completions offline, and installs
# /usr/local/share/lefthook-feature/prepare.sh and config for postCreateCommand. Runs as root at image build time;
# options arrive as environment variables:
#   version: VERSION
#   installHooks: INSTALLHOOKS
# POSIX sh, because Alpine images ship no bash.
set -eu

readonly MIN_VERSION="2.1.15"
readonly RELEASES="https://github.com/evilmartians/lefthook/releases"
readonly LATEST_URL="${RELEASES}/latest"
readonly TAG_PREFIX="${RELEASES}/tag/"
readonly CHECKSUMS="lefthook_checksums.txt"
readonly TARGET="/usr/local/bin/lefthook"
readonly SHARE_DIR="/usr/local/share/lefthook-feature"
readonly PREPARE_TARGET="/usr/local/share/lefthook-feature/prepare.sh"
readonly CONFIG_FILE="/usr/local/share/lefthook-feature/config"
readonly BASH_COMPLETION="/usr/local/share/bash-completion/completions/lefthook"
readonly ZSH_COMPLETION="/usr/local/share/zsh/site-functions/_lefthook"
readonly FISH_COMPLETION="/usr/share/fish/vendor_completions.d/lefthook.fish"
readonly STAGING_NAME=".lefthook-feature.XXXXXX"
readonly APT_LISTS_DIR="/var/lib/apt/lists"
readonly FAMILIES="the Debian, Ubuntu, Fedora, or Alpine family"

VERSION="${VERSION-latest}"
INSTALLHOOKS="${INSTALLHOOKS-auto}"

version=""
arch=""
pm=""
work=""
staged=""
staged_prepare=""
staged_config=""
staged_bash=""
staged_zsh=""
staged_fish=""
installed="false"
script_dir=""

log() {
  printf 'lefthook: %s\n' "$*"
}

fail() {
  printf 'lefthook: error: %s\n' "$*" >&2
  exit 1
}

# Removes all staged files and the work directory on every exit, success or failure. Short options: BusyBox rm has
# no long ones.
cleanup() {
  for cleanup_path in "${staged}" "${staged_prepare}" "${staged_config}" \
    "${staged_bash}" "${staged_zsh}" "${staged_fish}"; do
    if [ -n "${cleanup_path}" ]; then rm -f "${cleanup_path}"; fi
  done
  if [ -n "${work}" ]; then rm -rf "${work}"; fi
}

# Prints $1 without a leading "v" when it is v?MAJOR.MINOR.PATCH of decimal numbers without leading zeros; else 1.
normalize_version() {
  normalize_version_value="${1#v}"
  case "${normalize_version_value}" in
    *.*.*.*) return 1 ;;
    *.*.*) ;;
    *) return 1 ;;
  esac
  normalize_version_major="${normalize_version_value%%.*}"
  normalize_version_rest="${normalize_version_value#*.}"
  normalize_version_minor="${normalize_version_rest%%.*}"
  normalize_version_patch="${normalize_version_rest#*.}"
  for normalize_version_part in \
    "${normalize_version_major}" "${normalize_version_minor}" "${normalize_version_patch}"; do
    case "${normalize_version_part}" in
      '' | *[!0-9]* | 0?*) return 1 ;;
    esac
  done
  printf '%s\n' "${normalize_version_value}"
}

# Succeeds when normalized version $1 is at or above normalized version $2.
version_at_least() {
  version_at_least_a="$1"
  version_at_least_b="$2"
  for _ in 1 2 3; do
    version_at_least_x="${version_at_least_a%%.*}"
    version_at_least_y="${version_at_least_b%%.*}"
    if [ "${version_at_least_x}" -gt "${version_at_least_y}" ]; then return 0; fi
    if [ "${version_at_least_x}" -lt "${version_at_least_y}" ]; then return 1; fi
    version_at_least_a="${version_at_least_a#*.}"
    version_at_least_b="${version_at_least_b#*.}"
  done
  return 0
}

# Runs curl over HTTPS only on every hop, treating HTTP errors as failures. --retry 3 handles transient errors.
fetch() {
  curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --retry 3 "$@"
}

# Validates VERSION and INSTALLHOOKS before any platform changes or network requests. Sets ${version} for explicit
# releases and leaves it empty for "latest".
validate_options() {
  if [ "${VERSION}" != "latest" ]; then
    if ! version="$(normalize_version "${VERSION}")"; then
      fail "option version is \"${VERSION}\";" \
        "use \"latest\" or MAJOR.MINOR.PATCH of decimal numbers without leading zeros" \
        "(optional leading \"v\", ${MIN_VERSION} or later)"
    fi
    if ! version_at_least "${version}" "${MIN_VERSION}"; then
      fail "option version is ${version}, below the minimum ${MIN_VERSION}; set version to ${MIN_VERSION} or later"
    fi
  fi

  case "${INSTALLHOOKS}" in
    auto | on | off) ;;
    *) fail "option installHooks is \"${INSTALLHOOKS}\"; use \"auto\", \"on\", or \"off\"" ;;
  esac
}

# Fails unless architecture is x86_64/aarch64 and /etc/os-release identifies a supported distribution family.
# Runs before VERSION becomes readonly: /etc/os-release assigns it too.
detect_platform() {
  detect_platform_machine="$(uname -m)"
  case "${detect_platform_machine}" in
    x86_64) arch=x86_64 ;;
    aarch64) arch=arm64 ;;
    *) fail "unsupported architecture \"${detect_platform_machine}\"; use an x86_64 or aarch64 machine" ;;
  esac

  [ -f /etc/os-release ] \
    || fail "/etc/os-release is missing, so the distribution cannot be identified; use an image of ${FAMILIES}"
  # Read in subshells: os-release assigns VERSION, which would overwrite the option.
  # shellcheck source=/dev/null
  detect_platform_id="$(. /etc/os-release && printf '%s\n' "${ID:-}")"
  # shellcheck source=/dev/null
  detect_platform_id_like="$(. /etc/os-release && printf '%s\n' "${ID_LIKE:-}")"

  set -f
  for detect_platform_family in ${detect_platform_id} ${detect_platform_id_like}; do
    case "${detect_platform_family}" in
      debian | ubuntu)
        pm=apt-get
        break
        ;;
      fedora)
        pm=dnf
        break
        ;;
      alpine)
        pm=apk
        break
        ;;
    esac
  done
  set +f
  [ -n "${pm}" ] \
    || fail "unsupported distribution \"${detect_platform_id}\" (ID_LIKE \"${detect_platform_id_like}\");" \
      "use an image of ${FAMILIES}"
}

# Fails before any download or package install when a managed target path exists as a symlink or non-regular file.
check_targets() {
  for check_targets_path in "${TARGET}" "${BASH_COMPLETION}" "${ZSH_COMPLETION}" "${FISH_COMPLETION}" \
    "${PREPARE_TARGET}" "${CONFIG_FILE}"; do
    if [ -e "${check_targets_path}" ] || [ -L "${check_targets_path}" ]; then
      if [ ! -f "${check_targets_path}" ] || [ -L "${check_targets_path}" ]; then
        fail "${check_targets_path} exists and is not a regular file; remove it and retry"
      fi
    fi
  done
  if [ -e "${SHARE_DIR}" ] || [ -L "${SHARE_DIR}" ]; then
    if [ ! -d "${SHARE_DIR}" ] || [ -L "${SHARE_DIR}" ]; then
      fail "${SHARE_DIR} exists and is not a directory; remove it and retry"
    fi
  fi
}

# Installs only missing prerequisites from configured repositories and cleans package caches. Runs no package manager
# when all prerequisites are already present.
install_prerequisites() {
  set --
  if ! command -v curl >/dev/null 2>&1; then set -- "$@" curl; fi
  if ! command -v gzip >/dev/null 2>&1; then set -- "$@" gzip; fi
  if ! command -v sha256sum >/dev/null 2>&1; then set -- "$@" coreutils; fi
  if ! command -v git >/dev/null 2>&1; then set -- "$@" git; fi
  case "${pm}" in
    apt-get)
      if command -v dpkg-query >/dev/null 2>&1 \
        && install_prerequisites_status="$(
          dpkg-query --show --showformat '${Status}' ca-certificates 2>/dev/null
        )"; then
        case "${install_prerequisites_status}" in
          *'install ok installed'*) ;;
          *) set -- "$@" ca-certificates ;;
        esac
      else
        set -- "$@" ca-certificates
      fi
      ;;
    dnf)
      if ! command -v rpm >/dev/null 2>&1 || ! rpm --query ca-certificates >/dev/null 2>&1; then
        set -- "$@" ca-certificates
      fi
      ;;
    apk)
      if ! command -v apk >/dev/null 2>&1 || ! apk info --installed ca-certificates >/dev/null 2>&1; then
        set -- "$@" ca-certificates
      fi
      ;;
  esac
  if [ "$#" -eq 0 ]; then return 0; fi

  command -v "${pm}" >/dev/null 2>&1 \
    || fail "missing prerequisites ($*), and family package manager ${pm} is missing; use an image that has ${pm}"

  log "installing missing prerequisites with ${pm}: $*"
  case "${pm}" in
    apt-get)
      DEBIAN_FRONTEND=noninteractive apt-get update \
        || fail "apt-get update failed; check the image's package repositories and network access"
      DEBIAN_FRONTEND=noninteractive apt-get install --yes --no-install-recommends "$@" \
        || fail "apt-get install failed; check the image's package repositories and network access"
      rm -rf "${APT_LISTS_DIR:?}"/*
      ;;
    dnf)
      dnf install --assumeyes "$@" \
        || fail "dnf install failed; check the image's package repositories and network access"
      dnf clean all
      ;;
    apk)
      apk add --no-cache "$@" \
        || fail "apk add failed; check the image's package repositories and network access"
      ;;
  esac
}

# Resolves ${version} from the HTTPS redirect of ${LATEST_URL} without following the redirect.
resolve_latest() {
  resolve_latest_location="$(fetch --head --output /dev/null --write-out '%{redirect_url}' "${LATEST_URL}")" \
    || fail "cannot read ${LATEST_URL}; check network access to github.com, or set version to a release"
  [ -n "${resolve_latest_location}" ] \
    || fail "${LATEST_URL} did not redirect to a release; set version to a release"
  log "read the latest release from ${LATEST_URL}: ${resolve_latest_location}"
  resolve_latest_clean="${resolve_latest_location%%[?#]*}"
  resolve_latest_clean="${resolve_latest_clean%/}"
  case "${resolve_latest_clean}" in
    "${TAG_PREFIX}"*) ;;
    *)
      fail "unexpected redirect from ${LATEST_URL}: got \"${resolve_latest_location}\"," \
        "expected under ${TAG_PREFIX}; set version to a release"
      ;;
  esac
  resolve_latest_tag="${resolve_latest_clean#"${TAG_PREFIX}"}"
  case "${resolve_latest_tag}" in
    v*) ;;
    *)
      fail "unexpected redirect tag from ${LATEST_URL}: got \"${resolve_latest_tag}\"," \
        "expected vMAJOR.MINOR.PATCH; set version to a release"
      ;;
  esac
  if ! version="$(normalize_version "${resolve_latest_tag}")"; then
    fail "unexpected redirect tag from ${LATEST_URL}: got \"${resolve_latest_tag}\"," \
      "expected vMAJOR.MINOR.PATCH of decimal numbers without leading zeros; set version to a release"
  fi
  if ! version_at_least "${version}" "${MIN_VERSION}"; then
    fail "latest release from ${LATEST_URL} is \"${resolve_latest_tag}\"," \
      "below minimum ${MIN_VERSION}; set version to a release"
  fi
}

# Sets ${installed} to "true" when ${TARGET} already reports ${version} via isolated HOME.
check_installed() {
  if [ -f "${TARGET}" ] && [ ! -L "${TARGET}" ] && [ -x "${TARGET}" ]; then
    mkdir -p "${work}/home"
    chmod 0700 "${work}/home"
    if check_installed_out="$(HOME="${work}/home" "${TARGET}" version 2>/dev/null)"; then
      if [ "${check_installed_out}" = "${version}" ]; then
        installed="true"
        log "lefthook ${version} is already installed at ${TARGET}; keeping existing binary"
      fi
    fi
  fi
}

# Creates parent directories with mode 0755 under umask 022 and prints a new mktemp path next to target $1.
new_staged_file() {
  mkdir -p "${1%/*}"
  mktemp "${1%/*}/${STAGING_NAME}"
}

# Downloads lefthook_checksums.txt and the gzipped binary, verifies the unique SHA-256 entry, decompresses, and
# stages ${TARGET} after confirming the binary reports ${version}.
download_and_verify() {
  download_and_verify_asset="lefthook_${version}_Linux_${arch}.gz"
  download_and_verify_url="${RELEASES}/download/v${version}"

  download_and_verify_final="$(fetch --location --output "${work}/${CHECKSUMS}" --write-out '%{url_effective}' \
    "${download_and_verify_url}/${CHECKSUMS}")" \
    || fail "verification failed: cannot download ${download_and_verify_url}/${CHECKSUMS};" \
      "check that release v${version} exists and github.com is reachable"
  log "downloaded ${download_and_verify_url}/${CHECKSUMS} (final URL: ${download_and_verify_final%%\?*})"

  awk -v name="${download_and_verify_asset}" \
    'NF == 2 && $2 == name { print }' "${work}/${CHECKSUMS}" >"${work}/archive.raw.sha256"
  download_and_verify_entries="$(awk 'END { print NR }' "${work}/archive.raw.sha256")"
  [ "${download_and_verify_entries}" != "0" ] \
    || fail "verification failed: ${CHECKSUMS} of release v${version} lists no entry for ${download_and_verify_asset}"
  [ "${download_and_verify_entries}" = "1" ] \
    || fail "verification failed: ${CHECKSUMS} of release v${version} lists ${download_and_verify_entries}" \
      "entries for ${download_and_verify_asset}, expected exactly one"

  awk -v name="${download_and_verify_asset}" \
    'NF == 2 && length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/ && $2 == name {
      print tolower($1) "  " name
    }' "${work}/archive.raw.sha256" >"${work}/archive.sha256"
  download_and_verify_valid="$(awk 'END { print NR }' "${work}/archive.sha256")"
  [ "${download_and_verify_valid}" = "1" ] \
    || fail "verification failed: ${CHECKSUMS} entry for ${download_and_verify_asset} is not a 64-hex SHA-256 digest"

  download_and_verify_final="$(fetch --location --output "${work}/${download_and_verify_asset}" \
    --write-out '%{url_effective}' "${download_and_verify_url}/${download_and_verify_asset}")" \
    || fail "cannot download ${download_and_verify_url}/${download_and_verify_asset};" \
      "check that release v${version} publishes ${download_and_verify_asset}"
  log "downloaded ${download_and_verify_url}/${download_and_verify_asset}" \
    "(final URL: ${download_and_verify_final%%\?*})"

  # Short option: BusyBox sha256sum has no long ones.
  (cd "${work}" && sha256sum -c archive.sha256) \
    || fail "verification failed: ${download_and_verify_asset} does not match ${CHECKSUMS} of release v${version}"

  gzip -dc "${work}/${download_and_verify_asset}" >"${work}/lefthook" \
    || fail "cannot decompress ${download_and_verify_asset}; set version to another release"
  [ -s "${work}/lefthook" ] \
    || fail "decompressed binary from ${download_and_verify_asset} is empty; set version to another release"

  staged="$(new_staged_file "${TARGET}")"
  cp "${work}/lefthook" "${staged}"
  chmod 0755 "${staged}"
  mkdir -p "${work}/home"
  chmod 0700 "${work}/home"
  if ! download_and_verify_out="$(HOME="${work}/home" "${staged}" version 2>/dev/null)" \
    || [ "${download_and_verify_out}" != "${version}" ]; then
    fail "verification failed: downloaded binary does not run or report version ${version}"
  fi
}

# Stages bash, zsh, and fish completion files generated offline by binary $1 using isolated HOME.
stage_completions() {
  mkdir -p "${work}/home"
  chmod 0700 "${work}/home"
  staged_bash="$(new_staged_file "${BASH_COMPLETION}")"
  HOME="${work}/home" "$1" completion bash >"${staged_bash}" || fail "lefthook completion bash failed"
  staged_zsh="$(new_staged_file "${ZSH_COMPLETION}")"
  HOME="${work}/home" "$1" completion zsh >"${staged_zsh}" || fail "lefthook completion zsh failed"
  staged_fish="$(new_staged_file "${FISH_COMPLETION}")"
  HOME="${work}/home" "$1" completion fish >"${staged_fish}" || fail "lefthook completion fish failed"
  chmod 0644 "${staged_bash}" "${staged_zsh}" "${staged_fish}"
}

# Stages the postCreateCommand hook script and build-time installHooks config file.
stage_runtime_files() {
  mkdir -p "${SHARE_DIR}"
  staged_prepare="$(new_staged_file "${PREPARE_TARGET}")"
  cp "${script_dir}/scripts/prepare.sh" "${staged_prepare}"
  chmod 0755 "${staged_prepare}"

  staged_config="$(new_staged_file "${CONFIG_FILE}")"
  printf 'installHooks=%s\n' "${INSTALLHOOKS}" >"${staged_config}"
  chmod 0644 "${staged_config}"
}

# Atomically moves every staged file into place so any earlier failure leaves existing files untouched.
activate() {
  if [ -n "${staged}" ]; then
    mv -f "${staged}" "${TARGET}"
    staged=""
    log "installed lefthook ${version} to ${TARGET}"
  fi
  mv -f "${staged_bash}" "${BASH_COMPLETION}"
  staged_bash=""
  mv -f "${staged_zsh}" "${ZSH_COMPLETION}"
  staged_zsh=""
  mv -f "${staged_fish}" "${FISH_COMPLETION}"
  staged_fish=""
  mv -f "${staged_prepare}" "${PREPARE_TARGET}"
  staged_prepare=""
  mv -f "${staged_config}" "${CONFIG_FILE}"
  staged_config=""
  log "installed completions and runtime files under ${SHARE_DIR}"
}

main() {
  case "$0" in
    */*) script_dir="$(cd -P -- "${0%/*}" && pwd)" ;;
    *) script_dir="$(pwd)" ;;
  esac

  validate_options
  detect_platform
  readonly VERSION INSTALLHOOKS

  trap cleanup EXIT
  # dash does not run the EXIT trap when a signal ends the script; exiting from the signal's trap runs it, with the
  # status a shell reports for that signal.
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  umask 022

  check_targets
  install_prerequisites
  work="$(mktemp -d "${TMPDIR:-/tmp}/lefthook-feature.XXXXXX")"
  if [ "${VERSION}" = "latest" ]; then resolve_latest; fi
  check_installed
  if [ "${installed}" = "true" ]; then
    stage_completions "${TARGET}"
  else
    download_and_verify
    stage_completions "${staged}"
  fi
  stage_runtime_files
  activate
}

main "$@"
