#!/bin/sh
# Scenario test_version_floor: alpine:3.24 with version "v2.1.15". Verifies leading "v" acceptance, minimum baseline
# execution on musl, matching completions, and valid fish completion without (string=.
set -eu

# The path is computed from $0 at run time, so shellcheck cannot follow it.
# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

check "command -v lefthook resolves to /usr/local/bin/lefthook" lefthook_resolves_to_usr_local_bin
check "/usr/local/bin/lefthook is a regular root-owned file with mode 0755" lefthook_binary_metadata
check "lefthook version strips leading v and reports 2.1.15 on alpine musl" lefthook_reports_version 2.1.15

binary_is_static_musl_compatible() {
  if command -v ldd >/dev/null 2>&1; then
    set +e
    ldd_out="$(ldd "${LEFTHOOK_TARGET}" 2>&1)"
    ldd_rc="$?"
    set -e
    # On Alpine musl, a static binary prints "Not a valid dynamic program" or exits non-zero.
    if [ "${ldd_rc}" -eq 0 ] && printf '%s\n' "${ldd_out}" | grep -q '=>'; then
      printf '  expected static binary, ldd reported:\n%s\n' "${ldd_out}"
      return 1
    fi
  fi
  lefthook version >/dev/null
}
check "lefthook binary runs as a static executable on musl" binary_is_static_musl_compatible

check "completion files are root-owned 0644, match lefthook completion, and fish lacks (string=" \
  completions_match_lefthook
check "/usr/local/share/lefthook-feature/config is root-owned 0644 with installHooks=auto" config_file_valid auto
check "/usr/local/share/lefthook-feature/prepare.sh is root-owned 0755" prepare_hook_valid
check "no temporary directory or staged file of the install remains" no_install_leftovers

reportResults
