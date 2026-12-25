#!/usr/bin/env bash
# Scenario "test_version_floor": almalinux:10 with version "v0.14.0" and tinymistVersion "v0.14.0".
# Exercises leading v normalization, the 0.14.0 minimum release, and variable Noto Serif CJK font discovery.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/checks.sh"

check "neither the remote user's nor root's home holds files created by the install" no_feature_files_in_homes
check "no environment variable starting with TYPST_ or TINYMIST_ is set" no_feature_env_vars
check "command -v typst resolves to /usr/local/bin/typst (0755 root)" typst_resolves_to_usr_local_bin
check "command -v tinymist resolves to /usr/local/bin/tinymist (0755 root)" tinymist_resolves_to_usr_local_bin
check "typst --version reports 0.14.0 (without leading v)" typst_reports_version "0.14.0"
check "tinymist -V reports 0.14.0" tinymist_reports_version "0.14.0"

if can_sudo_root; then
  check "root also resolves /usr/local/bin/typst and runs typst --version (0.14.0)" root_resolves_typst "0.14.0"
  check "root also resolves /usr/local/bin/tinymist and runs tinymist -V (0.14.0)" \
    root_resolves_tinymist "0.14.0"
fi

# On AlmaLinux 10, only google-noto-serif-cjk-vf-fonts (variable) exists; typst >= 0.14.0 discovers it.
check "typst fonts lists Noto Sans CJK and variable Noto Serif CJK (SC and JP)" cjk_fonts_listed
check "CJK document using variable Noto Serif CJK SC and Noto Sans CJK JP compiles to nonempty PDF" compiles_cjk_pdf
check "all six completion files (0644 root) match 0.14.0 binary output" completions_match
check "package manager caches are clean" package_caches_clean
check "no staged or temporary install leftovers remain" no_install_leftovers

reportResults
