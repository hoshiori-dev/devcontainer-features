#!/bin/sh
# Scenario "fail_contract": debian:12 with default options. Exercises option, platform, target-path,
# redirect, release/archive, SHA256SUMS, and binary-version rejections against local fixtures via curl/uname
# stand-ins; verifies failed runs keep previous files intact with zero temp/staged residue; and verifies
# same-version skip, installCompletions toggling, missing just.1 regeneration, and unreadable binary replacement.
# POSIX sh.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

test_dir="$(cd "$(dirname "$0")" && pwd)"
installer="${test_dir}/_feature/install.sh"

case "$(uname -m)" in
  x86_64) just_arch="x86_64" ;;
  aarch64) just_arch="aarch64" ;;
  *)
    printf 'unsupported test arch: %s\n' "$(uname -m)" >&2
    exit 1
    ;;
esac

installed_ver="$(just --version)"
installed_ver="${installed_ver#just }"

if [ "${installed_ver}" = "1.59.0" ]; then
  alt_version="1.37.0"
else
  alt_version="1.59.0"
fi
readonly ALT_VERSION="${alt_version}"
readonly ALT_ARCHIVE="just-${ALT_VERSION}-${just_arch}-unknown-linux-musl.tar.gz"
readonly INSTALLED_ARCHIVE="just-${installed_ver}-${just_arch}-unknown-linux-musl.tar.gz"
readonly MANAGED_FILES="${JUST_BIN} ${JUST_MAN} ${JUST_BASH_COMP} ${JUST_ZSH_COMP} ${JUST_FISH_COMP}"

FIXTURE_DIR="$(mktemp -d)"
export FIXTURE_DIR
fixtures="${FIXTURE_DIR}/fixtures"
installer_tmp="${FIXTURE_DIR}/installer-tmp"
mkdir -p "${fixtures}" "${installer_tmp}" "${FIXTURE_DIR}/bin" "${FIXTURE_DIR}/uname" \
  "${FIXTURE_DIR}/no-pm" "${FIXTURE_DIR}/fail-pm" "${FIXTURE_DIR}/original"
cp "${test_dir}/fixture_curl.sh" "${FIXTURE_DIR}/bin/curl"

# Stand-in uname reporting unsupported architecture riscv64.
cat <<'EOF' >"${FIXTURE_DIR}/uname/uname"
#!/bin/sh
if [ "${1-}" = "-m" ] || [ "${1-}" = "--machine" ]; then
  echo riscv64
else
  exec /usr/bin/uname "$@"
fi
EOF

# Stand-in apt-get that fails if invoked when all prerequisites are already present.
printf '#!/bin/sh\necho "apt-get should not run when prerequisites are present" >&2\nexit 99\n' \
  >"${FIXTURE_DIR}/fail-pm/apt-get"

# PATH without apt-get and tar so a missing prerequisite triggers the missing package manager gate.
for p_dir in /usr/local/sbin /usr/local/bin /usr/sbin /usr/bin /sbin /bin; do
  [ -d "${p_dir}" ] || continue
  for p_bin in "${p_dir}"/*; do
    [ -e "${p_bin}" ] || continue
    p_name="${p_bin##*/}"
    case "${p_name}" in
      apt-get | tar) continue ;;
    esac
    if [ ! -e "${FIXTURE_DIR}/no-pm/${p_name}" ]; then
      ln -s "${p_bin}" "${FIXTURE_DIR}/no-pm/${p_name}"
    fi
  done
done

chmod +x "${FIXTURE_DIR}/bin/curl" "${FIXTURE_DIR}/uname/uname" "${FIXTURE_DIR}/fail-pm/apt-get"
touch "${FIXTURE_DIR}/requests" "${FIXTURE_DIR}/violations"

run_as_root_env() {
  if [ "$(id -u)" -eq 0 ]; then
    env "$@"
  else
    sudo -n env "$@"
  fi
}

snapshot_originals() {
  snapshot_originals_idx=0
  for snapshot_originals_path in ${MANAGED_FILES}; do
    snapshot_originals_idx=$((snapshot_originals_idx + 1))
    if [ -e "${snapshot_originals_path}" ]; then
      cp -p "${snapshot_originals_path}" "${FIXTURE_DIR}/original/f_${snapshot_originals_idx}"
    fi
  done
  if [ -L /etc/os-release ]; then
    readlink /etc/os-release >"${FIXTURE_DIR}/os-release.link"
  elif [ -f /etc/os-release ]; then
    cp -p /etc/os-release "${FIXTURE_DIR}/os-release.file"
  fi
}

restore_os_release() {
  if [ -e "${FIXTURE_DIR}/os-release.link" ]; then
    as_root rm -rf /etc/os-release
    as_root ln -s "$(cat "${FIXTURE_DIR}/os-release.link")" /etc/os-release
  elif [ -e "${FIXTURE_DIR}/os-release.file" ]; then
    as_root rm -rf /etc/os-release
    as_root cp -p "${FIXTURE_DIR}/os-release.file" /etc/os-release
  fi
}

restore_managed_files() {
  restore_managed_files_idx=0
  for restore_managed_files_path in ${MANAGED_FILES}; do
    restore_managed_files_idx=$((restore_managed_files_idx + 1))
    as_root rm -rf "${restore_managed_files_path}"
    if [ -e "${FIXTURE_DIR}/original/f_${restore_managed_files_idx}" ]; then
      as_root mkdir -p "${restore_managed_files_path%/*}"
      as_root cp -p "${FIXTURE_DIR}/original/f_${restore_managed_files_idx}" "${restore_managed_files_path}"
    fi
  done
}

cleanup() {
  restore_os_release
  restore_managed_files
  rm -rf "${FIXTURE_DIR}"
}

snapshot_originals
trap cleanup EXIT

# Build local release archive fixtures offline from the installed binary and mock binaries.
mkdir -p "${FIXTURE_DIR}/pkg-valid" "${FIXTURE_DIR}/pkg-mismatch" "${FIXTURE_DIR}/pkg-broken"

cp -p "${FIXTURE_DIR}/original/f_1" "${FIXTURE_DIR}/pkg-valid/just"
cp -p "${FIXTURE_DIR}/original/f_2" "${FIXTURE_DIR}/pkg-valid/just.1"
chmod 0755 "${FIXTURE_DIR}/pkg-valid/just"
chmod 0644 "${FIXTURE_DIR}/pkg-valid/just.1"
tar -czf "${fixtures}/valid-installed.tar.gz" -C "${FIXTURE_DIR}/pkg-valid" just just.1
valid_installed_sha="$(file_sha256 "${fixtures}/valid-installed.tar.gz")"

printf '#!/bin/sh\necho "just 9.9.9"\n' >"${FIXTURE_DIR}/pkg-mismatch/just"
printf '.TH just 1\n' >"${FIXTURE_DIR}/pkg-mismatch/just.1"
chmod 0755 "${FIXTURE_DIR}/pkg-mismatch/just"
chmod 0644 "${FIXTURE_DIR}/pkg-mismatch/just.1"
tar -czf "${fixtures}/mismatch-ver.tar.gz" -C "${FIXTURE_DIR}/pkg-mismatch" just just.1
mismatch_ver_sha="$(file_sha256 "${fixtures}/mismatch-ver.tar.gz")"

printf '#!/bin/sh\nexit 1\n' >"${FIXTURE_DIR}/pkg-broken/just"
printf '.TH just 1\n' >"${FIXTURE_DIR}/pkg-broken/just.1"
chmod 0755 "${FIXTURE_DIR}/pkg-broken/just"
chmod 0644 "${FIXTURE_DIR}/pkg-broken/just.1"
tar -czf "${fixtures}/broken-bin.tar.gz" -C "${FIXTURE_DIR}/pkg-broken" just just.1
broken_bin_sha="$(file_sha256 "${fixtures}/broken-bin.tar.gz")"

printf 'not a valid just tarball\n' >"${fixtures}/fake.tar.gz"
fake_sha="$(file_sha256 "${fixtures}/fake.tar.gz")"

# Flip the first hex character of fake_sha to create a guaranteed mismatched digest.
case "${fake_sha}" in
  0*) wrong_sha="1${fake_sha#0}" ;;
  *) wrong_sha="0${fake_sha#?}" ;;
esac

reset_serve() {
  rm -rf "${FIXTURE_DIR}/serve" "${FIXTURE_DIR}/latest_redirect"
  mkdir -p "${FIXTURE_DIR}/serve/github.com/casey/just/releases/download/${ALT_VERSION}" \
    "${FIXTURE_DIR}/serve/github.com/casey/just/releases/download/${installed_ver}"
}

targets_state() {
  for targets_state_path in ${MANAGED_FILES}; do
    if [ -f "${targets_state_path}" ] && [ ! -L "${targets_state_path}" ]; then
      targets_state_sha="$(file_sha256 "${targets_state_path}")" || return 1
      targets_state_stat="$(stat -c '%i %Y' "${targets_state_path}")" || return 1
      printf '%s %s %s\n' "${targets_state_path}" "${targets_state_sha}" "${targets_state_stat}"
    else
      printf 'absent-or-nonregular:%s\n' "${targets_state_path}"
    fi
  done
}

baseline_state="$(targets_state)"

# Runs install.sh expecting failure matching ERE $1 and at most $2 curl requests, leaving targets and tmp untouched.
run_expect_fail() {
  run_expect_fail_pattern="$1"
  run_expect_fail_max_reqs="$2"
  shift 2
  : >"${FIXTURE_DIR}/requests"
  run_expect_fail_out="${FIXTURE_DIR}/last.out"
  if run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/bin:${PATH}" "$@" "${installer}" >"${run_expect_fail_out}" 2>&1; then
    printf 'expected installer to fail, but it succeeded\n' >&2
    return 1
  fi
  if [ -n "${run_expect_fail_pattern}" ] && ! grep -qiE "${run_expect_fail_pattern}" "${run_expect_fail_out}"; then
    printf 'output did not match /%s/i:\n%s\n' "${run_expect_fail_pattern}" "$(cat "${run_expect_fail_out}")" >&2
    return 1
  fi
  run_expect_fail_reqs="$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')"
  if [ "${run_expect_fail_reqs}" -gt "${run_expect_fail_max_reqs}" ]; then
    printf 'expected at most %s curl request(s), got %s:\n%s\n' \
      "${run_expect_fail_max_reqs}" "${run_expect_fail_reqs}" "$(cat "${FIXTURE_DIR}/requests")" >&2
    return 1
  fi
  if [ "$(targets_state)" != "${baseline_state}" ]; then
    printf 'managed target state changed after failed install\n' >&2
    return 1
  fi
  dir_is_empty "${installer_tmp}" && no_install_leftovers
}

# 1. Option rejections before any network call or package manager invocation.
reset_serve
for bad_ver in "" "1.59" "1.09.0" "01.59.0" "1.59.00" "main" "1.59.0-rc.1" "vv1.59.0"; do
  check "reject malformed version '${bad_ver}' before network" \
    run_expect_fail "version" 0 VERSION="${bad_ver}"
done
check "malformed version message includes the bad value" \
  run_expect_fail "1\.59\.0-rc\.1" 0 VERSION="1.59.0-rc.1"

for old_ver in "1.36.0" "v1.36.0" "0.99.0"; do
  check "reject version below floor '${old_ver}' before network" \
    run_expect_fail "1\.37\.0" 0 VERSION="${old_ver}"
done

for bad_comp in "" "yes" "0" "TRUE"; do
  check "reject invalid installCompletions '${bad_comp}' before network" \
    run_expect_fail "installCompletions" 0 INSTALLCOMPLETIONS="${bad_comp}"
done
check "invalid installCompletions message includes the bad value" \
  run_expect_fail "yes" 0 INSTALLCOMPLETIONS="yes"

# 2. Platform gate rejections (architecture, /etc/os-release, distro, missing package manager) before network.
check "reject unsupported architecture riscv64 before network" \
  run_expect_fail "riscv64" 0 PATH="${FIXTURE_DIR}/uname:${FIXTURE_DIR}/bin:${PATH}"

as_root rm -f /etc/os-release
check "reject missing /etc/os-release before network" \
  run_expect_fail "/etc/os-release" 0

printf 'ID=slackware\n' | as_root tee /etc/os-release >/dev/null
check "reject unsupported distribution slackware before network" \
  run_expect_fail "slackware" 0
restore_os_release

check "reject missing package manager when prerequisite is missing" \
  run_expect_fail "apt-get" 0 PATH="${FIXTURE_DIR}/no-pm:${FIXTURE_DIR}/bin" VERSION="${ALT_VERSION}"

# 3. Non-regular file at managed target paths (directory and broken symlink) before network.
nonregular_path_rejected() {
  nonregular_path_rejected_target="$1"
  shift
  : >"${FIXTURE_DIR}/requests"
  nonregular_path_rejected_out="${FIXTURE_DIR}/nonregular.out"
  if run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/bin:${PATH}" "$@" "${installer}" >"${nonregular_path_rejected_out}" 2>&1; then
    printf 'expected installer to reject non-regular path %s\n' "${nonregular_path_rejected_target}" >&2
    return 1
  fi
  if ! grep -qiE "${nonregular_path_rejected_target}|regular|directory|symlink" \
    "${nonregular_path_rejected_out}"; then
    printf 'unexpected output for non-regular path %s:\n%s\n' \
      "${nonregular_path_rejected_target}" "$(cat "${nonregular_path_rejected_out}")" >&2
    return 1
  fi
  [ "$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')" -eq 0 ] \
    && dir_is_empty "${installer_tmp}" \
    && no_install_leftovers
}

as_root rm -f "${JUST_MAN}"
as_root mkdir -p "${JUST_MAN}"
check "reject directory at /usr/local/share/man/man1/just.1 before network" \
  nonregular_path_rejected "${JUST_MAN}" VERSION="${installed_ver}"
as_root rmdir "${JUST_MAN}"

as_root ln -s /nonexistent-just-man-target "${JUST_MAN}"
check "reject broken symlink at /usr/local/share/man/man1/just.1 before network" \
  nonregular_path_rejected "${JUST_MAN}" VERSION="${installed_ver}"
as_root rm -f "${JUST_MAN}"
as_root cp -p "${FIXTURE_DIR}/original/f_2" "${JUST_MAN}"

as_root rm -f "${JUST_BASH_COMP}"
as_root mkdir -p "${JUST_BASH_COMP}"
check "reject directory at completion target even when installCompletions is false" \
  nonregular_path_rejected "${JUST_BASH_COMP}" VERSION="${installed_ver}" INSTALLCOMPLETIONS="false"
check "directory at completion target was not removed by failed install" test -d "${JUST_BASH_COMP}"
as_root rmdir "${JUST_BASH_COMP}"
as_root cp -p "${FIXTURE_DIR}/original/f_3" "${JUST_BASH_COMP}"

as_root rm -f "${JUST_BIN}"
as_root mkdir -p "${JUST_BIN}"
check "reject directory at /usr/local/bin/just before network" \
  nonregular_path_rejected "${JUST_BIN}" VERSION="${installed_ver}"
as_root rmdir "${JUST_BIN}"
as_root cp -p "${FIXTURE_DIR}/original/f_1" "${JUST_BIN}"

baseline_state="$(targets_state)"

# 4. Unusable latest redirects (at most 1 request, no SHA256SUMS or archive downloaded).
reset_serve
check "fail when releases/latest request fails" \
  run_expect_fail "releases/latest" 1 VERSION="latest"

printf 'https://example.invalid/tag/1.59.0\n' >"${FIXTURE_DIR}/latest_redirect"
check "fail on latest redirect outside github.com/casey/just/releases/tag/" \
  run_expect_fail "example\.invalid" 1 VERSION="latest"

printf 'https://github.com/casey/just/releases/tag/v1.59.0\n' >"${FIXTURE_DIR}/latest_redirect"
check "fail on latest redirect carrying leading v" \
  run_expect_fail "v1\.59\.0" 1 VERSION="latest"

printf 'https://github.com/casey/just/releases/tag/1.59\n' >"${FIXTURE_DIR}/latest_redirect"
check "fail on latest redirect with malformed tag" \
  run_expect_fail "1\.59" 1 VERSION="latest"

printf 'https://github.com/casey/just/releases/tag/1.36.0\n' >"${FIXTURE_DIR}/latest_redirect"
check "fail on latest redirect below 1.37.0" \
  run_expect_fail "1\.36\.0|1\.37\.0" 1 VERSION="latest"

# 5. Missing release, missing archive, and SHA256SUMS verification failures (with rollback verification).
alt_serve="${FIXTURE_DIR}/serve/github.com/casey/just/releases/download/${ALT_VERSION}"

reset_serve
check "fail when requested release does not exist" \
  run_expect_fail "${ALT_VERSION}" 2 VERSION="${ALT_VERSION}"

reset_serve
printf '%s  %s\n' "${fake_sha}" "${ALT_ARCHIVE}" >"${alt_serve}/SHA256SUMS"
check "fail when archive asset is missing from release" \
  run_expect_fail "${ALT_VERSION}|${ALT_ARCHIVE}" 2 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/fake.tar.gz" "${alt_serve}/${ALT_ARCHIVE}"
check "fail when SHA256SUMS is missing" \
  run_expect_fail "verification failed|SHA256SUMS|${ALT_VERSION}" 2 VERSION="${ALT_VERSION}"

reset_serve
: >"${alt_serve}/SHA256SUMS"
cp "${fixtures}/fake.tar.gz" "${alt_serve}/${ALT_ARCHIVE}"
check "fail when SHA256SUMS is empty" \
  run_expect_fail "verification failed" 2 VERSION="${ALT_VERSION}"

reset_serve
printf '%s  just-%s-other-unknown-linux-musl.tar.gz\n' "${fake_sha}" "${ALT_VERSION}" >"${alt_serve}/SHA256SUMS"
cp "${fixtures}/fake.tar.gz" "${alt_serve}/${ALT_ARCHIVE}"
check "fail when SHA256SUMS has no entry for target archive" \
  run_expect_fail "verification failed" 2 VERSION="${ALT_VERSION}"

reset_serve
printf '%s  %s\n%s  %s\n' "${fake_sha}" "${ALT_ARCHIVE}" "${fake_sha}" "${ALT_ARCHIVE}" >"${alt_serve}/SHA256SUMS"
cp "${fixtures}/fake.tar.gz" "${alt_serve}/${ALT_ARCHIVE}"
check "fail when SHA256SUMS has duplicate entries for target archive" \
  run_expect_fail "verification failed" 2 VERSION="${ALT_VERSION}"

reset_serve
printf '%s  %s\n' "${wrong_sha}" "${ALT_ARCHIVE}" >"${alt_serve}/SHA256SUMS"
cp "${fixtures}/fake.tar.gz" "${alt_serve}/${ALT_ARCHIVE}"
check "fail when archive SHA-256 differs from SHA256SUMS" \
  run_expect_fail "verification failed" 2 VERSION="${ALT_VERSION}"

# 6. Extracted binary version verification failures (with rollback verification).
reset_serve
printf '%s  %s\n' "${mismatch_ver_sha}" "${ALT_ARCHIVE}" >"${alt_serve}/SHA256SUMS"
cp "${fixtures}/mismatch-ver.tar.gz" "${alt_serve}/${ALT_ARCHIVE}"
check "fail when extracted binary reports wrong version (names expected and reported)" \
  run_expect_fail "${ALT_VERSION}.*9\.9\.9|9\.9\.9.*${ALT_VERSION}" 2 VERSION="${ALT_VERSION}"

reset_serve
printf '%s  %s\n' "${broken_bin_sha}" "${ALT_ARCHIVE}" >"${alt_serve}/SHA256SUMS"
cp "${fixtures}/broken-bin.tar.gz" "${alt_serve}/${ALT_ARCHIVE}"
check "fail when extracted binary exits non-zero" \
  run_expect_fail "${ALT_VERSION}|version" 2 VERSION="${ALT_VERSION}"

# 7. Same-version idempotency: skip download, preserve inode/mtime, do not invoke package manager.
reset_serve
bin_stat_before="$(stat -c '%i %Y' "${JUST_BIN}")"
man_stat_before="$(stat -c '%i %Y' "${JUST_MAN}")"

same_version_skip_check() {
  same_version_skip_check_ver="$1"
  same_version_skip_check_comp="$2"
  : >"${FIXTURE_DIR}/requests"
  run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/fail-pm:${FIXTURE_DIR}/bin:${PATH}" \
    VERSION="${same_version_skip_check_ver}" INSTALLCOMPLETIONS="${same_version_skip_check_comp}" \
    "${installer}" >/dev/null
  [ "$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')" -eq 0 ] \
    && [ "$(stat -c '%i %Y' "${JUST_BIN}")" = "${bin_stat_before}" ] \
    && dir_is_empty "${installer_tmp}" \
    && no_install_leftovers
}

check "same-version reinstall skips download, skips package manager, and preserves binary inode/mtime" \
  same_version_skip_check "${installed_ver}" "true"
check "same-version reinstall preserves just.1 inode/mtime when present" \
  test "$(stat -c '%i %Y' "${JUST_MAN}")" = "${man_stat_before}"
check "same-version reinstall with leading v skips download and preserves binary inode/mtime" \
  same_version_skip_check "v${installed_ver}" "true"

# 8. Same-version installCompletions toggling (true -> false -> true) without downloading archive.
check "toggling installCompletions true -> false on same version skips download and preserves binary" \
  same_version_skip_check "${installed_ver}" "false"
check "all three completion files removed after toggling installCompletions to false" completions_absent
check "just.1 remains intact after toggling installCompletions to false" man_page_matches

check "toggling installCompletions false -> true on same version skips download and preserves binary" \
  same_version_skip_check "${installed_ver}" "true"
check "all three completion files regenerated after toggling installCompletions to true" completions_match
check "just.1 remains intact after toggling installCompletions to true" man_page_matches

# 9. Missing just.1 regeneration on same-version reinstall without downloading archive.
as_root rm -f "${JUST_MAN}"
check "same-version reinstall with missing just.1 skips download and preserves binary" \
  same_version_skip_check "${installed_ver}" "true"
check "missing just.1 regenerated via just --man on same-version reinstall" man_page_matches

as_root rm -f "${JUST_MAN}"
check "same-version reinstall with installCompletions=false also regenerates missing just.1" \
  same_version_skip_check "${installed_ver}" "false"
check "just.1 regenerated even when installCompletions is false" man_page_matches
check "completions remain absent when installCompletions is false" completions_absent

# 10. Unreadable existing /usr/local/bin/just replacement (non-zero exit and unrecognizable output).
installed_serve="${FIXTURE_DIR}/serve/github.com/casey/just/releases/download/${installed_ver}"

replace_unreadable_check() {
  replace_unreadable_check_body="$1"
  reset_serve
  printf '%s  %s\n' "${valid_installed_sha}" "${INSTALLED_ARCHIVE}" >"${installed_serve}/SHA256SUMS"
  cp "${fixtures}/valid-installed.tar.gz" "${installed_serve}/${INSTALLED_ARCHIVE}"
  printf '%s\n' "${replace_unreadable_check_body}" | as_root tee "${JUST_BIN}" >/dev/null
  as_root chmod 0755 "${JUST_BIN}"
  : >"${FIXTURE_DIR}/requests"
  run_as_root_env FIXTURE_DIR="${FIXTURE_DIR}" TMPDIR="${installer_tmp}" \
    PATH="${FIXTURE_DIR}/bin:${PATH}" \
    VERSION="${installed_ver}" INSTALLCOMPLETIONS="true" \
    "${installer}" >/dev/null
  [ "$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')" -eq 2 ] \
    && just_reports_version "${installed_ver}" \
    && man_page_matches \
    && completions_match \
    && dir_is_empty "${installer_tmp}" \
    && no_install_leftovers
}

check "replaces existing /usr/local/bin/just that exits non-zero" \
  replace_unreadable_check '#!/bin/sh
exit 1'

check "replaces existing /usr/local/bin/just that prints unrecognizable version" \
  replace_unreadable_check '#!/bin/sh
echo "not-a-valid-version"'

check "curl stand-in recorded zero transport-flag violations" test ! -s "${FIXTURE_DIR}/violations"

reportResults
