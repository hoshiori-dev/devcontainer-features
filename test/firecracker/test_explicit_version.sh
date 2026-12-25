#!/usr/bin/env bash
# Scenario "test_explicit_version": installs version 1.18.0 on debian:13 via the CLI, verifies both binaries and
# settings report 1.18.0, then runs the installer directly with a leading v (v1.17.0) to verify leading v acceptance
# and version replacement against an official release.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

check "firecracker reports explicit version 1.18.0" binary_reports_version firecracker 1.18.0
check "jailer reports explicit version 1.18.0" binary_reports_version jailer 1.18.0
check "settings record version 1.18.0 and extraTools=false" \
  bash -c "test \"\$(settings_field version)\" = 1.18.0 && test \"\$(settings_field extraTools)\" = false"
check "no *.debug files are installed in /usr/local/bin" no_debug_files
check "no extra tools are installed" no_extra_tools_installed

status=0
output="$(run_installer VERSION=v1.17.0)" || status=$?
printf '%s\n' "${output}"
check "installing with a leading v (v1.17.0) succeeds" test "${status}" -eq 0
check "firecracker reports 1.17.0 after installing v1.17.0" binary_reports_version firecracker 1.17.0
check "jailer reports 1.17.0 after installing v1.17.0" binary_reports_version jailer 1.17.0
check "settings record normalized version 1.17.0 without leading v" test "$(settings_field version)" = 1.17.0
check "check.sh exits zero after replacing with v1.17.0" check_script_reports_status
check "no temporary download or staging directories remain" no_install_leftovers

reportResults
