#!/usr/bin/env bash
# Scenario "fail_contract": debian:12 with default options. Exercises option, platform, target-path, redirect,
# release/archive, Tinymist .sha256, and binary-version rejections against local fixtures via curl/uname stand-ins;
# verifies failed runs keep previous files intact with zero temp/staged leftovers; and verifies same-version skip,
# disabling installTinymist offline, toggling installCompletions offline, and unreadable binary replacement.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/checks.sh"

test_dir="$(cd "$(dirname "$0")" && pwd)"
installer="${test_dir}/_feature/install.sh"

case "$(uname -m)" in
  x86_64) tool_arch="x86_64" ;;
  aarch64) tool_arch="aarch64" ;;
  *)
    printf 'unsupported test arch: %s\n' "$(uname -m)" >&2
    exit 1
    ;;
esac

installed_typst_line="$(typst --version)"
installed_typst_line="${installed_typst_line#typst }"
installed_typst="${installed_typst_line%% *}"

installed_tinymist_line="$(tinymist -V)"
installed_tinymist="${installed_tinymist_line#tinymist }"

if [[ "${installed_typst}" == "0.15.0" ]]; then
  alt_typst="0.14.0"
else
  alt_typst="0.15.0"
fi
if [[ "${installed_tinymist}" == "0.15.12" ]]; then
  alt_tinymist="0.14.0"
else
  alt_tinymist="0.15.12"
fi

readonly ALT_TYPST="${alt_typst}"
readonly ALT_TINYMIST="${alt_tinymist}"
readonly TYPST_PKG_DIR="typst-${tool_arch}-unknown-linux-musl"
readonly TINYMIST_PKG_DIR="tinymist-${tool_arch}-unknown-linux-musl"
readonly ALT_TYPST_ARCHIVE="${TYPST_PKG_DIR}.tar.xz"
readonly INSTALLED_TYPST_ARCHIVE="${TYPST_PKG_DIR}.tar.xz"
readonly ALT_TINYMIST_ARCHIVE="${TINYMIST_PKG_DIR}.tar.gz"
readonly INSTALLED_TINYMIST_ARCHIVE="${TINYMIST_PKG_DIR}.tar.gz"
readonly MANAGED_FILES=(
  "${TYPST_BIN}"
  "${TINYMIST_BIN}"
  "${TYPST_BASH_COMP}"
  "${TYPST_ZSH_COMP}"
  "${TYPST_FISH_COMP}"
  "${TINYMIST_BASH_COMP}"
  "${TINYMIST_ZSH_COMP}"
  "${TINYMIST_FISH_COMP}"
)

# Name scratch directories without "typst" or "tinymist" so leftover checks never match the fixture directory.
FIXTURE_DIR="$(mktemp -d)"
export FIXTURE_DIR
fixtures="${FIXTURE_DIR}/fixtures"
installer_tmp="${FIXTURE_DIR}/installer-tmp"
musl_marker="/lib/ld-musl-${tool_arch}.so.1"
musl_marker_created=false

mkdir -p "${fixtures}" "${installer_tmp}" "${FIXTURE_DIR}/bin" "${FIXTURE_DIR}/uname-bad" \
  "${FIXTURE_DIR}/uname-arm64" "${FIXTURE_DIR}/no-pm" "${FIXTURE_DIR}/fail-pm" "${FIXTURE_DIR}/original"
cp "${test_dir}/fixture_curl.sh" "${FIXTURE_DIR}/bin/curl"

# Stand-in uname reporting unsupported architecture riscv64.
cat <<'EOF' >"${FIXTURE_DIR}/uname-bad/uname"
#!/usr/bin/env bash
if [[ "${1-}" == "-m" || "${1-}" == "--machine" ]]; then
  echo riscv64
else
  exec /usr/bin/uname "$@"
fi
EOF

# Stand-in uname reporting aarch64 for the Arch Linux ARM rejection check.
cat <<'EOF' >"${FIXTURE_DIR}/uname-arm64/uname"
#!/usr/bin/env bash
if [[ "${1-}" == "-m" || "${1-}" == "--machine" ]]; then
  echo aarch64
else
  exec /usr/bin/uname "$@"
fi
EOF

# Stand-in apt-get that fails if invoked when all prerequisites and fonts are already present.
cat <<'EOF' >"${FIXTURE_DIR}/fail-pm/apt-get"
#!/usr/bin/env bash
echo "apt-get should not run when prerequisites and fonts are present" >&2
exit 99
EOF

# PATH without apt-get and tar so a missing prerequisite triggers the missing package manager gate.
for p_dir in /usr/local/sbin /usr/local/bin /usr/sbin /usr/bin /sbin /bin; do
  [[ -d "${p_dir}" ]] || continue
  for p_bin in "${p_dir}"/*; do
    [[ -e "${p_bin}" ]] || continue
    p_name="${p_bin##*/}"
    case "${p_name}" in
      apt-get | tar) continue ;;
    esac
    if [[ ! -e "${FIXTURE_DIR}/no-pm/${p_name}" ]]; then
      ln -s "${p_bin}" "${FIXTURE_DIR}/no-pm/${p_name}"
    fi
  done
done

chmod 0755 "${FIXTURE_DIR}/bin/curl" "${FIXTURE_DIR}/uname-bad/uname" \
  "${FIXTURE_DIR}/uname-arm64/uname" "${FIXTURE_DIR}/fail-pm/apt-get"
touch "${FIXTURE_DIR}/requests" "${FIXTURE_DIR}/violations"

run_as_root_env() {
  if [[ "$(id -u)" -eq 0 ]]; then
    env "$@"
  else
    sudo -n env "$@"
  fi
}

snapshot_originals() {
  local idx=0
  local path
  for path in "${MANAGED_FILES[@]}"; do
    idx=$((idx + 1))
    if [[ -e "${path}" ]]; then
      cp -p "${path}" "${FIXTURE_DIR}/original/f_${idx}"
    fi
  done
  if [[ -L /etc/os-release ]]; then
    readlink /etc/os-release >"${FIXTURE_DIR}/os-release.link"
  elif [[ -f /etc/os-release ]]; then
    cp -p /etc/os-release "${FIXTURE_DIR}/os-release.file"
  fi
}

restore_os_release() {
  if [[ -e "${FIXTURE_DIR}/os-release.link" ]]; then
    as_root rm -rf /etc/os-release
    as_root ln -s "$(cat "${FIXTURE_DIR}/os-release.link")" /etc/os-release
  elif [[ -e "${FIXTURE_DIR}/os-release.file" ]]; then
    as_root rm -rf /etc/os-release
    as_root cp -p "${FIXTURE_DIR}/os-release.file" /etc/os-release
  fi
}

remove_musl_marker() {
  if [[ "${musl_marker_created}" == "true" ]]; then
    as_root rm -f "${musl_marker}"
    musl_marker_created=false
  fi
}

restore_managed_files() {
  local idx=0
  local path
  for path in "${MANAGED_FILES[@]}"; do
    idx=$((idx + 1))
    as_root rm -rf "${path}"
    if [[ -e "${FIXTURE_DIR}/original/f_${idx}" ]]; then
      as_root mkdir -p "${path%/*}"
      as_root cp -p "${FIXTURE_DIR}/original/f_${idx}" "${path}"
    fi
  done
}

cleanup() {
  remove_musl_marker
  restore_os_release
  restore_managed_files
  rm -rf "${FIXTURE_DIR}"
}

snapshot_originals
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Build local release archive fixtures offline from the installed binaries and mock binaries.
mkdir -p "${FIXTURE_DIR}/pkg-typst-valid/${TYPST_PKG_DIR}" \
  "${FIXTURE_DIR}/pkg-typst-mismatch/${TYPST_PKG_DIR}" \
  "${FIXTURE_DIR}/pkg-typst-broken/${TYPST_PKG_DIR}" \
  "${FIXTURE_DIR}/pkg-tinymist-valid/${TINYMIST_PKG_DIR}" \
  "${FIXTURE_DIR}/pkg-tinymist-mismatch/${TINYMIST_PKG_DIR}" \
  "${FIXTURE_DIR}/pkg-tinymist-broken/${TINYMIST_PKG_DIR}"

cp -p "${FIXTURE_DIR}/original/f_1" "${FIXTURE_DIR}/pkg-typst-valid/${TYPST_PKG_DIR}/typst"
chmod 0755 "${FIXTURE_DIR}/pkg-typst-valid/${TYPST_PKG_DIR}/typst"
XZ_OPT=-0 tar -cJf "${fixtures}/valid-typst.tar.xz" -C "${FIXTURE_DIR}/pkg-typst-valid" "${TYPST_PKG_DIR}/typst"

cat <<'EOF' >"${FIXTURE_DIR}/pkg-typst-mismatch/${TYPST_PKG_DIR}/typst"
#!/usr/bin/env bash
echo "typst 9.9.9 (deadbeef)"
EOF
chmod 0755 "${FIXTURE_DIR}/pkg-typst-mismatch/${TYPST_PKG_DIR}/typst"
tar -cJf "${fixtures}/mismatch-typst.tar.xz" -C "${FIXTURE_DIR}/pkg-typst-mismatch" "${TYPST_PKG_DIR}/typst"

cat <<'EOF' >"${FIXTURE_DIR}/pkg-typst-broken/${TYPST_PKG_DIR}/typst"
#!/usr/bin/env bash
exit 1
EOF
chmod 0755 "${FIXTURE_DIR}/pkg-typst-broken/${TYPST_PKG_DIR}/typst"
tar -cJf "${fixtures}/broken-typst.tar.xz" -C "${FIXTURE_DIR}/pkg-typst-broken" "${TYPST_PKG_DIR}/typst"

cp -p "${FIXTURE_DIR}/original/f_2" "${FIXTURE_DIR}/pkg-tinymist-valid/${TINYMIST_PKG_DIR}/tinymist"
chmod 0755 "${FIXTURE_DIR}/pkg-tinymist-valid/${TINYMIST_PKG_DIR}/tinymist"
tar -czf "${fixtures}/valid-tinymist.tar.gz" -C "${FIXTURE_DIR}/pkg-tinymist-valid" "${TINYMIST_PKG_DIR}/tinymist"
valid_tinymist_sha="$(file_sha256 "${fixtures}/valid-tinymist.tar.gz")"

cat <<'EOF' >"${FIXTURE_DIR}/pkg-tinymist-mismatch/${TINYMIST_PKG_DIR}/tinymist"
#!/usr/bin/env bash
echo "tinymist 9.9.9"
EOF
chmod 0755 "${FIXTURE_DIR}/pkg-tinymist-mismatch/${TINYMIST_PKG_DIR}/tinymist"
tar -czf "${fixtures}/mismatch-tinymist.tar.gz" -C "${FIXTURE_DIR}/pkg-tinymist-mismatch" \
  "${TINYMIST_PKG_DIR}/tinymist"
mismatch_tinymist_sha="$(file_sha256 "${fixtures}/mismatch-tinymist.tar.gz")"

cat <<'EOF' >"${FIXTURE_DIR}/pkg-tinymist-broken/${TINYMIST_PKG_DIR}/tinymist"
#!/usr/bin/env bash
exit 1
EOF
chmod 0755 "${FIXTURE_DIR}/pkg-tinymist-broken/${TINYMIST_PKG_DIR}/tinymist"
tar -czf "${fixtures}/broken-tinymist.tar.gz" -C "${FIXTURE_DIR}/pkg-tinymist-broken" \
  "${TINYMIST_PKG_DIR}/tinymist"
broken_tinymist_sha="$(file_sha256 "${fixtures}/broken-tinymist.tar.gz")"

printf 'not a valid tinymist tarball\n' >"${fixtures}/fake.tar.gz"
fake_sha="$(file_sha256 "${fixtures}/fake.tar.gz")"

# Flip the first hex character of fake_sha to create a guaranteed mismatched digest.
case "${fake_sha}" in
  0*) wrong_sha="1${fake_sha#0}" ;;
  *) wrong_sha="0${fake_sha#?}" ;;
esac

reset_serve() {
  rm -rf "${FIXTURE_DIR}/serve" "${FIXTURE_DIR}/typst_latest_redirect" "${FIXTURE_DIR}/tinymist_latest_redirect"
  mkdir -p "${FIXTURE_DIR}/serve/github.com/typst/typst/releases/download/v${ALT_TYPST}" \
    "${FIXTURE_DIR}/serve/github.com/typst/typst/releases/download/v${installed_typst}" \
    "${FIXTURE_DIR}/serve/github.com/Myriad-Dreamin/tinymist/releases/download/v${ALT_TINYMIST}" \
    "${FIXTURE_DIR}/serve/github.com/Myriad-Dreamin/tinymist/releases/download/v${installed_tinymist}"
}

targets_state() {
  local path
  local sha
  local meta
  for path in "${MANAGED_FILES[@]}"; do
    if [[ -f "${path}" && ! -L "${path}" ]]; then
      sha="$(file_sha256 "${path}")" || return 1
      meta="$(stat -c '%i %Y' "${path}")" || return 1
      printf '%s %s %s\n' "${path}" "${sha}" "${meta}"
    else
      printf 'absent-or-nonregular:%s\n' "${path}"
    fi
  done
}

baseline_state="$(targets_state)"

# Runs install.sh expecting failure matching ERE $1 and at most $2 curl requests, leaving targets and tmp untouched.
run_expect_fail() {
  local pattern="$1"
  local max_reqs="$2"
  shift 2
  local out="${FIXTURE_DIR}/last.out"
  local reqs
  : >"${FIXTURE_DIR}/requests"
  if run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/bin:${PATH}" "$@" "${installer}" >"${out}" 2>&1; then
    printf 'expected installer to fail, but it succeeded\n' >&2
    return 1
  fi
  if [[ -n "${pattern}" ]] && ! grep -qiE "${pattern}" "${out}"; then
    printf 'output did not match /%s/i:\n%s\n' "${pattern}" "$(cat "${out}")" >&2
    return 1
  fi
  reqs="$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')"
  if [[ "${reqs}" -gt "${max_reqs}" ]]; then
    printf 'expected at most %s curl request(s), got %s:\n%s\n' \
      "${max_reqs}" "${reqs}" "$(cat "${FIXTURE_DIR}/requests")" >&2
    return 1
  fi
  if [[ "$(targets_state)" != "${baseline_state}" ]]; then
    printf 'managed target state changed after failed install\n' >&2
    return 1
  fi
  dir_is_empty "${installer_tmp}" && no_install_leftovers
}

# 1. Option rejections for all five options before any network call or package manager invocation.
reset_serve
for bad_ver in "" "0.15" "0.05.0" "00.15.0" "0.15.00" "main" "0.15.0-rc.1" "vv0.15.0"; do
  check "reject malformed version '${bad_ver}' before network" \
    run_expect_fail "version" 0 VERSION="${bad_ver}"
done
check "malformed version message includes value and minimum" \
  run_expect_fail "0\.15\.0-rc\.1" 0 VERSION="0.15.0-rc.1"
for old_ver in "0.13.9" "v0.13.1" "0.9.0"; do
  check "reject version below floor '${old_ver}' before network" \
    run_expect_fail "0\.14\.0" 0 VERSION="${old_ver}"
done

for bad_flag in "" "yes" "0" "TRUE"; do
  check "reject invalid installTinymist '${bad_flag}' before network" \
    run_expect_fail "installTinymist" 0 INSTALLTINYMIST="${bad_flag}"
  check "reject invalid installCjkFonts '${bad_flag}' before network" \
    run_expect_fail "installCjkFonts" 0 INSTALLCJKFONTS="${bad_flag}"
  check "reject invalid installCompletions '${bad_flag}' before network" \
    run_expect_fail "installCompletions" 0 INSTALLCOMPLETIONS="${bad_flag}"
done
check "invalid installTinymist message includes the bad value" \
  run_expect_fail "yes" 0 INSTALLTINYMIST="yes"
check "invalid installCjkFonts message includes the bad value" \
  run_expect_fail "yes" 0 INSTALLCJKFONTS="yes"
check "invalid installCompletions message includes the bad value" \
  run_expect_fail "yes" 0 INSTALLCOMPLETIONS="yes"

for bad_ver in "" "0.15" "0.05.0" "00.15.0" "0.15.00" "main" "0.15.0-rc.1" "vv0.15.0"; do
  check "reject malformed tinymistVersion '${bad_ver}' before network" \
    run_expect_fail "tinymistVersion" 0 TINYMISTVERSION="${bad_ver}"
done
check "malformed tinymistVersion message includes the bad value" \
  run_expect_fail "0\.15\.0-rc\.1" 0 TINYMISTVERSION="0.15.0-rc.1"
for old_ver in "0.13.9" "v0.13.1" "0.9.0"; do
  check "reject tinymistVersion below floor '${old_ver}' before network" \
    run_expect_fail "0\.14\.0" 0 TINYMISTVERSION="${old_ver}"
done
check "reject invalid tinymistVersion even when installTinymist is false" \
  run_expect_fail "tinymistVersion.*0\.13\.9|0\.13\.9.*0\.14\.0" 0 \
  INSTALLTINYMIST="false" TINYMISTVERSION="0.13.9"

# 2. Platform gate rejections before any network call or package manager invocation.
check "reject unsupported architecture riscv64 before network" \
  run_expect_fail "riscv64" 0 PATH="${FIXTURE_DIR}/uname-bad:${FIXTURE_DIR}/bin:${PATH}"

as_root rm -f /etc/os-release
check "reject missing /etc/os-release before network" \
  run_expect_fail "/etc/os-release" 0

printf 'ID=slackware\n' | as_root tee /etc/os-release >/dev/null
check "reject unsupported distribution slackware before network" \
  run_expect_fail "slackware" 0

printf 'ID=arch\n' | as_root tee /etc/os-release >/dev/null
check "reject Arch Linux on aarch64 before network" \
  run_expect_fail "arch|aarch64|arm64" 0 PATH="${FIXTURE_DIR}/uname-arm64:${FIXTURE_DIR}/bin:${PATH}"
restore_os_release

if [[ ! -e "${musl_marker}" ]]; then
  as_root touch "${musl_marker}"
  musl_marker_created=true
  check "reject image with /lib/ld-musl-* marker before network" \
    run_expect_fail "musl" 0
  remove_musl_marker
fi

check "reject missing package manager when prerequisite is missing" \
  run_expect_fail "apt-get" 0 PATH="${FIXTURE_DIR}/no-pm:${FIXTURE_DIR}/bin" \
  VERSION="${ALT_TYPST}" TINYMISTVERSION="${ALT_TINYMIST}"

# 3. Non-regular file at managed target paths (directory and broken symlink) before network.
nonregular_path_rejected() {
  local target="$1"
  shift
  local out="${FIXTURE_DIR}/nonregular.out"
  local before_state
  local reqs
  before_state="$(targets_state)"
  : >"${FIXTURE_DIR}/requests"
  if run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/bin:${PATH}" "$@" "${installer}" >"${out}" 2>&1; then
    printf 'expected installer to reject non-regular path %s\n' "${target}" >&2
    return 1
  fi
  if ! grep -qF -- "${target}" "${out}"; then
    printf 'output did not name non-regular target %s:\n%s\n' "${target}" "$(cat "${out}")" >&2
    return 1
  fi
  if [[ "$(targets_state | grep -vF -- "${target}")" \
    != "$(printf '%s\n' "${before_state}" | grep -vF -- "${target}")" ]]; then
    printf 'sibling managed target state changed after non-regular rejection for %s\n' "${target}" >&2
    return 1
  fi
  reqs="$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')"
  [[ "${reqs}" -eq 0 ]] && dir_is_empty "${installer_tmp}" && no_install_leftovers
}

as_root rm -f "${TYPST_BIN}"
as_root mkdir -p "${TYPST_BIN}"
check "reject directory at /usr/local/bin/typst before network" \
  nonregular_path_rejected "${TYPST_BIN}" VERSION="${installed_typst}" TINYMISTVERSION="${installed_tinymist}"
as_root rmdir "${TYPST_BIN}"
as_root cp -p "${FIXTURE_DIR}/original/f_1" "${TYPST_BIN}"

as_root rm -f "${TINYMIST_BIN}"
as_root ln -s /nonexistent-tinymist-target "${TINYMIST_BIN}"
check "reject broken symlink at /usr/local/bin/tinymist before network" \
  nonregular_path_rejected "${TINYMIST_BIN}" VERSION="${installed_typst}" TINYMISTVERSION="${installed_tinymist}"
as_root rm -f "${TINYMIST_BIN}"
as_root cp -p "${FIXTURE_DIR}/original/f_2" "${TINYMIST_BIN}"

as_root rm -f "${TYPST_BASH_COMP}"
as_root mkdir -p "${TYPST_BASH_COMP}"
check "reject directory at completion target even when installCompletions is false" \
  nonregular_path_rejected "${TYPST_BASH_COMP}" \
  VERSION="${installed_typst}" TINYMISTVERSION="${installed_tinymist}" INSTALLCOMPLETIONS="false"
check "directory at completion target was not removed by failed install" test -d "${TYPST_BASH_COMP}"
as_root rmdir "${TYPST_BASH_COMP}"
as_root cp -p "${FIXTURE_DIR}/original/f_3" "${TYPST_BASH_COMP}"

baseline_state="$(targets_state)"

# 4. Unusable latest redirects for both repositories.
reset_serve
check "fail when typst releases/latest request fails" \
  run_expect_fail "typst/typst/releases/latest" 1 VERSION="latest" TINYMISTVERSION="${installed_tinymist}"

printf 'https://example.invalid/tag/v0.15.1\n' >"${FIXTURE_DIR}/typst_latest_redirect"
check "fail on typst latest redirect outside github.com/typst/typst/releases/tag/" \
  run_expect_fail "example\.invalid" 1 VERSION="latest" TINYMISTVERSION="${installed_tinymist}"

printf 'http://github.com/typst/typst/releases/tag/v0.15.1\n' >"${FIXTURE_DIR}/typst_latest_redirect"
check "fail on non-HTTPS http:// typst latest redirect" \
  run_expect_fail "http://" 1 VERSION="latest" TINYMISTVERSION="${installed_tinymist}"

printf 'https://github.com/typst/typst/releases/tag/0.15.1\n' >"${FIXTURE_DIR}/typst_latest_redirect"
check "fail on typst latest redirect missing leading v" \
  run_expect_fail "0\.15\.1" 1 VERSION="latest" TINYMISTVERSION="${installed_tinymist}"

printf 'https://github.com/typst/typst/releases/tag/v0.15\n' >"${FIXTURE_DIR}/typst_latest_redirect"
check "fail on typst latest redirect with malformed tag" \
  run_expect_fail "v0\.15" 1 VERSION="latest" TINYMISTVERSION="${installed_tinymist}"

printf 'https://github.com/typst/typst/releases/tag/v0.13.1\n' >"${FIXTURE_DIR}/typst_latest_redirect"
check "fail on typst latest redirect below 0.14.0" \
  run_expect_fail "0\.13\.1|0\.14\.0" 1 VERSION="latest" TINYMISTVERSION="${installed_tinymist}"

reset_serve
check "fail when tinymist releases/latest request fails" \
  run_expect_fail "tinymist/releases/latest" 1 VERSION="${installed_typst}" TINYMISTVERSION="latest"

printf 'https://example.invalid/tag/v0.15.14\n' >"${FIXTURE_DIR}/tinymist_latest_redirect"
check "fail on tinymist latest redirect outside github.com/Myriad-Dreamin/tinymist/releases/tag/" \
  run_expect_fail "example\.invalid" 1 VERSION="${installed_typst}" TINYMISTVERSION="latest"

printf 'http://github.com/Myriad-Dreamin/tinymist/releases/tag/v0.15.14\n' >"${FIXTURE_DIR}/tinymist_latest_redirect"
check "fail on non-HTTPS http:// tinymist latest redirect" \
  run_expect_fail "http://" 1 VERSION="${installed_typst}" TINYMISTVERSION="latest"

printf 'https://github.com/Myriad-Dreamin/tinymist/releases/tag/0.15.14\n' >"${FIXTURE_DIR}/tinymist_latest_redirect"
check "fail on tinymist latest redirect missing leading v" \
  run_expect_fail "0\.15\.14" 1 VERSION="${installed_typst}" TINYMISTVERSION="latest"

printf 'https://github.com/Myriad-Dreamin/tinymist/releases/tag/v0.15\n' >"${FIXTURE_DIR}/tinymist_latest_redirect"
check "fail on tinymist latest redirect with malformed tag" \
  run_expect_fail "v0\.15" 1 VERSION="${installed_typst}" TINYMISTVERSION="latest"

printf 'https://github.com/Myriad-Dreamin/tinymist/releases/tag/v0.13.9\n' >"${FIXTURE_DIR}/tinymist_latest_redirect"
check "fail on tinymist latest redirect below 0.14.0" \
  run_expect_fail "0\.13\.9|0\.14\.0" 1 VERSION="${installed_typst}" TINYMISTVERSION="latest"

# 5. Missing releases and Tinymist .sha256 verification failures (with rollback verification).
typst_alt_serve="${FIXTURE_DIR}/serve/github.com/typst/typst/releases/download/v${ALT_TYPST}"
tinymist_alt_serve="${FIXTURE_DIR}/serve/github.com/Myriad-Dreamin/tinymist/releases/download/v${ALT_TINYMIST}"

reset_serve
check "fail when requested typst release does not exist" \
  run_expect_fail "${ALT_TYPST}" 1 VERSION="${ALT_TYPST}" TINYMISTVERSION="${installed_tinymist}"

reset_serve
check "fail when requested tinymist release does not exist" \
  run_expect_fail "${ALT_TINYMIST}" 1 VERSION="${installed_typst}" TINYMISTVERSION="${ALT_TINYMIST}"

reset_serve
cp "${fixtures}/fake.tar.gz" "${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}"
check "fail when tinymist .sha256 file is missing" \
  run_expect_fail "verification failed|sha256|${ALT_TINYMIST}" 1 \
  VERSION="${installed_typst}" TINYMISTVERSION="${ALT_TINYMIST}"

reset_serve
: >"${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}.sha256"
cp "${fixtures}/fake.tar.gz" "${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}"
check "fail when tinymist .sha256 file is empty" \
  run_expect_fail "verification failed" 1 VERSION="${installed_typst}" TINYMISTVERSION="${ALT_TINYMIST}"

reset_serve
printf '%s *tinymist-other-unknown-linux-musl.tar.gz\n' "${fake_sha}" \
  >"${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}.sha256"
cp "${fixtures}/fake.tar.gz" "${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}"
check "fail when tinymist .sha256 has no entry for target archive" \
  run_expect_fail "verification failed" 1 VERSION="${installed_typst}" TINYMISTVERSION="${ALT_TINYMIST}"

reset_serve
printf '%s *%s\n%s *%s\n' \
  "${fake_sha}" "${ALT_TINYMIST_ARCHIVE}" "${fake_sha}" "${ALT_TINYMIST_ARCHIVE}" \
  >"${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}.sha256"
cp "${fixtures}/fake.tar.gz" "${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}"
check "fail when tinymist .sha256 has duplicate entries for target archive" \
  run_expect_fail "verification failed" 1 VERSION="${installed_typst}" TINYMISTVERSION="${ALT_TINYMIST}"

reset_serve
printf '%s *%s\n' "${wrong_sha}" "${ALT_TINYMIST_ARCHIVE}" \
  >"${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}.sha256"
cp "${fixtures}/fake.tar.gz" "${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}"
check "fail when tinymist archive SHA-256 differs from .sha256" \
  run_expect_fail "verification failed" 2 VERSION="${installed_typst}" TINYMISTVERSION="${ALT_TINYMIST}"

# 6. Extracted binary version verification failures for both tools (with rollback verification).
reset_serve
cp "${fixtures}/mismatch-typst.tar.xz" "${typst_alt_serve}/${ALT_TYPST_ARCHIVE}"
check "fail when extracted typst reports wrong version (names expected and reported)" \
  run_expect_fail "${ALT_TYPST}.*9\.9\.9|9\.9\.9.*${ALT_TYPST}" 1 \
  VERSION="${ALT_TYPST}" TINYMISTVERSION="${installed_tinymist}"

reset_serve
cp "${fixtures}/broken-typst.tar.xz" "${typst_alt_serve}/${ALT_TYPST_ARCHIVE}"
check "fail when extracted typst exits non-zero" \
  run_expect_fail "${ALT_TYPST}" 1 VERSION="${ALT_TYPST}" TINYMISTVERSION="${installed_tinymist}"

reset_serve
printf '%s *%s\n' "${mismatch_tinymist_sha}" "${ALT_TINYMIST_ARCHIVE}" \
  >"${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}.sha256"
cp "${fixtures}/mismatch-tinymist.tar.gz" "${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}"
check "fail when extracted tinymist reports wrong version (names expected and reported)" \
  run_expect_fail "${ALT_TINYMIST}.*9\.9\.9|9\.9\.9.*${ALT_TINYMIST}" 2 \
  VERSION="${installed_typst}" TINYMISTVERSION="${ALT_TINYMIST}"

reset_serve
printf '%s *%s\n' "${broken_tinymist_sha}" "${ALT_TINYMIST_ARCHIVE}" \
  >"${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}.sha256"
cp "${fixtures}/broken-tinymist.tar.gz" "${tinymist_alt_serve}/${ALT_TINYMIST_ARCHIVE}"
check "fail when extracted tinymist exits non-zero" \
  run_expect_fail "${ALT_TINYMIST}" 2 VERSION="${installed_typst}" TINYMISTVERSION="${ALT_TINYMIST}"

# 7. Same-version idempotency: skip downloads, skip package manager, preserve inode/mtime for both binaries.
reset_serve
typst_stat_before="$(stat -c '%i %Y' "${TYPST_BIN}")"
tinymist_stat_before="$(stat -c '%i %Y' "${TINYMIST_BIN}")"

offline_reinstall() {
  local ver="$1"
  local install_tm="$2"
  local tm_ver="$3"
  local install_comp="$4"
  local reqs
  : >"${FIXTURE_DIR}/requests"
  run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/fail-pm:${FIXTURE_DIR}/bin:${PATH}" \
    VERSION="${ver}" INSTALLTINYMIST="${install_tm}" TINYMISTVERSION="${tm_ver}" \
    INSTALLCJKFONTS="true" INSTALLCOMPLETIONS="${install_comp}" \
    "${installer}" >/dev/null
  reqs="$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')"
  [[ "${reqs}" -eq 0 ]] && dir_is_empty "${installer_tmp}" && no_install_leftovers
}

check "same-version reinstall skips downloads and package manager" \
  offline_reinstall "${installed_typst}" "true" "${installed_tinymist}" "true"
check "same-version reinstall preserves typst inode and mtime" \
  test "$(stat -c '%i %Y' "${TYPST_BIN}")" = "${typst_stat_before}"
check "same-version reinstall preserves tinymist inode and mtime" \
  test "$(stat -c '%i %Y' "${TINYMIST_BIN}")" = "${tinymist_stat_before}"

check "same-version reinstall with leading v skips downloads" \
  offline_reinstall "v${installed_typst}" "true" "v${installed_tinymist}" "true"
check "same-version reinstall with leading v preserves typst inode and mtime" \
  test "$(stat -c '%i %Y' "${TYPST_BIN}")" = "${typst_stat_before}"
check "same-version reinstall with leading v preserves tinymist inode and mtime" \
  test "$(stat -c '%i %Y' "${TINYMIST_BIN}")" = "${tinymist_stat_before}"

# 8. Same-version installCompletions toggling (true -> false -> true) offline.
check "toggling installCompletions true -> false skips downloads" \
  offline_reinstall "${installed_typst}" "true" "${installed_tinymist}" "false"
check "all six completion files removed after toggling installCompletions to false" all_completions_absent
check "typst inode and mtime unchanged after toggling installCompletions to false" \
  test "$(stat -c '%i %Y' "${TYPST_BIN}")" = "${typst_stat_before}"
check "tinymist inode and mtime unchanged after toggling installCompletions to false" \
  test "$(stat -c '%i %Y' "${TINYMIST_BIN}")" = "${tinymist_stat_before}"

check "toggling installCompletions false -> true skips downloads" \
  offline_reinstall "${installed_typst}" "true" "${installed_tinymist}" "true"
check "all six completion files regenerated offline and match binaries" completions_match
check "typst inode and mtime unchanged after toggling installCompletions to true" \
  test "$(stat -c '%i %Y' "${TYPST_BIN}")" = "${typst_stat_before}"
check "tinymist inode and mtime unchanged after toggling installCompletions to true" \
  test "$(stat -c '%i %Y' "${TINYMIST_BIN}")" = "${tinymist_stat_before}"

# 9. Disabling installTinymist on a second install without downloading.
check "disabling installTinymist on second install skips downloads" \
  offline_reinstall "${installed_typst}" "false" "${installed_tinymist}" "true"
check "tinymist binary removed when installTinymist is false" tinymist_absent
check "tinymist completion files removed when installTinymist is false" tinymist_completions_absent
check "typst inode and mtime unchanged when installTinymist is false" \
  test "$(stat -c '%i %Y' "${TYPST_BIN}")" = "${typst_stat_before}"
check "typst completion files remain intact when installTinymist is false" typst_completions_match

# Restore tinymist and its completions before unreadable-binary replacement checks.
restore_managed_files

# 10. Unreadable existing binary replacement for both tools.
typst_installed_serve="${FIXTURE_DIR}/serve/github.com/typst/typst/releases/download/v${installed_typst}"
tinymist_installed_serve=\
"${FIXTURE_DIR}/serve/github.com/Myriad-Dreamin/tinymist/releases/download/v${installed_tinymist}"

replace_unreadable_typst() {
  local body="$1"
  local reqs
  reset_serve
  cp "${fixtures}/valid-typst.tar.xz" "${typst_installed_serve}/${INSTALLED_TYPST_ARCHIVE}"
  as_root rm -f "${TYPST_BIN}"
  printf '%s\n' "${body}" | as_root tee "${TYPST_BIN}" >/dev/null
  as_root chmod 0755 "${TYPST_BIN}"
  : >"${FIXTURE_DIR}/requests"
  run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/bin:${PATH}" \
    VERSION="${installed_typst}" INSTALLTINYMIST="true" TINYMISTVERSION="${installed_tinymist}" \
    INSTALLCJKFONTS="true" INSTALLCOMPLETIONS="true" \
    "${installer}" >/dev/null
  reqs="$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')"
  [[ "${reqs}" -eq 1 ]] \
    && typst_reports_version "${installed_typst}" \
    && completions_match \
    && dir_is_empty "${installer_tmp}" \
    && no_install_leftovers
}

replace_unreadable_tinymist() {
  local body="$1"
  local reqs
  reset_serve
  printf '%s *%s\n' "${valid_tinymist_sha}" "${INSTALLED_TINYMIST_ARCHIVE}" \
    >"${tinymist_installed_serve}/${INSTALLED_TINYMIST_ARCHIVE}.sha256"
  cp "${fixtures}/valid-tinymist.tar.gz" "${tinymist_installed_serve}/${INSTALLED_TINYMIST_ARCHIVE}"
  as_root rm -f "${TINYMIST_BIN}"
  printf '%s\n' "${body}" | as_root tee "${TINYMIST_BIN}" >/dev/null
  as_root chmod 0755 "${TINYMIST_BIN}"
  : >"${FIXTURE_DIR}/requests"
  run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/bin:${PATH}" \
    VERSION="${installed_typst}" INSTALLTINYMIST="true" TINYMISTVERSION="${installed_tinymist}" \
    INSTALLCJKFONTS="true" INSTALLCOMPLETIONS="true" \
    "${installer}" >/dev/null
  reqs="$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')"
  [[ "${reqs}" -eq 2 ]] \
    && tinymist_reports_version "${installed_tinymist}" \
    && completions_match \
    && dir_is_empty "${installer_tmp}" \
    && no_install_leftovers
}

check "replaces existing /usr/local/bin/typst that exits non-zero" \
  replace_unreadable_typst $'#!/usr/bin/env bash\nexit 1'

check "replaces existing /usr/local/bin/typst that prints unrecognizable version" \
  replace_unreadable_typst $'#!/usr/bin/env bash\necho "not-a-valid-version"'

check "replaces existing /usr/local/bin/tinymist that exits non-zero" \
  replace_unreadable_tinymist $'#!/usr/bin/env bash\nexit 1'

check "replaces existing /usr/local/bin/tinymist that prints unrecognizable version" \
  replace_unreadable_tinymist $'#!/usr/bin/env bash\necho "not-a-valid-version"'

upgrade_older_tinymist_text_sha256() {
  local reqs
  reset_serve
  printf '%s  %s\n' "${valid_tinymist_sha}" "${INSTALLED_TINYMIST_ARCHIVE}" \
    >"${tinymist_installed_serve}/${INSTALLED_TINYMIST_ARCHIVE}.sha256"
  cp "${fixtures}/valid-tinymist.tar.gz" "${tinymist_installed_serve}/${INSTALLED_TINYMIST_ARCHIVE}"
  as_root rm -f "${TINYMIST_BIN}"
  as_root tee "${TINYMIST_BIN}" >/dev/null <<'EOF'
#!/usr/bin/env bash
if [[ "${1-}" == "-V" ]]; then echo "tinymist 0.14.0"; else exit 0; fi
EOF
  as_root chmod 0755 "${TINYMIST_BIN}"
  : >"${FIXTURE_DIR}/requests"
  run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/bin:${PATH}" \
    VERSION="${installed_typst}" INSTALLTINYMIST="true" TINYMISTVERSION="${installed_tinymist}" \
    INSTALLCJKFONTS="true" INSTALLCOMPLETIONS="true" \
    "${installer}" >/dev/null
  reqs="$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')"
  [[ "${reqs}" -eq 2 ]] \
    && tinymist_reports_version "${installed_tinymist}" \
    && completions_match \
    && dir_is_empty "${installer_tmp}" \
    && no_install_leftovers
}

check "upgrades working older tinymist (0.14.0) using text-mode two-space .sha256" \
  upgrade_older_tinymist_text_sha256

check "curl stand-in recorded zero transport-flag violations" test ! -s "${FIXTURE_DIR}/violations"

reportResults
