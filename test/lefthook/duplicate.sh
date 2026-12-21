#!/bin/sh
# Install-twice test: lefthook is installed first with version 2.2.4 and installHooks on (the CLI's first non-default
# enum value), then with defaults (version latest, installHooks auto), verifying replacement, completions, and updated
# config. POSIX sh, because alpine:3.24 ships no bash.
set -eu

# The path is computed from $0 at run time, so shellcheck cannot follow it.
# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

if [ "${VERSION-}" != "2.2.4" ] || [ "${VERSION__DEFAULT-}" != "latest" ] \
  || [ "${INSTALLHOOKS-}" != "on" ] || [ "${INSTALLHOOKS__DEFAULT-}" != "auto" ]; then
  printf 'unexpected duplicate test inputs: VERSION=%s->%s INSTALLHOOKS=%s->%s\n' \
    "${VERSION-}" "${VERSION__DEFAULT-}" "${INSTALLHOOKS-}" "${INSTALLHOOKS__DEFAULT-}" >&2
  exit 1
fi

# Computed at run time: the second install selected whatever release the latest-release link names.
latest="$(latest_release)"
if [ "${latest}" = "2.2.4" ]; then
  echo 'the replace path would not run: the latest release is 2.2.4, the same as the first install' >&2
  exit 1
fi
printf 'first install: version=%s installHooks=%s; second install: version=%s installHooks=%s; latest now: %s\n' \
  "${VERSION}" "${INSTALLHOOKS}" "${VERSION__DEFAULT}" "${INSTALLHOOKS__DEFAULT}" "${latest}"

check "neither the remote user's nor root's home holds a file whose name contains lefthook" \
  no_lefthook_files_in_homes
check "command -v lefthook resolves to /usr/local/bin/lefthook" lefthook_resolves_to_usr_local_bin
check "/usr/local/bin/lefthook is a regular root-owned file with mode 0755" lefthook_binary_metadata

only_one_lefthook() {
  for only_one_path in /usr/local/bin/*lefthook* /usr/local/bin/.*lefthook*; do
    if [ -e "${only_one_path}" ] && [ "${only_one_path}" != "${LEFTHOOK_TARGET}" ]; then
      printf '  other file: %s\n' "${only_one_path}"
      return 1
    fi
  done
  [ -f "${LEFTHOOK_TARGET}" ]
}
check "/usr/local/bin holds only the single lefthook binary" only_one_lefthook

check "lefthook version reports the version the second install selected" lefthook_reports_version "${latest}"
check "completion files reflect the second install's version and fish lacks (string=" completions_match_lefthook
check "/usr/local/share/lefthook-feature/config is updated to installHooks=auto" config_file_valid auto
check "/usr/local/share/lefthook-feature/prepare.sh is root-owned 0755" prepare_hook_valid
check "no temporary directory or staged file of the installs remains" no_install_leftovers

reportResults
