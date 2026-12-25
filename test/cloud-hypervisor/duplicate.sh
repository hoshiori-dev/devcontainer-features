#!/usr/bin/env bash
# Install-twice test: the CLI installs first with non-default options (version 54.2, firmware false), then with the
# defaults (version latest, firmware true). Option values arrive as VERSION, FIRMWARE, and __DEFAULT counterparts.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

if [[ "${VERSION-}" != "54.2" || "${VERSION__DEFAULT-}" != "latest" \
  || "${FIRMWARE-}" != "false" || "${FIRMWARE__DEFAULT-}" != "true" ]]; then
  printf 'unexpected duplicate.sh options: version=%s->%s firmware=%s->%s\n' \
    "${VERSION-}" "${VERSION__DEFAULT-}" "${FIRMWARE-}" "${FIRMWARE__DEFAULT-}" >&2
  exit 1
fi

# Computed at run time: the second install resolves whatever /releases/latest points to.
latest="$(latest_release)"
if [[ "${latest}" == "54.2" ]]; then
  echo 'replace path would not run because latest matches 54.2' >&2
  exit 1
fi
printf 'first install: %s, firmware=%s; second install: %s, firmware=%s (resolved %s)\n' \
  "${VERSION}" "${FIRMWARE}" "${VERSION__DEFAULT}" "${FIRMWARE__DEFAULT}" "${latest}"

check "cloud-hypervisor resolves to /usr/local/bin/cloud-hypervisor (0755 root, no setcap)" \
  binary_resolves_to cloud-hypervisor "${CH_BIN}"
check "ch-remote resolves to /usr/local/bin/ch-remote (0755 root, no setcap)" \
  binary_resolves_to ch-remote "${CH_REMOTE_BIN}"
check "cloud-hypervisor --version reports upgraded latest release (${latest})" \
  binary_reports_version "${CH_BIN}" cloud-hypervisor "${latest}"
check "ch-remote --version reports upgraded latest release (${latest})" \
  binary_reports_version "${CH_REMOTE_BIN}" ch-remote "${latest}"
check "architecture-matching EDK2 firmware is present after second install (0644 root, non-empty)" firmware_installed
check "companion tools virtiofsd, qemu-img, and swtpm are not installed" no_companion_tools
check "settings file is root-owned 0644 with one remoteUser entry" settings_file_valid

if [[ ! -e /dev/kvm ]]; then
  check "start check exits zero and prints --device=/dev/kvm guidance when /dev/kvm is absent" check_reports_no_kvm
else
  check "start check exits zero" "${CH_CHECK}"
fi

check "package manager caches are clean" package_caches_clean
check "no temporary or staged install leftovers remain after second install" no_install_leftovers

reportResults
