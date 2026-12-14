#!/usr/bin/env bash
# Configures a cloud environment with the repository's pinned tools (.github/actions/setup-tools/action.yml),
# shell environment exports, and git pre-commit hook. Safe to re-run idempotently without interactive input.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_ROOT
readonly SETUP_TOOLS_ACTION="${REPO_ROOT}/.github/actions/setup-tools/action.yml"
readonly BASHRC_FILE="${HOME}/.bashrc"
# shellcheck disable=SC2016 # Preserve $HOME and $PATH literally in ~/.bashrc.
readonly BASHRC_PATH_LINE='export PATH="$HOME/.deno/bin:$HOME/.local/bin:$PATH"'
readonly BASHRC_OPENSPEC_UPDATE_LINE='export OPENSPEC_NO_UPDATE_CHECK=1'
readonly BASHRC_OPENSPEC_TELEMETRY_LINE='export OPENSPEC_TELEMETRY=0'

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

ensure_bashrc_line() {
  local line="$1"

  if ! grep -qxF -- "${line}" "${BASHRC_FILE}"; then
    printf '%s\n' "${line}" >> "${BASHRC_FILE}"
  fi
}

configure_shell() {
  if [[ -f "${BASHRC_FILE}" ]]; then
    # Remove the default interactive-only guard so BASH_ENV non-interactive shells load exports below.
    sed -i '/case \$- in/,/esac/d' "${BASHRC_FILE}"
  else
    : > "${BASHRC_FILE}"
  fi

  ensure_bashrc_line "${BASHRC_PATH_LINE}"
  ensure_bashrc_line "${BASHRC_OPENSPEC_UPDATE_LINE}"
  ensure_bashrc_line "${BASHRC_OPENSPEC_TELEMETRY_LINE}"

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

  if (( ${#missing_packages[@]} == 0 )); then
    return 0
  fi

  uid="$(id -u)"
  if (( uid != 0 )); then
    command -v sudo >/dev/null 2>&1 || fail "sudo is required to install apt packages: ${missing_packages[*]}"
    apt_prefix=(sudo)
  fi

  "${apt_prefix[@]}" env DEBIAN_FRONTEND=noninteractive apt-get update
  "${apt_prefix[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing_packages[@]}"
}

install_deno() {
  local deno_version="$1"
  local current_deno

  current_deno="$(deno --version 2>/dev/null | head -n 1 || true)"
  if [[ "${current_deno}" == "deno ${deno_version#v}" || "${current_deno}" == "deno ${deno_version#v} "* ]]; then
    return 0
  fi

  curl -fsSL https://deno.land/install.sh | CI=1 sh -s -- --no-modify-path "${deno_version}"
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
  npm install --global --no-audit --no-fund "@devcontainers/cli@${devcontainer_version}"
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
