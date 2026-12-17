#!/bin/sh
# Installs the k3d CLI from its GitHub release binary, verified against the release's checksums.txt, to
# /usr/local/bin/k3d, writes bash/zsh/fish completions, and installs /usr/local/bin/k3d-reset alongside the
# runtime cluster scripts and configuration under /usr/local/share/k3d-feature. Installs no container engine or
# Kubernetes client tools. Runs as root at image build time; options arrive as environment variables:
#   version: VERSION
#   clusterMode: CLUSTERMODE
#   clusterName: CLUSTERNAME
#   k3sImage: K3SIMAGE
#   servers: SERVERS
#   agents: AGENTS
#   disableComponents: DISABLECOMPONENTS
#   ports: PORTS
#   localRegistry: LOCALREGISTRY
#   doodNetworking: DOODNETWORKING
# POSIX sh, because Alpine images ship no bash.
set -eu

readonly MIN_VERSION="5.5.0"
readonly RELEASES="https://github.com/k3d-io/k3d/releases"
readonly LATEST_URL="${RELEASES}/latest"
readonly CHECKSUMS="checksums.txt"
readonly TARGET="/usr/local/bin/k3d"
readonly RESET_TARGET="/usr/local/bin/k3d-reset"
readonly SHARE_DIR="/usr/local/share/k3d-feature"
readonly CONFIG_FILE="/usr/local/share/k3d-feature/config"
readonly LIB_TARGET="/usr/local/share/k3d-feature/lib.sh"
readonly START_TARGET="/usr/local/share/k3d-feature/start.sh"
readonly BASH_COMPLETION="/usr/local/share/bash-completion/completions/k3d"
readonly ZSH_COMPLETION="/usr/local/share/zsh/site-functions/_k3d"
readonly FISH_COMPLETION="/usr/share/fish/vendor_completions.d/k3d.fish"
readonly STATE_DIR="/var/lib/k3d"
readonly STAGING_NAME=".k3d-feature.XXXXXX"
readonly APT_LISTS_DIR="/var/lib/apt/lists"
readonly FAMILIES="the Debian, Ubuntu, Fedora, or Alpine family"
readonly DISABLE_ALLOWLIST="coredns, servicelb, traefik, local-storage, metrics-server, runtimes, gateway-api-crd"
readonly NEWLINE="
"

VERSION="${VERSION-latest}"
CLUSTERMODE="${CLUSTERMODE-auto}"
CLUSTERNAME="${CLUSTERNAME-}"
K3SIMAGE="${K3SIMAGE-}"
SERVERS="${SERVERS-1}"
AGENTS="${AGENTS-0}"
DISABLECOMPONENTS="${DISABLECOMPONENTS-}"
PORTS="${PORTS-}"
LOCALREGISTRY="${LOCALREGISTRY-false}"
DOODNETWORKING="${DOODNETWORKING-auto}"

version=""
arch=""
pm=""
work=""
staged=""
staged_reset=""
staged_lib=""
staged_start=""
staged_config=""
staged_bash=""
staged_zsh=""
staged_fish=""
installed="false"
script_dir=""

log() {
  printf 'k3d: %s\n' "$*"
}

fail() {
  printf 'k3d: error: %s\n' "$*" >&2
  exit 1
}

# Removes all staged files and the work directory on every exit, success or failure.
cleanup() {
  for cleanup_path in "${staged}" "${staged_reset}" "${staged_lib}" "${staged_start}" "${staged_config}" \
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

# Succeeds when $1 is a decimal port integer in 1..65535 without leading zeros.
is_valid_port_number() {
  case "$1" in
    '' | 0* | *[!0-9]*) return 1 ;;
  esac
  [ "${#1}" -le 5 ] || return 1
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

# Succeeds when $1 is a single port or an ascending port range start-end in 1..65535.
is_valid_port_or_range() {
  case "$1" in
    *-*)
      is_valid_port_or_range_start="${1%%-*}"
      is_valid_port_or_range_end="${1#*-}"
      case "${is_valid_port_or_range_end}" in
        *-*) return 1 ;;
      esac
      is_valid_port_number "${is_valid_port_or_range_start}" \
        && is_valid_port_number "${is_valid_port_or_range_end}" \
        && [ "${is_valid_port_or_range_start}" -le "${is_valid_port_or_range_end}" ]
      ;;
    *)
      is_valid_port_number "$1"
      ;;
  esac
}

# Succeeds when $1 is a valid k3d node filter after @ (loadbalancer, all, server, agent, or indexed variants).
is_valid_node_filter() {
  case "$1" in
    loadbalancer | all | server | agent | 'server:*' | 'agent:*') return 0 ;;
    server:* | agent:*)
      is_valid_node_filter_idx="${1#*:}"
      case "${is_valid_node_filter_idx}" in
        *-*)
          is_valid_node_filter_a="${is_valid_node_filter_idx%%-*}"
          is_valid_node_filter_b="${is_valid_node_filter_idx#*-}"
          case "${is_valid_node_filter_a}" in '' | *[!0-9]* | 0?*) return 1 ;; esac
          case "${is_valid_node_filter_b}" in '' | *[!0-9]* | 0?*) return 1 ;; esac
          [ "${is_valid_node_filter_a}" -le "${is_valid_node_filter_b}" ]
          ;;
        '' | *[!0-9]* | 0?*) return 1 ;;
        *) return 0 ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

# Succeeds when $1 is one valid k3d port mapping [HOST:][HOSTPORT:]CONTAINERPORT[/PROTOCOL][@NODEFILTER].
is_valid_port_spec() {
  is_valid_port_spec_rest="$1"
  case "${is_valid_port_spec_rest}" in
    '' | -*) return 1 ;;
    *@*)
      is_valid_port_spec_filter="${is_valid_port_spec_rest#*@}"
      is_valid_port_spec_rest="${is_valid_port_spec_rest%%@*}"
      case "${is_valid_port_spec_filter}" in
        *@*) return 1 ;;
      esac
      is_valid_node_filter "${is_valid_port_spec_filter}" || return 1
      ;;
  esac
  case "${is_valid_port_spec_rest}" in
    */*)
      is_valid_port_spec_proto="${is_valid_port_spec_rest#*/}"
      is_valid_port_spec_rest="${is_valid_port_spec_rest%%/*}"
      case "${is_valid_port_spec_proto}" in
        tcp | udp | sctp) ;;
        *) return 1 ;;
      esac
      ;;
  esac
  case "${is_valid_port_spec_rest}" in
    *:*:*:*) return 1 ;;
    *:*:*)
      is_valid_port_spec_host="${is_valid_port_spec_rest%%:*}"
      is_valid_port_spec_after_host="${is_valid_port_spec_rest#*:}"
      is_valid_port_spec_hport="${is_valid_port_spec_after_host%%:*}"
      is_valid_port_spec_cport="${is_valid_port_spec_after_host#*:}"
      case "${is_valid_port_spec_host}" in
        '' | *[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-]*) return 1 ;;
      esac
      is_valid_port_or_range "${is_valid_port_spec_hport}" || return 1
      is_valid_port_or_range "${is_valid_port_spec_cport}" || return 1
      ;;
    *:*)
      is_valid_port_spec_hport="${is_valid_port_spec_rest%%:*}"
      is_valid_port_spec_cport="${is_valid_port_spec_rest#*:}"
      is_valid_port_or_range "${is_valid_port_spec_hport}" || return 1
      is_valid_port_or_range "${is_valid_port_spec_cport}" || return 1
      ;;
    *)
      is_valid_port_or_range "${is_valid_port_spec_rest}" || return 1
      ;;
  esac
}

# Validates all 10 option values before touching the network, packages, or filesystem. Sets ${version} when an
# explicit release is requested, leaving it empty for "latest".
validate_options() {
  if [ "${VERSION}" != "latest" ]; then
    if ! version="$(normalize_version "${VERSION}")"; then
      fail "option version is \"${VERSION}\";" \
        "use \"latest\" or a release version MAJOR.MINOR.PATCH such as 5.9.0, with or without a leading \"v\""
    fi
    if ! version_at_least "${version}" "${MIN_VERSION}"; then
      fail "option version is ${version}, below the minimum ${MIN_VERSION}; set version to ${MIN_VERSION} or later"
    fi
  fi

  case "${CLUSTERMODE}" in
    auto | on | off) ;;
    *) fail "option clusterMode is \"${CLUSTERMODE}\"; use \"auto\", \"on\", or \"off\"" ;;
  esac

  if [ -n "${CLUSTERNAME}" ]; then
    if [ "${#CLUSTERNAME}" -gt 32 ]; then
      fail "option clusterName is \"${CLUSTERNAME}\", which exceeds 32 characters;" \
        "use a lowercase DNS-1123 label up to 32 characters"
    fi
    case "${CLUSTERNAME}" in
      *[!abcdefghijklmnopqrstuvwxyz0123456789-]* | -* | *-)
        fail "option clusterName is \"${CLUSTERNAME}\";" \
          "use a lowercase DNS-1123 label (a-z, 0-9, '-', starting and ending with a-z or 0-9)"
        ;;
    esac
  fi

  if [ -n "${K3SIMAGE}" ]; then
    case "${K3SIMAGE}" in
      -* | /* | */ | :* | *: | @* | *@ | *//* | *::* | *@@* | \
        *[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._/:@-]*)
        fail "option k3sImage is \"${K3SIMAGE}\"; use a valid OCI image reference without whitespace or control chars"
        ;;
    esac
  fi

  case "${SERVERS}" in
    '' | 0* | *[!0-9]*)
      fail "option servers is \"${SERVERS}\"; use a positive decimal integer (>= 1)"
      ;;
  esac

  case "${AGENTS}" in
    0) ;;
    '' | 0* | *[!0-9]*)
      fail "option agents is \"${AGENTS}\"; use a non-negative decimal integer (>= 0)"
      ;;
  esac

  if [ -n "${DISABLECOMPONENTS}" ]; then
    case ",${DISABLECOMPONENTS}," in
      *,,*)
        fail "option disableComponents contains an empty item in \"${DISABLECOMPONENTS}\";" \
          "allowed values: ${DISABLE_ALLOWLIST}"
        ;;
    esac
    case "${DISABLECOMPONENTS}" in
      *[!abcdefghijklmnopqrstuvwxyz,-]*)
        fail "option disableComponents contains invalid characters in \"${DISABLECOMPONENTS}\";" \
          "allowed values: ${DISABLE_ALLOWLIST}"
        ;;
    esac
    validate_options_seen=""
    validate_options_old_ifs="${IFS}"
    IFS=','
    set -f
    for validate_options_item in ${DISABLECOMPONENTS}; do
      case "${validate_options_item}" in
        coredns | servicelb | traefik | local-storage | metrics-server | runtimes | gateway-api-crd) ;;
        *)
          set +f
          IFS="${validate_options_old_ifs}"
          fail "option disableComponents has unsupported item \"${validate_options_item}\";" \
            "allowed values: ${DISABLE_ALLOWLIST}"
          ;;
      esac
      case ",${validate_options_seen}," in
        *,"${validate_options_item}",*)
          set +f
          IFS="${validate_options_old_ifs}"
          fail "option disableComponents repeats \"${validate_options_item}\";" \
            "allowed values: ${DISABLE_ALLOWLIST}"
          ;;
      esac
      validate_options_seen="${validate_options_seen:+${validate_options_seen},}${validate_options_item}"
    done
    set +f
    IFS="${validate_options_old_ifs}"
  fi

  if [ -n "${PORTS}" ]; then
    case ",${PORTS}," in
      *,,*)
        fail "option ports contains an empty item in \"${PORTS}\"; use comma-separated k3d port specs"
        ;;
    esac
    case "${PORTS}" in
      *[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.:/@,*-]*)
        fail "option ports contains whitespace or unsupported characters in \"${PORTS}\""
        ;;
    esac
    validate_options_old_ifs="${IFS}"
    IFS=','
    set -f
    for validate_options_port in ${PORTS}; do
      if ! is_valid_port_spec "${validate_options_port}"; then
        set +f
        IFS="${validate_options_old_ifs}"
        fail "option ports has invalid mapping \"${validate_options_port}\";" \
          "use [HOST:][HOSTPORT:]CONTAINERPORT[/PROTOCOL][@NODEFILTER]"
      fi
    done
    set +f
    IFS="${validate_options_old_ifs}"
  fi

  case "${LOCALREGISTRY}" in
    true | false) ;;
    *) fail "option localRegistry is \"${LOCALREGISTRY}\"; use true or false" ;;
  esac

  case "${DOODNETWORKING}" in
    auto | network | host-gateway) ;;
    *) fail "option doodNetworking is \"${DOODNETWORKING}\"; use \"auto\", \"network\", or \"host-gateway\"" ;;
  esac
}

# Runs curl over HTTPS only on every hop, treating HTTP errors as failures. --retry 3 handles transient errors.
fetch() {
  curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --retry 3 "$@"
}

# Fails unless the architecture is x86_64/aarch64 and the distribution has a supported package manager. Runs before
# VERSION becomes readonly because /etc/os-release also assigns VERSION.
detect_platform() {
  detect_platform_machine="$(uname -m)"
  case "${detect_platform_machine}" in
    x86_64) arch=amd64 ;;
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
  command -v "${pm}" >/dev/null 2>&1 \
    || fail "distribution \"${detect_platform_id}\" is in a supported family," \
      "but its package manager ${pm} is missing; use an image that has ${pm}"
}

# Fails before any download or package install when an installed target path exists as a symlink or non-regular file.
check_targets() {
  for check_targets_path in "${TARGET}" "${RESET_TARGET}" "${CONFIG_FILE}" "${LIB_TARGET}" "${START_TARGET}" \
    "${BASH_COMPLETION}" "${ZSH_COMPLETION}" "${FISH_COMPLETION}"; do
    if [ -e "${check_targets_path}" ] || [ -L "${check_targets_path}" ]; then
      if [ ! -f "${check_targets_path}" ] || [ -L "${check_targets_path}" ]; then
        fail "${check_targets_path} exists and is not a regular file; remove it and retry"
      fi
    fi
  done
  for check_targets_dir in "${SHARE_DIR}" "${STATE_DIR}"; do
    if [ -e "${check_targets_dir}" ] || [ -L "${check_targets_dir}" ]; then
      if [ ! -d "${check_targets_dir}" ] || [ -L "${check_targets_dir}" ]; then
        fail "${check_targets_dir} exists and is not a directory; remove it and retry"
      fi
    fi
  done
}

# Installs curl and ca-certificates when missing from the image's configured repositories and cleans package caches.
install_prerequisites() {
  set --
  if ! command -v curl >/dev/null 2>&1; then set -- "$@" curl; fi
  case "${pm}" in
    apt-get)
      if ! install_prerequisites_status="$(
        dpkg-query --show --showformat '${Status}' ca-certificates 2>/dev/null
      )"; then
        install_prerequisites_status=""
      fi
      case "${install_prerequisites_status}" in
        *'install ok installed'*) ;;
        *) set -- "$@" ca-certificates ;;
      esac
      ;;
    dnf)
      if ! rpm --query ca-certificates >/dev/null 2>&1; then set -- "$@" ca-certificates; fi
      ;;
    apk)
      if ! apk info --installed ca-certificates >/dev/null 2>&1; then set -- "$@" ca-certificates; fi
      ;;
  esac
  if [ "$#" -eq 0 ]; then return 0; fi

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
  resolve_latest_tag="${resolve_latest_location%%[?#]*}"
  resolve_latest_tag="${resolve_latest_tag%/}"
  resolve_latest_tag="${resolve_latest_tag##*/}"
  if ! version="$(normalize_version "${resolve_latest_tag}")"; then
    fail "the latest release tag is \"${resolve_latest_tag}\", not MAJOR.MINOR.PATCH; set version to a release"
  fi
  if ! version_at_least "${version}" "${MIN_VERSION}"; then
    fail "the latest release tag is \"${resolve_latest_tag}\", below minimum ${MIN_VERSION}; set version to a release"
  fi
}

# Sets ${installed} to "true" when ${TARGET} already reports "k3d version v${version}".
check_installed() {
  if [ -f "${TARGET}" ] && [ ! -L "${TARGET}" ] && [ -x "${TARGET}" ]; then
    if check_installed_out="$("${TARGET}" --version 2>/dev/null)"; then
      check_installed_line="${check_installed_out%%"${NEWLINE}"*}"
      if [ "${check_installed_line}" = "k3d version v${version}" ]; then
        installed="true"
        log "k3d v${version} is already installed at ${TARGET}; keeping existing binary"
      fi
    fi
  fi
}

# Creates parent directories with mode 0755 under umask 022 and prints a new mktemp path next to target $1.
new_staged_file() {
  mkdir -p "${1%/*}"
  mktemp "${1%/*}/${STAGING_NAME}"
}

# Downloads checksums.txt and k3d-linux-${arch}, verifies the unique SHA-256 match, and stages ${TARGET}.
download_and_verify() {
  download_and_verify_asset="k3d-linux-${arch}"
  download_and_verify_url="${RELEASES}/download/v${version}"

  download_and_verify_final="$(fetch --location --output "${work}/${CHECKSUMS}" --write-out '%{url_effective}' \
    "${download_and_verify_url}/${CHECKSUMS}")" \
    || fail "cannot download ${download_and_verify_url}/${CHECKSUMS};" \
      "check that release v${version} exists and github.com is reachable"
  log "downloaded ${download_and_verify_url}/${CHECKSUMS} (final URL: ${download_and_verify_final%%\?*})"

  awk -v name="${download_and_verify_asset}" \
    'NF == 2 && length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/ && ($2 == name || $2 == "_dist/" name) {
      print tolower($1) "  " name
    }' "${work}/${CHECKSUMS}" >"${work}/binary.sha256"
  download_and_verify_entries="$(awk 'END { print NR }' "${work}/binary.sha256")"
  [ "${download_and_verify_entries}" != "0" ] \
    || fail "verification failed: ${CHECKSUMS} of release v${version} lists no entry for ${download_and_verify_asset}"
  [ "${download_and_verify_entries}" = "1" ] \
    || fail "verification failed: ${CHECKSUMS} of release v${version} lists ${download_and_verify_entries}" \
      "entries for ${download_and_verify_asset}, expected exactly one"

  download_and_verify_final="$(fetch --location --output "${work}/${download_and_verify_asset}" \
    --write-out '%{url_effective}' "${download_and_verify_url}/${download_and_verify_asset}")" \
    || fail "cannot download ${download_and_verify_url}/${download_and_verify_asset};" \
      "check that release v${version} publishes linux/${arch}"
  log "downloaded ${download_and_verify_url}/${download_and_verify_asset}" \
    "(final URL: ${download_and_verify_final%%\?*})"

  # Short option: BusyBox sha256sum has no long ones.
  (cd "${work}" && sha256sum -c binary.sha256) \
    || fail "verification failed: ${download_and_verify_asset} does not match ${CHECKSUMS} of release v${version}"

  staged="$(new_staged_file "${TARGET}")"
  cp "${work}/${download_and_verify_asset}" "${staged}"
  chmod 0755 "${staged}"
  if ! download_and_verify_out="$("${staged}" --version 2>/dev/null)" \
    || [ "${download_and_verify_out%%"${NEWLINE}"*}" != "k3d version v${version}" ]; then
    fail "verification failed: downloaded binary does not run or report k3d version v${version}"
  fi
}

# Stages bash, zsh, and fish completion files generated by binary $1.
stage_completions() {
  staged_bash="$(new_staged_file "${BASH_COMPLETION}")"
  "$1" completion bash >"${staged_bash}" || fail "k3d completion bash failed"
  staged_zsh="$(new_staged_file "${ZSH_COMPLETION}")"
  "$1" completion zsh >"${staged_zsh}" || fail "k3d completion zsh failed"
  staged_fish="$(new_staged_file "${FISH_COMPLETION}")"
  "$1" completion fish >"${staged_fish}" || fail "k3d completion fish failed"
  chmod 0644 "${staged_bash}" "${staged_zsh}" "${staged_fish}"
}

# Stages the runtime library, start hook, k3d-reset helper, and build-time option config file.
stage_runtime_files() {
  mkdir -p "${SHARE_DIR}" "${STATE_DIR}"
  staged_lib="$(new_staged_file "${LIB_TARGET}")"
  cp "${script_dir}/scripts/lib.sh" "${staged_lib}"
  chmod 0644 "${staged_lib}"

  staged_start="$(new_staged_file "${START_TARGET}")"
  cp "${script_dir}/scripts/start.sh" "${staged_start}"
  chmod 0755 "${staged_start}"

  staged_reset="$(new_staged_file "${RESET_TARGET}")"
  cp "${script_dir}/scripts/k3d-reset.sh" "${staged_reset}"
  chmod 0755 "${staged_reset}"

  staged_config="$(new_staged_file "${CONFIG_FILE}")"
  cat >"${staged_config}" <<EOF
clusterMode=${CLUSTERMODE}
clusterName=${CLUSTERNAME}
k3sImage=${K3SIMAGE}
servers=${SERVERS}
agents=${AGENTS}
disableComponents=${DISABLECOMPONENTS}
ports=${PORTS}
localRegistry=${LOCALREGISTRY}
doodNetworking=${DOODNETWORKING}
EOF
  chmod 0644 "${staged_config}"
}

# Atomically moves every staged file into place so any earlier failure leaves existing files untouched.
activate() {
  if [ -n "${staged}" ]; then
    mv -f "${staged}" "${TARGET}"
    staged=""
    log "installed k3d v${version} to ${TARGET}"
  fi
  mv -f "${staged_bash}" "${BASH_COMPLETION}"
  staged_bash=""
  mv -f "${staged_zsh}" "${ZSH_COMPLETION}"
  staged_zsh=""
  mv -f "${staged_fish}" "${FISH_COMPLETION}"
  staged_fish=""
  mv -f "${staged_lib}" "${LIB_TARGET}"
  staged_lib=""
  mv -f "${staged_start}" "${START_TARGET}"
  staged_start=""
  mv -f "${staged_reset}" "${RESET_TARGET}"
  staged_reset=""
  mv -f "${staged_config}" "${CONFIG_FILE}"
  staged_config=""
  log "installed completions, ${RESET_TARGET}, and runtime scripts under ${SHARE_DIR}"
}

main() {
  case "$0" in
    */*) script_dir="$(cd -P -- "${0%/*}" && pwd)" ;;
    *) script_dir="$(pwd)" ;;
  esac

  validate_options
  detect_platform
  readonly VERSION CLUSTERMODE CLUSTERNAME K3SIMAGE SERVERS AGENTS DISABLECOMPONENTS PORTS LOCALREGISTRY \
    DOODNETWORKING

  trap cleanup EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  umask 022

  check_targets
  install_prerequisites
  work="$(mktemp -d "${TMPDIR:-/tmp}/k3d-feature.XXXXXX")"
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
