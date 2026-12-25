#!/usr/bin/env bash
# Installs the Typst CLI and, by default, the Tinymist CLI (LSP, preview server, lint, and built-in typstyle formatter)
# from their upstream GitHub release archives to /usr/local/bin, with optional Noto CJK system fonts and offline
# bash, zsh, and fish shell completions.
# Runs as root at image build time; options arrive as environment variables:
#   version: VERSION
#   installTinymist: INSTALLTINYMIST
#   tinymistVersion: TINYMISTVERSION
#   installCjkFonts: INSTALLCJKFONTS
#   installCompletions: INSTALLCOMPLETIONS
set -euo pipefail

readonly MIN_VERSION="0.14.0"
readonly TYPST_RELEASES_URL="https://github.com/typst/typst/releases"
readonly TYPST_LATEST_URL="${TYPST_RELEASES_URL}/latest"
readonly TINYMIST_RELEASES_URL="https://github.com/Myriad-Dreamin/tinymist/releases"
readonly TINYMIST_LATEST_URL="${TINYMIST_RELEASES_URL}/latest"
readonly TYPST_TARGET="/usr/local/bin/typst"
readonly TINYMIST_TARGET="/usr/local/bin/tinymist"
readonly TYPST_BASH_COMPLETION="/usr/local/share/bash-completion/completions/typst"
readonly TYPST_ZSH_COMPLETION="/usr/local/share/zsh/site-functions/_typst"
# fish searches /usr/share/fish/vendor_completions.d rather than /usr/local/share.
readonly TYPST_FISH_COMPLETION="/usr/share/fish/vendor_completions.d/typst.fish"
readonly TINYMIST_BASH_COMPLETION="/usr/local/share/bash-completion/completions/tinymist"
readonly TINYMIST_ZSH_COMPLETION="/usr/local/share/zsh/site-functions/_tinymist"
readonly TINYMIST_FISH_COMPLETION="/usr/share/fish/vendor_completions.d/tinymist.fish"
readonly APT_LISTS_DIR="/var/lib/apt/lists"
readonly STAGING_PREFIX=".typst-feature"
readonly FAMILIES="debian, ubuntu, fedora, almalinux, or arch"

VERSION="${VERSION-latest}"
INSTALLTINYMIST="${INSTALLTINYMIST-true}"
TINYMISTVERSION="${TINYMISTVERSION-latest}"
INSTALLCJKFONTS="${INSTALLCJKFONTS-true}"
INSTALLCOMPLETIONS="${INSTALLCOMPLETIONS-true}"

typst_version=""
tinymist_version=""
resolved_version=""
os_id=""
arch=""
pm=""
skip_typst_download="false"
skip_tinymist_download="false"
work_dir=""
stage_result=""
staged_typst=""
staged_tinymist=""
staged_typst_bash=""
staged_typst_zsh=""
staged_typst_fish=""
staged_tinymist_bash=""
staged_tinymist_zsh=""
staged_tinymist_fish=""

log() {
  printf 'typst: %s\n' "$*"
}

fail() {
  printf 'typst: error: %s\n' "$*" >&2
  exit 1
}

# Removes temporary files and staged targets on every exit, success or failure.
cleanup() {
  local cleanup_file
  for cleanup_file in \
    "${stage_result}" "${staged_typst}" "${staged_tinymist}" \
    "${staged_typst_bash}" "${staged_typst_zsh}" "${staged_typst_fish}" \
    "${staged_tinymist_bash}" "${staged_tinymist_zsh}" "${staged_tinymist_fish}"; do
    if [[ -n "${cleanup_file}" ]]; then rm --force "${cleanup_file}"; fi
  done
  if [[ -n "${work_dir}" ]]; then rm --recursive --force "${work_dir}"; fi
}

# Runs curl over HTTPS only, including redirects, with failing HTTP statuses as errors.
# --retry 3 handles transient network errors.
fetch() {
  curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --retry 3 "$@"
}

# Prints $1 without an optional single leading "v" when it is MAJOR.MINOR.PATCH of decimal numbers without leading
# zeros; otherwise returns 1.
normalize_version() {
  local LC_ALL=C
  local candidate
  [[ "$1" != *$'\n'* ]] || return 1
  candidate="${1#v}"
  [[ "${candidate}" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || return 1
  printf '%s\n' "${candidate}"
}

# Succeeds when normalized version $1 is greater than or equal to normalized version $2.
version_at_least() {
  local a="$1"
  local b="$2"
  local x
  local y
  local _
  for _ in 1 2 3; do
    x="${a%%.*}"
    y="${b%%.*}"
    if (( 10#${x} > 10#${y} )); then return 0; fi
    if (( 10#${x} < 10#${y} )); then return 1; fi
    a="${a#*.}"
    b="${b#*.}"
  done
  return 0
}

# Validates all five options before running any package manager or network request.
# Leaves VERSION mutable until detect_platform reads /etc/os-release, which also assigns VERSION.
validate_options() {
  local hint
  hint="use \"latest\" or MAJOR.MINOR.PATCH without leading zeros (${MIN_VERSION} or newer, optional leading \"v\")"
  case "${INSTALLTINYMIST}" in
    true | false) ;;
    *) fail "option installTinymist is \"${INSTALLTINYMIST}\"; use true or false" ;;
  esac
  case "${INSTALLCJKFONTS}" in
    true | false) ;;
    *) fail "option installCjkFonts is \"${INSTALLCJKFONTS}\"; use true or false" ;;
  esac
  case "${INSTALLCOMPLETIONS}" in
    true | false) ;;
    *) fail "option installCompletions is \"${INSTALLCOMPLETIONS}\"; use true or false" ;;
  esac

  if [[ "${VERSION}" != latest ]]; then
    if ! typst_version="$(normalize_version "${VERSION}")"; then
      fail "option version is \"${VERSION}\"; ${hint}"
    fi
    if ! version_at_least "${typst_version}" "${MIN_VERSION}"; then
      fail "option version is \"${VERSION}\", below the minimum ${MIN_VERSION}; ${hint}"
    fi
  fi

  # Validate tinymistVersion even when installTinymist is false so typos fail immediately.
  if [[ "${TINYMISTVERSION}" != latest ]]; then
    if ! tinymist_version="$(normalize_version "${TINYMISTVERSION}")"; then
      fail "option tinymistVersion is \"${TINYMISTVERSION}\"; ${hint}"
    fi
    if ! version_at_least "${tinymist_version}" "${MIN_VERSION}"; then
      fail "option tinymistVersion is \"${TINYMISTVERSION}\", below the minimum ${MIN_VERSION}; ${hint}"
    fi
  fi
}

# Verifies CPU architecture and glibc distribution, setting ${os_id}, ${arch}, and ${pm}.
# Runs before VERSION becomes readonly because /etc/os-release also defines VERSION.
detect_platform() {
  local machine
  machine="$(uname --machine)"
  case "${machine}" in
    x86_64) arch="x86_64" ;;
    aarch64) arch="aarch64" ;;
    *) fail "unsupported architecture \"${machine}\"; use x86_64 or aarch64" ;;
  esac

  if [[ ! -f /etc/os-release || ! -r /etc/os-release ]]; then
    fail "/etc/os-release is missing or unreadable, so distribution cannot be identified; use ${FAMILIES}"
  fi
  # Read in a subshell because /etc/os-release defines VERSION, which would overwrite the option.
  # shellcheck source=/dev/null
  os_id="$(. /etc/os-release && printf '%s\n' "${ID:-}")"
  case "${os_id}" in
    debian | ubuntu) pm="apt-get" ;;
    fedora | almalinux) pm="dnf" ;;
    arch) pm="pacman" ;;
    *) fail "unsupported distribution \"${os_id}\"; use ${FAMILIES}" ;;
  esac

  if compgen -G '/lib/ld-musl-*' >/dev/null; then
    fail "unsupported musl platform (found /lib/ld-musl-*); use a glibc image (${FAMILIES})"
  fi
  if [[ "${os_id}" == arch && "${arch}" == aarch64 ]]; then
    fail "unsupported platform: Arch Linux on aarch64; use x86_64 or another supported distribution"
  fi
}

# Fails when any managed target path exists as a directory or non-regular file (excluding a symlink to a regular file),
# or when a target's parent directory exists and is not a directory.
check_targets() {
  local target
  local dir
  for target in \
    "${TYPST_TARGET}" "${TINYMIST_TARGET}" \
    "${TYPST_BASH_COMPLETION}" "${TYPST_ZSH_COMPLETION}" "${TYPST_FISH_COMPLETION}" \
    "${TINYMIST_BASH_COMPLETION}" "${TINYMIST_ZSH_COMPLETION}" "${TINYMIST_FISH_COMPLETION}"; do
    if [[ ( -e "${target}" || -L "${target}" ) && ! -f "${target}" ]]; then
      fail "${target} exists and is not a regular file; remove it, then install again"
    fi
    dir="${target%/*}"
    if [[ ( -e "${dir}" || -L "${dir}" ) && ! -d "${dir}" ]]; then
      fail "${dir} exists and is not a directory; remove it, then install again"
    fi
  done
}

# Succeeds when OS package $1 is already installed according to the distribution's local package database.
package_installed() {
  local package="$1"
  local status
  case "${os_id}" in
    debian | ubuntu)
      if ! status="$(dpkg-query --show --showformat='${db:Status-Status}' "${package}" 2>/dev/null)"; then
        return 1
      fi
      [[ "${status}" == installed ]]
      ;;
    fedora | almalinux)
      rpm --query "${package}" >/dev/null 2>&1
      ;;
    arch)
      pacman --query "${package}" >/dev/null 2>&1
      ;;
  esac
}

# Succeeds when a system CA certificate bundle exists and is non-empty.
has_ca_bundle() {
  local bundle
  for bundle in \
    /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem /etc/ssl/cert.pem; do
    if [[ -s "${bundle}" ]]; then return 0; fi
  done
  return 1
}

# Installs only missing prerequisites and requested Noto CJK font packages in one transaction and cleans caches.
install_missing() {
  local packages=()
  local font_packages=()
  local font
  if ! command -v curl >/dev/null 2>&1; then packages+=(curl); fi
  if ! has_ca_bundle; then packages+=(ca-certificates); fi
  if ! command -v tar >/dev/null 2>&1; then packages+=(tar); fi
  if ! command -v xz >/dev/null 2>&1; then
    if [[ "${os_id}" == debian || "${os_id}" == ubuntu ]]; then
      packages+=(xz-utils)
    else
      packages+=(xz)
    fi
  fi
  if ! command -v gzip >/dev/null 2>&1; then packages+=(gzip); fi
  if ! command -v sha256sum >/dev/null 2>&1; then packages+=(coreutils); fi

  if [[ "${INSTALLCJKFONTS}" == true ]]; then
    case "${os_id}" in
      debian | ubuntu) font_packages=(fonts-noto-cjk) ;;
      fedora) font_packages=(google-noto-sans-cjk-fonts google-noto-serif-cjk-fonts) ;;
      # AlmaLinux 10 ships only the variable Serif CJK font package.
      almalinux) font_packages=(google-noto-sans-cjk-fonts google-noto-serif-cjk-vf-fonts) ;;
      arch) font_packages=(noto-fonts-cjk) ;;
    esac
    for font in "${font_packages[@]}"; do
      if ! package_installed "${font}"; then packages+=("${font}"); fi
    done
  fi

  if (( ${#packages[@]} == 0 )); then return 0; fi

  command -v "${pm}" >/dev/null 2>&1 \
    || fail "cannot install missing packages (${packages[*]}): package manager ${pm} is missing"

  log "installing missing packages with ${pm}: ${packages[*]}"
  case "${pm}" in
    apt-get)
      export DEBIAN_FRONTEND=noninteractive
      if ! apt-get update; then
        rm --recursive --force "${APT_LISTS_DIR:?}"/*
        fail "apt-get update failed while installing packages: ${packages[*]}"
      fi
      if ! apt-get install --yes --no-install-recommends "${packages[@]}"; then
        apt-get clean || true
        rm --recursive --force "${APT_LISTS_DIR:?}"/*
        fail "apt-get install failed for packages: ${packages[*]}"
      fi
      apt-get clean
      rm --recursive --force "${APT_LISTS_DIR:?}"/*
      ;;
    dnf)
      if ! dnf install --assumeyes --setopt=install_weak_deps=False "${packages[@]}"; then
        dnf clean all || true
        fail "dnf install failed for packages: ${packages[*]}"
      fi
      dnf clean all
      ;;
    pacman)
      # Arch Linux supports installing packages only together with a full system upgrade.
      if ! pacman --sync --refresh --sysupgrade --noconfirm --needed "${packages[@]}"; then
        find /var/cache/pacman/pkg /var/lib/pacman/sync -mindepth 1 -delete || true
        fail "pacman --sync --refresh --sysupgrade failed for packages: ${packages[*]}"
      fi
      find /var/cache/pacman/pkg /var/lib/pacman/sync -mindepth 1 -delete
      ;;
  esac

  if ! command -v curl >/dev/null 2>&1 || ! has_ca_bundle \
    || ! command -v tar >/dev/null 2>&1 || ! command -v xz >/dev/null 2>&1 \
    || ! command -v gzip >/dev/null 2>&1 || ! command -v sha256sum >/dev/null 2>&1; then
    fail "prerequisites still missing after installing ${packages[*]}"
  fi
}

# Runs a CLI binary in a minimal temporary environment so it never reads or writes under a real HOME directory.
run_isolated() {
  local bin="$1"
  shift
  env -i PATH="${PATH}" HOME="${work_dir}/home" "${bin}" "$@"
}

# Succeeds when $2 is a regular executable (not a symlink) whose version output matches tool $1 at version $3.
installed_tool_matches() {
  local tool="$1"
  local target="$2"
  local expected="$3"
  local out
  local first_line
  if [[ ! -f "${target}" || -L "${target}" || ! -x "${target}" ]]; then
    return 1
  fi
  case "${tool}" in
    typst)
      if ! out="$(run_isolated "${target}" --version 2>/dev/null)"; then
        return 1
      fi
      first_line="${out%%$'\n'*}"
      [[ "${first_line}" == "typst ${expected}" || "${first_line}" == "typst ${expected} "* ]]
      ;;
    tinymist)
      if ! out="$(run_isolated "${target}" -V 2>/dev/null)"; then
        return 1
      fi
      [[ "${out}" == "tinymist ${expected}" ]]
      ;;
    *) return 1 ;;
  esac
}

# Resolves a latest GitHub release HEAD redirect ($2) under $3/tag/v<MAJOR.MINOR.PATCH> (>= MIN_VERSION), storing
# the normalized version in resolved_version. Relies on TLS alone (accepted in openspec/specs/typst/spec.md).
resolve_latest_release() {
  local label="$1"
  local latest_url="$2"
  local releases_url="$3"
  local location
  local tag
  local parsed
  log "resolving latest ${label} release from ${latest_url}"
  if ! location="$(
    fetch --max-redirs 0 --head --output /dev/null --write-out '%{redirect_url}' "${latest_url}"
  )"; then
    fail "cannot resolve latest ${label} release from ${latest_url};" \
      "check network access to github.com, or set an explicit version"
  fi
  location="${location%$'\r'}"
  location="${location%%[?#]*}"
  location="${location%/}"
  case "${location}" in
    "${releases_url}/tag/"*) ;;
    *)
      fail "${latest_url} redirected to \"${location}\"; expected a tag URL under ${releases_url}/tag/"
      ;;
  esac
  tag="${location#"${releases_url}/tag/"}"
  if [[ "${tag}" != v* ]]; then
    fail "${latest_url} redirected to \"${location}\", whose tag \"${tag}\" lacks the required leading \"v\""
  fi
  if ! parsed="$(normalize_version "${tag}")"; then
    fail "${latest_url} redirected to \"${location}\", which does not name a vMAJOR.MINOR.PATCH release"
  fi
  if ! version_at_least "${parsed}" "${MIN_VERSION}"; then
    fail "${latest_url} redirected to \"${location}\", below the minimum ${MIN_VERSION}"
  fi
  resolved_version="${parsed}"
}

# Downloads the static musl typst archive, extracts only typst, and checks --version.
# Upstream publishes no checksum, signature, or attestation; TLS alone is accepted (openspec/specs/typst/spec.md).
fetch_and_verify_typst() {
  local asset="typst-${arch}-unknown-linux-musl.tar.xz"
  local url="${TYPST_RELEASES_URL}/download/v${typst_version}/${asset}"
  local archive="${work_dir}/${asset}"
  local extract_dir="${work_dir}/typst-extract"
  local member="typst-${arch}-unknown-linux-musl/typst"
  local final_url
  local reported
  local first_line

  log "downloading typst ${typst_version} from ${url}"
  final_url="$(
    fetch --location --max-redirs 5 --output "${archive}" --write-out '%{url_effective}' "${url}"
  )" || fail "cannot download ${url}; check that typst release ${typst_version} exists for ${arch}"
  log "downloaded ${url} (final URL: ${final_url%%\?*})"

  mkdir --parents "${extract_dir}"
  tar --extract --xz --no-same-owner --no-same-permissions --no-wildcards \
    --file "${archive}" --directory "${extract_dir}" "${member}" \
    || fail "cannot extract ${member} from ${asset}; check that typst release ${typst_version} is valid"
  [[ -f "${extract_dir}/${member}" && ! -L "${extract_dir}/${member}" ]] \
    || fail "${asset} does not contain ${member} as a regular file"
  chmod 0755 "${extract_dir}/${member}"

  if ! reported="$(run_isolated "${extract_dir}/${member}" --version 2>&1)"; then
    fail "extracted typst binary failed to run --version (expected \"typst ${typst_version}\", got \"${reported}\")"
  fi
  first_line="${reported%%$'\n'*}"
  if [[ "${first_line}" != "typst ${typst_version}" && "${first_line}" != "typst ${typst_version} "* ]]; then
    fail "extracted typst binary reported \"${first_line}\", expected \"typst ${typst_version}\""
  fi
  cp "${extract_dir}/${member}" "${work_dir}/typst"
  chmod 0755 "${work_dir}/typst"
}

# Downloads tinymist and its unsigned .sha256 file (TLS-only risk accepted in openspec/specs/typst/spec.md), verifies
# exactly one matching entry and the SHA-256 digest before extracting only tinymist, and checks -V.
fetch_and_verify_tinymist() {
  local LC_ALL=C
  local asset="tinymist-${arch}-unknown-linux-musl.tar.gz"
  local base_url="${TINYMIST_RELEASES_URL}/download/v${tinymist_version}"
  local checksum_url="${base_url}/${asset}.sha256"
  local archive_url="${base_url}/${asset}"
  local checksum_file="${work_dir}/${asset}.sha256"
  local archive="${work_dir}/${asset}"
  local extract_dir="${work_dir}/tinymist-extract"
  local member="tinymist-${arch}-unknown-linux-musl/tinymist"
  local final_url
  local line
  local digest
  local sep
  local name
  local match_count
  local expected_digest
  local actual_digest
  local reported

  log "downloading tinymist ${tinymist_version} checksum from ${checksum_url}"
  final_url="$(
    fetch --location --max-redirs 5 --output "${checksum_file}" --write-out '%{url_effective}' "${checksum_url}"
  )" || fail "verification failed: cannot download ${checksum_url};" \
    "check that tinymist release ${tinymist_version} exists for ${arch}"
  log "downloaded ${checksum_url} (final URL: ${final_url%%\?*})"

  # Accept both "<64-hex>  <filename>" (text mode) and "<64-hex> *<filename>" (binary mode).
  match_count=0
  expected_digest=""
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%$'\r'}"
    if [[ "${#line}" -eq $(( 66 + ${#asset} )) ]]; then
      digest="${line:0:64}"
      sep="${line:64:2}"
      name="${line:66}"
      if [[ "${digest}" =~ ^[0-9a-fA-F]{64}$ \
        && ( "${sep}" == "  " || "${sep}" == " *" ) \
        && "${name}" == "${asset}" ]]; then
        match_count=$(( match_count + 1 ))
        expected_digest="${digest,,}"
      fi
    fi
  done <"${checksum_file}"
  if [[ "${match_count}" -ne 1 || -z "${expected_digest}" ]]; then
    fail "verification failed: ${asset}.sha256 for tinymist ${tinymist_version} holds ${match_count} entries" \
      "for ${asset}, expected 1"
  fi

  log "downloading tinymist ${tinymist_version} from ${archive_url}"
  final_url="$(
    fetch --location --max-redirs 5 --output "${archive}" --write-out '%{url_effective}' "${archive_url}"
  )" || fail "cannot download ${archive_url}; check that tinymist release ${tinymist_version} exists for ${arch}"
  log "downloaded ${archive_url} (final URL: ${final_url%%\?*})"

  actual_digest="$(sha256sum "${archive}")"
  actual_digest="${actual_digest%% *}"
  if [[ "${actual_digest}" != "${expected_digest}" ]]; then
    fail "verification failed: SHA-256 mismatch for ${asset}" \
      "(expected ${expected_digest}, got ${actual_digest})"
  fi

  mkdir --parents "${extract_dir}"
  tar --extract --gzip --no-same-owner --no-same-permissions --no-wildcards \
    --file "${archive}" --directory "${extract_dir}" "${member}" \
    || fail "cannot extract ${member} from ${asset}; check that tinymist release ${tinymist_version} is valid"
  [[ -f "${extract_dir}/${member}" && ! -L "${extract_dir}/${member}" ]] \
    || fail "${asset} does not contain ${member} as a regular file"
  chmod 0755 "${extract_dir}/${member}"

  if ! reported="$(run_isolated "${extract_dir}/${member}" -V 2>&1)"; then
    fail "extracted tinymist binary failed to run -V" \
      "(expected \"tinymist ${tinymist_version}\", got \"${reported}\")"
  fi
  if [[ "${reported}" != "tinymist ${tinymist_version}" ]]; then
    fail "extracted tinymist binary reported \"${reported}\", expected \"tinymist ${tinymist_version}\""
  fi
  cp "${extract_dir}/${member}" "${work_dir}/tinymist"
  chmod 0755 "${work_dir}/tinymist"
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

# Generates offline completion scripts in ${work_dir} and stages every file to be written beside its destination.
stage_all() {
  local typst_bin="${work_dir}/typst"
  local tinymist_bin="${work_dir}/tinymist"
  if [[ "${skip_typst_download}" == true ]]; then typst_bin="${TYPST_TARGET}"; fi
  if [[ "${skip_tinymist_download}" == true ]]; then tinymist_bin="${TINYMIST_TARGET}"; fi

  if [[ "${INSTALLCOMPLETIONS}" == true ]]; then
    run_isolated "${typst_bin}" completions bash >"${work_dir}/typst.bash" \
      || fail "failed to generate typst bash completion offline"
    run_isolated "${typst_bin}" completions zsh >"${work_dir}/typst.zsh" \
      || fail "failed to generate typst zsh completion offline"
    run_isolated "${typst_bin}" completions fish >"${work_dir}/typst.fish" \
      || fail "failed to generate typst fish completion offline"
    if [[ ! -s "${work_dir}/typst.bash" || ! -s "${work_dir}/typst.zsh" || ! -s "${work_dir}/typst.fish" ]]; then
      fail "generated typst shell completion output was empty"
    fi
    if [[ "${INSTALLTINYMIST}" == true ]]; then
      run_isolated "${tinymist_bin}" completion bash >"${work_dir}/tinymist.bash" \
        || fail "failed to generate tinymist bash completion offline"
      run_isolated "${tinymist_bin}" completion zsh >"${work_dir}/tinymist.zsh" \
        || fail "failed to generate tinymist zsh completion offline"
      run_isolated "${tinymist_bin}" completion fish >"${work_dir}/tinymist.fish" \
        || fail "failed to generate tinymist fish completion offline"
      if [[ ! -s "${work_dir}/tinymist.bash" \
        || ! -s "${work_dir}/tinymist.zsh" \
        || ! -s "${work_dir}/tinymist.fish" ]]; then
        fail "generated tinymist shell completion output was empty"
      fi
    fi
  fi

  if [[ "${skip_typst_download}" != true ]]; then
    stage_beside "${TYPST_TARGET}" 0755 "${work_dir}/typst"
    staged_typst="${stage_result}"
    stage_result=""
  fi
  if [[ "${INSTALLTINYMIST}" == true && "${skip_tinymist_download}" != true ]]; then
    stage_beside "${TINYMIST_TARGET}" 0755 "${work_dir}/tinymist"
    staged_tinymist="${stage_result}"
    stage_result=""
  fi
  if [[ "${INSTALLCOMPLETIONS}" == true ]]; then
    stage_beside "${TYPST_BASH_COMPLETION}" 0644 "${work_dir}/typst.bash"
    staged_typst_bash="${stage_result}"
    stage_result=""
    stage_beside "${TYPST_ZSH_COMPLETION}" 0644 "${work_dir}/typst.zsh"
    staged_typst_zsh="${stage_result}"
    stage_result=""
    stage_beside "${TYPST_FISH_COMPLETION}" 0644 "${work_dir}/typst.fish"
    staged_typst_fish="${stage_result}"
    stage_result=""
    if [[ "${INSTALLTINYMIST}" == true ]]; then
      stage_beside "${TINYMIST_BASH_COMPLETION}" 0644 "${work_dir}/tinymist.bash"
      staged_tinymist_bash="${stage_result}"
      stage_result=""
      stage_beside "${TINYMIST_ZSH_COMPLETION}" 0644 "${work_dir}/tinymist.zsh"
      staged_tinymist_zsh="${stage_result}"
      stage_result=""
      stage_beside "${TINYMIST_FISH_COMPLETION}" 0644 "${work_dir}/tinymist.fish"
      staged_tinymist_fish="${stage_result}"
      stage_result=""
    fi
  fi
}

# Atomically moves all staged files into place and removes disabled tinymist or completion files afterward.
commit_install() {
  if [[ -n "${staged_typst}" ]]; then
    mv --force "${staged_typst}" "${TYPST_TARGET}"
    staged_typst=""
  fi
  if [[ -n "${staged_tinymist}" ]]; then
    mv --force "${staged_tinymist}" "${TINYMIST_TARGET}"
    staged_tinymist=""
  fi
  if [[ "${INSTALLCOMPLETIONS}" == true ]]; then
    if [[ -n "${staged_typst_bash}" ]]; then
      mv --force "${staged_typst_bash}" "${TYPST_BASH_COMPLETION}"
      staged_typst_bash=""
    fi
    if [[ -n "${staged_typst_zsh}" ]]; then
      mv --force "${staged_typst_zsh}" "${TYPST_ZSH_COMPLETION}"
      staged_typst_zsh=""
    fi
    if [[ -n "${staged_typst_fish}" ]]; then
      mv --force "${staged_typst_fish}" "${TYPST_FISH_COMPLETION}"
      staged_typst_fish=""
    fi
    if [[ "${INSTALLTINYMIST}" == true ]]; then
      if [[ -n "${staged_tinymist_bash}" ]]; then
        mv --force "${staged_tinymist_bash}" "${TINYMIST_BASH_COMPLETION}"
        staged_tinymist_bash=""
      fi
      if [[ -n "${staged_tinymist_zsh}" ]]; then
        mv --force "${staged_tinymist_zsh}" "${TINYMIST_ZSH_COMPLETION}"
        staged_tinymist_zsh=""
      fi
      if [[ -n "${staged_tinymist_fish}" ]]; then
        mv --force "${staged_tinymist_fish}" "${TINYMIST_FISH_COMPLETION}"
        staged_tinymist_fish=""
      fi
    fi
  else
    rm --force \
      "${TYPST_BASH_COMPLETION}" "${TYPST_ZSH_COMPLETION}" "${TYPST_FISH_COMPLETION}" \
      "${TINYMIST_BASH_COMPLETION}" "${TINYMIST_ZSH_COMPLETION}" "${TINYMIST_FISH_COMPLETION}"
  fi

  if [[ "${INSTALLTINYMIST}" == false ]]; then
    rm --force \
      "${TINYMIST_TARGET}" \
      "${TINYMIST_BASH_COMPLETION}" "${TINYMIST_ZSH_COMPLETION}" "${TINYMIST_FISH_COMPLETION}"
  fi
}

main() {
  umask 022
  trap cleanup EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  validate_options
  detect_platform
  readonly VERSION INSTALLTINYMIST TINYMISTVERSION INSTALLCJKFONTS INSTALLCOMPLETIONS
  check_targets
  install_missing

  work_dir="$(mktemp --directory "${TMPDIR:-/tmp}/typst-feature.XXXXXX")"
  mkdir --parents "${work_dir}/home"

  if [[ "${VERSION}" == latest ]]; then
    resolve_latest_release "typst" "${TYPST_LATEST_URL}" "${TYPST_RELEASES_URL}"
    typst_version="${resolved_version}"
  fi
  if installed_tool_matches "typst" "${TYPST_TARGET}" "${typst_version}"; then
    log "typst ${typst_version} is already installed at ${TYPST_TARGET}; skipping archive download"
    skip_typst_download="true"
  else
    fetch_and_verify_typst
  fi

  if [[ "${INSTALLTINYMIST}" == true ]]; then
    if [[ "${TINYMISTVERSION}" == latest ]]; then
      resolve_latest_release "tinymist" "${TINYMIST_LATEST_URL}" "${TINYMIST_RELEASES_URL}"
      tinymist_version="${resolved_version}"
    fi
    if installed_tool_matches "tinymist" "${TINYMIST_TARGET}" "${tinymist_version}"; then
      log "tinymist ${tinymist_version} is already installed at ${TINYMIST_TARGET}; skipping archive download"
      skip_tinymist_download="true"
    else
      fetch_and_verify_tinymist
    fi
  fi

  stage_all
  commit_install
  log "installed typst ${typst_version} for ${arch} to ${TYPST_TARGET}" \
    "(installTinymist=${INSTALLTINYMIST}, installCjkFonts=${INSTALLCJKFONTS}," \
    "installCompletions=${INSTALLCOMPLETIONS})"
}

main "$@"
