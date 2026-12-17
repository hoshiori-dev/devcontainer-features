#!/bin/sh
# Scenario fail_options_and_platform: debian:12 with default options. Exercises option rejection, target-type
# rejection, unsupported platform checks, unusable latest redirect, checksum/download verification failures,
# idempotent same-version skip, and corrupt-binary replacement against local fixtures without hitting the network.
set -eu

# The path is computed from $0 at run time, so shellcheck cannot follow it.
# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

test_dir="$(cd "$(dirname "$0")" && pwd)"
installer="${test_dir}/_feature/install.sh"
case "$(uname -m)" in
  x86_64) arch=amd64 ;;
  aarch64) arch=arm64 ;;
esac
asset_name="k3d-linux-${arch}"
installed_ver="$(k3d --version | sed -n '1s/^k3d version v//p')"

FIXTURE_DIR="$(mktemp -d)"
export FIXTURE_DIR
fixtures="${FIXTURE_DIR}/fixtures"
mkdir -p "${fixtures}" "${FIXTURE_DIR}/bin" "${FIXTURE_DIR}/uname" "${FIXTURE_DIR}/original"
cp "${test_dir}/fixture_curl.sh" "${FIXTURE_DIR}/bin/curl"
# shellcheck disable=SC2016 # Parameters expand when the stand-in runs.
printf '#!/bin/sh\nif [ "${1-}" = "-m" ]; then echo riscv64; else exec /usr/bin/uname "$@"; fi\n' \
  >"${FIXTURE_DIR}/uname/uname"
chmod +x "${FIXTURE_DIR}/bin/curl" "${FIXTURE_DIR}/uname/uname"
touch "${FIXTURE_DIR}/requests" "${FIXTURE_DIR}/violations"

# Snapshot the build's installation to restore on exit.
cp -p "${K3D_TARGET}" "${FIXTURE_DIR}/original/k3d"
cp -p "${K3D_RESET_TARGET}" "${FIXTURE_DIR}/original/k3d-reset"
cp -p "${K3D_CONFIG}" "${FIXTURE_DIR}/original/config"
cp -p "${K3D_BASH_COMP}" "${FIXTURE_DIR}/original/bash"
cp -p "${K3D_ZSH_COMP}" "${FIXTURE_DIR}/original/zsh"
cp -p "${K3D_FISH_COMP}" "${FIXTURE_DIR}/original/fish"

restore() {
  if [ -e /usr/bin/apt-get.hidden ]; then mv /usr/bin/apt-get.hidden /usr/bin/apt-get; fi
  if [ -e /etc/os-release.saved ] || [ -L /etc/os-release.saved ]; then
    rm -f /etc/os-release
    mv /etc/os-release.saved /etc/os-release
  fi
  rm -rf "${K3D_TARGET}" "${K3D_RESET_TARGET}"
  cp -p "${FIXTURE_DIR}/original/k3d" "${K3D_TARGET}"
  cp -p "${FIXTURE_DIR}/original/k3d-reset" "${K3D_RESET_TARGET}"
  cp -p "${FIXTURE_DIR}/original/config" "${K3D_CONFIG}"
  cp -p "${FIXTURE_DIR}/original/bash" "${K3D_BASH_COMP}"
  cp -p "${FIXTURE_DIR}/original/zsh" "${K3D_ZSH_COMP}"
  cp -p "${FIXTURE_DIR}/original/fish" "${K3D_FISH_COMP}"
  rm -rf "${FIXTURE_DIR}"
}
trap restore EXIT

# Prepare local binary and checksum fixtures from the installed binary.
cp -p "${K3D_TARGET}" "${fixtures}/${asset_name}"
printf 'not a k3d binary\n' >"${fixtures}/fake-bin"
real_sha="$(sha256sum "${fixtures}/${asset_name}" | awk '{ print $1 }')"
printf '%s  _dist/%s\n' "${real_sha}" "${asset_name}" >"${fixtures}/sums-valid"
printf '0000000000000000000000000000000000000000000000000000000000000000  _dist/%s\n' "${asset_name}" \
  >"${fixtures}/sums-bad"
printf '%s  _dist/%s\n%s  %s\n' "${real_sha}" "${asset_name}" "${real_sha}" "${asset_name}" \
  >"${fixtures}/sums-dup"
printf '%s  _dist/k3d-linux-other\n' "${real_sha}" >"${fixtures}/sums-missing-entry"

reset_serve() {
  rm -rf "${FIXTURE_DIR}/serve"
  mkdir -p "${FIXTURE_DIR}/serve/github.com/k3d-io/k3d/releases/download/v${installed_ver}"
  : >"${FIXTURE_DIR}/requests"
}

targets_state() {
  for targets_state_p in "${K3D_TARGET}" "${K3D_RESET_TARGET}" "${K3D_CONFIG}" \
    "${K3D_BASH_COMP}" "${K3D_ZSH_COMP}" "${K3D_FISH_COMP}"; do
    if [ -f "${targets_state_p}" ] && [ ! -L "${targets_state_p}" ]; then
      printf '%s %s\n' "$(sha256sum <"${targets_state_p}")" "$(stat -c '%i %Y' "${targets_state_p}")"
    else
      printf 'non-regular:%s\n' "${targets_state_p}"
    fi
  done
}

# Runs install.sh with stubbed curl ($@ env overrides), asserting exit != 0, message match $1, and zero requests
# when $2 = "no-net".
expect_fail_install() {
  expect_fail_pattern="$1"
  expect_fail_net="$2"
  shift 2
  before_state="$(targets_state)"
  : >"${FIXTURE_DIR}/requests"
  set +e
  out="$(env PATH="${FIXTURE_DIR}/bin:${PATH}" "$@" "${installer}" 2>&1)"
  rc="$?"
  set -e
  if [ "${rc}" -eq 0 ]; then
    printf '  expected failure for %s, got exit 0\n' "${expect_fail_pattern}"
    return 1
  fi
  if ! printf '%s\n' "${out}" | grep -Eq "${expect_fail_pattern}"; then
    printf '  output did not match /%s/:\n%s\n' "${expect_fail_pattern}" "${out}"
    return 1
  fi
  if [ "${expect_fail_net}" = "no-net" ] && [ -s "${FIXTURE_DIR}/requests" ]; then
    printf '  unexpected network requests:\n%s\n' "$(cat "${FIXTURE_DIR}/requests")"
    return 1
  fi
  after_state="$(targets_state)"
  if [ "${before_state}" != "${after_state}" ]; then
    printf '  target state mutated on failure\n'
    return 1
  fi
}

check_invalid_options() {
  reset_serve
  expect_fail_install 'version' no-net VERSION='' \
    && expect_fail_install 'version' no-net VERSION='5.9.0-rc.0' \
    && expect_fail_install '5\.5\.0' no-net VERSION='5.4.9' \
    && expect_fail_install 'clusterMode' no-net CLUSTERMODE='always' \
    && expect_fail_install 'clusterName' no-net CLUSTERNAME='-bad' \
    && expect_fail_install 'clusterName' no-net CLUSTERNAME='BadName' \
    && expect_fail_install 'clusterName' no-net CLUSTERNAME='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' \
    && expect_fail_install 'k3sImage' no-net K3SIMAGE='bad image' \
    && expect_fail_install 'k3sImage' no-net K3SIMAGE='-bad' \
    && expect_fail_install 'servers' no-net SERVERS='0' \
    && expect_fail_install 'servers' no-net SERVERS='abc' \
    && expect_fail_install 'agents' no-net AGENTS='-1' \
    && expect_fail_install 'agents' no-net AGENTS='' \
    && expect_fail_install 'disableComponents' no-net DISABLECOMPONENTS='unknown' \
    && expect_fail_install 'disableComponents' no-net DISABLECOMPONENTS='traefik,traefik' \
    && expect_fail_install 'disableComponents' no-net DISABLECOMPONENTS='traefik,' \
    && expect_fail_install 'ports' no-net PORTS='8080:80@bogus' \
    && expect_fail_install 'ports' no-net PORTS='99999:80' \
    && expect_fail_install 'ports' no-net PORTS='8080 80' \
    && expect_fail_install 'localRegistry' no-net LOCALREGISTRY='yes' \
    && expect_fail_install 'doodNetworking' no-net DOODNETWORKING='socat'
}
check "all invalid options fail before any download" check_invalid_options

check_non_regular_targets() {
  reset_serve
  rm -f "${K3D_TARGET}"
  ln -s /bin/true "${K3D_TARGET}"
  set +e
  out="$(env PATH="${FIXTURE_DIR}/bin:${PATH}" "${installer}" 2>&1)"
  rc="$?"
  set -e
  rm -f "${K3D_TARGET}"
  cp -p "${FIXTURE_DIR}/original/k3d" "${K3D_TARGET}"
  [ "${rc}" -ne 0 ] || return 1
  printf '%s\n' "${out}" | grep -q '/usr/local/bin/k3d' || return 1
  [ ! -s "${FIXTURE_DIR}/requests" ] || return 1

  rm -f "${K3D_RESET_TARGET}"
  mkdir "${K3D_RESET_TARGET}"
  set +e
  out="$(env PATH="${FIXTURE_DIR}/bin:${PATH}" "${installer}" 2>&1)"
  rc="$?"
  set -e
  rmdir "${K3D_RESET_TARGET}"
  cp -p "${FIXTURE_DIR}/original/k3d-reset" "${K3D_RESET_TARGET}"
  [ "${rc}" -ne 0 ] || return 1
  printf '%s\n' "${out}" | grep -q '/usr/local/bin/k3d-reset' || return 1
  [ ! -s "${FIXTURE_DIR}/requests" ]
}
check "non-regular /usr/local/bin/k3d or /usr/local/bin/k3d-reset fails before network requests" \
  check_non_regular_targets

check_unsupported_platforms() {
  reset_serve
  expect_fail_install 'riscv64' no-net PATH="${FIXTURE_DIR}/uname:${FIXTURE_DIR}/bin:${PATH}" || return 1

  mv /etc/os-release /etc/os-release.saved
  expect_fail_install '/etc/os-release' no-net || return 1
  printf 'ID=gentoo\n' >/etc/os-release
  expect_fail_install 'unsupported distribution' no-net || return 1
  rm -f /etc/os-release
  mv /etc/os-release.saved /etc/os-release

  mv /usr/bin/apt-get /usr/bin/apt-get.hidden
  expect_fail_install 'apt-get' no-net || return 1
  mv /usr/bin/apt-get.hidden /usr/bin/apt-get
}
check "unsupported arch, distro, or missing package manager fails before downloads" check_unsupported_platforms

check_unusable_latest_redirects() {
  for bad_tag in v5.9.0-rc.0 v5.4.9 badtag; do
    reset_serve
    printf 'https://github.com/k3d-io/k3d/releases/tag/%s\n' "${bad_tag}" \
      >"${FIXTURE_DIR}/serve/github.com/k3d-io/k3d/releases/latest.redirect"
    expect_fail_install "${bad_tag}" net || return 1
    if grep -q '/download/' "${FIXTURE_DIR}/requests"; then
      printf '  binary/checksum downloaded for bad tag %s\n' "${bad_tag}"
      return 1
    fi
  done
}
check "unusable latest redirect tags fail before downloading binary or checksums" check_unusable_latest_redirects

check_verification_failures() {
  base_serve="${FIXTURE_DIR}/serve/github.com/k3d-io/k3d/releases/download/v${installed_ver}"
  # Force the replacement path for every verification failure case by placing a non-matching stub binary.
  printf '#!/bin/sh\necho "k3d version v0.0.0"\n' >"${K3D_TARGET}"
  chmod 0755 "${K3D_TARGET}"

  reset_serve
  expect_fail_install 'checksums\.txt' net VERSION="${installed_ver}" || {
    cp -p "${FIXTURE_DIR}/original/k3d" "${K3D_TARGET}"
    return 1
  }

  reset_serve
  cp "${fixtures}/sums-missing-entry" "${base_serve}/checksums.txt"
  expect_fail_install 'verification failed' net VERSION="v${installed_ver}" || {
    cp -p "${FIXTURE_DIR}/original/k3d" "${K3D_TARGET}"
    return 1
  }

  reset_serve
  cp "${fixtures}/sums-dup" "${base_serve}/checksums.txt"
  expect_fail_install 'verification failed' net VERSION="v${installed_ver}" || {
    cp -p "${FIXTURE_DIR}/original/k3d" "${K3D_TARGET}"
    return 1
  }

  reset_serve
  cp "${fixtures}/sums-valid" "${base_serve}/checksums.txt"
  expect_fail_install "${asset_name}" net VERSION="v${installed_ver}" || {
    cp -p "${FIXTURE_DIR}/original/k3d" "${K3D_TARGET}"
    return 1
  }

  reset_serve
  cp "${fixtures}/sums-bad" "${base_serve}/checksums.txt"
  cp "${fixtures}/${asset_name}" "${base_serve}/${asset_name}"
  expect_fail_install 'verification failed' net VERSION="${installed_ver}" || {
    cp -p "${FIXTURE_DIR}/original/k3d" "${K3D_TARGET}"
    return 1
  }
  cp -p "${FIXTURE_DIR}/original/k3d" "${K3D_TARGET}"
}
check "missing, duplicate, or mismatched checksums fail and keep existing binary" check_verification_failures

check_same_version_skips_download() {
  reset_serve
  before_ino="$(stat -c '%i:%Y' "${K3D_TARGET}")"
  env PATH="${FIXTURE_DIR}/bin:${PATH}" VERSION="${installed_ver}" "${installer}" >/dev/null
  after_ino="$(stat -c '%i:%Y' "${K3D_TARGET}")"
  [ "${before_ino}" = "${after_ino}" ] || return 1
  [ ! -s "${FIXTURE_DIR}/requests" ]
}
check "same version twice keeps /usr/local/bin/k3d untouched with zero downloads" check_same_version_skips_download

check_valid_wildcard_ports_accepted() {
  reset_serve
  env PATH="${FIXTURE_DIR}/bin:${PATH}" VERSION="${installed_ver}" \
    PORTS='8080:80@server:*,8443:443@agent:*' "${installer}" >/dev/null
  config_has ports '8080:80@server:*,8443:443@agent:*' \
    && [ ! -s "${FIXTURE_DIR}/requests" ]
}
check "wildcard @server:* and @agent:* ports are accepted" check_valid_wildcard_ports_accepted

check_corrupt_binary_replaced() {
  reset_serve
  base_serve="${FIXTURE_DIR}/serve/github.com/k3d-io/k3d/releases/download/v${installed_ver}"
  cp "${fixtures}/sums-valid" "${base_serve}/checksums.txt"
  cp "${fixtures}/${asset_name}" "${base_serve}/${asset_name}"
  corrupt_tmp="$(mktemp /usr/local/bin/.corrupt-k3d.XXXXXX)"
  printf 'corrupt\n' >"${corrupt_tmp}"
  chmod 0000 "${corrupt_tmp}"
  mv -f "${corrupt_tmp}" "${K3D_TARGET}"
  env PATH="${FIXTURE_DIR}/bin:${PATH}" VERSION="${installed_ver}" "${installer}" >/dev/null
  k3d_reports_version "${installed_ver}"
}
check "unreadable or corrupt /usr/local/bin/k3d is replaced cleanly" check_corrupt_binary_replaced

check "curl stand-in recorded zero HTTPS/fail flag violations" test ! -s "${FIXTURE_DIR}/violations"

reportResults
