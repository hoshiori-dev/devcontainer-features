#!/bin/sh
# Scenario "test_version_floor": alpine:3.24 with version="v2026.9.0" (leading v, minimum release, static musl build).
# POSIX sh, because alpine:3.24 ships no bash.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

check "command -v mise resolves to /usr/local/bin/mise (0755 root)" mise_resolves_to_usr_local_bin
check "mise --version strips leading v and reports 2026.9.0" mise_reports_version "2026.9.0"
check "mise doctor --json reports musl target, disabled self-update, shims_on_path, and dirs" doctor_matches_expected
check "mise self-update is disabled with instructions on 2026.9.0" self_update_is_disabled
check "offline completions match 2026.9.0 output" completions_match
check "mise.1 manual page is installed (0644 root)" man_page_installed
check "${MISE_PROFILE} is root's regular file mode 0644" profile_snippet_is_valid
check "clean sh -l login shell puts shims first and once on PATH" clean_login_shell_path_ok
check "${MISE_FISH_ACTIVATE} is root's regular file mode 0644 with guards" fish_activate_is_valid
check "root install creates no group mise" no_mise_group
check "${MISE_VOLUME} is owned by root mode 0755" volume_is_root_755
check "package manager caches are clean" package_caches_clean
check "no staged or temporary leftovers remain" no_install_leftovers

reportResults
