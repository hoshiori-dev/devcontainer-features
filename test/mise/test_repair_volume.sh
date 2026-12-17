#!/usr/bin/env bash
# Scenario "test_repair_volume": /usr/local/share/mise-feature/initialize on Ubuntu as vscode with passwordless sudo.
# Covers foreign UID & root entries, external symlinks, 6755 executable special-bit clearing, no-op when fitting,
# ls -lnARb fallback when find is absent, and warning without blocking when sudo is absent/denied/failing.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib

readonly INIT="/usr/local/share/mise-feature/initialize"
readonly VOLUME_DIR="/var/lib/mise"
readonly FOREIGN_ID=23457
readonly EXTERNAL_FILE="/tmp/mise-repair-external-file"
readonly EXTERNAL_DIR="/tmp/mise-repair-external-dir"

work_dir=""

cleanup() {
  if [[ -n "${work_dir}" ]]; then rm -rf "${work_dir}"; fi
  sudo rm -rf "${EXTERNAL_FILE}" "${EXTERNAL_DIR}" 2>/dev/null || true
}

volume_modes() {
  sudo find "${VOLUME_DIR}" -printf '%P %m\n' | sort
}

volume_state() {
  sudo find "${VOLUME_DIR}" -printf '%P %U %G %m\n' | sort
}

external_state() {
  stat -c '%u %g %a' "${EXTERNAL_FILE}" "${EXTERNAL_DIR}" "${EXTERNAL_DIR}/file"
}

run_init_with_path() {
  env PATH="$1" SUDO_RECORD="${2-}" "${INIT}" 2>"${work_dir}/warning"
}

warning_names() {
  grep -q '^mise: warning: .*\/var\/lib\/mise' "${work_dir}/warning" \
    && grep -q "$1" "${work_dir}/warning"
}

user_owns_everything_with_group_mise() {
  local not_owned not_in_group
  not_owned="$(find -P "${VOLUME_DIR}" ! -uid "$(id -u)" -print -quit)"
  not_in_group="$(find -P "${VOLUME_DIR}" ! -group mise -print -quit)"
  [[ -z "${not_owned}" && -z "${not_in_group}" ]]
}

# Symlinks selected commands into directory $1 (skipping any omitted command).
populate_bin_dir() {
  local dest="$1"
  shift
  local cmd resolved
  mkdir -p "${dest}"
  for cmd in "$@"; do
    resolved="$(command -v "${cmd}")"
    ln -sf "${resolved}" "${dest}/${cmd}"
  done
}

umask 022
trap cleanup EXIT
work_dir="$(mktemp -d)"

check "the remote user is not root" [ "$(id -u)" != 0 ]

# Prepare volume fixtures with foreign UID ownership and symlinks pointing outside /var/lib/mise.
mkdir -p "${VOLUME_DIR}/data/tools" "${VOLUME_DIR}/cache/dl" "${VOLUME_DIR}/state/trusted"
printf '%s\n' 'cached-data' >"${VOLUME_DIR}/cache/dl/item"
printf '%s\n' 'trusted-state' >"${VOLUME_DIR}/state/trusted/record"
sudo mkdir -p "${EXTERNAL_DIR}"
sudo touch "${EXTERNAL_FILE}" "${EXTERNAL_DIR}/file"
ln -s "${EXTERNAL_FILE}" "${VOLUME_DIR}/cache/external-file"
ln -s "${EXTERNAL_DIR}" "${VOLUME_DIR}/cache/external-dir"
external_before="$(external_state)"

sudo chown -hR "${FOREIGN_ID}:${FOREIGN_ID}" "${VOLUME_DIR}"
modes_before="$(volume_modes)"
foreign_state="$(volume_state)"

# 1. Warning paths when sudo is absent, denied, or failing.
populate_bin_dir "${work_dir}/no-sudo-bin" sh id awk find ls mkdir
check "initialize warns and exits 0 when sudo is absent" \
  run_init_with_path "${work_dir}/no-sudo-bin"
check "warning names /var/lib/mise and missing sudo" warning_names 'sudo is not available'
check "volume ownership stays unchanged when sudo is absent" \
  [ "$(volume_state)" = "${foreign_state}" ]

mkdir -p "${work_dir}/stubs"
cat >"${work_dir}/stubs/sudo" <<'STUB'
#!/bin/sh
echo 'simulated sudo failure' >&2
exit 1
STUB
chmod 0755 "${work_dir}/stubs/sudo"

check "initialize warns and exits 0 when sudo fails" \
  run_init_with_path "${work_dir}/stubs:${PATH}"
check "warning names /var/lib/mise and sudo failure reason" warning_names 'simulated sudo failure'
check "volume ownership stays unchanged when sudo fails" \
  [ "$(volume_state)" = "${foreign_state}" ]

# 2. Successful repair with passwordless sudo.
check "initialize repairs foreign volume with passwordless sudo" "${INIT}"
check "remote user owns everything in volume with group mise" user_owns_everything_with_group_mise
check "repair preserves ordinary permission bits" [ "$(volume_modes)" = "${modes_before}" ]
check "repair changes nothing outside ${VOLUME_DIR}" [ "$(external_state)" = "${external_before}" ]
volume_subdirs_writable() {
  local d
  for d in data data/shims cache state; do
    touch "${VOLUME_DIR}/${d}/.ok" && rm -f "${VOLUME_DIR}/${d}/.ok" || return 1
  done
}

check "volume subdirectories remain writable" volume_subdirs_writable

# 3. Foreign 6755 executable inside 2775 directory: setuid/setgid cleared and not restored.
special_dir="${VOLUME_DIR}/cache/special-modes"
special_file="${special_dir}/executable"
mkdir -p "${special_dir}"
printf '%s\n' 'mode fixture' >"${special_file}"
sudo chown -hR "${FOREIGN_ID}:${FOREIGN_ID}" "${special_dir}"
sudo chmod 2775 "${special_dir}"
sudo chmod 6755 "${special_file}"

check "foreign executable starts with mode 6755" [ "$(stat -c %a "${special_file}")" = 6755 ]
check "initialize repairs volume containing foreign 6755 executable" "${INIT}"
check "chown clears setuid and setgid bits to mode 755" [ "$(stat -c %a "${special_file}")" = 755 ]
check "directory keeps mode 2775" [ "$(stat -c %a "${special_dir}")" = 2775 ]
check "executable content is preserved" [ "$(cat "${special_file}")" = 'mode fixture' ]
check "executable belongs to remote user and group mise" \
  [ "$(stat -c '%u %G' "${special_file}")" = "$(id -u) mise" ]

# 4. Root-owned file left inside user-owned volume.
sudo mkdir -p "${VOLUME_DIR}/cache/deep/root"
sudo touch "${VOLUME_DIR}/cache/deep/root/file"
check "initialize repairs root-owned file among user files" "${INIT}"
check "remote user owns previously root-owned file" \
  [ "$(stat -c %u "${VOLUME_DIR}/cache/deep/root/file")" = "$(id -u)" ]

# 5. No-op when volume already fits (sudo not invoked, even with user-owned 6755 file).
cat >"${work_dir}/stubs/sudo" <<'STUB'
#!/bin/sh
: >"${SUDO_RECORD}"
exit 1
STUB
chmod 0755 "${work_dir}/stubs/sudo"
chmod 6755 "${special_file}"
fitting_state="$(volume_state)"

check "initialize succeeds on fitting volume without running sudo" \
  run_init_with_path "${work_dir}/stubs:${PATH}" "${work_dir}/called"
check "sudo is not invoked on fitting volume" test ! -e "${work_dir}/called"
check "no warning is printed on fitting volume" test ! -s "${work_dir}/warning"
check "fitting volume state is untouched" [ "$(volume_state)" = "${fitting_state}" ]

# 6. ls -lnARb fallback when find is absent.
populate_bin_dir "${work_dir}/no-find-bin" sh id awk ls mkdir sudo chown
check "find is absent in fallback PATH" \
  env PATH="${work_dir}/no-find-bin" sh -c '! command -v find >/dev/null 2>&1'
check "ls fallback skips sudo on fitting volume" \
  run_init_with_path "${work_dir}/stubs:${work_dir}/no-find-bin" "${work_dir}/called-ls"
check "sudo is not invoked by ls fallback when fitting" test ! -e "${work_dir}/called-ls"
check "ls fallback prints no warning when fitting" test ! -s "${work_dir}/warning"

sudo mkdir -p "${VOLUME_DIR}/cache/ls-fallback"
sudo touch "${VOLUME_DIR}/cache/ls-fallback/root-file"
check "ls fallback repairs non-fitting root file when find is absent" \
  run_init_with_path "${work_dir}/no-find-bin"
check "ls fallback transferred ownership to remote user and group mise" \
  [ "$(stat -c '%u %G' "${VOLUME_DIR}/cache/ls-fallback/root-file")" = "$(id -u) mise" ]

reportResults
