# shellcheck shell=sh
# Shared POSIX sh test harness and assertions for test/lefthook/. Alpine ships no bash, so compatibility, duplicate,
# and scenario tests avoid dev-container-features-test-lib (which uses bash arrays) and source this file instead.

failed=""

readonly LEFTHOOK_TARGET="/usr/local/bin/lefthook"
readonly LEFTHOOK_SHARE_DIR="/usr/local/share/lefthook-feature"
readonly LEFTHOOK_CONFIG_FILE="${LEFTHOOK_SHARE_DIR}/config"
readonly LEFTHOOK_PREPARE="${LEFTHOOK_SHARE_DIR}/prepare.sh"
readonly LEFTHOOK_BASH_COMP="/usr/local/share/bash-completion/completions/lefthook"
readonly LEFTHOOK_ZSH_COMP="/usr/local/share/zsh/site-functions/_lefthook"
readonly LEFTHOOK_FISH_COMP="/usr/share/fish/vendor_completions.d/lefthook.fish"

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

# Lists failed labels and exits 1, or exits 0 when every check passed. The camelCase name matches the bash library.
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

# Prints the latest lefthook release version without leading "v", read via HEAD without following the redirect.
latest_release() {
  latest_release_loc="$(curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --retry 3 \
    --head --output /dev/null --write-out '%{redirect_url}' \
    https://github.com/evilmartians/lefthook/releases/latest)" || return 1
  if [ -z "${latest_release_loc}" ]; then
    echo 'the latest-release link did not redirect to a release' >&2
    return 1
  fi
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

lefthook_resolves_to_usr_local_bin() {
  resolves_to_path lefthook "${LEFTHOOK_TARGET}"
}

# Checks that path $1 is a regular non-symlink file owned by root with octal mode $2.
file_is_regular_root_mode() {
  file_check_path="$1"
  file_check_mode="$2"
  if [ ! -f "${file_check_path}" ] || [ -L "${file_check_path}" ]; then
    printf '  missing or non-regular file: %s\n' "${file_check_path}"
    return 1
  fi
  file_check_meta="$(stat -c '%u:%a' "${file_check_path}")" || return 1
  if [ "${file_check_meta}" != "0:${file_check_mode}" ]; then
    printf '  %s has uid:mode %s, expected 0:%s\n' "${file_check_path}" "${file_check_meta}" "${file_check_mode}"
    return 1
  fi
}

lefthook_binary_metadata() {
  file_is_regular_root_mode "${LEFTHOOK_TARGET}" 755
}

# Checks that `lefthook version` exits 0 and prints exactly $1.
lefthook_reports_version() {
  lefthook_reports_version_out="$(lefthook version)" || return 1
  printf "  got '%s', expected '%s'\n" "${lefthook_reports_version_out}" "$1"
  [ "${lefthook_reports_version_out}" = "$1" ]
}

# Checks that all three completion files exist as regular root-owned mode 0644 files matching `lefthook completion`,
# and that fish completion contains no `(string=` Go default-value syntax.
completions_match_lefthook() {
  completions_tmp="$(mktemp)" || return 1
  for completions_pair in \
    "bash:${LEFTHOOK_BASH_COMP}" "zsh:${LEFTHOOK_ZSH_COMP}" "fish:${LEFTHOOK_FISH_COMP}"; do
    completions_shell="${completions_pair%%:*}"
    completions_file="${completions_pair#*:}"
    if ! file_is_regular_root_mode "${completions_file}" 644; then
      rm -f "${completions_tmp}"
      return 1
    fi
    if ! lefthook completion "${completions_shell}" >"${completions_tmp}"; then
      printf '  lefthook completion %s failed\n' "${completions_shell}"
      rm -f "${completions_tmp}"
      return 1
    fi
    completions_want="$(sha256sum <"${completions_tmp}" | awk '{ print $1 }')"
    completions_have="$(sha256sum <"${completions_file}" | awk '{ print $1 }')"
    if [ "${completions_want}" != "${completions_have}" ]; then
      printf '  %s differs from lefthook completion %s\n' "${completions_file}" "${completions_shell}"
      rm -f "${completions_tmp}"
      return 1
    fi
  done
  rm -f "${completions_tmp}"
  if grep -Fq '(string=' "${LEFTHOOK_FISH_COMP}"; then
    printf '  %s contains invalid (string= syntax\n' "${LEFTHOOK_FISH_COMP}"
    return 1
  fi
}

# Checks that ${LEFTHOOK_CONFIG_FILE} contains exact line "$1=$2".
config_has() {
  grep -Fxq "$1=$2" "${LEFTHOOK_CONFIG_FILE}"
}

config_file_valid() {
  file_is_regular_root_mode "${LEFTHOOK_CONFIG_FILE}" 644 && config_has installHooks "$1"
}

prepare_hook_valid() {
  file_is_regular_root_mode "${LEFTHOOK_PREPARE}" 755
}

# Neither the remote user's nor root's home holds a file or directory whose name contains "lefthook".
no_lefthook_files_in_homes() {
  no_lefthook_found="$(as_root find "${HOME}" /root -name '*lefthook*' 2>/dev/null)" || return 1
  if [ -n "${no_lefthook_found}" ]; then
    printf '  found:\n%s\n' "${no_lefthook_found}"
    return 1
  fi
}

# Checks that apt, dnf, and apk caches hold no regular files.
package_caches_empty() {
  for package_caches_dir in /var/lib/apt/lists /var/cache/libdnf5 /var/cache/dnf /var/cache/apk; do
    if [ ! -d "${package_caches_dir}" ]; then continue; fi
    package_caches_files="$(as_root find "${package_caches_dir}" -type f)" || return 1
    if [ -n "${package_caches_files}" ]; then
      printf '  files remain under %s:\n%s\n' "${package_caches_dir}" "${package_caches_files}"
      return 1
    fi
  done
}

# Checks that no temporary directory or staged file of install.sh remains.
no_install_leftovers() {
  for no_install_leftovers_path in \
    /tmp/lefthook-feature.* "${TMPDIR:-/tmp}"/lefthook-feature.* \
    /usr/local/bin/.lefthook-feature.* \
    /usr/local/share/lefthook-feature/.lefthook-feature.* \
    /usr/local/share/bash-completion/completions/.lefthook-feature.* \
    /usr/local/share/zsh/site-functions/.lefthook-feature.* \
    /usr/share/fish/vendor_completions.d/.lefthook-feature.*; do
    if as_root test -e "${no_install_leftovers_path}"; then
      printf '  leftover: %s\n' "${no_install_leftovers_path}"
      return 1
    fi
  done
}
