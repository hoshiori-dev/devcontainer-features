#!/bin/sh
# Install-twice test: installs version 1.59.0 with installCompletions false, then defaults (latest, true).
# Option values arrive as VERSION, INSTALLCOMPLETIONS, VERSION__DEFAULT, and INSTALLCOMPLETIONS__DEFAULT.
# POSIX sh, because alpine:3.24 ships no bash.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

if [ "${VERSION-}" != "1.59.0" ] || [ "${VERSION__DEFAULT-}" != "latest" ] \
  || [ "${INSTALLCOMPLETIONS-}" != "false" ] || [ "${INSTALLCOMPLETIONS__DEFAULT-}" != "true" ]; then
  printf 'unexpected duplicate.sh options: version=%s->%s installCompletions=%s->%s\n' \
    "${VERSION-}" "${VERSION__DEFAULT-}" "${INSTALLCOMPLETIONS-}" "${INSTALLCOMPLETIONS__DEFAULT-}" >&2
  exit 1
fi

# Computed at run time: the second install resolves whatever /releases/latest points to.
latest="$(latest_release)"
if [ "${latest}" = "1.59.0" ]; then
  echo 'replace path would not run because latest matches 1.59.0' >&2
  exit 1
fi
printf 'first install: %s, installCompletions=%s; second install: %s, installCompletions=%s (resolved %s)\n' \
  "${VERSION}" "${INSTALLCOMPLETIONS}" "${VERSION__DEFAULT}" "${INSTALLCOMPLETIONS__DEFAULT}" "${latest}"

check "neither the remote user's nor root's home holds files created by the installs" no_just_files_in_homes
check "no environment variable starting with JUST_ is set" no_just_env_vars
check "command -v just resolves to /usr/local/bin/just (0755 root)" just_resolves_to_usr_local_bin
check "just --version reports upgraded latest release (${latest})" just_reports_version "${latest}"

if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
  check "root also resolves /usr/local/bin/just and runs just --version (${latest})" root_resolves_just "${latest}"
fi

check "running a recipe from a temporary justfile succeeds" just_runs_recipe
check "/usr/local/share/man/man1/just.1 (0644 root) matches upgraded release" man_page_matches
check "completion files (0644 root) are present and match upgraded release" completions_match
check "package manager caches are clean" package_caches_clean
check "no staged or temporary leftovers remain after second install" no_install_leftovers

reportResults
