#!/bin/sh
# Scenario test_version_explicit: alpine:3.24 with version 5.8.3. POSIX sh, because alpine:3.24 ships no bash.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

check "k3d resolves to /usr/local/bin/k3d" k3d_resolves_to_usr_local_bin
check "k3d --version reports k3d version v5.8.3" k3d_reports_version "5.8.3"
check "completion files match k3d v5.8.3" completions_match_k3d

reportResults
