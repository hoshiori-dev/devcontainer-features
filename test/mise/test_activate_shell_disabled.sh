#!/bin/sh
# Scenario "test_activate_shell_disabled": ubuntu24.04 as vscode with activateShell=false.
# Verifies shims stay on PATH while bash, zsh, and fish have no interactive activation hooks.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

rc_files_have_no_mise_markers() {
  for rc_file in /etc/bash.bashrc /etc/bashrc /etc/zsh/zshrc /etc/zshrc; do
    if [ -e "${rc_file}" ] && grep -qE '>>> mise-feature >>>|<<< mise-feature <<<' "${rc_file}"; then
      return 1
    fi
  done
  return 0
}

fish_activate_absent() {
  [ ! -e "${MISE_FISH_ACTIVATE}" ] && [ ! -L "${MISE_FISH_ACTIVATE}" ]
}

check "command -v mise resolves to /usr/local/bin/mise (0755 root)" mise_resolves_to_usr_local_bin
check "mise doctor --json reports expected target, disabled self-update, shims_on_path, and dirs" doctor_matches_expected
check "mise self-update is disabled with instructions" self_update_is_disabled
check "completion files match mise completion output" completions_match
check "mise.1 manual page installed (0644 root)" man_page_installed
check "${MISE_PROFILE} is root's regular file mode 0644" profile_snippet_is_valid
check "clean sh -l login shell puts shims first and once on PATH" clean_login_shell_path_ok
check "shims appear once before system directories on PATH" path_shims_before_system "${PATH}" once
check "sh -l login shell keeps shims ahead of system directories without duplicates" login_shell_path_ok sh
check "bash -l login shell keeps shims ahead of system directories without duplicates" login_shell_path_ok bash
check "system bash and zsh rc files contain no mise-feature marker blocks" rc_files_have_no_mise_markers
check "${MISE_FISH_ACTIVATE} is absent when activateShell is false" fish_activate_absent
check "bash -i does not activate mise when activateShell is false" shell_doctor_activated_is bash -ic false
check "zsh -i does not activate mise when activateShell is false" shell_doctor_activated_is zsh -ic false
check "remote user is a member of group mise" member_of_mise
check "${MISE_VOLUME} belongs to group mise mode 2775" volume_is_group_2775
check "no staged or temporary leftovers remain" no_install_leftovers

reportResults
