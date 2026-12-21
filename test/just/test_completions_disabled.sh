#!/bin/sh
# Scenario "test_completions_disabled": ubuntu24.04 as vscode with installCompletions=false.
# Verifies all three completion files are absent while /usr/local/bin/just and just.1 exist and match.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

check "neither the remote user's nor root's home holds files created by the install" no_just_files_in_homes
check "no environment variable starting with JUST_ is set" no_just_env_vars
check "command -v just resolves to /usr/local/bin/just (0755 root)" just_resolves_to_usr_local_bin

# Computed at run time: default version installs whatever /releases/latest points to.
latest="$(latest_release)"
check "just --version reports resolved latest release (${latest})" just_reports_version "${latest}"
check "root also resolves /usr/local/bin/just and runs just --version (${latest})" root_resolves_just "${latest}"
check "running a recipe from a temporary justfile succeeds" just_runs_recipe
check "/usr/local/share/man/man1/just.1 (0644 root) matches just --man" man_page_matches
check "all three shell completion files are absent when installCompletions is false" completions_absent
check "package manager caches are clean" package_caches_clean
check "no staged or temporary install leftovers remain" no_install_leftovers

reportResults
