#!/bin/sh
# Scenario "test_changed_uid": group access and volume initialization after Dev Container tooling remaps the remote
# user's UID, reusing a pre-existing empty group `mise` (GID 23458). POSIX sh.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

readonly BUILD_UID=23456
readonly EXPECTED_GID=23458

volume_dirs_ready_and_writable() {
  for vol_sub in data data/shims cache state; do
    [ -d "${MISE_VOLUME}/${vol_sub}" ] || return 1
    [ "$(stat -c %u "${MISE_VOLUME}/${vol_sub}")" = "$(id -u)" ] || return 1
    touch "${MISE_VOLUME}/${vol_sub}/.write-test" && rm -f "${MISE_VOLUME}/${vol_sub}/.write-test" || return 1
  done
}

init_no_sudo_needed() {
  stub_dir="$(mktemp -d)"
  ok=0
  printf '#!/bin/sh\necho "sudo should not run" >&2\nexit 99\n' > "${stub_dir}/sudo"
  chmod 0755 "${stub_dir}/sudo"
  if ! PATH="${stub_dir}:${PATH}" "${MISE_INIT}" 2>"${stub_dir}/err" || [ -s "${stub_dir}/err" ]; then
    ok=1
  fi
  rm -rf "${stub_dir}"
  return "${ok}"
}

check "the tooling remapped the remote user's UID away from ${BUILD_UID}" [ "$(id -u)" != "${BUILD_UID}" ]
check "remote user is a member of group mise" member_of_mise
check "existing empty group mise kept its GID ${EXPECTED_GID}" \
  [ "$(awk -F: '$1 == "mise" {print $3}' /etc/group)" = "${EXPECTED_GID}" ]
check "group mise has single member developer" group_mise_single_member
check "${MISE_VOLUME} belongs to group mise mode 2775" volume_is_group_2775
check "remapped remote user no longer owns ${MISE_VOLUME} root directly" \
  [ "$(stat -c %u "${MISE_VOLUME}")" != "$(id -u)" ]
check "remote user writes to data, data/shims, cache, and state without privilege" volume_dirs_ready_and_writable
check "initialize runs cleanly without sudo or warnings on fitting volume" init_no_sudo_needed
check "command -v mise resolves to /usr/local/bin/mise (0755 root)" mise_resolves_to_usr_local_bin
check "mise doctor --json reports expected state" doctor_matches_expected

reportResults
