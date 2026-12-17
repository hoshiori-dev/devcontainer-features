# shellcheck shell=sh
# Shared POSIX assertions for mise feature tests across Debian, Ubuntu, Fedora, AlmaLinux, Alpine, openSUSE, and Arch.
# Sourced by test.sh, duplicate.sh, and scenario scripts (do not add set -eu or top-level exit here).

readonly MISE_BIN="/usr/local/bin/mise"
readonly MISE_MAN="/usr/local/share/man/man1/mise.1"
readonly MISE_BASH_COMP="/usr/local/share/bash-completion/completions/mise"
readonly MISE_ZSH_COMP="/usr/local/share/zsh/site-functions/_mise"
readonly MISE_FISH_COMP="/usr/share/fish/vendor_completions.d/mise.fish"
readonly MISE_FISH_ACTIVATE="/usr/share/fish/vendor_conf.d/mise-activate.fish"
readonly MISE_SELF_UPDATE="/usr/local/lib/mise/mise-self-update-instructions.toml"
readonly MISE_PROFILE="/etc/profile.d/mise.sh"
readonly MISE_INIT="/usr/local/share/mise-feature/initialize"
readonly MISE_VOLUME="/var/lib/mise"
readonly MISE_SHIMS="/var/lib/mise/data/shims"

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

# Lists the failed labels and exits 1, or exits 0 when every check passed.
reportResults() {
  if [ -n "${failed}" ]; then
    printf 'Failed tests:%s\n' "${failed}" >&2
    exit 1
  fi
  echo "Test Passed!"
  exit 0
}

# Queries upstream's /releases/latest HTTPS redirect without following it and prints YYYY.M.PATCH.
latest_release() {
  latest_url="$(
    curl --proto '=https' --max-redirs 0 --fail --head --silent --show-error --retry 3 \
      --output /dev/null --write-out '%{redirect_url}' "https://github.com/jdx/mise/releases/latest"
  )"
  latest_url="${latest_url%"$(printf '\r')"}"
  latest_url="${latest_url%%[?#]*}"
  latest_url="${latest_url%/}"
  latest_tag="${latest_url##*/}"
  printf '%s\n' "${latest_tag#v}"
}

# Prints the expected Rust target triple reported by `mise doctor --json` for this container.
expected_target_triple() {
  case "$(uname -m)" in
    x86_64) triple_arch="x86_64" ;;
    aarch64) triple_arch="aarch64" ;;
    *) return 1 ;;
  esac
  for triple_loader in /lib/ld-musl-*.so.1; do
    if [ -e "${triple_loader}" ]; then
      printf '%s-unknown-linux-musl\n' "${triple_arch}"
      return 0
    fi
  done
  printf '%s-unknown-linux-gnu\n' "${triple_arch}"
}

is_root_file_with_mode() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c '%u %g %a' "$1")" = "0 0 $2" ]
}

is_root_dir_with_mode() {
  [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -c '%u %g %a' "$1")" = "0 0 $2" ]
}

dir_is_empty() {
  for dir_item in "$1"/* "$1"/.*; do
    case "${dir_item##*/}" in
      . | ..) continue ;;
    esac
    if [ -e "${dir_item}" ] || [ -L "${dir_item}" ]; then
      return 1
    fi
  done
  return 0
}

mise_resolves_to_usr_local_bin() {
  resolved_path="$(command -v mise)"
  [ -n "${resolved_path}" ] \
    && [ "$(readlink -f "${resolved_path}")" = "${MISE_BIN}" ] \
    && is_root_file_with_mode "${MISE_BIN}" 755
}

mise_reports_version() {
  ver_out="$(mise --version)"
  ver_first="${ver_out%% *}"
  [ "${ver_first}" = "$1" ]
}

env_is_expected() {
  [ "${MISE_DATA_DIR-}" = "/var/lib/mise/data" ] \
    && [ "${MISE_CACHE_DIR-}" = "/var/lib/mise/cache" ] \
    && [ "${MISE_STATE_DIR-}" = "/var/lib/mise/state" ] \
    && [ -z "${MISE_CONFIG_DIR+set}" ] \
    && [ -z "${MISE_TRUSTED_CONFIG_PATHS+set}" ]
}

is_mount() {
  grep -q "^[^ ]* [^ ]* [^ ]* [^ ]* $1 " /proc/self/mountinfo
}

init_script_is_valid() {
  is_root_file_with_mode "${MISE_INIT}" 755
}

profile_snippet_is_valid() {
  is_root_file_with_mode "${MISE_PROFILE}" 644
}

fish_activate_is_valid() {
  is_root_file_with_mode "${MISE_FISH_ACTIVATE}" 644 \
    && grep -q 'status is-interactive' "${MISE_FISH_ACTIVATE}" \
    && grep -q 'MISE_FISH_AUTO_ACTIVATE' "${MISE_FISH_ACTIVATE}" \
    && grep -q '!= "0"' "${MISE_FISH_ACTIVATE}"
}

doctor_json_flat() {
  mise doctor --json | tr '\n\r\t' '   '
}

doctor_matches_expected() {
  doc_target="$(expected_target_triple)"
  doc_json="$(doctor_json_flat)"
  printf '%s\n' "${doc_json}" | grep -q "\"target\": *\"${doc_target}\"" \
    && printf '%s\n' "${doc_json}" | grep -q '"self_update_available": *false' \
    && printf '%s\n' "${doc_json}" | grep -q '"shims_on_path": *true' \
    && printf '%s\n' "${doc_json}" | grep -q '"/var/lib/mise/data"' \
    && printf '%s\n' "${doc_json}" | grep -q '"/var/lib/mise/cache"' \
    && printf '%s\n' "${doc_json}" | grep -q '"/var/lib/mise/state"' \
    && printf '%s\n' "${doc_json}" | grep -q "\"config\": *\"${HOME}/.config/mise"
}

self_update_is_disabled() {
  is_root_file_with_mode "${MISE_SELF_UPDATE}" 644 \
    && su_before="$(stat -c '%i %Y' "${MISE_BIN}")" \
    && ! su_out="$(mise self-update 2>&1)" \
    && [ "$(stat -c '%i %Y' "${MISE_BIN}")" = "${su_before}" ] \
    && printf '%s\n' "${su_out}" | grep -q "devcontainer.json"
}

path_starts_with_shims_once() {
  case "$1" in
    "${MISE_SHIMS}" | "${MISE_SHIMS}":*) ;;
    *) return 1 ;;
  esac
  count="$(printf '%s\n' "$1" | tr ':' '\n' | awk -v s="${MISE_SHIMS}" '$0 == s { c++ } END { print c + 0 }')"
  [ "${count}" = "1" ]
}

# Verifies /etc/profile.d/mise.sh puts shims strictly first and once in a clean login shell.
clean_login_shell_path_ok() {
  # shellcheck disable=SC2016 # ${PATH} intentionally expands inside the login subshell, not here.
  clean_login_out="$(env -i HOME="${HOME}" sh -l -c 'printf "%s\n" "${PATH}"' </dev/null)"
  path_starts_with_shims_once "${clean_login_out}"
}

# Verifies shims appear before all system directories on PATH $1 (allowing only user-local ~/.local/bin and ~/bin
# prepended by distro /root/.bashrc on Fedora/AlmaLinux), and exactly once when $2 is "once".
path_shims_before_system() {
  shims_seen=0
  shims_count=0
  shims_ifs="${IFS}"
  IFS=:
  set -f
  for shims_entry in $1; do
    if [ "${shims_entry}" = "${MISE_SHIMS}" ]; then
      shims_seen=1
      shims_count=$((shims_count + 1))
    elif [ "${shims_seen}" -eq 0 ]; then
      case "${shims_entry}" in
        "${HOME}/.local/bin" | "${HOME}/bin") ;;
        *)
          set +f
          IFS="${shims_ifs}"
          return 1
          ;;
      esac
    fi
  done
  set +f
  IFS="${shims_ifs}"
  if [ "${2-once}" = "once" ]; then
    [ "${shims_count}" -eq 1 ]
  else
    [ "${shims_count}" -ge 1 ]
  fi
}

login_shell_path_ok() {
  # shellcheck disable=SC2016 # ${PATH} intentionally expands inside the login subshell, not here.
  login_out="$("$1" -l -c 'printf "%s\n" "${PATH}"' </dev/null)"
  path_shims_before_system "${login_out}" once
}

shell_doctor_activated_is() {
  shell_bin="$1"
  shell_flag="$2"
  expected_bool="$3"
  doc_out="$(
    unset MISE_SHELL __MISE_DIFF __MISE_SESSION __MISE_ORIG_PATH
    "${shell_bin}" "${shell_flag}" 'mise doctor --json' </dev/null 2>/dev/null | tr '\n\r\t' '   '
  )"
  printf '%s\n' "${doc_out}" | grep -q "\"activated\": *${expected_bool}"
}

member_of_mise() {
  case " $(id -Gn) " in
    *" mise "*) return 0 ;;
    *) return 1 ;;
  esac
}

no_mise_group() {
  ! grep -q "^mise:" /etc/group
}

group_mise_single_member() {
  [ "$(grep -c "^mise:" /etc/group)" = "1" ] \
    && [ "$(awk -F: '$1 == "mise" {print $4}' /etc/group)" = "$(id -un)" ]
}

volume_is_root_755() {
  is_root_dir_with_mode "${MISE_VOLUME}" 755
}

volume_is_group_2775() {
  [ -d "${MISE_VOLUME}" ] && [ ! -L "${MISE_VOLUME}" ] \
    && [ "$(stat -c '%G %a' "${MISE_VOLUME}")" = "mise 2775" ]
}

completions_match() {
  comp_tmp="$(mktemp -d)"
  comp_ok=0
  for comp_shell in bash zsh fish; do
    env -i PATH="${PATH}" HOME="${comp_tmp}" \
      MISE_DATA_DIR="${comp_tmp}/d" MISE_CACHE_DIR="${comp_tmp}/c" \
      MISE_STATE_DIR="${comp_tmp}/s" MISE_CONFIG_DIR="${comp_tmp}/cfg" \
      MISE_OFFLINE=1 MISE_DISABLE_UPDATE_WARNING=1 \
      "${MISE_BIN}" completion "${comp_shell}" > "${comp_tmp}/${comp_shell}" || comp_ok=1
  done
  if [ "${comp_ok}" -eq 0 ]; then
    for comp_pair in \
      "${MISE_BASH_COMP}:${comp_tmp}/bash" \
      "${MISE_ZSH_COMP}:${comp_tmp}/zsh" \
      "${MISE_FISH_COMP}:${comp_tmp}/fish"; do
      comp_dest="${comp_pair%%:*}"
      comp_gen="${comp_pair#*:}"
      if ! is_root_file_with_mode "${comp_dest}" 644; then
        comp_ok=1
        break
      fi
      if [ "$(sha256sum "${comp_dest}" | awk '{print $1}')" != "$(sha256sum "${comp_gen}" | awk '{print $1}')" ]; then
        comp_ok=1
        break
      fi
    done
  fi
  rm -rf "${comp_tmp}"
  return "${comp_ok}"
}

man_page_installed() {
  [ -s "${MISE_MAN}" ] && is_root_file_with_mode "${MISE_MAN}" 644
}

no_install_leftovers() {
  for leftover_dir in /usr/local/bin /usr/local/share/man/man1 \
    /usr/local/share/bash-completion/completions /usr/local/share/zsh/site-functions \
    /usr/share/fish/vendor_completions.d /usr/share/fish/vendor_conf.d \
    /usr/local/lib/mise /etc/profile.d /usr/local/share/mise-feature /etc /etc/zsh; do
    for leftover_item in "${leftover_dir}"/.mise-feature.*; do
      [ -e "${leftover_item}" ] && return 1
    done
  done
  [ ! -e /usr/local/bin/mise.d ]
}

zypp_tree_clean() {
  for zypp_entry in "$1"/*; do
    [ -e "${zypp_entry}" ] || continue
    if [ -d "${zypp_entry}" ]; then
      zypp_tree_clean "${zypp_entry}" || return 1
    else
      case "${zypp_entry}" in
        *.rpm | *.xml | *.solv) return 1 ;;
      esac
    fi
  done
  return 0
}

package_caches_clean() {
  if command -v apt-get >/dev/null 2>&1; then
    for cache_f in /var/lib/apt/lists/*_Packages* /var/lib/apt/lists/*_Sources* \
      /var/lib/apt/lists/*Release* /var/cache/apt/archives/*.deb; do
      [ -e "${cache_f}" ] && return 1
    done
  elif command -v dnf >/dev/null 2>&1; then
    for cache_d in /var/cache/dnf /var/cache/libdnf5; do
      if [ -d "${cache_d}" ] \
        && find "${cache_d}" -type f \( -name 'repomd.xml' -o -name '*.rpm' \) 2>/dev/null | grep -q .; then
        return 1
      fi
    done
  elif command -v apk >/dev/null 2>&1; then
    for cache_f in /var/cache/apk/*; do
      [ -e "${cache_f}" ] && return 1
    done
  elif command -v zypper >/dev/null 2>&1; then
    if [ -d /var/cache/zypp ]; then
      zypp_tree_clean /var/cache/zypp || return 1
    fi
  elif command -v pacman >/dev/null 2>&1; then
    for cache_f in /var/lib/pacman/sync/* /var/cache/pacman/pkg/*; do
      [ -e "${cache_f}" ] && return 1
    done
  fi
  return 0
}
