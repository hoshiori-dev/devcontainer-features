#!/usr/bin/env bash
# Scenario "test_version_floor": debian:13 with version="v40.0" (leading v, minimum release) and firmware=false.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

check "cloud-hypervisor resolves to /usr/local/bin/cloud-hypervisor (0755 root, no setcap)" \
  binary_resolves_to cloud-hypervisor "${CH_BIN}"
check "ch-remote resolves to /usr/local/bin/ch-remote (0755 root, no setcap)" \
  binary_resolves_to ch-remote "${CH_REMOTE_BIN}"
check "cloud-hypervisor --version strips leading v and reports 40.0 (accepting v40.0.0 on line 1)" \
  binary_reports_version "${CH_BIN}" cloud-hypervisor "40.0"
check "ch-remote --version strips leading v and reports 40.0 (accepting v40.0.0 on line 1)" \
  binary_reports_version "${CH_REMOTE_BIN}" ch-remote "40.0"
check "no EDK2 firmware file is installed when firmware is false" firmware_absent
check "companion tools virtiofsd, qemu-img, and swtpm are not installed" no_companion_tools
check "settings file is root-owned 0644 with one remoteUser entry" settings_file_valid

if [[ ! -e /dev/kvm ]]; then
  check "start check exits zero and prints --device=/dev/kvm guidance when /dev/kvm is absent" check_reports_no_kvm
else
  check "start check exits zero" "${CH_CHECK}"
fi

check "package manager caches are clean" package_caches_clean
check "no temporary or staged install leftovers remain" no_install_leftovers

reportResults
