# shellcheck shell=bash
# Shared bash assertions for typst feature tests across Ubuntu, Debian, Fedora, AlmaLinux, and Arch Linux.
# Sourced after dev-container-features-test-lib by test.sh, duplicate.sh, and scenario scripts.

readonly TYPST_BIN="/usr/local/bin/typst"
readonly TINYMIST_BIN="/usr/local/bin/tinymist"
readonly TYPST_BASH_COMP="/usr/local/share/bash-completion/completions/typst"
readonly TYPST_ZSH_COMP="/usr/local/share/zsh/site-functions/_typst"
# fish searches /usr/share/fish/vendor_completions.d rather than /usr/local/share.
readonly TYPST_FISH_COMP="/usr/share/fish/vendor_completions.d/typst.fish"
readonly TINYMIST_BASH_COMP="/usr/local/share/bash-completion/completions/tinymist"
readonly TINYMIST_ZSH_COMP="/usr/local/share/zsh/site-functions/_tinymist"
readonly TINYMIST_FISH_COMP="/usr/share/fish/vendor_completions.d/tinymist.fish"

readonly TYPST_LATEST_URL="https://github.com/typst/typst/releases/latest"
readonly TINYMIST_LATEST_URL="https://github.com/Myriad-Dreamin/tinymist/releases/latest"

# Runs a command as root: directly when already root, else through passwordless sudo.
as_root() {
  if [[ "$(id -u)" -eq 0 ]]; then
    "$@"
  else
    sudo -n "$@"
  fi
}

# Returns 0 when directory $1 holds no entries other than . and ..
dir_is_empty() {
  local item
  for item in "$1"/* "$1"/.*; do
    case "${item##*/}" in
      . | ..) continue ;;
    esac
    if [[ -e "${item}" || -L "${item}" ]]; then
      return 1
    fi
  done
  return 0
}

# Returns 0 when $1 is a regular file (not a symlink) owned by root:root with octal mode $2.
is_root_file_with_mode() {
  local mode
  [[ -f "$1" && ! -L "$1" ]] || return 1
  mode="$(stat -c '%u %g %a' "$1")" || return 1
  [[ "${mode}" == "0 0 $2" ]]
}

# Prints the SHA-256 hex digest of file $1 without a pipeline so a failing sha256sum is never masked.
file_sha256() {
  local out
  out="$(sha256sum "$1")" || return 1
  printf '%s\n' "${out%% *}"
}

# Queries a GitHub /releases/latest HTTPS redirect without following it and prints the bare version (without leading v).
# Computed at run time: default installs pick whatever release /releases/latest points to during build.
latest_release_from() {
  local latest_url="$1"
  local prefix="$2"
  local redirect_url
  local tag
  redirect_url="$(
    curl --proto '=https' --max-redirs 0 --fail --head --silent --show-error --retry 3 \
      --output /dev/null --write-out '%{redirect_url}' "${latest_url}"
  )" || return 1
  redirect_url="${redirect_url%$'\r'}"
  redirect_url="${redirect_url%%[?#]*}"
  redirect_url="${redirect_url%/}"
  if [[ "${redirect_url}" != "${prefix}"v* ]]; then
    printf 'unexpected latest-release redirect for %s: %s\n' "${latest_url}" "${redirect_url}" >&2
    return 1
  fi
  tag="${redirect_url#"${prefix}v"}"
  if [[ ! "${tag}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'unexpected latest-release tag for %s: %s\n' "${latest_url}" "${redirect_url}" >&2
    return 1
  fi
  printf '%s\n' "${tag}"
}

latest_typst_release() {
  latest_release_from "${TYPST_LATEST_URL}" "https://github.com/typst/typst/releases/tag/"
}

latest_tinymist_release() {
  latest_release_from "${TINYMIST_LATEST_URL}" "https://github.com/Myriad-Dreamin/tinymist/releases/tag/"
}

# Verifies `command -v $1` resolves (following symlinks) to regular root-owned 0755 file $2.
binary_resolves_to() {
  local name="$1"
  local target="$2"
  local found
  local resolved
  found="$(command -v "${name}")" || return 1
  printf '  command -v %s: %s\n' "${name}" "${found}"
  resolved="$(readlink -f "${found}")" || return 1
  [[ "${resolved}" == "${target}" ]] && is_root_file_with_mode "${target}" 755
}

typst_resolves_to_usr_local_bin() {
  binary_resolves_to typst "${TYPST_BIN}"
}

tinymist_resolves_to_usr_local_bin() {
  binary_resolves_to tinymist "${TINYMIST_BIN}"
}

# Verifies `typst --version` exits 0 and starts with "typst $1" (exact token boundary).
typst_reports_version() {
  local expected="$1"
  local out
  local first_line
  out="$(typst --version)" || return 1
  first_line="${out%%$'\n'*}"
  printf "  got '%s', expected prefix 'typst %s'\n" "${first_line}" "${expected}"
  [[ "${first_line}" == "typst ${expected}" || "${first_line}" == "typst ${expected} "* ]]
}

# Verifies `tinymist -V` equals "tinymist $1".
tinymist_reports_version() {
  local expected="$1"
  local out
  out="$(tinymist -V)" || return 1
  printf "  got '%s', expected 'tinymist %s'\n" "${out}" "${expected}"
  [[ "${out}" == "tinymist ${expected}" ]]
}

# Verifies root resolves `typst` to /usr/local/bin/typst and reports version $1.
root_resolves_typst() {
  local expected="$1"
  local out
  local first_line
  # ${resolved} intentionally expands inside the root subshell, not here.
  # shellcheck disable=SC2016
  sudo -n bash -c 'resolved="$(command -v typst)" && [[ "$(readlink -f "${resolved}")" == "/usr/local/bin/typst" ]]' \
    || return 1
  out="$(sudo -n typst --version)" || return 1
  first_line="${out%%$'\n'*}"
  printf "  root got '%s', expected prefix 'typst %s'\n" "${first_line}" "${expected}"
  [[ "${first_line}" == "typst ${expected}" || "${first_line}" == "typst ${expected} "* ]]
}

# Verifies root resolves `tinymist` to /usr/local/bin/tinymist and reports version $1.
root_resolves_tinymist() {
  local expected="$1"
  local out
  # ${resolved} intentionally expands inside the root subshell, not here.
  # shellcheck disable=SC2016
  sudo -n bash -c \
    'resolved="$(command -v tinymist)" && [[ "$(readlink -f "${resolved}")" == "/usr/local/bin/tinymist" ]]' \
    || return 1
  out="$(sudo -n tinymist -V)" || return 1
  printf "  root got '%s', expected 'tinymist %s'\n" "${out}" "${expected}"
  [[ "${out}" == "tinymist ${expected}" ]]
}

# Verifies passwordless sudo is available when running as a non-root user.
can_sudo_root() {
  [[ "$(id -u)" -ne 0 ]] && command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null
}

# Verifies `tinymist` is neither on PATH nor present at /usr/local/bin/tinymist.
tinymist_absent() {
  if command -v tinymist >/dev/null 2>&1; then
    printf '  unexpected tinymist on PATH: %s\n' "$(command -v tinymist)"
    return 1
  fi
  if [[ -e "${TINYMIST_BIN}" || -L "${TINYMIST_BIN}" ]]; then
    printf '  unexpected file: %s\n' "${TINYMIST_BIN}"
    return 1
  fi
  return 0
}

# Verifies Noto CJK Sans and Serif families (SC and JP) are discoverable by `typst fonts`.
cjk_fonts_listed() {
  local fonts
  local family
  fonts="$(typst fonts)" || return 1
  for family in "Noto Sans CJK SC" "Noto Serif CJK SC" "Noto Sans CJK JP" "Noto Serif CJK JP"; do
    if ! printf '%s\n' "${fonts}" | grep -qxF "${family}"; then
      printf '  missing font family in typst fonts: %s\n' "${family}"
      return 1
    fi
  done
  return 0
}

# Verifies no Noto CJK font families are discoverable by `typst fonts`.
cjk_fonts_absent() {
  local fonts
  local found
  fonts="$(typst fonts)" || return 1
  found="$(printf '%s\n' "${fonts}" | grep -F 'Noto' | grep -F 'CJK' || true)"
  if [[ -n "${found}" ]]; then
    printf '  unexpected Noto CJK fonts:\n%s\n' "${found}"
    return 1
  fi
  return 0
}

# Compiles a document explicitly selecting Noto Serif CJK SC and Noto Sans CJK JP to a nonempty PDF.
compiles_cjk_pdf() {
  local work
  local status=0
  work="$(mktemp -d)" || return 1
  cat <<'EOF' >"${work}/cjk.typ"
#set text(font: "Noto Serif CJK SC", lang: "zh")
= 中文测试
你好世界，简体中文排版测试。

#set text(font: "Noto Sans CJK JP", lang: "ja")
= 日本語テスト
こんにちは世界、日本語の組版テスト。
EOF
  if ! typst compile "${work}/cjk.typ" "${work}/cjk.pdf"; then
    status=1
  elif [[ ! -s "${work}/cjk.pdf" ]]; then
    printf '  compiled CJK PDF is empty\n'
    status=1
  fi
  rm -rf "${work}"
  return "${status}"
}

# Compiles a document citing a local BibTeX bibliography to a nonempty PDF.
compiles_bibtex_pdf() {
  local work
  local status=0
  work="$(mktemp -d)" || return 1
  cat <<'EOF' >"${work}/refs.bib"
@article{example2026,
  author  = {Ada Lovelace},
  title   = {Notes on the Analytical Engine},
  journal = {Journal of Computing},
  year    = {2026},
}
EOF
  cat <<'EOF' >"${work}/paper.typ"
= Citation Test
See @example2026 for details.
#bibliography("refs.bib")
EOF
  if ! typst compile "${work}/paper.typ" "${work}/paper.pdf"; then
    status=1
  elif [[ ! -s "${work}/paper.pdf" ]]; then
    printf '  compiled BibTeX PDF is empty\n'
    status=1
  fi
  rm -rf "${work}"
  return "${status}"
}

# Verifies one completion file (0644, root) is nonempty and byte-identical to the command output.
single_completion_matches() {
  local dest="$1"
  local bin="$2"
  local subcmd="$3"
  local shell_name="$4"
  local work
  local expected_sha
  local actual_sha
  local status=0
  if ! is_root_file_with_mode "${dest}" 644 || [[ ! -s "${dest}" ]]; then
    printf '  invalid completion file (expected regular 0644 root, nonempty): %s\n' "${dest}"
    return 1
  fi
  work="$(mktemp -d)" || return 1
  if ! "${bin}" "${subcmd}" "${shell_name}" >"${work}/expected"; then
    status=1
  else
    actual_sha="$(file_sha256 "${dest}")" || status=1
    expected_sha="$(file_sha256 "${work}/expected")" || status=1
    if [[ "${status}" -eq 0 && "${actual_sha}" != "${expected_sha}" ]]; then
      printf '  completion mismatch: %s\n' "${dest}"
      status=1
    fi
  fi
  rm -rf "${work}"
  return "${status}"
}

# Verifies all three typst completion files (0644, root) match `typst completions <shell>`.
typst_completions_match() {
  single_completion_matches "${TYPST_BASH_COMP}" "${TYPST_BIN}" completions bash \
    && single_completion_matches "${TYPST_ZSH_COMP}" "${TYPST_BIN}" completions zsh \
    && single_completion_matches "${TYPST_FISH_COMP}" "${TYPST_BIN}" completions fish
}

# Verifies all three tinymist completion files (0644, root) match `tinymist completion <shell>`.
tinymist_completions_match() {
  single_completion_matches "${TINYMIST_BASH_COMP}" "${TINYMIST_BIN}" completion bash \
    && single_completion_matches "${TINYMIST_ZSH_COMP}" "${TINYMIST_BIN}" completion zsh \
    && single_completion_matches "${TINYMIST_FISH_COMP}" "${TINYMIST_BIN}" completion fish
}

completions_match() {
  typst_completions_match && tinymist_completions_match
}

# Verifies none of the three typst completion files exists (including broken symlinks).
typst_completions_absent() {
  local path
  for path in "${TYPST_BASH_COMP}" "${TYPST_ZSH_COMP}" "${TYPST_FISH_COMP}"; do
    if [[ -e "${path}" || -L "${path}" ]]; then
      printf '  unexpected completion file: %s\n' "${path}"
      return 1
    fi
  done
  return 0
}

# Verifies none of the three tinymist completion files exists (including broken symlinks).
tinymist_completions_absent() {
  local path
  for path in "${TINYMIST_BASH_COMP}" "${TINYMIST_ZSH_COMP}" "${TINYMIST_FISH_COMP}"; do
    if [[ -e "${path}" || -L "${path}" ]]; then
      printf '  unexpected completion file: %s\n' "${path}"
      return 1
    fi
  done
  return 0
}

all_completions_absent() {
  typst_completions_absent && tinymist_completions_absent
}

# Verifies directory $1 holds no entry matching *typst* or *tinymist* (case-insensitive).
dir_has_no_feature_entries() {
  local found
  found="$(find "$1" \( -iname '*typst*' -o -iname '*tinymist*' \) 2>/dev/null || true)"
  if [[ -n "${found}" ]]; then
    printf '  found:\n%s\n' "${found}"
    return 1
  fi
  return 0
}

# Verifies neither the remote user's home nor /root contains files or directories created by the install.
no_feature_files_in_homes() {
  dir_has_no_feature_entries "${HOME}" || return 1
  if [[ "${HOME}" == "/root" ]]; then
    return 0
  fi
  if [[ "$(id -u)" -eq 0 || -r /root ]]; then
    dir_has_no_feature_entries /root || return 1
  elif can_sudo_root; then
    local found
    found="$(sudo -n find /root \( -iname '*typst*' -o -iname '*tinymist*' \) 2>/dev/null || true)"
    if [[ -n "${found}" ]]; then
      printf '  found in /root:\n%s\n' "${found}"
      return 1
    fi
  fi
  return 0
}

# Verifies no environment variable starting with TYPST_ or TINYMIST_ is set.
no_feature_env_vars() {
  local set_vars
  set_vars="$(env | grep -E '^(TYPST_|TINYMIST_)' || true)"
  if [[ -n "${set_vars}" ]]; then
    printf '  set:\n%s\n' "${set_vars}"
    return 1
  fi
  return 0
}

# Verifies no temporary directories or staged dotfiles from install.sh remain.
no_install_leftovers() {
  local tmp_dir
  local entry
  local dir
  for tmp_dir in /tmp "${TMPDIR:-/tmp}"; do
    for entry in "${tmp_dir}"/typst-feature.* "${tmp_dir}"/tinymist-feature.*; do
      if [[ -e "${entry}" || -L "${entry}" ]]; then
        printf '  leftover temp: %s\n' "${entry}"
        return 1
      fi
    done
  done
  for dir in /usr/local/bin /usr/local/share/bash-completion/completions \
    /usr/local/share/zsh/site-functions /usr/share/fish/vendor_completions.d; do
    for entry in "${dir}"/.*typst* "${dir}"/.*tinymist*; do
      if [[ -e "${entry}" || -L "${entry}" ]]; then
        printf '  leftover staged: %s\n' "${entry}"
        return 1
      fi
    done
  done
  return 0
}

# Verifies package manager caches hold no package indexes or downloaded packages.
package_caches_clean() {
  local file
  local dir
  local found
  if command -v apt-get >/dev/null 2>&1; then
    for file in /var/lib/apt/lists/*_Packages* /var/lib/apt/lists/*_Sources* \
      /var/lib/apt/lists/*Release* /var/cache/apt/archives/*.deb; do
      if [[ -e "${file}" ]]; then
        printf '  unclean apt cache: %s\n' "${file}"
        return 1
      fi
    done
  elif command -v dnf >/dev/null 2>&1; then
    for dir in /var/cache/dnf /var/cache/libdnf5; do
      if [[ -d "${dir}" ]]; then
        found="$(find "${dir}" -type f \( -name 'repomd.xml' -o -name '*.rpm' \) 2>/dev/null || true)"
        if [[ -n "${found}" ]]; then
          printf '  unclean dnf cache:\n%s\n' "${found}"
          return 1
        fi
      fi
    done
  elif command -v pacman >/dev/null 2>&1; then
    for file in /var/lib/pacman/sync/* /var/cache/pacman/pkg/*; do
      if [[ -e "${file}" ]]; then
        printf '  unclean pacman cache: %s\n' "${file}"
        return 1
      fi
    done
  fi
  return 0
}
