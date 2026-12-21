#!/bin/sh
# Scenario "test_version_floor": alpine:3.24 with version="v1.37.0" (leading v, minimum release, BusyBox userland).
# POSIX sh, because alpine:3.24 ships no bash.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

check "neither the remote user's nor root's home holds files created by the install" no_just_files_in_homes
check "no environment variable starting with JUST_ is set" no_just_env_vars
check "command -v just resolves to /usr/local/bin/just (0755 root)" just_resolves_to_usr_local_bin
check "just --version strips leading v and reports 1.37.0" just_reports_version "1.37.0"
check "running a recipe from a temporary justfile succeeds on BusyBox" just_runs_recipe
check "/usr/local/share/man/man1/just.1 (0644 root) matches just --man for 1.37.0" man_page_matches
check "completion files (0644 root) match just --completions output for 1.37.0" completions_match
check "bash, zsh, fish, man, and bash-completion were not installed on alpine" alpine_no_extra_packages
check "package manager caches are clean" package_caches_clean
check "no staged or temporary install leftovers remain" no_install_leftovers

reportResults
