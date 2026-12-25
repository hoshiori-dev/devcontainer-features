#!/usr/bin/env bash
# Scenario "test_restart_by_hand": firecracker with default options on ubuntu24.04 as non-root remote user vscode.
# Verifies re-running start.sh preserves state and ignores option env vars, checks check.sh behavior for absent KVM,
# inaccessible KVM, failed start record, and stale start record (restoring container state via trap), and checks
# non-root start.sh does nothing.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

record_backup=""
kvm_hidden=false
saved_kvm_mode=""
saved_kvm_group=""

restore_state() {
  if [[ "${kvm_hidden}" == true && -e /dev/kvm.fc_test_backup ]]; then
    as_root mv /dev/kvm.fc_test_backup /dev/kvm || true
    kvm_hidden=false
  fi
  if [[ -n "${saved_kvm_mode}" && -e /dev/kvm ]]; then
    as_root chgrp "${saved_kvm_group}" /dev/kvm || true
    as_root chmod "${saved_kvm_mode}" /dev/kvm || true
    saved_kvm_mode=""
  fi
  if [[ -n "${record_backup}" && -f "${record_backup}" ]]; then
    as_root cp "${record_backup}" "${FC_RECORD}" || true
    as_root chown root:root "${FC_RECORD}" || true
    as_root chmod 0644 "${FC_RECORD}" || true
    rm -f "${record_backup}"
  fi
}
trap restore_state EXIT

check_fails_naming() {
  local output
  if output="$("${FC_CHECK}" 2>&1)"; then
    printf '  expected check.sh to fail, but it exited 0: %s\n' "${output}" >&2
    return 1
  fi
  printf '%s\n' "${output}"
  grep -q -- "$1" <<<"${output}"
}

check_warns_kvm_absent() {
  local output
  output="$("${FC_CHECK}" 2>&1)" || return 1
  printf '%s\n' "${output}"
  grep -q 'warning:' <<<"${output}" && grep -qi 'requires KVM' <<<"${output}"
}

settings_before="$(cat "${FC_SETTINGS}")"
record_before="$(cat "${FC_RECORD}")"
marker="${FC_DATA_DIR}/restart-marker"
printf 'keep-me\n' >"${marker}"

nonroot_start_leaves_record_unchanged() {
  "${FC_START}" && [[ "$(cat "${FC_RECORD}")" == "${record_before}" ]]
}

# Non-root start.sh does nothing and leaves the record unchanged.
check "non-root start.sh exits zero without touching the start record" nonroot_start_leaves_record_unchanged

# Re-running start.sh as root with option-like env vars preserves settings, data, and record semantics.
check "re-running start.sh as root exits zero even with option env vars set" \
  as_root env VERSION=0.0.1 EXTRATOOLS=true "${FC_START}"
check "settings are unchanged by re-running start.sh with option env vars" \
  test "$(cat "${FC_SETTINGS}")" = "${settings_before}"
check "start record still matches PID 1 start time and reports started" \
  bash -c "test \"\$(record_field start)\" = \"\$(pid1_start_time)\" && test \"\$(record_field result)\" = started"
check "existing data under /var/lib/firecracker is preserved" test "$(cat "${marker}")" = "keep-me"
rm -f "${marker}"

record_backup="$(mktemp)"
cp "${FC_RECORD}" "${record_backup}"

# Failed start record causes check.sh to fail.
as_root sed -i 's/^result=.*/result=failed/; s/^reason=.*/reason=simulated failure/' "${FC_RECORD}"
check "check.sh fails when start record reports result=failed" check_fails_naming 'simulated failure'
as_root cp "${record_backup}" "${FC_RECORD}"

# When /dev/kvm is present, verify both inaccessible-KVM failure and absent-KVM warning paths cleanly.
if [[ -c /dev/kvm ]]; then
  saved_kvm_mode="$(stat -c '%a' /dev/kvm)"
  saved_kvm_group="$(stat -c '%G' /dev/kvm)"

  # Inaccessible /dev/kvm must fail check.sh with an actionable error naming /dev/kvm.
  as_root chgrp root /dev/kvm
  as_root chmod 0600 /dev/kvm
  check "check.sh fails naming /dev/kvm when non-root user lacks access" check_fails_naming '/dev/kvm'
  check "re-running start.sh restores /dev/kvm group kvm mode 0660" \
    bash -c "as_root '${FC_START}' && test \"\$(stat -c '%G %a' /dev/kvm)\" = 'kvm 660'"
  if [[ "$(stat -c '%G %a' /dev/kvm)" == "kvm 660" ]]; then
    saved_kvm_mode=""
    saved_kvm_group=""
  fi

  # Temporarily move /dev/kvm within the container's private tmpfs to exercise absent-KVM startup and check.sh warning.
  as_root mv /dev/kvm /dev/kvm.fc_test_backup
  kvm_hidden=true
  check "start.sh exits zero and records kvm=absent with result=started when /dev/kvm is absent" \
    bash -c "as_root '${FC_START}' && test \"\$(record_field result)\" = started && \
test \"\$(record_field kvm)\" = absent"
  check "check.sh warns and exits zero when /dev/kvm is absent" check_warns_kvm_absent
  as_root mv /dev/kvm.fc_test_backup /dev/kvm
  kvm_hidden=false
  check "start.sh restores kvm=available once /dev/kvm is back" \
    bash -c "as_root '${FC_START}' && test \"\$(record_field kvm)\" = available"
else
  check "check.sh warns and exits zero when /dev/kvm is absent" check_warns_kvm_absent
fi

# Stale start record (from an earlier container start). If PID 1 is non-root check.sh fails immediately; if PID 1 is
# root check.sh waits up to 60s before failing with the stale-record message.
as_root sed -i 's/^start=.*/start=0/' "${FC_RECORD}"
check "check.sh fails on a stale start record" check_fails_naming 'holds no record for the current container start'
as_root cp "${record_backup}" "${FC_RECORD}"
as_root chown root:root "${FC_RECORD}"
as_root chmod 0644 "${FC_RECORD}"
rm -f "${record_backup}"
record_backup=""

check "check.sh passes again once the start record is restored" check_script_reports_status

reportResults
