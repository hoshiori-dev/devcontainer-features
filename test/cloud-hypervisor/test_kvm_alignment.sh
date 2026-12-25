#!/usr/bin/env bash
# Scenario "test_kvm_alignment": ubuntu24.04 as vscode with default options.
# Uses a stand-in character device (major 1, minor 3 — /dev/null) at /dev/kvm to verify align_kvm_group.sh and
# check.sh across all alignment rules without modifying device metadata. Cleans up any mock /dev/kvm on exit.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

readonly MOCK_KVM="/dev/kvm"

created_kvm=false
settings_backup=""

cleanup() {
  if [[ -n "${settings_backup}" && -f "${settings_backup}" && ! -L "${settings_backup}" ]]; then
    as_root cp -p "${settings_backup}" "${CH_SETTINGS}" || true
    as_root rm -f "${settings_backup}" || true
  fi
  if [[ "${created_kvm}" == true && ( -e "${MOCK_KVM}" || -L "${MOCK_KVM}" ) ]]; then
    as_root rm -f "${MOCK_KVM}" || true
  fi
}

trap cleanup EXIT

make_kvm() {
  local gid="$1"
  local mode="$2"
  as_root rm -f "${MOCK_KVM}"
  as_root mknod "${MOCK_KVM}" c 1 3
  created_kvm=true
  as_root chown "root:${gid}" "${MOCK_KVM}"
  as_root chmod "${mode}" "${MOCK_KVM}"
}

kvm_listing() {
  as_root stat -c '%u %g %a %F' "${MOCK_KVM}"
}

# Runs align_kvm_group.sh as root and asserts it exits zero without changing /dev/kvm metadata.
align_preserves_kvm() {
  local before after
  before="$(kvm_listing)"
  as_root "${CH_ALIGN}" || return 1
  after="$(kvm_listing)"
  [[ "${before}" == "${after}" ]]
}

group_gid() {
  getent group "$1" | cut -d: -f3
}

is_member() {
  [[ " $(id -nG vscode) " == *" $1 "* ]]
}

# Selects an existing container group with GID > 0 that vscode does not already belong to.
pick_existing_group() {
  local candidate gid user_gids
  user_gids=" $(id -G vscode) "
  for candidate in audio video plugdev tape dialout; do
    if gid="$(getent group "${candidate}" | cut -d: -f3)" && [[ -n "${gid}" ]] \
      && ((gid > 0)) && [[ "${user_gids}" != *" ${gid} "* ]]; then
      printf '%s\n' "${candidate}"
      return 0
    fi
  done
  while IFS=: read -r candidate _ gid _; do
    if [[ "${candidate}" != "root" && "${candidate}" != "kvm-host" ]] \
      && ((gid > 0)) && [[ "${user_gids}" != *" ${gid} "* ]]; then
      printf '%s\n' "${candidate}"
      return 0
    fi
  done < <(getent group)
  return 1
}

check_reports_usable_kvm() {
  local output version
  version="$("${CH_BIN}" --version)" || return 1
  version="${version%%$'\n'*}"
  version="${version%$'\r'}"
  output="$("${CH_CHECK}" 2>&1)" || return 1
  printf '%s\n' "${output}"
  grep -qF "${version}" <<<"${output}" && grep -qi 'available' <<<"${output}"
}

check_reports_unusable_kvm() {
  local output status=0
  output="$("${CH_CHECK}" 2>&1)" || status=$?
  printf '%s\n' "${output}"
  ((status != 0)) && grep -q 'result=' <<<"${output}" && grep -q 'reason=' <<<"${output}"
}

check_manual_rerun_idempotent() {
  local before after status=0
  before="$(cat "${CH_RECORD}")" || return 1
  "${CH_CHECK}" >/dev/null 2>&1 || status=$?
  after="$(cat "${CH_RECORD}")" || return 1
  ((status == 0)) && [[ "${before}" == "${after}" ]]
}

record_mode_matches() {
  local actual expected="$1"
  actual="$(record_field deviceMode)"
  [[ "${actual}" == "${expected}" || "${actual}" == "0${expected}" ]]
}

record_has() {
  local pair key expected actual
  for pair in "$@"; do
    key="${pair%%=*}"
    expected="${pair#*=}"
    actual="$(record_field "${key}")" || return 1
    if [[ "${actual}" != "${expected}" ]]; then
      printf '  expected %s=%s, got %s\n' "${key}" "${expected}" "${actual}"
      return 1
    fi
  done
  return 0
}

if [[ -e "${MOCK_KVM}" || -L "${MOCK_KVM}" ]]; then
  printf 'test_kvm_alignment requires /dev/kvm to be absent before creating a mock device\n' >&2
  exit 1
fi

groups_before="$(id -nG vscode)"

# Case: /dev/kvm absent.
check "No /dev/kvm: start check exits zero and prints --device=/dev/kvm guidance" check_reports_no_kvm
check "No /dev/kvm: start record shows kvm=unavailable and result=unchanged" \
  record_has kvm=unavailable result=unchanged

# Case: /dev/kvm is a symlink to /dev/null -> treat as unavailable and unchanged.
as_root ln -s /dev/null "${MOCK_KVM}"
created_kvm=true
check "Symlinked /dev/kvm: entrypoint exits zero and leaves symlink unchanged" align_preserves_kvm
# $1 intentionally expands inside the inner bash -c so missing symlinks fail inside check.
# shellcheck disable=SC2016
check "Symlinked /dev/kvm: target remains /dev/null" \
  bash -c '[[ -L "$1" && "$(readlink "$1")" == /dev/null ]]' _ "${MOCK_KVM}"
check "Symlinked /dev/kvm: remote user groups are unchanged" test "$(id -nG vscode)" = "${groups_before}"
check "Symlinked /dev/kvm: no kvm-host group was created" bash -c '! getent group kvm-host'
check "Symlinked /dev/kvm: start record shows kvm=unavailable and result=unchanged" \
  record_has kvm=unavailable result=unchanged
check "Symlinked /dev/kvm: start check exits zero and prints --device=/dev/kvm guidance" check_reports_no_kvm
as_root rm -f "${MOCK_KVM}"
created_kvm=false

# Case: GID 0 (root group).
make_kvm 0 0660
check "GID 0: entrypoint exits zero and leaves /dev/kvm unchanged" align_preserves_kvm
check "GID 0: remote user groups are unchanged" test "$(id -nG vscode)" = "${groups_before}"
check "GID 0: no kvm-host group was created" bash -c '! getent group kvm-host'
check "GID 0: start record shows result=unchanged and deviceGid=0" \
  record_has result=unchanged deviceGid=0
check "GID 0: start check exits non-zero and prints the record" check_reports_unusable_kvm

# Case: world-read/write device.
make_kvm 4242 0666
check "World-rw /dev/kvm: entrypoint exits zero and leaves /dev/kvm unchanged" align_preserves_kvm
check "World-rw /dev/kvm: remote user groups are unchanged" test "$(id -nG vscode)" = "${groups_before}"
check "World-rw /dev/kvm: no kvm-host group was created" bash -c '! getent group kvm-host'
check "World-rw /dev/kvm: start record shows result=unchanged and deviceGid=4242" \
  record_has result=unchanged deviceGid=4242
check "World-rw /dev/kvm: start check exits zero because device is world rw" check_reports_usable_kvm

# Case: missing group read/write permission.
make_kvm 4242 0640
check "Group read-only /dev/kvm: entrypoint exits zero and leaves /dev/kvm unchanged" align_preserves_kvm
check "Group read-only /dev/kvm: remote user groups are unchanged" test "$(id -nG vscode)" = "${groups_before}"
check "Group read-only /dev/kvm: no kvm-host group was created" bash -c '! getent group kvm-host'
check "Group read-only /dev/kvm: start record shows result=unchanged" record_has result=unchanged
check "Group read-only /dev/kvm: record reports mode 640" record_mode_matches 640
check "Group read-only /dev/kvm: start check exits non-zero and prints the record" check_reports_unusable_kvm

# Case: unused non-zero GID with group rw -> create kvm-host.
make_kvm 4242 0660
check "Unused GID: entrypoint exits zero and leaves /dev/kvm unchanged" align_preserves_kvm
check "Unused GID: kvm-host has GID 4242" test "$(group_gid kvm-host)" = 4242
check "Unused GID: remote user is a member of kvm-host" is_member kvm-host
check "Unused GID: a new process of vscode can read and write /dev/kvm" \
  as_root runuser -u vscode -- test -r "${MOCK_KVM}" -a -w "${MOCK_KVM}"
check "Unused GID: start record names result=aligned, kvm=available, deviceGid=4242, group=kvm-host" \
  record_has result=aligned kvm=available deviceGid=4242 group=kvm-host remoteUser=vscode
check "Unused GID: start record reports mode 660" record_mode_matches 660
check "Unused GID: start record is readable and not writable by vscode" start_record_valid
check "Unused GID: start check exits zero with version and KVM availability summary" check_reports_usable_kvm
check "Unused GID: manual re-run of start check leaves start record unchanged" check_manual_rerun_idempotent

# Case: host GID changed between starts -> renumber kvm-host.
make_kvm 4343 0660
check "Host GID changed: entrypoint exits zero and leaves /dev/kvm unchanged" align_preserves_kvm
check "Host GID changed: kvm-host has new GID 4343" test "$(group_gid kvm-host)" = 4343
check "Host GID changed: remote user is still a member of kvm-host" is_member kvm-host
check "Host GID changed: start record names deviceGid=4343 and group=kvm-host" \
  record_has result=aligned deviceGid=4343 group=kvm-host
check "Host GID changed: start check exits zero" check_reports_usable_kvm

# Case: existing group matches /dev/kvm GID -> join existing group without renumbering.
existing_group="$(pick_existing_group)"
existing_gid="$(group_gid "${existing_group}")"
make_kvm "${existing_gid}" 0660
check "Existing group (${existing_group}): entrypoint exits zero and leaves /dev/kvm unchanged" align_preserves_kvm
check "Existing group (${existing_group}): remote user is a member" is_member "${existing_group}"
check "Existing group (${existing_group}): no group was renumbered" \
  test "$(group_gid kvm-host):$(group_gid "${existing_group}")" = "4343:${existing_gid}"
check "Existing group (${existing_group}): start record names group and GID" \
  record_has result=aligned "group=${existing_group}" "deviceGid=${existing_gid}"

# Case: non-root entrypoint exits zero and changes nothing, writing no record.
groups_now="$(id -nG vscode)"
record_before="$(cat "${CH_RECORD}")"
make_kvm 4545 0660
check "Non-root entrypoint: exits zero" "${CH_ALIGN}"
check "Non-root entrypoint: no group changed" \
  test "$(id -nG vscode):$(group_gid kvm-host)" = "${groups_now}:4343"
check "Non-root entrypoint: start record was not rewritten" test "$(cat "${CH_RECORD}")" = "${record_before}"

# Case: environment variables do not override settings file.
make_kvm 4646 0660
check "Environment override ignored: entrypoint exits zero" \
  as_root env REMOTE_USER=nobody _REMOTE_USER=nobody "${CH_ALIGN}"
check "Environment override ignored: kvm-host aligned to 4646 for vscode" \
  test "$(group_gid kvm-host):$(record_field remoteUser)" = "4646:vscode"

# Case: root remote user in settings.
tmp_backup="$(as_root mktemp)"
if ! as_root cp -p "${CH_SETTINGS}" "${tmp_backup}"; then
  as_root rm -f "${tmp_backup}" || true
  exit 1
fi
settings_backup="${tmp_backup}"
printf 'remoteUser=root\n' | as_root tee "${CH_SETTINGS}" >/dev/null
make_kvm 4747 0660
check "Root remote user: entrypoint exits zero and leaves /dev/kvm unchanged" align_preserves_kvm
check "Root remote user: no group was created or changed" \
  test "$(id -nG vscode):$(group_gid kvm-host)" = "${groups_now}:4646"
check "Root remote user: start record shows remoteUser=root and result=unchanged" \
  record_has remoteUser=root result=unchanged
as_root cp -p "${settings_backup}" "${CH_SETTINGS}"
as_root rm -f "${settings_backup}"
settings_backup=""

# Remove mock /dev/kvm and confirm clean unavailable state.
as_root rm -f "${MOCK_KVM}"
created_kvm=false
check "After removing mock /dev/kvm: entrypoint exits zero" as_root "${CH_ALIGN}"
check "After removing mock /dev/kvm: start record reports kvm=unavailable" \
  record_has kvm=unavailable result=unchanged
check "After removing mock /dev/kvm: start check exits zero with --device=/dev/kvm guidance" check_reports_no_kvm

reportResults
