#!/bin/sh
# Install-twice test: k3d is installed first with non-default options (version 5.8.3, clusterMode on, etc.), then
# with defaults (version latest, clusterMode auto, etc.), verifying the second install replaces the binary and
# completions and applies all default options in /usr/local/share/k3d-feature/config. POSIX sh, because alpine:3.24
# ships no bash.
set -eu

# The path is computed from $0 at run time, so shellcheck cannot follow it.
# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

if [ "${VERSION-}" != "5.8.3" ] || [ "${VERSION__DEFAULT-}" != "latest" ] \
  || [ "${CLUSTERMODE-}" != "on" ] || [ "${CLUSTERMODE__DEFAULT-}" != "auto" ] \
  || [ "${LOCALREGISTRY-}" != "true" ] || [ "${LOCALREGISTRY__DEFAULT-}" != "false" ]; then
  printf 'unexpected duplicate test inputs: VERSION=%s->%s CLUSTERMODE=%s->%s LOCALREGISTRY=%s->%s\n' \
    "${VERSION-}" "${VERSION__DEFAULT-}" "${CLUSTERMODE-}" "${CLUSTERMODE__DEFAULT-}" \
    "${LOCALREGISTRY-}" "${LOCALREGISTRY__DEFAULT-}" >&2
  exit 1
fi

# Computed at run time: the second install selected whatever release the latest-release link points to.
latest="$(latest_release)"
if [ "${latest}" = "5.8.3" ]; then
  echo 'the replace path would not run: the latest release is 5.8.3, the same as the first install' >&2
  exit 1
fi

check "command -v k3d resolves to /usr/local/bin/k3d" k3d_resolves_to_usr_local_bin
check "command -v k3d-reset resolves to /usr/local/bin/k3d-reset" k3d_reset_resolves_to_usr_local_bin
check "k3d --version reports the version the second install selected" k3d_reports_version "${latest}"
check "completion files reflect the second install's version" completions_match_k3d

config_reflects_defaults() {
  config_has clusterMode "${CLUSTERMODE__DEFAULT}" \
    && config_has clusterName "${CLUSTERNAME__DEFAULT-}" \
    && config_has k3sImage "${K3SIMAGE__DEFAULT-}" \
    && config_has servers "${SERVERS__DEFAULT-1}" \
    && config_has agents "${AGENTS__DEFAULT-0}" \
    && config_has disableComponents "${DISABLECOMPONENTS__DEFAULT-}" \
    && config_has ports "${PORTS__DEFAULT-}" \
    && config_has localRegistry "${LOCALREGISTRY__DEFAULT}" \
    && config_has doodNetworking "${DOODNETWORKING__DEFAULT-auto}"
}
check "start configuration reflects the second install's default options" config_reflects_defaults
check "no temporary directory or staged file of the installs remains" no_install_leftovers

reportResults
