#!/usr/bin/env bash
# Scenario "test_extra_tools": installs firecracker with extraTools=true on fedora:44 and verifies the bundled
# non-debug helper binaries are installed without version/arch suffixes, executable by every user, and recorded in
# /usr/local/share/firecracker/extra-tools.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

expected_tools_installed() {
  local tool path mode
  for tool in cpu-template-helper snapshot-editor seccompiler-bin; do
    path="${FC_BIN_DIR}/${tool}"
    [[ -f "${path}" && ! -L "${path}" && -x "${path}" ]] || {
      printf '  missing or non-executable tool: %s\n' "${path}" >&2
      return 1
    }
    mode="$(stat -c '%a' "${path}")"
    [[ "${mode}" == 755 ]] || {
      printf '  expected mode 755 on %s, got %s\n' "${path}" "${mode}" >&2
      return 1
    }
  done
  # Every name recorded in extra-tools exists as an executable regular file without a -v<ver>-<arch> suffix.
  local recorded count=0
  while IFS= read -r recorded; do
    [[ -n "${recorded}" ]] || continue
    if [[ "${recorded}" =~ -v[0-9]+\.[0-9]+\.[0-9]+- ]]; then
      printf '  recorded tool still has version suffix: %s\n' "${recorded}" >&2
      return 1
    fi
    if [[ "${recorded}" == *.debug ]]; then
      printf '  recorded tool is a debug file: %s\n' "${recorded}" >&2
      return 1
    fi
    path="${FC_BIN_DIR}/${recorded}"
    [[ -f "${path}" && ! -L "${path}" && -x "${path}" ]] || {
      printf '  recorded tool missing or not executable: %s\n' "${path}" >&2
      return 1
    }
    count=$((count + 1))
  done <"${FC_EXTRA_TOOLS_FILE}"
  ((count >= 3))
}

extra_tools_record_ok() {
  [[ -f "${FC_EXTRA_TOOLS_FILE}" ]] || return 1
  [[ "$(stat -c '%U:%G %a' "${FC_EXTRA_TOOLS_FILE}")" == "root:root 644" ]] || return 1
  local tool
  for tool in cpu-template-helper snapshot-editor seccompiler-bin; do
    grep -qx "${tool}" "${FC_EXTRA_TOOLS_FILE}" || {
      printf '  %s not listed in %s\n' "${tool}" "${FC_EXTRA_TOOLS_FILE}" >&2
      return 1
    }
  done
  # rebase-snap may be present or removed in future releases; when present in /usr/local/bin it must be recorded.
  if [[ -e "${FC_BIN_DIR}/rebase-snap" ]]; then
    grep -qx "rebase-snap" "${FC_EXTRA_TOOLS_FILE}" || return 1
    [[ "$(stat -c '%a' "${FC_BIN_DIR}/rebase-snap")" == 755 ]] || return 1
  fi
}

check "firecracker and jailer are installed at /usr/local/bin with mode 0755" core_binaries_mode_ok
check "settings record extraTools=true" test "$(settings_field extraTools)" = true
check "bundled helper tools exist without suffixes and are executable by every user" expected_tools_installed
check "extra-tools record is root-owned mode 0644 and lists installed helpers" extra_tools_record_ok
check "no *.debug files are installed in /usr/local/bin" no_debug_files
check "package-manager caches are empty" package_caches_empty
check "check.sh exits zero with a matching KVM summary or warning" check_script_reports_status

reportResults
