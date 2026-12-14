#!/usr/bin/env bash
# Configures a cloud environment with the repository's pinned tools (.github/actions/setup-tools/action.yml),
# shell environment exports, and git pre-commit hook. Expects Debian/Ubuntu with apt-get, npm, git, and sha256sum;
# installs curl, unzip, shellcheck, git-lfs, and pipx (when pipx and uv are absent) via apt-get, and verifies Deno
# against official GitHub Release SHA-256 checksums. Safe to re-run idempotently without interactive input.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_ROOT
readonly SETUP_TOOLS_ACTION="${REPO_ROOT}/.github/actions/setup-tools/action.yml"
readonly DENO_RELEASES_URL="https://github.com/denoland/deno/releases/download"
readonly BASHRC_FILE="${HOME}/.bashrc"
readonly BASHRC_MARKER_START='# >>> devcontainer-features environment >>>'
readonly BASHRC_MARKER_END='# <<< devcontainer-features environment <<<'
# shellcheck disable=SC2016 # Preserve $HOME and $PATH literally in ~/.bashrc.
readonly BASHRC_PATH_LINE='export PATH="$HOME/.deno/bin:$HOME/.local/bin:$PATH"'
readonly BASHRC_OPENSPEC_UPDATE_LINE='export OPENSPEC_NO_UPDATE_CHECK=1'
readonly BASHRC_OPENSPEC_TELEMETRY_LINE='export OPENSPEC_TELEMETRY=0'

tmp_dir=""
staged_deno=""

cleanup() {
  local status=$?

  if [[ -n "${staged_deno}" ]]; then
    rm -f "${staged_deno}"
  fi
  if [[ -n "${tmp_dir}" ]]; then
    rm -rf "${tmp_dir}"
  fi
  return "${status}"
}

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

configure_shell() {
  local expected_block
  local current_head=""

  expected_block="$(printf '%s\n%s\n%s\n%s\n%s' \
    "${BASHRC_MARKER_START}" \
    "${BASHRC_PATH_LINE}" \
    "${BASHRC_OPENSPEC_UPDATE_LINE}" \
    "${BASHRC_OPENSPEC_TELEMETRY_LINE}" \
    "${BASHRC_MARKER_END}")"

  if [[ -f "${BASHRC_FILE}" ]]; then
    current_head="$(head -n 5 "${BASHRC_FILE}")"
    if [[ "${current_head}" != "${expected_block}" ]]; then
      printf '%s\n' "${expected_block}" > "${tmp_dir}/bashrc"
      if grep -qxF -- "${BASHRC_MARKER_START}" "${BASHRC_FILE}" \
        && grep -qxF -- "${BASHRC_MARKER_END}" "${BASHRC_FILE}"; then
        awk -v start="${BASHRC_MARKER_START}" -v end="${BASHRC_MARKER_END}" '
          $0 == start { skip = 1; next }
          skip && $0 == end { skip = 0; next }
          !skip { print }
        ' "${BASHRC_FILE}" >> "${tmp_dir}/bashrc"
      else
        cat "${BASHRC_FILE}" >> "${tmp_dir}/bashrc"
      fi
      cat "${tmp_dir}/bashrc" > "${BASHRC_FILE}"
    fi
  else
    printf '%s\n' "${expected_block}" > "${BASHRC_FILE}"
  fi

  export PATH="${HOME}/.deno/bin:${HOME}/.local/bin:${PATH}"
  export OPENSPEC_NO_UPDATE_CHECK=1
  export OPENSPEC_TELEMETRY=0
}

read_pin() {
  local pattern="$1"
  local label="$2"
  local value

  [[ -f "${SETUP_TOOLS_ACTION}" ]] || fail "missing ${SETUP_TOOLS_ACTION}"
  value="$(sed -n "${pattern}" "${SETUP_TOOLS_ACTION}")"
  [[ -n "${value}" ]] || fail "missing ${label} pin in ${SETUP_TOOLS_ACTION}"
  printf '%s\n' "${value}"
}

install_apt_packages() {
  local -a missing_packages=()
  local -a apt_prefix=()
  local uid

  if ! command -v shellcheck >/dev/null 2>&1; then
    missing_packages+=(shellcheck)
  fi
  if ! command -v git-lfs >/dev/null 2>&1; then
    missing_packages+=(git-lfs)
  fi
  if ! command -v curl >/dev/null 2>&1; then
    missing_packages+=(curl)
  fi
  if ! command -v unzip >/dev/null 2>&1; then
    missing_packages+=(unzip)
  fi
  if ! command -v pipx >/dev/null 2>&1 && ! command -v uv >/dev/null 2>&1; then
    missing_packages+=(pipx)
  fi

  if (( ${#missing_packages[@]} == 0 )); then
    return 0
  fi

  uid="$(id -u)"
  if (( uid != 0 )); then
    command -v sudo >/dev/null 2>&1 || fail "sudo is required to install apt packages: ${missing_packages[*]}"
    apt_prefix=(sudo -n)
  fi

  "${apt_prefix[@]}" env DEBIAN_FRONTEND=noninteractive apt-get update
  "${apt_prefix[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing_packages[@]}"
}

fetch_file() {
  local url="$1"
  local dest="$2"

  curl --proto '=https' --proto-redir '=https' --fail --silent --show-error \
    --location --retry 3 --connect-timeout 30 --output "${dest}" "${url}"
}

read_checksum() {
  local file="$1"
  local expected_name="$2"
  local line
  local -a lines=()

  mapfile -t lines < "${file}"
  if (( ${#lines[@]} != 1 )); then
    fail "${file} must contain one checksum line, found ${#lines[@]}"
  fi

  line="${lines[0]%$'\r'}"
  if [[ ! "${line}" =~ ^([0-9A-Fa-f]{64})\ [\ *](.+)$ || "${BASH_REMATCH[2]}" != "${expected_name}" ]]; then
    fail "unexpected checksum format in ${file} for ${expected_name}"
  fi

  printf '%s\n' "${BASH_REMATCH[1],,}"
}

install_deno() {
  local deno_version="$1"
  local expected_version="${deno_version#v}"
  local current_deno machine target base archive archive_sum exe_sum
  local archive_expected exe_expected sum archive_actual exe_actual
  local deno_bin_dir="${HOME}/.deno/bin"
  local extract_dir="${tmp_dir}/deno-extract"
  local staged_version

  current_deno="$(deno --version 2>/dev/null | head -n 1 || true)"
  if [[ "${current_deno}" == "deno ${expected_version}" || "${current_deno}" == "deno ${expected_version} "* ]]; then
    return 0
  fi

  command -v curl >/dev/null 2>&1 || fail "curl is required to install deno"
  command -v unzip >/dev/null 2>&1 || fail "unzip is required to install deno"
  command -v sha256sum >/dev/null 2>&1 || fail "sha256sum is required to verify deno"

  machine="$(uname -m)"
  case "${machine}" in
    x86_64) target="x86_64-unknown-linux-gnu" ;;
    aarch64 | arm64) target="aarch64-unknown-linux-gnu" ;;
    *) fail "unsupported architecture for deno: ${machine}" ;;
  esac

  base="${DENO_RELEASES_URL}/${deno_version}"
  archive="deno-${target}.zip"
  archive_sum="${archive}.sha256sum"
  exe_sum="deno-${target}.sha256sum"

  fetch_file "${base}/${archive_sum}" "${tmp_dir}/${archive_sum}"
  fetch_file "${base}/${exe_sum}" "${tmp_dir}/${exe_sum}"
  archive_expected="$(read_checksum "${tmp_dir}/${archive_sum}" "${archive}")"
  exe_expected="$(read_checksum "${tmp_dir}/${exe_sum}" deno)"

  fetch_file "${base}/${archive}" "${tmp_dir}/${archive}"
  sum="$(sha256sum "${tmp_dir}/${archive}")"
  archive_actual="${sum%% *}"
  if [[ "${archive_actual}" != "${archive_expected}" ]]; then
    fail "checksum mismatch for ${archive}: expected ${archive_expected}, got ${archive_actual}"
  fi

  rm -rf "${extract_dir}"
  mkdir -p "${extract_dir}"
  unzip -q "${tmp_dir}/${archive}" deno -d "${extract_dir}"
  if [[ ! -f "${extract_dir}/deno" || -L "${extract_dir}/deno" ]]; then
    fail "${archive} does not contain a regular deno binary"
  fi

  sum="$(sha256sum "${extract_dir}/deno")"
  exe_actual="${sum%% *}"
  if [[ "${exe_actual}" != "${exe_expected}" ]]; then
    fail "checksum mismatch for extracted deno binary: expected ${exe_expected}, got ${exe_actual}"
  fi

  mkdir -p "${deno_bin_dir}"
  staged_deno="$(mktemp "${deno_bin_dir}/.deno.XXXXXX")"
  cp "${extract_dir}/deno" "${staged_deno}"
  chmod 0755 "${staged_deno}"
  staged_version="$("${staged_deno}" --version 2>/dev/null | head -n 1 || true)"
  if [[ "${staged_version}" != "deno ${expected_version}" ]] \
    && [[ "${staged_version}" != "deno ${expected_version} "* ]]; then
    fail "verified deno binary reported \"${staged_version}\", expected deno ${expected_version}"
  fi
  mv -f "${staged_deno}" "${deno_bin_dir}/deno"
  staged_deno=""
}

install_python_package() {
  local package_spec="$1"
  local force_flag="${2:-}"

  if command -v pipx >/dev/null 2>&1; then
    if [[ "${force_flag}" == "--force" ]]; then
      pipx install --force "${package_spec}"
    else
      pipx install "${package_spec}"
    fi
    return 0
  fi

  if command -v uv >/dev/null 2>&1; then
    if [[ "${force_flag}" == "--force" ]]; then
      uv tool install --force "${package_spec}"
    else
      uv tool install "${package_spec}"
    fi
    return 0
  fi

  fail "pipx or uv is required to install ${package_spec}"
}

install_python_tools() {
  local just_version="$1"
  local current_just

  current_just="$(just --version 2>/dev/null || true)"
  if [[ "${current_just}" != "just ${just_version}" ]]; then
    install_python_package "rust-just==${just_version}" --force
  fi

  if ! command -v pre-commit >/dev/null 2>&1; then
    install_python_package pre-commit
  fi

  if ! command -v uv >/dev/null 2>&1; then
    install_python_package uv
  fi
}

install_devcontainer_cli() {
  local devcontainer_version="$1"
  local current_devcontainer

  current_devcontainer="$(devcontainer --version 2>/dev/null || true)"
  if [[ "${current_devcontainer}" == "${devcontainer_version}" ]]; then
    return 0
  fi

  command -v npm >/dev/null 2>&1 || fail "npm is required to install @devcontainers/cli"
  mkdir -p "${HOME}/.local"
  npm install --global --prefix "${HOME}/.local" --no-audit --no-fund "@devcontainers/cli@${devcontainer_version}"
}

install_openspec() {
  local openspec_package="$1"
  local openspec_version="${openspec_package##*@}"
  local openspec_bin="${HOME}/.deno/bin/openspec"
  local current_openspec=""

  if [[ -x "${openspec_bin}" ]]; then
    current_openspec="$(OPENSPEC_NO_UPDATE_CHECK=1 OPENSPEC_TELEMETRY=0 "${openspec_bin}" --version 2>/dev/null || true)"
  fi

  if [[ "${current_openspec}" == "${openspec_version}" ]] \
    && grep -Fq -- '--allow-net=edge.openspec.dev' "${openspec_bin}" 2>/dev/null; then
    return 0
  fi

  deno install --global --force \
    --allow-read \
    --allow-write \
    --allow-env \
    --allow-sys=cpus,homedir,uid \
    --allow-net=edge.openspec.dev \
    "${openspec_package}"
}

install_git_hooks() {
  if git -C "${REPO_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    (cd "${REPO_ROOT}" && pre-commit install)
  fi
}

main() {
  local deno_version
  local just_version
  local devcontainer_version
  local openspec_package

  tmp_dir="$(mktemp -d)"
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  configure_shell

  deno_version="$(read_pin 's/^[[:space:]]*deno-version:[[:space:]]*\(v[0-9][0-9.]*\)[[:space:]]*$/\1/p' deno)"
  just_version="$(read_pin 's/.*rust-just==\([0-9][0-9.]*\).*/\1/p' just)"
  devcontainer_version="$(read_pin 's/.*@devcontainers\/cli@\([0-9][0-9.]*\).*/\1/p' devcontainer)"
  openspec_package="$(read_pin 's/^[[:space:]]*\(npm:@fission-ai\/openspec@[0-9][0-9.]*\)[[:space:]]*$/\1/p' openspec)"

  install_apt_packages
  install_deno "${deno_version}"
  install_python_tools "${just_version}"
  install_devcontainer_cli "${devcontainer_version}"
  install_openspec "${openspec_package}"
  install_git_hooks
}

main "$@"
