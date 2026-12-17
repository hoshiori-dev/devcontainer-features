# shellcheck shell=sh
# Shared POSIX sh test harness and assertions for test/k3d/. Alpine ships no bash, so compatibility and duplicate
# tests avoid dev-container-features-test-lib (which uses bash arrays) and source this file instead.

failed=""

readonly K3D_TARGET="/usr/local/bin/k3d"
readonly K3D_RESET_TARGET="/usr/local/bin/k3d-reset"
readonly K3D_CONFIG="/usr/local/share/k3d-feature/config"
readonly K3D_START="/usr/local/share/k3d-feature/start.sh"
readonly K3D_BASH_COMP="/usr/local/share/bash-completion/completions/k3d"
readonly K3D_ZSH_COMP="/usr/local/share/zsh/site-functions/_k3d"
readonly K3D_FISH_COMP="/usr/share/fish/vendor_completions.d/k3d.fish"

# Runs a command and records the label when it fails: check <label> <command> [args...].
check() {
  check_label="$1"
  shift
  printf "Testing '%s'\n" "${check_label}"
  if "$@"; then
    printf "Passed '%s'\n" "${check_label}"
  else
    printf "FAILED '%s'\n" "${check_label}" >&2
    failed="${failed}
  - ${check_label}"
  fi
}

# Lists failed labels and exits 1, or exits 0 when every check passed.
reportResults() {
  if [ -n "${failed}" ]; then
    printf 'Failed tests:%s\n' "${failed}" >&2
    exit 1
  fi
  echo "Test Passed!"
  exit 0
}

# Runs a command as root directly or via passwordless sudo.
as_root() {
  if [ "$(id -u)" = "0" ]; then
    "$@"
  else
    sudo -n "$@"
  fi
}

# Prints the latest k3d release version without leading "v".
latest_release() {
  latest_release_loc="$(curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --retry 3 \
    --head --output /dev/null --write-out '%{redirect_url}' \
    https://github.com/k3d-io/k3d/releases/latest)" || return 1
  [ -n "${latest_release_loc}" ] || return 1
  latest_release_tag="${latest_release_loc%%[?#]*}"
  latest_release_tag="${latest_release_tag%/}"
  latest_release_tag="${latest_release_tag##*/}"
  printf '%s\n' "${latest_release_tag#v}"
}

# Checks that `command -v $1` resolves (following directory symlinks such as /usr/local/sbin -> bin) to $2.
resolves_to_path() {
  resolves_to_path_found="$(command -v "$1")" || return 1
  printf '  command -v %s: %s\n' "$1" "${resolves_to_path_found}"
  resolves_to_path_dir="$(cd -P "${resolves_to_path_found%/*}" && pwd)" || return 1
  [ "${resolves_to_path_dir}/${resolves_to_path_found##*/}" = "$2" ]
}

k3d_resolves_to_usr_local_bin() {
  resolves_to_path k3d "${K3D_TARGET}"
}

k3d_reset_resolves_to_usr_local_bin() {
  resolves_to_path k3d-reset "${K3D_RESET_TARGET}"
}

run_start_hook() {
  "${K3D_START}"
}

# Checks that `k3d --version` prints "k3d version v$1" on its first line.
k3d_reports_version() {
  k3d_reports_version_out="$(k3d --version)" || return 1
  k3d_reports_version_first="$(printf '%s\n' "${k3d_reports_version_out}" | sed -n 1p)"
  printf "  got '%s', expected 'k3d version v%s'\n" "${k3d_reports_version_first}" "$1"
  [ "${k3d_reports_version_first}" = "k3d version v$1" ]
}

# Checks that all three completion files exist as mode 0644 regular files matching `k3d completion <shell>`.
completions_match_k3d() {
  completions_match_k3d_tmp="$(mktemp)" || return 1
  for completions_match_k3d_pair in \
    "bash:${K3D_BASH_COMP}" "zsh:${K3D_ZSH_COMP}" "fish:${K3D_FISH_COMP}"; do
    completions_match_k3d_shell="${completions_match_k3d_pair%%:*}"
    completions_match_k3d_file="${completions_match_k3d_pair#*:}"
    if [ ! -f "${completions_match_k3d_file}" ] || [ -L "${completions_match_k3d_file}" ]; then
      printf '  missing or non-regular completion file: %s\n' "${completions_match_k3d_file}"
      rm -f "${completions_match_k3d_tmp}"
      return 1
    fi
    completions_match_k3d_mode="$(stat -c '%a' "${completions_match_k3d_file}")"
    if [ "${completions_match_k3d_mode}" != "644" ]; then
      printf '  %s mode is %s, expected 644\n' "${completions_match_k3d_file}" "${completions_match_k3d_mode}"
      rm -f "${completions_match_k3d_tmp}"
      return 1
    fi
    k3d completion "${completions_match_k3d_shell}" >"${completions_match_k3d_tmp}" || {
      rm -f "${completions_match_k3d_tmp}"
      return 1
    }
    completions_match_k3d_want="$(sha256sum <"${completions_match_k3d_tmp}" | awk '{ print $1 }')"
    completions_match_k3d_have="$(sha256sum <"${completions_match_k3d_file}" | awk '{ print $1 }')"
    if [ "${completions_match_k3d_want}" != "${completions_match_k3d_have}" ]; then
      printf '  %s differs from k3d completion %s\n' "${completions_match_k3d_file}" "${completions_match_k3d_shell}"
      rm -f "${completions_match_k3d_tmp}"
      return 1
    fi
  done
  rm -f "${completions_match_k3d_tmp}"
}

# Checks that ${K3D_CONFIG} contains exact line "$1=$2".
config_has() {
  grep -Fxq "$1=$2" "${K3D_CONFIG}"
}

# Checks that apt, dnf, and apk caches hold no regular files.
package_caches_empty() {
  for package_caches_empty_dir in /var/lib/apt/lists /var/cache/libdnf5 /var/cache/apk; do
    if [ ! -d "${package_caches_empty_dir}" ]; then continue; fi
    package_caches_empty_files="$(as_root find "${package_caches_empty_dir}" -type f)" || return 1
    if [ -n "${package_caches_empty_files}" ]; then
      printf '  files remain under %s:\n%s\n' "${package_caches_empty_dir}" "${package_caches_empty_files}"
      return 1
    fi
  done
}

# Checks that no temporary directory or staged file of install.sh remains.
no_install_leftovers() {
  for no_install_leftovers_path in \
    /tmp/k3d-feature.* "${TMPDIR:-/tmp}"/k3d-feature.* \
    /usr/local/bin/.k3d-feature.* \
    /usr/local/share/k3d-feature/.k3d-feature.* \
    /usr/local/share/bash-completion/completions/.k3d-feature.* \
    /usr/local/share/zsh/site-functions/.k3d-feature.* \
    /usr/share/fish/vendor_completions.d/.k3d-feature.*; do
    if as_root test -e "${no_install_leftovers_path}"; then
      printf '  leftover: %s\n' "${no_install_leftovers_path}"
      return 1
    fi
  done
}
