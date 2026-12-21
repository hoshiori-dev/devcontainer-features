#!/bin/sh
# Installs the just command runner from its checksum-verified GitHub release archive to /usr/local/bin/just, together
# with /usr/local/share/man/man1/just.1 and optional bash, zsh, and fish completions.
# Runs as root at image build time; options arrive as environment variables:
#   version: VERSION
#   installCompletions: INSTALLCOMPLETIONS
# POSIX sh, because Alpine images ship no bash.
set -eu

readonly MIN_VERSION="1.37.0"
readonly RELEASES_URL="https://github.com/casey/just/releases"
readonly LATEST_URL="${RELEASES_URL}/latest"
readonly TARGET="/usr/local/bin/just"
readonly MAN_TARGET="/usr/local/share/man/man1/just.1"
readonly BASH_COMPLETION="/usr/local/share/bash-completion/completions/just"
readonly ZSH_COMPLETION="/usr/local/share/zsh/site-functions/_just"
# fish searches /usr/share/fish/vendor_completions.d rather than /usr/local/share.
readonly FISH_COMPLETION="/usr/share/fish/vendor_completions.d/just.fish"
readonly APT_LISTS_DIR="/var/lib/apt/lists"
readonly FAMILIES="Debian/Ubuntu, Fedora/RHEL, Alpine, openSUSE/SUSE, or Arch Linux"
readonly STAGING_PREFIX=".just-feature"
# A newline, used to check command output with POSIX parameter expansion.
readonly NEWLINE='
'

VERSION="${VERSION-latest}"
INSTALLCOMPLETIONS="${INSTALLCOMPLETIONS-true}"

version=""
arch=""
pm=""
ca_package=""
skip_download="false"
work=""
stage_result=""
staged_bin=""
staged_man=""
staged_bash=""
staged_zsh=""
staged_fish=""

log() {
  printf 'just: %s\n' "$*"
}

fail() {
  printf 'just: error: %s\n' "$*" >&2
  exit 1
}

# Removes temporary files and staged targets on every exit, success or failure. Uses short -f/-rf for BusyBox rm.
cleanup() {
  for cleanup_file in \
    "${stage_result}" "${staged_bin}" "${staged_man}" "${staged_bash}" "${staged_zsh}" "${staged_fish}"; do
    if [ -n "${cleanup_file}" ]; then rm -f "${cleanup_file}"; fi
  done
  if [ -n "${work}" ]; then rm -rf "${work}"; fi
}

# Runs curl over HTTPS only, including redirects, with failing HTTP statuses as errors.
# --retry 3 handles transient network errors.
fetch() {
  curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --retry 3 "$@"
}

# Prints $1 without an optional single leading "v" when it is MAJOR.MINOR.PATCH of decimal numbers without leading
# zeros; otherwise returns 1.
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
      '' | *[!0-9]*) return 1 ;;
      0) ;;
      0*) return 1 ;;
    esac
  done
  printf '%s\n' "${normalize_version_value}"
}

# Succeeds when normalized version $1 is greater than or equal to normalized version $2.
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

# Validates VERSION and INSTALLCOMPLETIONS before running any package manager or network request.
validate_options() {
  case "${INSTALLCOMPLETIONS}" in
    true | false) ;;
    *) fail "option installCompletions is \"${INSTALLCOMPLETIONS}\"; use true or false" ;;
  esac
  if [ "${VERSION}" = "latest" ]; then return 0; fi
  if ! version="$(normalize_version "${VERSION}")"; then
    fail "option version is \"${VERSION}\";" \
      "use \"latest\" or MAJOR.MINOR.PATCH without leading zeros (${MIN_VERSION} or newer, optional leading \"v\")"
  fi
  if ! version_at_least "${version}" "${MIN_VERSION}"; then
    fail "option version is \"${version}\", below the minimum ${MIN_VERSION}; set version to ${MIN_VERSION} or later"
  fi
}

# Verifies CPU architecture and OS family, setting ${arch}, ${pm}, and ${ca_package}.
# Runs before VERSION becomes readonly because /etc/os-release also defines VERSION.
detect_platform() {
  detect_platform_machine="$(uname -m)"
  case "${detect_platform_machine}" in
    x86_64) arch="x86_64" ;;
    aarch64) arch="aarch64" ;;
    *) fail "unsupported architecture \"${detect_platform_machine}\"; use an x86_64 or aarch64 machine" ;;
  esac

  if [ ! -f /etc/os-release ] || [ ! -r /etc/os-release ]; then
    fail "/etc/os-release is missing or unreadable, so distribution cannot be identified; use ${FAMILIES}"
  fi
  # Read in subshells: /etc/os-release defines VERSION, which would overwrite the option.
  # shellcheck source=/dev/null
  detect_platform_id="$(. /etc/os-release && printf '%s\n' "${ID:-}")"
  # shellcheck source=/dev/null
  detect_platform_id_like="$(. /etc/os-release && printf '%s\n' "${ID_LIKE:-}")"

  # ID decides first, then each word of ID_LIKE in order; set -f prevents globbing during word splitting.
  set -f
  for detect_platform_word in ${detect_platform_id} ${detect_platform_id_like}; do
    case "${detect_platform_word}" in
      debian | ubuntu)
        pm="apt-get"
        ca_package="ca-certificates"
        break
        ;;
      fedora | rhel | centos)
        pm="dnf"
        ca_package="ca-certificates"
        break
        ;;
      alpine)
        pm="apk"
        ca_package="ca-certificates"
        break
        ;;
      opensuse* | suse)
        pm="zypper"
        ca_package="ca-certificates-mozilla"
        break
        ;;
      arch)
        pm="pacman"
        ca_package="ca-certificates"
        break
        ;;
    esac
  done
  set +f
  [ -n "${pm}" ] \
    || fail "unsupported distribution \"${detect_platform_id}\" (ID_LIKE \"${detect_platform_id_like}\");" \
      "use ${FAMILIES}"
}

# Fails when any managed target path exists as a directory or non-regular file (excluding a symlink to a regular file),
# or when a target's parent directory exists and is not a directory.
check_targets() {
  for check_targets_file in \
    "${TARGET}" "${MAN_TARGET}" "${BASH_COMPLETION}" "${ZSH_COMPLETION}" "${FISH_COMPLETION}"; do
    if [ -e "${check_targets_file}" ] || [ -L "${check_targets_file}" ]; then
      if [ ! -f "${check_targets_file}" ]; then
        fail "${check_targets_file} exists and is not a regular file; remove it, then install again"
      fi
    fi
    check_targets_dir="${check_targets_file%/*}"
    if { [ -e "${check_targets_dir}" ] || [ -L "${check_targets_dir}" ]; } && [ ! -d "${check_targets_dir}" ]; then
      fail "${check_targets_dir} exists and is not a directory; remove it, then install again"
    fi
  done
}

# Succeeds when a system CA certificate bundle exists and is non-empty.
has_ca_bundle() {
  for has_ca_bundle_path in \
    /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem; do
    if [ -s "${has_ca_bundle_path}" ]; then return 0; fi
  done
  return 1
}

# Installs only missing download and verification prerequisites in one package-manager transaction and cleans caches.
# The missing package names are collected in this function's positional parameters.
install_missing() {
  set --
  if ! command -v curl >/dev/null 2>&1; then set -- "$@" curl; fi
  if ! has_ca_bundle; then set -- "$@" "${ca_package}"; fi
  if ! command -v tar >/dev/null 2>&1; then set -- "$@" tar; fi
  if ! command -v gzip >/dev/null 2>&1; then set -- "$@" gzip; fi
  if ! command -v sha256sum >/dev/null 2>&1; then set -- "$@" coreutils; fi
  if [ "$#" -eq 0 ]; then return 0; fi

  command -v "${pm}" >/dev/null 2>&1 \
    || fail "cannot install missing prerequisites ($*): package manager ${pm} is missing"

  log "installing missing prerequisites with ${pm}: $*"
  case "${pm}" in
    apt-get)
      export DEBIAN_FRONTEND=noninteractive
      if ! apt-get update; then
        rm -rf "${APT_LISTS_DIR:?}"/*
        fail "apt-get update failed while installing prerequisites: $*"
      fi
      if ! apt-get install -y --no-install-recommends "$@"; then
        apt-get clean || true
        rm -rf "${APT_LISTS_DIR:?}"/*
        fail "apt-get install failed for prerequisites: $*"
      fi
      apt-get clean
      rm -rf "${APT_LISTS_DIR:?}"/*
      ;;
    dnf)
      if ! dnf install -y --setopt=install_weak_deps=False "$@"; then
        dnf clean all || true
        fail "dnf install failed for prerequisites: $*"
      fi
      dnf clean all
      ;;
    apk)
      apk add --no-cache "$@" \
        || fail "apk add failed for prerequisites: $*"
      ;;
    zypper)
      if ! zypper --non-interactive install --no-recommends "$@"; then
        zypper --non-interactive clean --all || true
        fail "zypper install failed for prerequisites: $*"
      fi
      zypper --non-interactive clean --all
      ;;
    pacman)
      if ! pacman -Syu --needed --noconfirm "$@"; then
        find /var/cache/pacman/pkg /var/lib/pacman/sync -mindepth 1 -delete || true
        fail "pacman -Syu failed for prerequisites: $*"
      fi
      find /var/cache/pacman/pkg /var/lib/pacman/sync -mindepth 1 -delete
      ;;
  esac

  if ! command -v curl >/dev/null 2>&1 || ! has_ca_bundle \
    || ! command -v tar >/dev/null 2>&1 || ! command -v gzip >/dev/null 2>&1 \
    || ! command -v sha256sum >/dev/null 2>&1; then
    fail "prerequisites still missing after installing $*"
  fi
}

# Runs a just binary in a minimal temporary environment so it never reads or writes under a real HOME directory.
run_just() {
  run_just_bin="$1"
  shift
  env -i PATH="${PATH}" HOME="${work}/home" "${run_just_bin}" "$@"
}

# Prints the version reported by "$1 --version" when $1 is a regular executable reporting "just <version>", or prints
# nothing when absent, symlinked, non-executable, or unreadable.
installed_just_version() {
  if [ ! -f "$1" ] || [ -L "$1" ] || [ ! -x "$1" ]; then
    return 0
  fi
  if ! installed_just_version_out="$(run_just "$1" --version 2>/dev/null)"; then
    return 0
  fi
  case "${installed_just_version_out}" in
    *"${NEWLINE}"*) return 0 ;;
    "just "*) printf '%s\n' "${installed_just_version_out#just }" ;;
  esac
}

# Resolves VERSION="latest" from GitHub's HTTPS HEAD redirect without following redirects.
# Relies on TLS alone (accepted in openspec/specs/just/spec.md, "Resolve the latest just release").
resolve_release() {
  if [ "${VERSION}" != "latest" ]; then
    return 0
  fi
  log "resolving latest just release from ${LATEST_URL}"
  if ! resolve_release_location="$(
    fetch --max-redirs 0 --head --output /dev/null --write-out '%{redirect_url}' "${LATEST_URL}"
  )"; then
    fail "cannot resolve latest just release from ${LATEST_URL};" \
      "check network access to github.com, or set version to a release"
  fi
  resolve_release_location="${resolve_release_location%"$(printf '\r')"}"
  resolve_release_location="${resolve_release_location%%[?#]*}"
  resolve_release_location="${resolve_release_location%/}"
  case "${resolve_release_location}" in
    "${RELEASES_URL}/tag/"*) ;;
    *)
      fail "${LATEST_URL} redirected to \"${resolve_release_location}\";" \
        "expected a tag URL under ${RELEASES_URL}/tag/"
      ;;
  esac
  resolve_release_tag="${resolve_release_location#"${RELEASES_URL}/tag/"}"
  case "${resolve_release_tag}" in
    v*)
      fail "${LATEST_URL} redirected to \"${resolve_release_location}\"," \
        "whose tag \"${resolve_release_tag}\" carries an unexpected leading \"v\""
      ;;
  esac
  if ! version="$(normalize_version "${resolve_release_tag}")"; then
    fail "${LATEST_URL} redirected to \"${resolve_release_location}\"," \
      "which does not name a bare MAJOR.MINOR.PATCH release"
  fi
  if ! version_at_least "${version}" "${MIN_VERSION}"; then
    fail "${LATEST_URL} redirected to \"${resolve_release_location}\", below the minimum ${MIN_VERSION}"
  fi
}

# Downloads SHA256SUMS and the static musl release archive, verifies the archive's SHA-256 against the single matching
# entry, extracts only just and just.1, and verifies the extracted binary reports "just ${version}".
# SHA256SUMS is unsigned and relies on TLS alone (accepted in openspec/specs/just/spec.md).
fetch_and_verify() {
  fetch_and_verify_asset="just-${version}-${arch}-unknown-linux-musl.tar.gz"
  fetch_and_verify_base="${RELEASES_URL}/download/${version}"
  fetch_and_verify_sums="${work}/SHA256SUMS"
  fetch_and_verify_archive="${work}/${fetch_and_verify_asset}"
  fetch_and_verify_extract="${work}/extract"

  fetch_and_verify_final="$(
    fetch --location --max-redirs 5 --output "${fetch_and_verify_sums}" --write-out '%{url_effective}' \
      "${fetch_and_verify_base}/SHA256SUMS"
  )" || fail "verification failed: cannot download ${fetch_and_verify_base}/SHA256SUMS;" \
    "check that release ${version} exists and that github.com is reachable"
  log "downloaded ${fetch_and_verify_base}/SHA256SUMS (final URL: ${fetch_and_verify_final%%\?*})"

  fetch_and_verify_matches="$(
    awk -v target_name="${fetch_and_verify_asset}" '
      { sub(/\r$/, "") }
      length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/ \
        && (substr($0, 65, 2) == "  " || substr($0, 65, 2) == " *") \
        && substr($0, 67) == target_name {
        count++
        digest = tolower($1)
      }
      END { printf "%d %s\n", count + 0, digest }
    ' "${fetch_and_verify_sums}"
  )"
  fetch_and_verify_count="${fetch_and_verify_matches%% *}"
  fetch_and_verify_digest="${fetch_and_verify_matches#* }"
  if [ "${fetch_and_verify_count}" -ne 1 ] || [ -z "${fetch_and_verify_digest}" ]; then
    fail "verification failed: SHA256SUMS for release ${version} holds ${fetch_and_verify_count} entries" \
      "for ${fetch_and_verify_asset}, expected 1"
  fi

  fetch_and_verify_final="$(
    fetch --location --max-redirs 5 --output "${fetch_and_verify_archive}" --write-out '%{url_effective}' \
      "${fetch_and_verify_base}/${fetch_and_verify_asset}"
  )" || fail "cannot download ${fetch_and_verify_base}/${fetch_and_verify_asset};" \
    "check that release ${version} publishes an archive for ${arch}"
  log "downloaded ${fetch_and_verify_base}/${fetch_and_verify_asset} (final URL: ${fetch_and_verify_final%%\?*})"

  fetch_and_verify_actual="$(sha256sum "${fetch_and_verify_archive}")"
  fetch_and_verify_actual="${fetch_and_verify_actual%% *}"
  if [ "${fetch_and_verify_actual}" != "${fetch_and_verify_digest}" ]; then
    fail "verification failed: SHA-256 mismatch for ${fetch_and_verify_asset}" \
      "(expected ${fetch_and_verify_digest}, got ${fetch_and_verify_actual})"
  fi

  mkdir -p "${fetch_and_verify_extract}"
  tar -xzf "${fetch_and_verify_archive}" -C "${fetch_and_verify_extract}" just just.1 \
    || fail "cannot extract just and just.1 from ${fetch_and_verify_asset}; set version to another release"
  if [ ! -f "${fetch_and_verify_extract}/just" ] || [ -L "${fetch_and_verify_extract}/just" ]; then
    fail "${fetch_and_verify_asset} does not contain just as a regular file"
  fi
  if [ ! -f "${fetch_and_verify_extract}/just.1" ] || [ -L "${fetch_and_verify_extract}/just.1" ]; then
    fail "${fetch_and_verify_asset} does not contain just.1 as a regular file"
  fi
  chmod 0755 "${fetch_and_verify_extract}/just"

  if ! fetch_and_verify_reported="$(run_just "${fetch_and_verify_extract}/just" --version 2>&1)"; then
    fail "extracted just binary failed to run --version" \
      "(expected \"just ${version}\", got \"${fetch_and_verify_reported}\")"
  fi
  if [ "${fetch_and_verify_reported}" != "just ${version}" ]; then
    fail "extracted just binary reported \"${fetch_and_verify_reported}\", expected \"just ${version}\""
  fi
}

# Stages $3 beside target path $1 with mode $2 and root ownership, storing the staged path in stage_result.
stage_beside() {
  stage_beside_target="$1"
  stage_beside_mode="$2"
  stage_beside_src="$3"
  stage_beside_dir="${stage_beside_target%/*}"
  mkdir -p "${stage_beside_dir}"
  stage_result="$(mktemp "${stage_beside_dir}/${STAGING_PREFIX}.XXXXXX")"
  cp "${stage_beside_src}" "${stage_result}"
  chmod "${stage_beside_mode}" "${stage_result}"
  chown 0:0 "${stage_result}"
}

# Generates offline artifacts in ${work} first, then stages every file to be written beside its destination.
stage_all() {
  if [ "${skip_download}" = "true" ]; then
    stage_all_bin="${TARGET}"
  else
    stage_all_bin="${work}/extract/just"
  fi

  stage_all_man_src=""
  if [ "${skip_download}" != "true" ]; then
    stage_all_man_src="${work}/extract/just.1"
  elif [ ! -f "${MAN_TARGET}" ] || [ -L "${MAN_TARGET}" ]; then
    run_just "${stage_all_bin}" --man > "${work}/just.1" \
      || fail "failed to generate manual page from ${stage_all_bin}"
    [ -s "${work}/just.1" ] || fail "generated manual page was empty"
    stage_all_man_src="${work}/just.1"
  fi

  if [ "${INSTALLCOMPLETIONS}" = "true" ]; then
    run_just "${stage_all_bin}" --completions bash > "${work}/just.bash" \
      || fail "failed to generate bash completion offline"
    run_just "${stage_all_bin}" --completions zsh > "${work}/just.zsh" \
      || fail "failed to generate zsh completion offline"
    run_just "${stage_all_bin}" --completions fish > "${work}/just.fish" \
      || fail "failed to generate fish completion offline"
    if [ ! -s "${work}/just.bash" ] || [ ! -s "${work}/just.zsh" ] || [ ! -s "${work}/just.fish" ]; then
      fail "generated shell completion output was empty"
    fi
  fi

  if [ "${skip_download}" != "true" ]; then
    stage_beside "${TARGET}" 0755 "${work}/extract/just"
    staged_bin="${stage_result}"
    stage_result=""
  fi
  if [ -n "${stage_all_man_src}" ]; then
    stage_beside "${MAN_TARGET}" 0644 "${stage_all_man_src}"
    staged_man="${stage_result}"
    stage_result=""
  fi
  if [ "${INSTALLCOMPLETIONS}" = "true" ]; then
    stage_beside "${BASH_COMPLETION}" 0644 "${work}/just.bash"
    staged_bash="${stage_result}"
    stage_result=""
    stage_beside "${ZSH_COMPLETION}" 0644 "${work}/just.zsh"
    staged_zsh="${stage_result}"
    stage_result=""
    stage_beside "${FISH_COMPLETION}" 0644 "${work}/just.fish"
    staged_fish="${stage_result}"
    stage_result=""
  fi
}

# Atomically moves all staged files into place and removes completion files when installCompletions is false.
commit_install() {
  if [ -n "${staged_bin}" ]; then
    mv -f "${staged_bin}" "${TARGET}"
    staged_bin=""
  fi
  if [ -n "${staged_man}" ]; then
    mv -f "${staged_man}" "${MAN_TARGET}"
    staged_man=""
  fi
  if [ "${INSTALLCOMPLETIONS}" = "true" ]; then
    if [ -n "${staged_bash}" ]; then
      mv -f "${staged_bash}" "${BASH_COMPLETION}"
      staged_bash=""
    fi
    if [ -n "${staged_zsh}" ]; then
      mv -f "${staged_zsh}" "${ZSH_COMPLETION}"
      staged_zsh=""
    fi
    if [ -n "${staged_fish}" ]; then
      mv -f "${staged_fish}" "${FISH_COMPLETION}"
      staged_fish=""
    fi
  else
    rm -f "${BASH_COMPLETION}" "${ZSH_COMPLETION}" "${FISH_COMPLETION}"
  fi
}

main() {
  umask 022
  trap cleanup EXIT
  # dash does not run the EXIT trap on signals; exiting from each signal trap runs cleanup with the signal status.
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  validate_options
  detect_platform
  readonly VERSION INSTALLCOMPLETIONS
  check_targets
  install_missing

  work="$(mktemp -d "${TMPDIR:-/tmp}/just-feature.XXXXXX")"
  mkdir -p "${work}/home"

  resolve_release
  main_existing_ver="$(installed_just_version "${TARGET}")"
  if [ "${main_existing_ver}" = "${version}" ]; then
    log "just ${version} is already installed at ${TARGET}; skipping archive download"
    skip_download="true"
  else
    fetch_and_verify
  fi

  stage_all
  commit_install
  log "installed just ${version} for ${arch} to ${TARGET} (installCompletions=${INSTALLCOMPLETIONS})"
}

main "$@"
