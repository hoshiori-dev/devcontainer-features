# shellcheck shell=sh
# Shared POSIX assertions for just feature tests across Debian, Ubuntu, Fedora, AlmaLinux, Alpine, openSUSE, and Arch.
# Sourced by test.sh, duplicate.sh, and scenario scripts (do not add set -eu or top-level exit here).

readonly JUST_BIN="/usr/local/bin/just"
readonly JUST_MAN="/usr/local/share/man/man1/just.1"
readonly JUST_BASH_COMP="/usr/local/share/bash-completion/completions/just"
readonly JUST_ZSH_COMP="/usr/local/share/zsh/site-functions/_just"
readonly JUST_FISH_COMP="/usr/share/fish/vendor_completions.d/just.fish"

failed=""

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

# Lists the failed labels and exits 1, or exits 0 when every check passed. The camelCase name is the library's.
reportResults() {
  if [ -n "${failed}" ]; then
    printf 'Failed tests:%s\n' "${failed}" >&2
    exit 1
  fi
  echo "Test Passed!"
  exit 0
}

# Runs a command as root: directly when already root, else through passwordless sudo.
as_root() {
  if [ "$(id -u)" = "0" ]; then
    "$@"
  else
    sudo -n "$@"
  fi
}

# Returns 0 when directory $1 holds no entries other than . and ...
dir_is_empty() {
  for dir_is_empty_item in "$1"/* "$1"/.*; do
    case "${dir_is_empty_item##*/}" in
      . | ..) continue ;;
    esac
    if [ -e "${dir_is_empty_item}" ] || [ -L "${dir_is_empty_item}" ]; then
      return 1
    fi
  done
  return 0
}

# Queries upstream's /releases/latest HTTPS redirect without following it and prints the bare release version.
# Computed at run time: default installs pick whatever release /releases/latest points to during build.
latest_release() {
  latest_release_url="$(
    curl --proto '=https' --max-redirs 0 --fail --head --silent --show-error --retry 3 \
      --output /dev/null --write-out '%{redirect_url}' "https://github.com/casey/just/releases/latest"
  )" || return 1
  latest_release_url="${latest_release_url%"$(printf '\r')"}"
  latest_release_url="${latest_release_url%%[?#]*}"
  latest_release_url="${latest_release_url%/}"
  latest_release_tag="${latest_release_url##*/}"
  if [ -z "${latest_release_tag}" ]; then
    echo 'the latest-release link did not redirect to a release tag' >&2
    return 1
  fi
  printf '%s\n' "${latest_release_tag}"
}

# Returns 0 when $1 is a regular file (not a symlink) owned by root:root with octal mode $2.
is_root_file_with_mode() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c '%u %g %a' "$1")" = "0 0 $2" ]
}

# Verifies `command -v just` resolves (following symlinks) to /usr/local/bin/just (regular file, 0755, root).
just_resolves_to_usr_local_bin() {
  just_resolves_to_usr_local_bin_path="$(command -v just)" || return 1
  printf '  command -v just: %s\n' "${just_resolves_to_usr_local_bin_path}"
  [ -n "${just_resolves_to_usr_local_bin_path}" ] \
    && [ "$(readlink -f "${just_resolves_to_usr_local_bin_path}")" = "${JUST_BIN}" ] \
    && is_root_file_with_mode "${JUST_BIN}" 755
}

# Prints the SHA-256 hex digest of file $1 without a pipeline so a failing sha256sum is never masked.
file_sha256() {
  file_sha256_out="$(sha256sum "$1")" || return 1
  printf '%s\n' "${file_sha256_out%% *}"
}

# Verifies root resolves `just` to /usr/local/bin/just and `just --version` exits 0 (and equals "just $1" if given).
root_resolves_just() {
  # ${resolved} intentionally expands inside the root subshell, not here.
  # shellcheck disable=SC2016
  sudo -n sh -c 'resolved="$(command -v just)" && [ "$(readlink -f "${resolved}")" = "/usr/local/bin/just" ]' \
    || return 1
  root_resolves_just_out="$(sudo -n just --version)" || return 1
  if [ "$#" -ge 1 ]; then
    printf "  root got '%s', expected 'just %s'\n" "${root_resolves_just_out}" "$1"
    [ "${root_resolves_just_out}" = "just $1" ]
  fi
}

# Verifies `just --version` exits 0 and prints "just $1".
just_reports_version() {
  just_reports_version_out="$(just --version)" || return 1
  printf "  got '%s', expected 'just %s'\n" "${just_reports_version_out}" "$1"
  [ "${just_reports_version_out}" = "just $1" ]
}

# Runs a temporary justfile recipe and verifies its output.
just_runs_recipe() {
  just_runs_recipe_dir="$(mktemp -d)" || return 1
  printf 'hello:\n    @printf "hello-from-just\\n"\n' >"${just_runs_recipe_dir}/justfile"
  if ! just_runs_recipe_out="$(cd "${just_runs_recipe_dir}" && just hello)"; then
    rm -rf "${just_runs_recipe_dir}"
    return 1
  fi
  rm -rf "${just_runs_recipe_dir}"
  printf "  recipe output: '%s'\n" "${just_runs_recipe_out}"
  [ "${just_runs_recipe_out}" = "hello-from-just" ]
}

# Verifies /usr/local/share/man/man1/just.1 (0644, root) exists, is non-empty, and matches `just --man`.
man_page_matches() {
  man_page_matches_tmp="$(mktemp -d)" || return 1
  man_page_matches_ok=0
  if ! is_root_file_with_mode "${JUST_MAN}" 644 || [ ! -s "${JUST_MAN}" ]; then
    man_page_matches_ok=1
  elif ! "${JUST_BIN}" --man >"${man_page_matches_tmp}/just.1"; then
    man_page_matches_ok=1
  else
    man_page_matches_actual="$(file_sha256 "${JUST_MAN}")" || man_page_matches_ok=1
    man_page_matches_expected="$(file_sha256 "${man_page_matches_tmp}/just.1")" || man_page_matches_ok=1
    if [ "${man_page_matches_ok}" -eq 0 ] \
      && [ "${man_page_matches_actual}" != "${man_page_matches_expected}" ]; then
      man_page_matches_ok=1
    fi
  fi
  rm -rf "${man_page_matches_tmp}"
  return "${man_page_matches_ok}"
}

# Verifies all three completion files (0644, root) exist, are non-empty, and match `just --completions <shell>`.
completions_match() {
  completions_match_tmp="$(mktemp -d)" || return 1
  completions_match_ok=0
  for completions_match_shell in bash zsh fish; do
    "${JUST_BIN}" --completions "${completions_match_shell}" \
      >"${completions_match_tmp}/${completions_match_shell}" || completions_match_ok=1
  done
  if [ "${completions_match_ok}" -eq 0 ]; then
    for completions_match_pair in \
      "${JUST_BASH_COMP}:${completions_match_tmp}/bash" \
      "${JUST_ZSH_COMP}:${completions_match_tmp}/zsh" \
      "${JUST_FISH_COMP}:${completions_match_tmp}/fish"; do
      completions_match_dest="${completions_match_pair%%:*}"
      completions_match_gen="${completions_match_pair#*:}"
      if ! is_root_file_with_mode "${completions_match_dest}" 644 || [ ! -s "${completions_match_dest}" ]; then
        completions_match_ok=1
        break
      fi
      completions_match_actual="$(file_sha256 "${completions_match_dest}")" || {
        completions_match_ok=1
        break
      }
      completions_match_expected="$(file_sha256 "${completions_match_gen}")" || {
        completions_match_ok=1
        break
      }
      if [ "${completions_match_actual}" != "${completions_match_expected}" ]; then
        completions_match_ok=1
        break
      fi
    done
  fi
  rm -rf "${completions_match_tmp}"
  return "${completions_match_ok}"
}

# Verifies none of the three shell completion files exists (including broken symlinks).
completions_absent() {
  for completions_absent_path in "${JUST_BASH_COMP}" "${JUST_ZSH_COMP}" "${JUST_FISH_COMP}"; do
    if [ -e "${completions_absent_path}" ] || [ -L "${completions_absent_path}" ]; then
      printf '  unexpected completion file: %s\n' "${completions_absent_path}"
      return 1
    fi
  done
  return 0
}

# Returns 0 when directory $1 and its subdirectories hold no entry matching *just* (case-insensitive).
# Pure POSIX traversal without findutils, because opensuse/leap:16.0 ships no find binary.
dir_has_no_just_entries() {
  for dir_has_no_just_entries_item in "$1"/* "$1"/.*; do
    dir_has_no_just_entries_base="${dir_has_no_just_entries_item##*/}"
    case "${dir_has_no_just_entries_base}" in
      . | ..) continue ;;
    esac
    if [ ! -e "${dir_has_no_just_entries_item}" ] && [ ! -L "${dir_has_no_just_entries_item}" ]; then
      continue
    fi
    case "${dir_has_no_just_entries_base}" in
      *[Jj][Uu][Ss][Tt]*)
        printf '  found: %s\n' "${dir_has_no_just_entries_item}"
        return 1
        ;;
    esac
    if [ -d "${dir_has_no_just_entries_item}" ] && [ ! -L "${dir_has_no_just_entries_item}" ]; then
      (dir_has_no_just_entries "${dir_has_no_just_entries_item}") || return 1
    fi
  done
  return 0
}

# Verifies neither the remote user's home nor /root contains files or directories created by the install.
no_just_files_in_homes() {
  dir_has_no_just_entries "${HOME}" || return 1
  if [ "${HOME}" = "/root" ]; then
    return 0
  fi
  if [ "$(id -u)" -eq 0 ] || [ -r /root ]; then
    dir_has_no_just_entries /root || return 1
  elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    # Variables intentionally expand inside the root subshell rather than in this shell.
    # shellcheck disable=SC2016
    sudo -n sh -c '
      scan() {
        for item in "$1"/* "$1"/.*; do
          base="${item##*/}"
          case "${base}" in . | ..) continue ;; esac
          if [ ! -e "${item}" ] && [ ! -L "${item}" ]; then continue; fi
          case "${base}" in
            *[Jj][Uu][Ss][Tt]*)
              printf "  found: %s\n" "${item}"
              return 1
              ;;
          esac
          if [ -d "${item}" ] && [ ! -L "${item}" ]; then
            (scan "${item}") || return 1
          fi
        done
      }
      scan /root
    ' || return 1
  fi
  return 0
}

# Verifies no environment variable starting with JUST_ is set.
no_just_env_vars() {
  no_just_env_vars_set="$(env | grep '^JUST_' || true)"
  if [ -n "${no_just_env_vars_set}" ]; then
    printf '  set:\n%s\n' "${no_just_env_vars_set}"
    return 1
  fi
  return 0
}

# Verifies optional shells, bash-completion, and man were not pulled in on Alpine.
alpine_no_extra_packages() {
  ! command -v bash >/dev/null 2>&1 \
    && ! command -v zsh >/dev/null 2>&1 \
    && ! command -v fish >/dev/null 2>&1 \
    && ! command -v man >/dev/null 2>&1 \
    && [ ! -e /usr/share/bash-completion/bash_completion ]
}

# Verifies no temporary directories or staged files from install.sh remain.
no_install_leftovers() {
  for no_install_leftovers_tmp in /tmp/just-feature.* "${TMPDIR:-/tmp}"/just-feature.*; do
    if [ -e "${no_install_leftovers_tmp}" ] || [ -L "${no_install_leftovers_tmp}" ]; then
      printf '  leftover temp: %s\n' "${no_install_leftovers_tmp}"
      return 1
    fi
  done
  for no_install_leftovers_dir in /usr/local/bin /usr/local/share/man/man1 \
    /usr/local/share/bash-completion/completions /usr/local/share/zsh/site-functions \
    /usr/share/fish/vendor_completions.d; do
    for no_install_leftovers_item in "${no_install_leftovers_dir}"/.just-feature.* \
      "${no_install_leftovers_dir}"/.just.*; do
      if [ -e "${no_install_leftovers_item}" ] || [ -L "${no_install_leftovers_item}" ]; then
        printf '  leftover staged: %s\n' "${no_install_leftovers_item}"
        return 1
      fi
    done
  done
  return 0
}

zypp_tree_clean() {
  for zypp_tree_clean_entry in "$1"/*; do
    [ -e "${zypp_tree_clean_entry}" ] || continue
    if [ -d "${zypp_tree_clean_entry}" ]; then
      zypp_tree_clean "${zypp_tree_clean_entry}" || return 1
    else
      case "${zypp_tree_clean_entry}" in
        *.rpm | *.xml | *.solv) return 1 ;;
      esac
    fi
  done
  return 0
}

# Verifies package manager caches hold no package indexes or downloaded packages.
package_caches_clean() {
  if command -v apt-get >/dev/null 2>&1; then
    for package_caches_clean_file in /var/lib/apt/lists/*_Packages* /var/lib/apt/lists/*_Sources* \
      /var/lib/apt/lists/*Release* /var/cache/apt/archives/*.deb; do
      [ -e "${package_caches_clean_file}" ] && return 1
    done
  elif command -v dnf >/dev/null 2>&1; then
    for package_caches_clean_dir in /var/cache/dnf /var/cache/libdnf5; do
      if [ -d "${package_caches_clean_dir}" ]; then
        package_caches_clean_found="$(
          find "${package_caches_clean_dir}" -type f \( -name 'repomd.xml' -o -name '*.rpm' \) 2>/dev/null || true
        )"
        if [ -n "${package_caches_clean_found}" ]; then
          return 1
        fi
      fi
    done
  elif command -v apk >/dev/null 2>&1; then
    for package_caches_clean_file in /var/cache/apk/*; do
      [ -e "${package_caches_clean_file}" ] && return 1
    done
  elif command -v zypper >/dev/null 2>&1; then
    if [ -d /var/cache/zypp ]; then
      zypp_tree_clean /var/cache/zypp || return 1
    fi
  elif command -v pacman >/dev/null 2>&1; then
    for package_caches_clean_file in /var/lib/pacman/sync/* /var/cache/pacman/pkg/*; do
      [ -e "${package_caches_clean_file}" ] && return 1
    done
  fi
  return 0
}
