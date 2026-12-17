#!/bin/sh
# Scenario test_version_leading_v: ubuntu24.04 (remoteUser vscode) with version v5.8.3 and clusterMode off.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

check "k3d --version reports k3d version v5.8.3" k3d_reports_version "5.8.3"
check "completion files match k3d v5.8.3" completions_match_k3d
check "config records clusterMode=off" config_has clusterMode off
check "start.sh exits 0 immediately without Docker when clusterMode is off" run_start_hook

reportResults
