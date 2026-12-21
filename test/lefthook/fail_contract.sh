#!/bin/sh
# Scenario fail_contract: debian:12 with default options. Exercises option rejection, target-path checks, platform
# validation, unusable latest redirect, missing release/checksum/archive, checksum count and SHA-256 mismatch, binary
# version mismatch, prerequisites-present pm skip, failed second-install rollback, same-version reinstall skip with
# config update, and HTTPS-only curl flags against local fixtures without hitting the network.
set -eu

# The path is computed from $0 at run time, so shellcheck cannot follow it.
# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

test_dir="$(cd "$(dirname "$0")" && pwd)"
installer="${test_dir}/_feature/install.sh"
case "$(uname -m)" in
  x86_64) arch=x86_64 ;;
  aarch64) arch=arm64 ;;
esac
installed_ver="$(lefthook version)"
asset_name="lefthook_${installed_ver}_Linux_${arch}.gz"

FIXTURE_DIR="$(mktemp -d)"
export FIXTURE_DIR
fixtures="${FIXTURE_DIR}/fixtures"
mkdir -p "${fixtures}" "${FIXTURE_DIR}/bin" "${FIXTURE_DIR}/pm_spy" "${FIXTURE_DIR}/uname" "${FIXTURE_DIR}/original"
cp "${test_dir}/fixture_curl.sh" "${FIXTURE_DIR}/bin/curl"

# Stand-in package manager that records invocations and fails if called when forbidden.
cat >"${FIXTURE_DIR}/pm_spy/apt-get" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${FIXTURE_DIR}/pm_calls"
echo 'apt-get spy: unexpected package manager invocation' >&2
exit 99
EOF

# Stand-in uname reporting unsupported armv7l architecture for both -m and --machine.
cat >"${FIXTURE_DIR}/uname/uname" <<'EOF'
#!/bin/sh
case "${1-}" in
  -m | --machine) echo armv7l ;;
  *) exec /usr/bin/uname "$@" ;;
esac
EOF
chmod 0755 "${FIXTURE_DIR}/bin/curl" "${FIXTURE_DIR}/pm_spy/apt-get" "${FIXTURE_DIR}/uname/uname"
touch "${FIXTURE_DIR}/requests" "${FIXTURE_DIR}/curl_args" "${FIXTURE_DIR}/violations" "${FIXTURE_DIR}/pm_calls"

# Snapshot the build's installation to restore on exit.
cp -p "${LEFTHOOK_TARGET}" "${FIXTURE_DIR}/original/lefthook"
cp -p "${LEFTHOOK_PREPARE}" "${FIXTURE_DIR}/original/prepare.sh"
cp -p "${LEFTHOOK_CONFIG_FILE}" "${FIXTURE_DIR}/original/config"
cp -p "${LEFTHOOK_BASH_COMP}" "${FIXTURE_DIR}/original/bash"
cp -p "${LEFTHOOK_ZSH_COMP}" "${FIXTURE_DIR}/original/zsh"
cp -p "${LEFTHOOK_FISH_COMP}" "${FIXTURE_DIR}/original/fish"

restore_targets() {
  rm -rf "${LEFTHOOK_TARGET}" "${LEFTHOOK_PREPARE}" "${LEFTHOOK_CONFIG_FILE}" \
    "${LEFTHOOK_BASH_COMP}" "${LEFTHOOK_ZSH_COMP}" "${LEFTHOOK_FISH_COMP}"
  cp -p "${FIXTURE_DIR}/original/lefthook" "${LEFTHOOK_TARGET}"
  cp -p "${FIXTURE_DIR}/original/prepare.sh" "${LEFTHOOK_PREPARE}"
  cp -p "${FIXTURE_DIR}/original/config" "${LEFTHOOK_CONFIG_FILE}"
  cp -p "${FIXTURE_DIR}/original/bash" "${LEFTHOOK_BASH_COMP}"
  cp -p "${FIXTURE_DIR}/original/zsh" "${LEFTHOOK_ZSH_COMP}"
  cp -p "${FIXTURE_DIR}/original/fish" "${LEFTHOOK_FISH_COMP}"
}

restore() {
  if [ -e /usr/bin/apt-get.hidden ]; then mv /usr/bin/apt-get.hidden /usr/bin/apt-get; fi
  if [ -e /usr/bin/git.hidden ]; then mv /usr/bin/git.hidden /usr/bin/git; fi
  if [ -e /etc/os-release.saved ] || [ -L /etc/os-release.saved ]; then
    rm -f /etc/os-release
    mv /etc/os-release.saved /etc/os-release
  fi
  restore_targets
  rm -rf "${FIXTURE_DIR}"
}
trap restore EXIT

# Prepare gzipped binary, wrong-version binary, and checksum fixtures.
gzip -c "${LEFTHOOK_TARGET}" >"${fixtures}/${asset_name}"
real_sha="$(sha256sum "${fixtures}/${asset_name}" | awk '{ print $1 }')"
printf '%s  %s\n' "${real_sha}" "${asset_name}" >"${fixtures}/sums-valid"
printf '0000000000000000000000000000000000000000000000000000000000000000  %s\n' "${asset_name}" >"${fixtures}/sums-bad"
printf '%s  %s\n%s  %s\n' "${real_sha}" "${asset_name}" "${real_sha}" "${asset_name}" >"${fixtures}/sums-dup"
printf '%s  lefthook_%s_Linux_other.gz\n' "${real_sha}" "${installed_ver}" >"${fixtures}/sums-missing-entry"

wrong_bin="${fixtures}/wrong-lefthook"
printf '#!/bin/sh\necho 9.9.9\n' >"${wrong_bin}"
chmod 0755 "${wrong_bin}"
gzip -c "${wrong_bin}" >"${fixtures}/wrong-version.gz"
wrong_sha="$(sha256sum "${fixtures}/wrong-version.gz" | awk '{ print $1 }')"
printf '%s  %s\n' "${wrong_sha}" "${asset_name}" >"${fixtures}/sums-wrong-version"

reset_serve() {
  rm -rf "${FIXTURE_DIR}/serve"
  mkdir -p "${FIXTURE_DIR}/serve/github.com/evilmartians/lefthook/releases/download/v${installed_ver}"
  : >"${FIXTURE_DIR}/requests"
  : >"${FIXTURE_DIR}/pm_calls"
}

targets_state() {
  for targets_p in "${LEFTHOOK_TARGET}" "${LEFTHOOK_PREPARE}" "${LEFTHOOK_CONFIG_FILE}" \
    "${LEFTHOOK_BASH_COMP}" "${LEFTHOOK_ZSH_COMP}" "${LEFTHOOK_FISH_COMP}"; do
    if [ -f "${targets_p}" ] && [ ! -L "${targets_p}" ]; then
      printf '%s %s\n' "$(sha256sum <"${targets_p}")" "$(stat -c '%u:%a:%i:%Y' "${targets_p}")"
    else
      printf 'non-regular:%s\n' "${targets_p}"
    fi
  done
}

# Runs install.sh with curl and apt-get stubs, asserting exit != 0, output matching $1, zero requests when
# $2 = "no-net", zero pm calls when $3 = "no-pm", and all 6 managed targets unchanged.
expect_fail_install() {
  expect_pattern="$1"
  expect_net="$2"
  expect_pm="$3"
  shift 3
  before_state="$(targets_state)"
  : >"${FIXTURE_DIR}/requests"
  : >"${FIXTURE_DIR}/pm_calls"
  set +e
  out="$(env PATH="${FIXTURE_DIR}/bin:${FIXTURE_DIR}/pm_spy:${PATH}" "$@" "${installer}" 2>&1)"
  rc="$?"
  set -e
  if [ "${rc}" -eq 0 ]; then
    printf '  expected failure for /%s/, got exit 0\n' "${expect_pattern}"
    return 1
  fi
  if ! printf '%s\n' "${out}" | grep -Eq "${expect_pattern}"; then
    printf '  output did not match /%s/:\n%s\n' "${expect_pattern}" "${out}"
    return 1
  fi
  if [ "${expect_net}" = "no-net" ] && [ -s "${FIXTURE_DIR}/requests" ]; then
    printf '  unexpected network requests:\n%s\n' "$(cat "${FIXTURE_DIR}/requests")"
    return 1
  fi
  if [ "${expect_pm}" = "no-pm" ] && [ -s "${FIXTURE_DIR}/pm_calls" ]; then
    printf '  unexpected package manager calls:\n%s\n' "$(cat "${FIXTURE_DIR}/pm_calls")"
    return 1
  fi
  after_state="$(targets_state)"
  if [ "${before_state}" != "${after_state}" ]; then
    printf '  managed targets mutated on failure\n'
    return 1
  fi
}

# 1. Invalid, empty, malformed, pre-release, and below-floor VERSION values rejected before download or pm.
check_invalid_versions() {
  reset_serve
  nl_ver="$(printf '2.2.4\n2.2.4')"
  expect_fail_install 'version' no-net no-pm VERSION='' \
    && expect_fail_install 'version' no-net no-pm VERSION='2.2' \
    && expect_fail_install 'version' no-net no-pm VERSION='2.02.4' \
    && expect_fail_install 'version' no-net no-pm VERSION='main' \
    && expect_fail_install 'version' no-net no-pm VERSION='2.3.0-rc.1' \
    && expect_fail_install 'version' no-net no-pm VERSION='v2.3.0-beta.1' \
    && expect_fail_install 'version' no-net no-pm VERSION="${nl_ver}" \
    && expect_fail_install '2\.1\.15' no-net no-pm VERSION='2.1.14' \
    && expect_fail_install '2\.1\.15' no-net no-pm VERSION='v2.1.14'
}
check "invalid, empty, malformed, pre-release, and below-floor VERSION fail before download/pm" check_invalid_versions

# 2. Invalid INSTALLHOOKS values rejected before download or pm.
check_invalid_install_hooks() {
  reset_serve
  expect_fail_install 'installHooks' no-net no-pm INSTALLHOOKS='' \
    && expect_fail_install 'installHooks' no-net no-pm INSTALLHOOKS='always' \
    && expect_fail_install 'installHooks' no-net no-pm INSTALLHOOKS='true' \
    && expect_fail_install 'installHooks' no-net no-pm INSTALLHOOKS='AUTO'
}
check "invalid INSTALLHOOKS values fail before download/pm" check_invalid_install_hooks

# 3. Unusable latest redirect fails before any /download/ request.
check_unusable_latest_redirects() {
  latest_file="${FIXTURE_DIR}/serve/github.com/evilmartians/lefthook/releases/latest"

  reset_serve
  : >"${latest_file}.redirect"
  expect_fail_install 'releases/latest' net no-pm VERSION=latest || return 1
  if grep -q '/download/' "${FIXTURE_DIR}/requests"; then return 1; fi

  reset_serve
  printf 'https://example.com/evilmartians/lefthook/releases/tag/v2.3.3\n' >"${latest_file}.redirect"
  expect_fail_install 'releases/latest' net no-pm VERSION=latest || return 1
  if grep -q '/download/' "${FIXTURE_DIR}/requests"; then return 1; fi

  for bad_tag in v2.4.0-rc.1 badtag v2.1.14; do
    reset_serve
    printf 'https://github.com/evilmartians/lefthook/releases/tag/%s\n' "${bad_tag}" >"${latest_file}.redirect"
    expect_fail_install "${bad_tag}" net no-pm VERSION=latest || return 1
    if grep -q '/download/' "${FIXTURE_DIR}/requests"; then
      printf '  unexpected /download/ request for bad tag %s\n' "${bad_tag}"
      return 1
    fi
  done

  reset_serve
  : >"${latest_file}.fail"
  expect_fail_install 'releases/latest' net no-pm VERSION=latest || return 1
  if grep -q '/download/' "${FIXTURE_DIR}/requests"; then return 1; fi
}
check "unusable latest redirect (empty, wrong prefix, pre-release, malformed, below floor, error) fails" \
  check_unusable_latest_redirects

# 4. Missing release, missing checksums, missing archive, bad checksum count, SHA-256 mismatch, version mismatch.
check_verification_and_download_failures() {
  base_serve="${FIXTURE_DIR}/serve/github.com/evilmartians/lefthook/releases/download/v${installed_ver}"

  # Missing release/checksums for an unpublished version (keeps real binary intact).
  reset_serve
  expect_fail_install '9\.9\.9|checksums' net no-pm VERSION='9.9.9' || return 1

  # Force the replacement path with a stub reporting 0.0.0.
  printf '#!/bin/sh\necho 0.0.0\n' >"${LEFTHOOK_TARGET}"
  chmod 0755 "${LEFTHOOK_TARGET}"

  # Missing checksums file.
  reset_serve
  if ! expect_fail_install 'lefthook_checksums\.txt' net no-pm VERSION="${installed_ver}"; then
    cp -p "${FIXTURE_DIR}/original/lefthook" "${LEFTHOOK_TARGET}"
    return 1
  fi

  # Zero entries matching archive.
  reset_serve
  cp "${fixtures}/sums-missing-entry" "${base_serve}/lefthook_checksums.txt"
  if ! expect_fail_install 'verification failed' net no-pm VERSION="v${installed_ver}"; then
    cp -p "${FIXTURE_DIR}/original/lefthook" "${LEFTHOOK_TARGET}"
    return 1
  fi

  # Duplicate entries matching archive.
  reset_serve
  cp "${fixtures}/sums-dup" "${base_serve}/lefthook_checksums.txt"
  if ! expect_fail_install 'verification failed' net no-pm VERSION="v${installed_ver}"; then
    cp -p "${FIXTURE_DIR}/original/lefthook" "${LEFTHOOK_TARGET}"
    return 1
  fi

  # Missing archive while valid checksums exist.
  reset_serve
  cp "${fixtures}/sums-valid" "${base_serve}/lefthook_checksums.txt"
  if ! expect_fail_install "${asset_name}" net no-pm VERSION="v${installed_ver}"; then
    cp -p "${FIXTURE_DIR}/original/lefthook" "${LEFTHOOK_TARGET}"
    return 1
  fi

  # SHA-256 digest mismatch.
  reset_serve
  cp "${fixtures}/sums-bad" "${base_serve}/lefthook_checksums.txt"
  cp "${fixtures}/${asset_name}" "${base_serve}/${asset_name}"
  if ! expect_fail_install 'verification failed' net no-pm VERSION="${installed_ver}"; then
    cp -p "${FIXTURE_DIR}/original/lefthook" "${LEFTHOOK_TARGET}"
    return 1
  fi

  # Extracted binary version mismatch (checksum valid for the wrong binary).
  reset_serve
  cp "${fixtures}/sums-wrong-version" "${base_serve}/lefthook_checksums.txt"
  cp "${fixtures}/wrong-version.gz" "${base_serve}/${asset_name}"
  if ! expect_fail_install 'verification failed.*version' net no-pm VERSION="${installed_ver}"; then
    cp -p "${FIXTURE_DIR}/original/lefthook" "${LEFTHOOK_TARGET}"
    return 1
  fi

  cp -p "${FIXTURE_DIR}/original/lefthook" "${LEFTHOOK_TARGET}"
}
check "missing release/checksums/archive, bad checksum entry count, SHA mismatch, and version mismatch fail" \
  check_verification_and_download_failures

# 5. Unsupported arch, missing/unknown /etc/os-release, and missing package manager when prerequisite is missing.
check_unsupported_platforms() {
  reset_serve
  expect_fail_install 'armv7l' no-net no-pm PATH="${FIXTURE_DIR}/uname:${FIXTURE_DIR}/bin:${FIXTURE_DIR}/pm_spy:${PATH}" \
    || return 1

  mv /etc/os-release /etc/os-release.saved
  expect_fail_install '/etc/os-release' no-net no-pm || return 1
  printf 'ID=gentoo\n' >/etc/os-release
  expect_fail_install 'unsupported distribution' no-net no-pm || return 1
  rm -f /etc/os-release
  mv /etc/os-release.saved /etc/os-release

  # Hide apt-get AND git so a missing prerequisite triggers the package manager check.
  mv /usr/bin/apt-get /usr/bin/apt-get.hidden
  mv /usr/bin/git /usr/bin/git.hidden
  set +e
  out="$(env PATH="${FIXTURE_DIR}/bin:${PATH}" "${installer}" 2>&1)"
  rc="$?"
  set -e
  mv /usr/bin/git.hidden /usr/bin/git
  mv /usr/bin/apt-get.hidden /usr/bin/apt-get
  if [ "${rc}" -eq 0 ]; then
    echo '  expected failure when apt-get and git are missing'
    return 1
  fi
  printf '%s\n' "${out}" | grep -q 'apt-get' || {
    printf '  output did not mention apt-get:\n%s\n' "${out}"
    return 1
  }
  [ ! -s "${FIXTURE_DIR}/requests" ] || return 1
}
check "unsupported arch, missing/unknown os-release, and missing pm fail before download/pm" \
  check_unsupported_platforms

# 6. Prerequisites already present skips package manager.
check_prereqs_present_skips_pm() {
  reset_serve
  env PATH="${FIXTURE_DIR}/bin:${FIXTURE_DIR}/pm_spy:${PATH}" VERSION="${installed_ver}" "${installer}" >/dev/null
  [ ! -s "${FIXTURE_DIR}/pm_calls" ] || {
    printf '  package manager called despite prereqs present:\n%s\n' "$(cat "${FIXTURE_DIR}/pm_calls")"
    return 1
  }
  [ ! -s "${FIXTURE_DIR}/requests" ]
}
check "prerequisites already present skips package manager" check_prereqs_present_skips_pm

# 7. Non-regular target paths rejected before download or pm.
assert_non_regular_fails() {
  target_path="$1"
  target_kind="$2"
  reset_serve
  rm -f "${target_path}"
  if [ "${target_kind}" = "symlink" ]; then
    ln -s /bin/true "${target_path}"
  else
    mkdir "${target_path}"
  fi
  set +e
  out="$(env PATH="${FIXTURE_DIR}/bin:${FIXTURE_DIR}/pm_spy:${PATH}" "${installer}" 2>&1)"
  rc="$?"
  set -e
  rm -rf "${target_path}"
  restore_targets
  if [ "${rc}" -eq 0 ]; then
    printf '  expected failure for %s at %s\n' "${target_kind}" "${target_path}"
    return 1
  fi
  if ! printf '%s\n' "${out}" | grep -Fq "${target_path}"; then
    printf '  output did not name %s:\n%s\n' "${target_path}" "${out}"
    return 1
  fi
  [ ! -s "${FIXTURE_DIR}/requests" ] && [ ! -s "${FIXTURE_DIR}/pm_calls" ]
}

check_non_regular_targets() {
  assert_non_regular_fails "${LEFTHOOK_TARGET}" symlink \
    && assert_non_regular_fails "${LEFTHOOK_TARGET}" dir \
    && assert_non_regular_fails "${LEFTHOOK_CONFIG_FILE}" symlink \
    && assert_non_regular_fails "${LEFTHOOK_PREPARE}" dir \
    && assert_non_regular_fails "${LEFTHOOK_BASH_COMP}" symlink
}
check "non-regular managed target paths fail before download or pm" check_non_regular_targets

# 8. Failed second install preserves earlier binary, completions, prepare.sh, and config with no leftovers.
check_failed_second_install_rollback() {
  reset_serve
  expect_fail_install '9\.9\.9|checksums' net no-pm VERSION='9.9.9' INSTALLHOOKS='off' || return 1
  config_file_valid auto \
    && prepare_hook_valid \
    && lefthook_binary_metadata \
    && completions_match_lefthook \
    && no_install_leftovers
}
check "failed second install preserves earlier binary, completions, prepare.sh, config, and no leftovers" \
  check_failed_second_install_rollback

# 9. Same-version reinstall skips archive download, keeps binary inode/mtime, and updates config to new installHooks.
check_same_version_skips_download_and_updates_config() {
  reset_serve
  before_ino="$(stat -c '%i:%Y' "${LEFTHOOK_TARGET}")"
  env PATH="${FIXTURE_DIR}/bin:${FIXTURE_DIR}/pm_spy:${PATH}" \
    VERSION="${installed_ver}" INSTALLHOOKS='off' "${installer}" >/dev/null
  after_ino="$(stat -c '%i:%Y' "${LEFTHOOK_TARGET}")"
  [ "${before_ino}" = "${after_ino}" ] || {
    printf '  binary inode:mtime changed: %s -> %s\n' "${before_ino}" "${after_ino}"
    return 1
  }
  [ ! -s "${FIXTURE_DIR}/requests" ] || {
    printf '  unexpected network requests on same-version reinstall:\n%s\n' "$(cat "${FIXTURE_DIR}/requests")"
    return 1
  }
  [ ! -s "${FIXTURE_DIR}/pm_calls" ] || return 1
  config_file_valid off || return 1

  # Restore installHooks=auto and verify inode/mtime still unchanged.
  env PATH="${FIXTURE_DIR}/bin:${FIXTURE_DIR}/pm_spy:${PATH}" \
    VERSION="${installed_ver}" INSTALLHOOKS='auto' "${installer}" >/dev/null
  [ "${before_ino}" = "$(stat -c '%i:%Y' "${LEFTHOOK_TARGET}")" ] \
    && config_file_valid auto \
    && no_install_leftovers
}
check "same-version reinstall skips download, keeps binary inode/mtime, and updates config" \
  check_same_version_skips_download_and_updates_config

# 10. All curl calls respected HTTPS-only flags and HEAD-without-location for latest.
check "curl stand-in recorded zero HTTPS/fail/HEAD flag violations" test ! -s "${FIXTURE_DIR}/violations"

reportResults
