#!/bin/sh
# Install-twice test: installs version 2026.11.16 with activateShell false, then defaults (latest, activateShell true).
# Option values arrive as VERSION, ACTIVATESHELL, VERSION__DEFAULT, and ACTIVATESHELL__DEFAULT.
# POSIX sh, because alpine:3.24 ships no bash.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

if [ "${VERSION-}" != "2026.11.16" ] || [ "${VERSION__DEFAULT-}" != "latest" ] \
  || [ "${ACTIVATESHELL-}" != "false" ] || [ "${ACTIVATESHELL__DEFAULT-}" != "true" ]; then
  printf 'unexpected duplicate.sh options: version=%s->%s activateShell=%s->%s\n' \
    "${VERSION-}" "${VERSION__DEFAULT-}" "${ACTIVATESHELL-}" "${ACTIVATESHELL__DEFAULT-}" >&2
  exit 1
fi

latest="$(latest_release)"
if [ "${latest}" = "2026.11.16" ]; then
  printf 'replace path would not run because latest matches 2026.11.16\n' >&2
  exit 1
fi
printf 'first install: %s, activateShell=%s; second install: %s, activateShell=%s (resolved %s)\n' \
  "${VERSION}" "${ACTIVATESHELL}" "${VERSION__DEFAULT}" "${ACTIVATESHELL__DEFAULT}" "${latest}"

check "command -v mise resolves to /usr/local/bin/mise (0755 root)" mise_resolves_to_usr_local_bin
check "mise --version reports upgraded latest release (${latest})" mise_reports_version "${latest}"
check "mise doctor --json passes after upgrade" doctor_matches_expected
check "completion files match upgraded release" completions_match
check "mise.1 manual page present (0644 root)" man_page_installed
check "mise self-update remains disabled after second install" self_update_is_disabled
check "${MISE_PROFILE} remains root's regular file mode 0644" profile_snippet_is_valid
check "clean sh -l login shell keeps shims first and once on PATH" clean_login_shell_path_ok
check "shims stay ahead of system directories on PATH" path_shims_before_system "${PATH}" any

if command -v bash >/dev/null 2>&1 && { [ -f /etc/bash.bashrc ] || [ -f /etc/bashrc ]; }; then
  check "bash -i interactive activation restored on second install" shell_doctor_activated_is bash -ic true
fi
if command -v zsh >/dev/null 2>&1 && { [ -f /etc/zsh/zshrc ] || [ -f /etc/zshrc ]; }; then
  check "zsh -i interactive activation restored on second install" shell_doctor_activated_is zsh -ic true
fi
check "${MISE_FISH_ACTIVATE} restored on second install" fish_activate_is_valid

if [ "$(id -u)" -eq 0 ]; then
  check "root install keeps no group mise" no_mise_group
  check "${MISE_VOLUME} keeps 0:0 755" volume_is_root_755
else
  check "group mise appears once in /etc/group with single user membership" group_mise_single_member
  check "${MISE_VOLUME} keeps mise 2775" volume_is_group_2775
fi

check "no install leftovers remain after second install" no_install_leftovers

reportResults
