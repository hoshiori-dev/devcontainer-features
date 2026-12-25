#!/usr/bin/env bash
# Install-twice test: the CLI installs firecracker first with non-default options (an explicit version proposal and
# extraTools true), then with defaults (version latest, extraTools false). Option values arrive as VERSION,
# EXTRATOOLS, and their __DEFAULT counterparts.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

# The release the latest-release link names when the test runs; a release between build and test fails once.
latest="$(latest_release_version)"
printf 'first install: version=%s extraTools=%s; second install: version=%s extraTools=%s; latest now: %s\n' \
  "${VERSION-}" "${EXTRATOOLS-}" "${VERSION__DEFAULT-}" "${EXTRATOOLS__DEFAULT-}" "${latest}"

check "the CLI ran non-default options first and defaults second" \
  bash -c "test -n '${VERSION-}' && test '${VERSION__DEFAULT-}' = latest && \
test '${EXTRATOOLS-}' = true && test '${EXTRATOOLS__DEFAULT-}' = false"
check "firecracker reports the default latest release after the second install" \
  binary_reports_version firecracker "${latest}"
check "jailer reports the default latest release after the second install" \
  binary_reports_version jailer "${latest}"
check "settings record latest and extraTools=false after the second install" \
  bash -c "test \"\$(settings_field version)\" = '${latest}' && test \"\$(settings_field extraTools)\" = false"
check "previously recorded extra tools are removed when extraTools becomes false" no_extra_tools_installed
check "no *.debug files are installed in /usr/local/bin" no_debug_files
check "kvm group membership holds for non-root remote user" kvm_group_ok
check "check.sh exits zero with a matching KVM summary or warning" check_script_reports_status
check "no temporary download or staging directories remain" no_install_leftovers

reportResults
