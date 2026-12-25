#!/usr/bin/env bash
# Scenario "test_firmware_toggle": ubuntu24.04 as vscode with firmware=true.
# Re-runs _feature/install.sh with the same version to verify firmware=false removes the file, same-version reinstall
# preserves binary inodes and mtimes without re-downloading, and firmware=true restores the firmware file.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

file_stamp() {
  stat -c '%i %Y' "$1"
}

installed_ver="$(installed_ch_version)"
ch_stamp_before="$(file_stamp "${CH_BIN}")"
remote_stamp_before="$(file_stamp "${CH_REMOTE_BIN}")"

check "initial install provides EDK2 firmware (0644 root, non-empty)" firmware_installed
check "initial settings file records remoteUser=vscode" grep -qx 'remoteUser=vscode' "${CH_SETTINGS}"

status=0
output="$(run_installer VERSION="${installed_ver}" FIRMWARE=false _REMOTE_USER=vscode)" || status=$?
printf '%s\n' "${output}"
check "same-version reinstall with firmware=false exits zero" test "${status}" -eq 0
check "firmware=false removes both EDK2 firmware files" firmware_absent
check "same-version reinstall with firmware=false preserves cloud-hypervisor inode and mtime" \
  test "$(file_stamp "${CH_BIN}")" = "${ch_stamp_before}"
check "same-version reinstall with firmware=false preserves ch-remote inode and mtime" \
  test "$(file_stamp "${CH_REMOTE_BIN}")" = "${remote_stamp_before}"
check "settings file still records remoteUser=vscode after firmware=false reinstall" \
  grep -qx 'remoteUser=vscode' "${CH_SETTINGS}"

status=0
output="$(run_installer VERSION="${installed_ver}" FIRMWARE=true _REMOTE_USER=vscode)" || status=$?
printf '%s\n' "${output}"
check "same-version reinstall with firmware=true exits zero" test "${status}" -eq 0
check "firmware=true restores architecture-matching EDK2 firmware (0644 root, non-empty)" firmware_installed
check "same-version reinstall with firmware=true preserves cloud-hypervisor inode and mtime" \
  test "$(file_stamp "${CH_BIN}")" = "${ch_stamp_before}"
check "same-version reinstall with firmware=true preserves ch-remote inode and mtime" \
  test "$(file_stamp "${CH_REMOTE_BIN}")" = "${remote_stamp_before}"
check "settings file still records remoteUser=vscode after firmware=true reinstall" \
  grep -qx 'remoteUser=vscode' "${CH_SETTINGS}"
check "no temporary or staged install leftovers remain" no_install_leftovers

reportResults
