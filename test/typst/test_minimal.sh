#!/usr/bin/env bash
# Scenario "test_minimal": debian:12 with installTinymist, installCjkFonts, and installCompletions set to false.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/checks.sh"

check "neither the remote user's nor root's home holds files created by the install" no_feature_files_in_homes
check "no environment variable starting with TYPST_ or TINYMIST_ is set" no_feature_env_vars
check "command -v typst resolves to /usr/local/bin/typst (0755 root)" typst_resolves_to_usr_local_bin

# Computed at run time: version defaults to latest.
latest_typst="$(latest_typst_release)"
check "typst --version reports resolved latest release (${latest_typst})" typst_reports_version "${latest_typst}"

check "tinymist is not installed" tinymist_absent
check "no managed completion files exist" all_completions_absent
check "no Noto CJK font families are discoverable by typst" cjk_fonts_absent
check "bash-completion, zsh, and fish were not installed" bash -c \
  '[[ ! -e /usr/share/bash-completion/bash_completion ]] \
    && ! command -v zsh >/dev/null 2>&1 && ! command -v fish >/dev/null 2>&1'
check "package manager caches are clean" package_caches_clean
check "no staged or temporary install leftovers remain" no_install_leftovers

reportResults
