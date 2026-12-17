#!/bin/sh
# Installs mise from upstream's OpenPGP-verified GitHub releases to /usr/local/bin/mise with shims on PATH, interactive
# shell activation hooks, offline shell completions, man page, disabled self-update, a /var/lib/mise volume mount point
# owned for the remote user via group mise, and the onCreateCommand initialization script.
# Runs as root at image build time; options arrive as environment variables:
#   version: VERSION
#   activateShell: ACTIVATESHELL
# POSIX sh, because Alpine images ship no bash.
set -eu

readonly MIN_VERSION="2026.9.0"
readonly MIN_GLIBC_MAJOR=2
readonly MIN_GLIBC_MINOR=18
readonly RELEASES_URL="https://github.com/jdx/mise/releases"
readonly GPG_KEY_URL="https://mise.jdx.dev/gpg-key.pub"
# Pinned primary OpenPGP key fingerprint of upstream "mise releases <release@mise.jdx.dev>".
readonly SIGNING_FINGERPRINT="24853EC9F655CE80B48E6C3A8B81C9D17413A06D"
readonly TARGET="/usr/local/bin/mise"
readonly MAN_TARGET="/usr/local/share/man/man1/mise.1"
readonly BASH_COMPLETION="/usr/local/share/bash-completion/completions/mise"
readonly ZSH_COMPLETION="/usr/local/share/zsh/site-functions/_mise"
# fish searches /usr/share/fish/vendor_* rather than /usr/local/share.
readonly FISH_COMPLETION="/usr/share/fish/vendor_completions.d/mise.fish"
readonly FISH_ACTIVATE="/usr/share/fish/vendor_conf.d/mise-activate.fish"
readonly SELF_UPDATE_INSTRUCTIONS="/usr/local/lib/mise/mise-self-update-instructions.toml"
readonly PROFILE_SNIPPET="/etc/profile.d/mise.sh"
readonly FEATURE_DIR="/usr/local/share/mise-feature"
readonly INITIALIZE_TARGET="${FEATURE_DIR}/initialize"
readonly VOLUME_DIR="/var/lib/mise"
readonly SHIMS_DIR="${VOLUME_DIR}/data/shims"
readonly GROUP="mise"
readonly MARKER_BEGIN="# >>> mise-feature >>>"
readonly MARKER_END="# <<< mise-feature <<<"
readonly APT_LISTS_DIR="/var/lib/apt/lists"
readonly FAMILIES="Debian/Ubuntu, Fedora/RHEL, Alpine, openSUSE/SUSE, or Arch Linux"
readonly STAGING_PREFIX=".mise-feature"
# A newline, used to trim command output with POSIX parameter expansion.
readonly NEWLINE='
'

VERSION="${VERSION-latest}"
ACTIVATESHELL="${ACTIVATESHELL-true}"
REMOTE_USER="${_REMOTE_USER:-root}"

version=""
arch=""
libc=""
target=""
pm=""
gpg_package=""
ca_package=""
gpg_bin=""
remote_uid=""
remote_gid=""
mise_gid=""
skip_download="false"
work=""
stage_result=""
staged_bin=""
staged_man=""
staged_bash=""
staged_zsh=""
staged_fish=""
staged_self_update=""
staged_profile=""
staged_fish_activate=""
staged_init=""
staged_bash_1=""
staged_bash_2=""
staged_zsh_1=""
staged_zsh_2=""

log() {
  printf 'mise: %s\n' "$*"
}

fail() {
  printf 'mise: error: %s\n' "$*" >&2
  exit 1
}

# Removes temporary files and staged targets on every exit, success or failure. Uses short -f/-rf for BusyBox rm.
cleanup() {
  for cleanup_file in \
    "${stage_result}" "${staged_bin}" "${staged_man}" "${staged_bash}" "${staged_zsh}" "${staged_fish}" \
    "${staged_self_update}" "${staged_profile}" "${staged_fish_activate}" "${staged_init}" \
    "${staged_bash_1}" "${staged_bash_2}" "${staged_zsh_1}" "${staged_zsh_2}"; do
    if [ -n "${cleanup_file}" ]; then rm -f "${cleanup_file}"; fi
  done
  if [ -n "${work}" ]; then rm -rf "${work}"; fi
}

# Prints $1 without an optional single leading "v" when it is YYYY.M.PATCH of decimal numbers without leading zeros.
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

# Validates VERSION and ACTIVATESHELL before touching packages or network.
validate_options() {
  case "${ACTIVATESHELL}" in
    true | false) ;;
    *) fail "option activateShell is \"${ACTIVATESHELL}\"; use true or false" ;;
  esac
  if [ "${VERSION}" = "latest" ]; then return 0; fi
  if ! version="$(normalize_version "${VERSION}")"; then
    fail "option version is \"${VERSION}\";" \
      "use \"latest\" or a CalVer release YYYY.M.PATCH without leading zeros (such as 2026.11.16), optional \"v\""
  fi
  if ! version_at_least "${version}" "${MIN_VERSION}"; then
    fail "option version is \"${version}\", below the minimum ${MIN_VERSION}; set version to ${MIN_VERSION} or later"
  fi
}

# Verifies CPU architecture, OS family, C library (musl or glibc >= 2.18), and sets platform target variables.
# Runs before VERSION is marked readonly because /etc/os-release also defines VERSION.
detect_platform() {
  detect_platform_machine="$(uname -m)"
  case "${detect_platform_machine}" in
    x86_64) arch=x64 ;;
    aarch64) arch=arm64 ;;
    *) fail "unsupported architecture \"${detect_platform_machine}\"; use an x86_64 or aarch64 machine" ;;
  esac

  [ -r /etc/os-release ] \
    || fail "/etc/os-release is missing or unreadable, so distribution cannot be checked; use ${FAMILIES}"
  # shellcheck source=/dev/null
  detect_platform_id="$(. /etc/os-release && printf '%s\n' "${ID:-}")"
  # shellcheck source=/dev/null
  detect_platform_id_like="$(. /etc/os-release && printf '%s\n' "${ID_LIKE:-}")"

  set -f
  for detect_platform_word in ${detect_platform_id} ${detect_platform_id_like}; do
    case "${detect_platform_word}" in
      debian | ubuntu)
        pm=apt-get
        gpg_package=gpg
        ca_package=ca-certificates
        break
        ;;
      fedora | rhel | centos)
        pm=dnf
        gpg_package=gnupg2
        ca_package=ca-certificates
        break
        ;;
      alpine)
        pm=apk
        gpg_package=gpg
        ca_package=ca-certificates
        break
        ;;
      opensuse* | suse)
        pm=zypper
        gpg_package=gpg2
        ca_package=ca-certificates-mozilla
        break
        ;;
      arch)
        pm=pacman
        gpg_package=gnupg
        ca_package=ca-certificates
        break
        ;;
    esac
  done
  set +f
  [ -n "${pm}" ] \
    || fail "unsupported distribution \"${detect_platform_id}\" (ID_LIKE \"${detect_platform_id_like}\");" \
      "use ${FAMILIES}"

  for detect_platform_loader in /lib/ld-musl-*.so.1; do
    if [ -e "${detect_platform_loader}" ]; then
      libc=musl
      break
    fi
  done
  if [ -z "${libc}" ]; then
    detect_platform_ldd="$(ldd --version 2>&1 || true)"
    case "${detect_platform_ldd}" in
      *musl*) libc=musl ;;
    esac
  fi

  if [ "${libc}" = "musl" ]; then
    target="linux-${arch}-musl"
    return 0
  fi

  if ! command -v getconf >/dev/null 2>&1; then
    fail "cannot verify C library requirement (glibc >= ${MIN_GLIBC_MAJOR}.${MIN_GLIBC_MINOR}): getconf is missing"
  fi
  detect_platform_glibc="$(getconf GNU_LIBC_VERSION 2>/dev/null || true)"
  case "${detect_platform_glibc}" in
    glibc\ *)
      detect_platform_ver="${detect_platform_glibc#glibc }"
      detect_platform_ver="${detect_platform_ver%%[!0-9.]*}"
      case "${detect_platform_ver}" in
        *.*)
          detect_platform_major="${detect_platform_ver%%.*}"
          detect_platform_rest="${detect_platform_ver#*.}"
          detect_platform_minor="${detect_platform_rest%%.*}"
          ;;
        *)
          fail "cannot parse glibc version from \"${detect_platform_glibc}\";" \
            "C library requirement is glibc >= ${MIN_GLIBC_MAJOR}.${MIN_GLIBC_MINOR} or musl"
          ;;
      esac
      for detect_platform_part in "${detect_platform_major}" "${detect_platform_minor}"; do
        case "${detect_platform_part}" in
          '' | *[!0-9]*)
            fail "cannot parse glibc version from \"${detect_platform_glibc}\";" \
              "C library requirement is glibc >= ${MIN_GLIBC_MAJOR}.${MIN_GLIBC_MINOR} or musl"
            ;;
        esac
      done
      if [ "${detect_platform_major}" -lt "${MIN_GLIBC_MAJOR}" ] \
        || { [ "${detect_platform_major}" -eq "${MIN_GLIBC_MAJOR}" ] \
          && [ "${detect_platform_minor}" -lt "${MIN_GLIBC_MINOR}" ]; }; then
        fail "glibc ${detect_platform_major}.${detect_platform_minor} is below the C library requirement" \
          "glibc >= ${MIN_GLIBC_MAJOR}.${MIN_GLIBC_MINOR}"
      fi
      libc=glibc
      target="linux-${arch}"
      ;;
    *)
      fail "unidentified C library (getconf returned \"${detect_platform_glibc}\");" \
        "C library requirement is glibc >= ${MIN_GLIBC_MAJOR}.${MIN_GLIBC_MINOR} or musl"
      ;;
  esac
}

# Validates REMOTE_USER existence, exclusivity of group mise, and group-management tool availability before changes.
check_remote_user_and_group() {
  remote_uid="$(id -u "${REMOTE_USER}" 2>/dev/null)" \
    || fail "remote user \"${REMOTE_USER}\" does not exist; create the user or set remoteUser to an existing account"
  if [ "${remote_uid}" -eq 0 ]; then
    return 0
  fi
  remote_gid="$(id -g "${REMOTE_USER}")"
  mise_gid="$(awk -F: -v group="${GROUP}" '$1 == group {print $3; exit}' /etc/group 2>/dev/null || true)"
  if [ -n "${mise_gid}" ]; then
    if [ "${mise_gid}" = "${remote_gid}" ]; then
      fail "group ${GROUP} is the primary group of \"${REMOTE_USER}\"; give the user another primary group"
    fi
    check_group_members="$(
      awk -F: -v group="${GROUP}" -v user="${REMOTE_USER}" '$1 == group {
        n = split($4, members, ",")
        for (i = 1; i <= n; i++) if (members[i] != "" && members[i] != user) printf "%s ", members[i]
      }' /etc/group
    )"
    check_group_primary="$(
      awk -F: -v gid="${mise_gid}" -v user="${REMOTE_USER}" -v listed=" ${check_group_members}" \
        '$4 == gid && $1 != user && index(listed, " " $1 " ") == 0 {printf "%s ", $1}' /etc/passwd
    )"
    check_group_others="${check_group_members}${check_group_primary}"
    if [ -n "${check_group_others}" ]; then
      fail "conflict on existing group ${GROUP} with other account(s): ${check_group_others% };" \
        "remove them from ${GROUP} or use an image without that group"
    fi
  elif [ "${pm}" = "apk" ]; then
    command -v addgroup >/dev/null 2>&1 || fail "cannot create group ${GROUP}: addgroup is missing"
  else
    command -v groupadd >/dev/null 2>&1 || fail "cannot create group ${GROUP}: groupadd is missing"
  fi

  if [ -n "${mise_gid}" ]; then
    check_group_gids="$(id -G "${REMOTE_USER}")"
    case " ${check_group_gids} " in
      *" ${mise_gid} "*) return 0 ;;
    esac
  fi
  if [ "${pm}" = "apk" ]; then
    command -v addgroup >/dev/null 2>&1 || fail "cannot add \"${REMOTE_USER}\" to group ${GROUP}: addgroup is missing"
  else
    command -v usermod >/dev/null 2>&1 || fail "cannot add \"${REMOTE_USER}\" to group ${GROUP}: usermod is missing"
  fi
}

# Fails when any managed target file or mount path exists with a non-regular / non-directory type.
check_targets() {
  for check_targets_file in \
    "${TARGET}" "${MAN_TARGET}" "${BASH_COMPLETION}" "${ZSH_COMPLETION}" "${FISH_COMPLETION}" \
    "${SELF_UPDATE_INSTRUCTIONS}" "${PROFILE_SNIPPET}" "${FISH_ACTIVATE}" "${INITIALIZE_TARGET}"; do
    if [ -e "${check_targets_file}" ] || [ -L "${check_targets_file}" ]; then
      if [ ! -f "${check_targets_file}" ] || [ -L "${check_targets_file}" ]; then
        fail "${check_targets_file} exists but is not a regular file; remove it, then install again"
      fi
    fi
    check_targets_dir="${check_targets_file%/*}"
    if [ -e "${check_targets_dir}" ] && [ ! -d "${check_targets_dir}" ]; then
      fail "${check_targets_dir} exists but is not a directory; remove it, then install again"
    fi
  done
  if [ -e "${VOLUME_DIR}" ] || [ -L "${VOLUME_DIR}" ]; then
    if [ ! -d "${VOLUME_DIR}" ] || [ -L "${VOLUME_DIR}" ]; then
      fail "${VOLUME_DIR} exists but is not a directory; remove it, then install again"
    fi
  fi
  for check_targets_rc in /etc/bash.bashrc /etc/bashrc /etc/zsh/zshrc /etc/zshrc; do
    if [ -e "${check_targets_rc}" ] && [ ! -f "${check_targets_rc}" ] && [ ! -L "${check_targets_rc}" ]; then
      fail "${check_targets_rc} exists but is not a file; remove it, then install again"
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

# Sets gpg_bin to gpg or gpg2 when available; succeeds when one is present.
find_gpg_bin() {
  if command -v gpg >/dev/null 2>&1; then
    gpg_bin=gpg
    return 0
  fi
  if command -v gpg2 >/dev/null 2>&1; then
    gpg_bin=gpg2
    return 0
  fi
  return 1
}

# Installs only missing download and verification prerequisites in one package-manager transaction and cleans caches.
install_missing() {
  install_missing_pkgs=""
  if ! command -v curl >/dev/null 2>&1; then
    install_missing_pkgs="${install_missing_pkgs} curl"
  fi
  if ! has_ca_bundle; then
    install_missing_pkgs="${install_missing_pkgs} ${ca_package}"
  fi
  if ! find_gpg_bin; then
    install_missing_pkgs="${install_missing_pkgs} ${gpg_package}"
  fi
  if ! command -v tar >/dev/null 2>&1; then
    install_missing_pkgs="${install_missing_pkgs} tar"
  fi
  if ! command -v gzip >/dev/null 2>&1; then
    install_missing_pkgs="${install_missing_pkgs} gzip"
  fi
  if ! command -v sha256sum >/dev/null 2>&1; then
    install_missing_pkgs="${install_missing_pkgs} coreutils"
  fi
  install_missing_pkgs="${install_missing_pkgs# }"
  if [ -z "${install_missing_pkgs}" ]; then
    return 0
  fi

  command -v "${pm}" >/dev/null 2>&1 \
    || fail "cannot install missing prerequisites (${install_missing_pkgs}): package manager ${pm} is missing"

  log "installing missing prerequisites with ${pm}: ${install_missing_pkgs}"
  # shellcheck disable=SC2086 # install_missing_pkgs holds fixed alphanumeric package names without globs.
  case "${pm}" in
    apt-get)
      export DEBIAN_FRONTEND=noninteractive
      if ! apt-get update; then
        rm -rf "${APT_LISTS_DIR:?}"/*
        fail "apt-get update failed while installing prerequisites: ${install_missing_pkgs}"
      fi
      if ! apt-get install -y --no-install-recommends ${install_missing_pkgs}; then
        apt-get clean || true
        rm -rf "${APT_LISTS_DIR:?}"/*
        fail "apt-get install failed for prerequisites: ${install_missing_pkgs}"
      fi
      apt-get clean
      rm -rf "${APT_LISTS_DIR:?}"/*
      ;;
    dnf)
      dnf install -y --setopt=install_weak_deps=False ${install_missing_pkgs} \
        || fail "dnf install failed for prerequisites: ${install_missing_pkgs}"
      dnf clean all
      ;;
    apk)
      apk add --no-cache ${install_missing_pkgs} \
        || fail "apk add failed for prerequisites: ${install_missing_pkgs}"
      ;;
    zypper)
      zypper --non-interactive install --no-recommends ${install_missing_pkgs} \
        || fail "zypper install failed for prerequisites: ${install_missing_pkgs}"
      zypper --non-interactive clean --all
      ;;
    pacman)
      pacman -Syu --needed --noconfirm ${install_missing_pkgs} \
        || fail "pacman -Syu failed for prerequisites: ${install_missing_pkgs}"
      find /var/cache/pacman/pkg /var/lib/pacman/sync -mindepth 1 -delete
      ;;
  esac

  if ! command -v curl >/dev/null 2>&1 || ! has_ca_bundle || ! find_gpg_bin \
    || ! command -v tar >/dev/null 2>&1 || ! command -v gzip >/dev/null 2>&1 \
    || ! command -v sha256sum >/dev/null 2>&1; then
    fail "prerequisites still missing after installing ${install_missing_pkgs}"
  fi
}

# Runs a mise binary in a minimal temporary environment with network and update checks disabled.
run_mise() {
  run_mise_bin="$1"
  shift
  env -i PATH="${PATH}" HOME="${work}/home" \
    XDG_CONFIG_HOME="${work}/home/.config" XDG_CACHE_HOME="${work}/home/.cache" \
    XDG_STATE_HOME="${work}/home/.local/state" \
    MISE_DATA_DIR="${work}/mise/data" MISE_CACHE_DIR="${work}/mise/cache" \
    MISE_STATE_DIR="${work}/mise/state" MISE_CONFIG_DIR="${work}/mise/config" \
    MISE_OFFLINE=1 MISE_DISABLE_UPDATE_WARNING=1 \
    "${run_mise_bin}" "$@"
}

# Returns the leading CalVer release reported by `mise --version` at $1, or empty when absent/unparseable.
installed_mise_version() {
  if [ ! -f "$1" ] || [ -L "$1" ] || [ ! -x "$1" ]; then
    return 0
  fi
  if ! installed_mise_out="$(run_mise "$1" --version 2>/dev/null)"; then
    return 0
  fi
  installed_mise_line="${installed_mise_out%%"${NEWLINE}"*}"
  installed_mise_ver="${installed_mise_line%% *}"
  printf '%s\n' "${installed_mise_ver}"
}

# Resolves VERSION="latest" from GitHub's HTTPS HEAD redirect without following redirects.
resolve_release() {
  if [ "${VERSION}" != "latest" ]; then
    return 0
  fi
  log "resolving latest mise release from ${RELEASES_URL}/latest"
  if ! resolve_location="$(
    curl --proto '=https' --max-redirs 0 --fail --head --silent --show-error --retry 3 \
      --output /dev/null --write-out '%{redirect_url}' "${RELEASES_URL}/latest"
  )"; then
    fail "cannot resolve latest mise release from ${RELEASES_URL}/latest"
  fi
  resolve_location="${resolve_location%"$(printf '\r')"}"
  resolve_location="${resolve_location%%[?#]*}"
  resolve_location="${resolve_location%/}"
  case "${resolve_location}" in
    "${RELEASES_URL}/tag/"*) ;;
    *)
      fail "${RELEASES_URL}/latest redirected to \"${resolve_location}\";" \
        "expected a tag URL under ${RELEASES_URL}/tag/"
      ;;
  esac
  resolve_tag="${resolve_location#"${RELEASES_URL}/tag/"}"
  case "${resolve_tag}" in
    v*) ;;
    *)
      fail "${RELEASES_URL}/latest redirected to \"${resolve_location}\", which names no vYYYY.M.PATCH tag"
      ;;
  esac
  if ! version="$(normalize_version "${resolve_tag}")"; then
    fail "${RELEASES_URL}/latest redirected to \"${resolve_location}\", which names no valid CalVer release"
  fi
  if ! version_at_least "${version}" "${MIN_VERSION}"; then
    fail "${RELEASES_URL}/latest redirected to \"${resolve_location}\", below minimum ${MIN_VERSION}"
  fi
}

# Downloads GPG key without redirects, pins its primary fingerprint, verifies SHASUMS256.asc, verifies the archive's
# SHA-256 against the decrypted signed list, extracts mise and mise.1, and verifies the binary reports ${version}.
fetch_and_verify() {
  fetch_key="${work}/gpg-key.pub"
  fetch_gnupg="${work}/gnupg"
  fetch_keyring="${work}/trusted.gpg"
  fetch_status="${work}/gpg-status.txt"
  fetch_sums="${work}/SHASUMS256.verified"
  fetch_asc="${work}/SHASUMS256.asc"
  fetch_asset="mise-v${version}-${target}.tar.gz"
  fetch_archive="${work}/${fetch_asset}"
  fetch_extract="${work}/extract"
  fetch_release_base="${RELEASES_URL}/download/v${version}"

  mkdir -p "${fetch_gnupg}"
  chmod 0700 "${fetch_gnupg}"
  mkdir -p "${fetch_extract}"

  log "fetching release signing key from ${GPG_KEY_URL}"
  curl --proto '=https' --location --max-redirs 0 --fail --silent --show-error --retry 3 \
    --output "${fetch_key}" "${GPG_KEY_URL}" \
    || fail "cannot download release signing key from ${GPG_KEY_URL}"

  fetch_colons="$(
    GNUPGHOME="${fetch_gnupg}" "${gpg_bin}" --batch --with-colons --show-keys "${fetch_key}"
  )" || fail "OpenPGP key from ${GPG_KEY_URL} could not be parsed (expected fingerprint ${SIGNING_FINGERPRINT})"

  fetch_pub_count="$(
    printf '%s\n' "${fetch_colons}" | awk -F: '
      $1 == "pub" { count++ }
      END { print count + 0 }
    '
  )"
  fetch_primary_fpr="$(
    printf '%s\n' "${fetch_colons}" | awk -F: '
      $1 == "pub" { in_primary = 1; next }
      $1 == "sub" || $1 == "uid" { in_primary = 0 }
      in_primary && $1 == "fpr" { print $10; exit }
    '
  )"
  if [ "${fetch_pub_count}" -ne 1 ] || [ "${fetch_primary_fpr}" != "${SIGNING_FINGERPRINT}" ]; then
    fail "OpenPGP key from ${GPG_KEY_URL} failed verification:" \
      "expected 1 primary key with fingerprint ${SIGNING_FINGERPRINT}," \
      "got ${fetch_pub_count} primary key(s) (${fetch_primary_fpr:-none})"
  fi

  GNUPGHOME="${fetch_gnupg}" "${gpg_bin}" --batch --yes --dearmor --output "${fetch_keyring}" "${fetch_key}" \
    || fail "cannot dearmor OpenPGP key from ${GPG_KEY_URL}"

  log "downloading ${fetch_release_base}/SHASUMS256.asc"
  curl --proto '=https' --proto-redir '=https' --location --max-redirs 5 --fail --silent --show-error --retry 3 \
    --output "${fetch_asc}" "${fetch_release_base}/SHASUMS256.asc" \
    || fail "cannot download SHASUMS256.asc for mise ${version} (verification failed)"

  if ! GNUPGHOME="${fetch_gnupg}" "${gpg_bin}" --batch --no-default-keyring --keyring "${fetch_keyring}" \
    --status-file "${fetch_status}" --output "${fetch_sums}" --decrypt "${fetch_asc}" >/dev/null 2>&1; then
    fail "OpenPGP signature verification failed for mise ${version} SHASUMS256.asc"
  fi

  if ! awk -v expected="${SIGNING_FINGERPRINT}" '
    $1 == "[GNUPG:]" && ($2 == "BADSIG" || $2 == "ERRSIG" || $2 == "EXPSIG" \
      || $2 == "EXPKEYSIG" || $2 == "REVKEYSIG") { bad = 1 }
    $1 == "[GNUPG:]" && $2 == "VALIDSIG" {
      primary = ($12 != "" ? $12 : $3)
      if (primary == expected) {
        valid++
      } else {
        bad = 1
      }
    }
    END { exit((!bad && valid >= 1) ? 0 : 1) }
  ' "${fetch_status}"; then
    fail "OpenPGP signature verification failed: SHASUMS256.asc not validly signed by ${SIGNING_FINGERPRINT}"
  fi

  fetch_expected_name="./${fetch_asset}"
  fetch_digest_matches="$(
    awk -v target_name="${fetch_expected_name}" '
      { sub(/\r$/, "") }
      length($1) == 64 && $1 ~ /^[0-9a-f]+$/ && substr($0, 65, 2) == "  " && substr($0, 67) == target_name {
        count++
        digest = $1
      }
      END { printf "%d %s\n", count + 0, digest }
    ' "${fetch_sums}"
  )"
  fetch_digest_count="${fetch_digest_matches%% *}"
  fetch_digest="${fetch_digest_matches#* }"
  if [ "${fetch_digest_count}" -ne 1 ] || [ -z "${fetch_digest}" ]; then
    fail "checksum verification failed: expected 1 signed entry for ${fetch_expected_name}" \
      "for mise ${version}, found ${fetch_digest_count}"
  fi

  log "downloading ${fetch_release_base}/${fetch_asset}"
  curl --proto '=https' --proto-redir '=https' --location --max-redirs 5 --fail --silent --show-error --retry 3 \
    --output "${fetch_archive}" "${fetch_release_base}/${fetch_asset}" \
    || fail "cannot download archive ${fetch_asset} for mise ${version}"

  fetch_actual="$(sha256sum "${fetch_archive}")"
  fetch_actual="${fetch_actual%% *}"
  if [ "${fetch_actual}" != "${fetch_digest}" ]; then
    fail "SHA-256 verification failed for ${fetch_asset}: expected ${fetch_digest}, got ${fetch_actual}"
  fi

  tar -xzf "${fetch_archive}" -C "${fetch_extract}" mise/bin/mise mise/man/man1/mise.1 \
    || fail "cannot extract mise/bin/mise and mise/man/man1/mise.1 from ${fetch_asset}"
  if [ ! -f "${fetch_extract}/mise/bin/mise" ] || [ -L "${fetch_extract}/mise/bin/mise" ]; then
    fail "extracted mise/bin/mise is missing or not a regular file"
  fi
  if [ ! -f "${fetch_extract}/mise/man/man1/mise.1" ] || [ -L "${fetch_extract}/mise/man/man1/mise.1" ]; then
    fail "extracted mise/man/man1/mise.1 is missing or not a regular file"
  fi
  chmod 0755 "${fetch_extract}/mise/bin/mise"

  fetch_bin_ver="$(installed_mise_version "${fetch_extract}/mise/bin/mise")"
  if [ "${fetch_bin_ver}" != "${version}" ]; then
    fail "extracted binary reported version \"${fetch_bin_ver}\", expected \"${version}\""
  fi
}

# Writes content to a temporary staged file beside $1, sets permissions $2, and stores the path in stage_result.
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

# Prepares an updated copy of system rc file $1 (adding or stripping the mise-feature block for shell $2) when a
# change is required, storing the staged file path in stage_result or leaving stage_result empty when unchanged/absent.
prepare_rc_stage() {
  prepare_rc_path="$1"
  prepare_rc_shell="$2"
  stage_result=""
  if [ ! -f "${prepare_rc_path}" ] || [ -L "${prepare_rc_path}" ]; then
    return 0
  fi
  prepare_rc_clean="${work}/rc_clean"
  awk -v begin="${MARKER_BEGIN}" -v end="${MARKER_END}" '
    $0 == begin { skip = 1; next }
    $0 == end { skip = 0; next }
    !skip { print }
  ' "${prepare_rc_path}" > "${prepare_rc_clean}"

  prepare_rc_out="${work}/rc_out"
  if [ "${ACTIVATESHELL}" = "true" ]; then
    if [ "${prepare_rc_shell}" = "bash" ]; then
      prepare_rc_var="BASH_VERSION"
    else
      prepare_rc_var="ZSH_VERSION"
    fi
    cp "${prepare_rc_clean}" "${prepare_rc_out}"
    if [ -s "${prepare_rc_out}" ] && [ -n "$(tail -c 1 "${prepare_rc_out}")" ]; then
      printf '\n' >> "${prepare_rc_out}"
    fi
    cat >> "${prepare_rc_out}" <<EOF
${MARKER_BEGIN}
case "\$-" in
  *i*)
    if [ -n "\${${prepare_rc_var}:-}" ] && [ -x ${TARGET} ]; then
      eval "\$(${TARGET} activate ${prepare_rc_shell})"
    fi
    ;;
esac
${MARKER_END}
EOF
  else
    mv -f "${prepare_rc_clean}" "${prepare_rc_out}"
  fi

  prepare_rc_before="$(sha256sum "${prepare_rc_path}")"
  prepare_rc_after="$(sha256sum "${prepare_rc_out}")"
  if [ "${prepare_rc_before%% *}" = "${prepare_rc_after%% *}" ]; then
    return 0
  fi
  stage_beside "${prepare_rc_path}" 0644 "${prepare_rc_out}"
}

# Generates all auxiliary payloads in ${work} first, then stages every target file atomically beside its destination.
stage_all() {
  stage_all_source_dir="$(dirname "$0")"
  stage_all_init_src="${stage_all_source_dir}/scripts/initialize.sh"
  [ -r "${stage_all_init_src}" ] || fail "missing bundled initialization script ${stage_all_init_src}"

  if [ "${skip_download}" = "true" ]; then
    stage_all_mise_src="${TARGET}"
  else
    stage_all_mise_src="${work}/extract/mise/bin/mise"
  fi

  run_mise "${stage_all_mise_src}" completion bash > "${work}/mise.bash" \
    || fail "failed to generate bash completion offline"
  run_mise "${stage_all_mise_src}" completion zsh > "${work}/mise.zsh" \
    || fail "failed to generate zsh completion offline"
  run_mise "${stage_all_mise_src}" completion fish > "${work}/mise.fish" \
    || fail "failed to generate fish completion offline"
  if [ ! -s "${work}/mise.bash" ] || [ ! -s "${work}/mise.zsh" ] || [ ! -s "${work}/mise.fish" ]; then
    fail "generated shell completion output was empty"
  fi

  cat > "${work}/self-update.toml" <<'EOF'
message = "mise is managed by the Dev Container feature; change its version option in devcontainer.json and rebuild."
EOF

  cat > "${work}/profile.sh" <<EOF
case ":\${PATH-}:" in
  *:${SHIMS_DIR}:*) ;;
  *) PATH="${SHIMS_DIR}\${PATH:+:\${PATH}}" ;;
esac
export PATH
EOF

  if [ "${ACTIVATESHELL}" = "true" ]; then
    cat > "${work}/activate.fish" <<EOF
if status is-interactive; and test -x ${TARGET}
  if not set -q MISE_FISH_AUTO_ACTIVATE; or test "\$MISE_FISH_AUTO_ACTIVATE" != "0"
    ${TARGET} activate fish | source
  end
end
EOF
  fi

  # Stage RC edits and static assets only after all offline generations succeed.
  if [ "${skip_download}" != "true" ]; then
    stage_beside "${TARGET}" 0755 "${work}/extract/mise/bin/mise"
    staged_bin="${stage_result}"
    stage_result=""
    stage_beside "${MAN_TARGET}" 0644 "${work}/extract/mise/man/man1/mise.1"
    staged_man="${stage_result}"
    stage_result=""
  fi
  stage_beside "${BASH_COMPLETION}" 0644 "${work}/mise.bash"
  staged_bash="${stage_result}"
  stage_result=""
  stage_beside "${ZSH_COMPLETION}" 0644 "${work}/mise.zsh"
  staged_zsh="${stage_result}"
  stage_result=""
  stage_beside "${FISH_COMPLETION}" 0644 "${work}/mise.fish"
  staged_fish="${stage_result}"
  stage_result=""
  stage_beside "${SELF_UPDATE_INSTRUCTIONS}" 0644 "${work}/self-update.toml"
  staged_self_update="${stage_result}"
  stage_result=""
  stage_beside "${PROFILE_SNIPPET}" 0644 "${work}/profile.sh"
  staged_profile="${stage_result}"
  stage_result=""
  stage_beside "${INITIALIZE_TARGET}" 0755 "${stage_all_init_src}"
  staged_init="${stage_result}"
  stage_result=""
  if [ "${ACTIVATESHELL}" = "true" ]; then
    stage_beside "${FISH_ACTIVATE}" 0644 "${work}/activate.fish"
    staged_fish_activate="${stage_result}"
    stage_result=""
  fi
  prepare_rc_stage /etc/bash.bashrc bash
  staged_bash_1="${stage_result}"
  stage_result=""
  prepare_rc_stage /etc/bashrc bash
  staged_bash_2="${stage_result}"
  stage_result=""
  prepare_rc_stage /etc/zsh/zshrc zsh
  staged_zsh_1="${stage_result}"
  stage_result=""
  prepare_rc_stage /etc/zshrc zsh
  staged_zsh_2="${stage_result}"
  stage_result=""
}

# Creates group mise (if non-root) and moves every staged file into place atomically.
commit_install() {
  if [ "${remote_uid}" -ne 0 ]; then
    if [ -z "${mise_gid}" ]; then
      log "creating system group ${GROUP}"
      if [ "${pm}" = "apk" ]; then
        addgroup -S "${GROUP}" || fail "cannot create group ${GROUP}"
      else
        groupadd -r "${GROUP}" || fail "cannot create group ${GROUP}"
      fi
      mise_gid="$(awk -F: -v group="${GROUP}" '$1 == group {print $3; exit}' /etc/group)"
      [ -n "${mise_gid}" ] || fail "group ${GROUP} not found after creation"
    fi
    commit_gids="$(id -G "${REMOTE_USER}")"
    case " ${commit_gids} " in
      *" ${mise_gid} "*) ;;
      *)
        log "adding ${REMOTE_USER} to group ${GROUP}"
        if [ "${pm}" = "apk" ]; then
          addgroup "${REMOTE_USER}" "${GROUP}" || fail "cannot add \"${REMOTE_USER}\" to group ${GROUP}"
        else
          usermod -aG "${GROUP}" "${REMOTE_USER}" || fail "cannot add \"${REMOTE_USER}\" to group ${GROUP}"
        fi
        ;;
    esac
  fi

  if [ -n "${staged_bin}" ]; then mv -f "${staged_bin}" "${TARGET}"; staged_bin=""; fi
  if [ -n "${staged_man}" ]; then mv -f "${staged_man}" "${MAN_TARGET}"; staged_man=""; fi
  if [ -n "${staged_bash}" ]; then mv -f "${staged_bash}" "${BASH_COMPLETION}"; staged_bash=""; fi
  if [ -n "${staged_zsh}" ]; then mv -f "${staged_zsh}" "${ZSH_COMPLETION}"; staged_zsh=""; fi
  if [ -n "${staged_fish}" ]; then mv -f "${staged_fish}" "${FISH_COMPLETION}"; staged_fish=""; fi
  if [ -n "${staged_self_update}" ]; then
    mv -f "${staged_self_update}" "${SELF_UPDATE_INSTRUCTIONS}"
    staged_self_update=""
  fi
  if [ -n "${staged_profile}" ]; then mv -f "${staged_profile}" "${PROFILE_SNIPPET}"; staged_profile=""; fi
  if [ -n "${staged_init}" ]; then mv -f "${staged_init}" "${INITIALIZE_TARGET}"; staged_init=""; fi
  if [ "${ACTIVATESHELL}" = "true" ]; then
    if [ -n "${staged_fish_activate}" ]; then
      mv -f "${staged_fish_activate}" "${FISH_ACTIVATE}"
      staged_fish_activate=""
    fi
  else
    rm -f "${FISH_ACTIVATE}"
  fi
  if [ -n "${staged_bash_1}" ]; then mv -f "${staged_bash_1}" /etc/bash.bashrc; staged_bash_1=""; fi
  if [ -n "${staged_bash_2}" ]; then mv -f "${staged_bash_2}" /etc/bashrc; staged_bash_2=""; fi
  if [ -n "${staged_zsh_1}" ]; then mv -f "${staged_zsh_1}" /etc/zsh/zshrc; staged_zsh_1=""; fi
  if [ -n "${staged_zsh_2}" ]; then mv -f "${staged_zsh_2}" /etc/zshrc; staged_zsh_2=""; fi

  mkdir -p "${VOLUME_DIR}"
  if [ "${remote_uid}" -eq 0 ]; then
    chown 0:0 "${VOLUME_DIR}"
    chmod 0755 "${VOLUME_DIR}"
  else
    chown "${remote_uid}:${mise_gid}" "${VOLUME_DIR}"
    chmod 2775 "${VOLUME_DIR}"
  fi
}

main() {
  umask 022
  trap cleanup EXIT
  validate_options
  detect_platform
  readonly VERSION ACTIVATESHELL REMOTE_USER
  check_remote_user_and_group
  check_targets
  work="$(mktemp -d)"
  mkdir -p "${work}/home/.config" "${work}/home/.cache" "${work}/home/.local/state" \
    "${work}/mise/data" "${work}/mise/cache" "${work}/mise/state" "${work}/mise/config"
  install_missing
  resolve_release

  main_existing_ver="$(installed_mise_version "${TARGET}")"
  if [ "${main_existing_ver}" = "${version}" ]; then
    log "mise ${version} is already installed at ${TARGET}; skipping archive download"
    skip_download="true"
  else
    fetch_and_verify
  fi

  stage_all
  commit_install
  log "installed mise ${version} for ${target} (activateShell=${ACTIVATESHELL})"
}

main "$@"
