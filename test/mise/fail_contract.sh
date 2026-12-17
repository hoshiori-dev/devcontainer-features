#!/bin/sh
# Scenario "fail_contract": debian:12 with default options. Exercises option, platform, user/group, target,
# redirect, key/signature/signed-block, and checksum rejections against local fixtures via a recording curl stand-in,
# verifies failed runs leave existing files and temp state untouched, and tests same-version activateShell toggling
# without re-downloading. POSIX sh.
set -eu

# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

test_dir="$(cd "$(dirname "$0")" && pwd)"
installer="${test_dir}/_feature/install.sh"
readonly ALT_VERSION="2026.11.16"
case "$(uname -m)" in
  x86_64) mise_arch=x64 ;;
  aarch64) mise_arch=arm64 ;;
  *)
    printf 'unsupported test arch: %s\n' "$(uname -m)" >&2
    exit 1
    ;;
esac
archive_name="mise-v${ALT_VERSION}-linux-${mise_arch}.tar.gz"

installed_ver="$(mise --version)"
installed_ver="${installed_ver%% *}"

FIXTURE_DIR="$(mktemp -d)"
export FIXTURE_DIR
fixtures="${FIXTURE_DIR}/fixtures"
mkdir -p "${fixtures}" "${FIXTURE_DIR}/bin" "${FIXTURE_DIR}/uname" "${FIXTURE_DIR}/getconf-old" \
  "${FIXTURE_DIR}/getconf-bad" "${FIXTURE_DIR}/no-pm" "${FIXTURE_DIR}/original"
cp "${test_dir}/fixture_curl.sh" "${FIXTURE_DIR}/bin/curl"

# Stand-in binaries for architecture and C-library rejection tests.
# shellcheck disable=SC2016 # Stand-ins expand their own arguments at invocation time.
printf '#!/bin/sh\nif [ "${1-}" = "-m" ] || [ "${1-}" = "--machine" ]; then echo riscv64; else exec /usr/bin/uname "$@"; fi\n' \
  >"${FIXTURE_DIR}/uname/uname"
# shellcheck disable=SC2016 # Stand-ins expand their own arguments at invocation time.
printf '#!/bin/sh\nif [ "${1-}" = "GNU_LIBC_VERSION" ]; then echo "glibc 2.17"; else exec /usr/bin/getconf "$@"; fi\n' \
  >"${FIXTURE_DIR}/getconf-old/getconf"
# shellcheck disable=SC2016 # Stand-ins expand their own arguments at invocation time.
printf '#!/bin/sh\nif [ "${1-}" = "GNU_LIBC_VERSION" ]; then echo "unknown-libc"; else exec /usr/bin/getconf "$@"; fi\n' \
  >"${FIXTURE_DIR}/getconf-bad/getconf"

for p_dir in /usr/local/sbin /usr/local/bin /usr/sbin /usr/bin /sbin /bin; do
  [ -d "${p_dir}" ] || continue
  for p_bin in "${p_dir}"/*; do
    [ -e "${p_bin}" ] || continue
    p_name="${p_bin##*/}"
    case "${p_name}" in
      apt-get | gpg | gpg2) continue ;;
    esac
    if [ ! -e "${FIXTURE_DIR}/no-pm/${p_name}" ]; then
      ln -s "${p_bin}" "${FIXTURE_DIR}/no-pm/${p_name}"
    fi
  done
done

chmod +x "${FIXTURE_DIR}/bin/curl" "${FIXTURE_DIR}/uname/uname" \
  "${FIXTURE_DIR}/getconf-old/getconf" "${FIXTURE_DIR}/getconf-bad/getconf"
touch "${FIXTURE_DIR}/requests" "${FIXTURE_DIR}/violations"

readonly MANAGED_FILES="${MISE_BIN} ${MISE_MAN} ${MISE_BASH_COMP} ${MISE_ZSH_COMP} ${MISE_FISH_COMP} \
  ${MISE_SELF_UPDATE} ${MISE_PROFILE} ${MISE_INIT} ${MISE_FISH_ACTIVATE} /etc/bash.bashrc"

snapshot_originals() {
  snap_idx=0
  for snap_path in ${MANAGED_FILES}; do
    snap_idx=$((snap_idx + 1))
    if [ -e "${snap_path}" ]; then
      cp -p "${snap_path}" "${FIXTURE_DIR}/original/f_${snap_idx}"
    fi
  done
  if [ -L /etc/os-release ]; then
    readlink /etc/os-release >"${FIXTURE_DIR}/os-release.link"
  elif [ -f /etc/os-release ]; then
    cp -p /etc/os-release "${FIXTURE_DIR}/os-release.file"
  fi
}

restore_originals() {
  if [ -e "${FIXTURE_DIR}/os-release.link" ]; then
    rm -rf /etc/os-release
    ln -s "$(cat "${FIXTURE_DIR}/os-release.link")" /etc/os-release
  elif [ -e "${FIXTURE_DIR}/os-release.file" ]; then
    rm -rf /etc/os-release
    cp -p "${FIXTURE_DIR}/os-release.file" /etc/os-release
  fi
  for test_u in mise_u1 mise_u2 mise_other mise_primary; do
    if id "${test_u}" >/dev/null 2>&1; then userdel -r "${test_u}" 2>/dev/null || userdel "${test_u}" 2>/dev/null || true; fi
  done
  if grep -q '^mise:' /etc/group 2>/dev/null; then groupdel mise 2>/dev/null || true; fi
  chown 0:0 "${MISE_VOLUME}" 2>/dev/null || true
  chmod 0755 "${MISE_VOLUME}" 2>/dev/null || true

  snap_idx=0
  for snap_path in ${MANAGED_FILES}; do
    snap_idx=$((snap_idx + 1))
    rm -rf "${snap_path}"
    if [ -e "${FIXTURE_DIR}/original/f_${snap_idx}" ]; then
      mkdir -p "${snap_path%/*}"
      cp -p "${FIXTURE_DIR}/original/f_${snap_idx}" "${snap_path}"
    fi
  done
}

cleanup() {
  restore_originals
  rm -rf "${FIXTURE_DIR}"
}
snapshot_originals
trap cleanup EXIT

# Fetch upstream key and signed checksum lists once using real curl, then synthesize tampering fixtures.
real_fetch() {
  /usr/bin/curl --proto '=https' --location --max-redirs 0 --fail --silent --show-error --retry 3 --output "$1" "$2"
}
real_fetch "${fixtures}/gpg-key.pub" "https://mise.jdx.dev/gpg-key.pub"
/usr/bin/curl --proto '=https' --proto-redir '=https' --location --max-redirs 5 --fail --silent --show-error \
  --retry 3 --output "${fixtures}/sums-alt.asc" \
  "https://github.com/jdx/mise/releases/download/v${ALT_VERSION}/SHASUMS256.asc"
/usr/bin/curl --proto '=https' --proto-redir '=https' --location --max-redirs 5 --fail --silent --show-error \
  --retry 3 --output "${fixtures}/sums-floor.asc" \
  "https://github.com/jdx/mise/releases/download/v2026.9.0/SHASUMS256.asc"
printf 'not a valid mise tarball\n' >"${fixtures}/fake.tar.gz"

DEBIAN_FRONTEND=noninteractive apt-get update >/dev/null
DEBIAN_FRONTEND=noninteractive apt-get install --yes --no-install-recommends gpg-agent >/dev/null
rm -rf /var/lib/apt/lists/*

other_home="${FIXTURE_DIR}/other-gnupg"
mkdir -m 700 "${other_home}"
other_gpg() {
  gpg --batch --quiet --homedir "${other_home}" --pinentry-mode loopback --passphrase '' "$@"
}
other_gpg --quick-gen-key 'Fixture Signer <fixture@example.invalid>' ed25519 sign never
other_gpg --armor --export >"${fixtures}/key-other.pub"
other_gpg --import "${fixtures}/gpg-key.pub"
other_gpg --armor --export >"${fixtures}/key-two.pub"
other_gpg --output "${fixtures}/sums-alt.plain" --decrypt "${fixtures}/sums-alt.asc" 2>/dev/null
other_gpg --local-user 'Fixture Signer <fixture@example.invalid>' \
  --output "${fixtures}/sums-untrusted.asc" --clearsign "${fixtures}/sums-alt.plain"
gpgconf --homedir "${other_home}" --kill gpg-agent

# Alter one checksum digit inside the signed block of SHASUMS256.asc.
awk '
  !done && length($1) == 64 && $1 ~ /^[0-9a-f]+$/ && index($0, "  ./mise-") == 65 {
    c = (substr($0, 1, 1) == "0") ? "1" : "0"
    print c substr($0, 2)
    done = 1
    next
  }
  { print }
' "${fixtures}/sums-alt.asc" >"${fixtures}/sums-tampered.asc"

# Append an unsigned entry matching fake.tar.gz outside the signed block of v2026.9.0's SHASUMS256.asc.
cp "${fixtures}/sums-floor.asc" "${fixtures}/sums-outside.asc"
printf '%s  ./%s\n' "$(sha256sum "${fixtures}/fake.tar.gz" | awk '{print $1}')" "${archive_name}" \
  >>"${fixtures}/sums-outside.asc"

reset_serve() {
  rm -rf "${FIXTURE_DIR}/serve" "${FIXTURE_DIR}/latest_redirect"
  mkdir -p "${FIXTURE_DIR}/serve/mise.jdx.dev" \
    "${FIXTURE_DIR}/serve/github.com/jdx/mise/releases/download/v${ALT_VERSION}"
}

targets_state() {
  for state_p in ${MANAGED_FILES}; do
    if [ -f "${state_p}" ] && [ ! -L "${state_p}" ]; then
      printf '%s %s %s\n' "${state_p}" "$(sha256sum "${state_p}" | awk '{print $1}')" \
        "$(stat -c '%i %Y' "${state_p}")"
    else
      printf 'absent-or-nonregular:%s\n' "${state_p}"
    fi
  done
}

baseline_state="$(targets_state)"

run_expect_fail() {
  expect_pattern="$1"
  expect_max_reqs="$2"
  shift 2
  : >"${FIXTURE_DIR}/requests"
  err_out="${FIXTURE_DIR}/last.out"
  if env PATH="${FIXTURE_DIR}/bin:${PATH}" "$@" "${installer}" >"${err_out}" 2>&1; then
    printf 'expected installer to fail, but it succeeded\n' >&2
    return 1
  fi
  if [ -n "${expect_pattern}" ] && ! grep -qE "${expect_pattern}" "${err_out}"; then
    printf 'output did not match /%s/:\n%s\n' "${expect_pattern}" "$(cat "${err_out}")" >&2
    return 1
  fi
  req_count="$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')"
  if [ "${req_count}" -gt "${expect_max_reqs}" ]; then
    printf 'expected at most %s curl request(s), got %s:\n%s\n' \
      "${expect_max_reqs}" "${req_count}" "$(cat "${FIXTURE_DIR}/requests")" >&2
    return 1
  fi
  [ "$(targets_state)" = "${baseline_state}" ] && no_install_leftovers
}

# 1. Option rejections before any network call.
reset_serve
for bad_ver in "" "2026.11" "2026.09.0" "main" "2026.11.0-alpha" "vv2026.11.16"; do
  check "reject malformed version '${bad_ver}' before network" \
    run_expect_fail "option version" 0 VERSION="${bad_ver}"
done
for old_ver in "2026.8.9" "v2026.8.9"; do
  check "reject version below floor '${old_ver}' before network" \
    run_expect_fail "2026\.9\.0" 0 VERSION="${old_ver}"
done
for bad_act in "" "yes" "0"; do
  check "reject invalid activateShell '${bad_act}' before network" \
    run_expect_fail "activateShell" 0 ACTIVATESHELL="${bad_act}"
done

# 2. Platform, C-library, package manager, user, group, and target rejections before network.
check "reject unsupported architecture riscv64 before network" \
  run_expect_fail "riscv64" 0 PATH="${FIXTURE_DIR}/uname:${FIXTURE_DIR}/bin:${PATH}"

rm -f /etc/os-release
check "reject missing /etc/os-release before network" \
  run_expect_fail "/etc/os-release" 0
printf 'ID=slackware\n' >/etc/os-release
check "reject unsupported distribution before network" \
  run_expect_fail "unsupported distribution.*slackware" 0
if [ -e "${FIXTURE_DIR}/os-release.link" ]; then
  rm -f /etc/os-release
  ln -s "$(cat "${FIXTURE_DIR}/os-release.link")" /etc/os-release
elif [ -e "${FIXTURE_DIR}/os-release.file" ]; then
  cp -p "${FIXTURE_DIR}/os-release.file" /etc/os-release
fi

check "reject glibc below 2.18 before network" \
  run_expect_fail "2\.18" 0 PATH="${FIXTURE_DIR}/getconf-old:${FIXTURE_DIR}/bin:${PATH}"
check "reject unidentified C library before network" \
  run_expect_fail "unidentified C library" 0 PATH="${FIXTURE_DIR}/getconf-bad:${FIXTURE_DIR}/bin:${PATH}"
check "reject missing package manager when prerequisite is missing" \
  run_expect_fail "apt-get is missing" 0 PATH="${FIXTURE_DIR}/no-pm:${FIXTURE_DIR}/bin"
check "reject missing remote user before network" \
  run_expect_fail "does not exist" 0 _REMOTE_USER="no_such_mise_user"

# Group conflict and second-install different non-root remote user.
useradd -m mise_other
useradd -m mise_u1
useradd -m mise_u2
groupadd -r mise
usermod -aG mise mise_other
check "reject existing group mise owned by another account before network" \
  run_expect_fail "conflict on existing group mise" 0 _REMOTE_USER="mise_u1"
gpasswd -d mise_other mise >/dev/null
useradd -m -g mise mise_primary
check "reject existing group mise as primary group before network" \
  run_expect_fail "primary group" 0 _REMOTE_USER="mise_primary"
userdel -r mise_primary 2>/dev/null || userdel mise_primary
groupdel mise

check "install for first non-root remote user mise_u1 succeeds without download" \
  env PATH="${FIXTURE_DIR}/bin:${PATH}" _REMOTE_USER="mise_u1" VERSION="${installed_ver}" "${installer}"

different_user_rejected() {
  : >"${FIXTURE_DIR}/requests"
  if env PATH="${FIXTURE_DIR}/bin:${PATH}" _REMOTE_USER=mise_u2 VERSION="${installed_ver}" \
    "${installer}" >"${FIXTURE_DIR}/u2.out" 2>&1; then
    return 1
  fi
  grep -q "conflict on existing group mise" "${FIXTURE_DIR}/u2.out" \
    && [ "$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')" -eq 0 ]
}

check "second install for different non-root user mise_u2 fails before network" different_user_rejected
userdel -r mise_u1 2>/dev/null || userdel mise_u1
userdel -r mise_u2 2>/dev/null || userdel mise_u2
userdel -r mise_other 2>/dev/null || userdel mise_other
groupdel mise
chown 0:0 "${MISE_VOLUME}"
chmod 0755 "${MISE_VOLUME}"
baseline_state="$(targets_state)"

# Non-regular target path check: temporarily replace MISE_SELF_UPDATE with a directory.
rm -f "${MISE_SELF_UPDATE}"
mkdir -p "${MISE_SELF_UPDATE}"

nonregular_target_rejected() {
  : >"${FIXTURE_DIR}/requests"
  if env PATH="${FIXTURE_DIR}/bin:${PATH}" VERSION="${installed_ver}" "${installer}" >"${FIXTURE_DIR}/tgt.out" 2>&1; then
    return 1
  fi
  grep -q "not a regular file" "${FIXTURE_DIR}/tgt.out" \
    && [ "$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')" -eq 0 ]
}

check "reject non-regular target path before network" nonregular_target_rejected
rmdir "${MISE_SELF_UPDATE}"
cp -p "${FIXTURE_DIR}/original/f_6" "${MISE_SELF_UPDATE}"
baseline_state="$(targets_state)"

# 3. Bad latest redirects (at most 1 request to /releases/latest).
reset_serve
check "fail when releases/latest fails" run_expect_fail "releases/latest" 1 VERSION="latest"
printf 'https://example.invalid/tag/v2026.11.16\n' >"${FIXTURE_DIR}/latest_redirect"
check "fail on latest redirect outside github.com/jdx/mise/releases/tag/" \
  run_expect_fail "example\.invalid" 1 VERSION="latest"
printf 'https://github.com/jdx/mise/releases/tag/2026.11.16\n' >"${FIXTURE_DIR}/latest_redirect"
check "fail on latest redirect without leading v" \
  run_expect_fail "vYYYY\.M\.PATCH" 1 VERSION="latest"
printf 'https://github.com/jdx/mise/releases/tag/vv2026.11.16\n' >"${FIXTURE_DIR}/latest_redirect"
check "fail on latest redirect with double leading v" \
  run_expect_fail "valid CalVer" 1 VERSION="latest"
printf 'https://github.com/jdx/mise/releases/tag/v2026.8.9\n' >"${FIXTURE_DIR}/latest_redirect"
check "fail on latest redirect below 2026.9.0" \
  run_expect_fail "below minimum 2026\.9\.0" 1 VERSION="latest"

# 4. Key, signature, signed-block, missing asset, and SHA-256 verification failures.
reset_serve
touch "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub.redirect"
check "reject redirect on gpg-key.pub" run_expect_fail "signing key" 1 VERSION="${ALT_VERSION}"

reset_serve
check "fail when gpg-key.pub is missing" run_expect_fail "signing key" 1 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/key-other.pub" "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub"
check "reject gpg-key.pub with wrong primary fingerprint" \
  run_expect_fail "24853EC9F655CE80B48E6C3A8B81C9D17413A06D" 1 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/key-two.pub" "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub"
check "reject gpg-key.pub holding more than one primary key" \
  run_expect_fail "primary key" 1 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/gpg-key.pub" "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub"
check "fail when SHASUMS256.asc is missing" \
  run_expect_fail "${ALT_VERSION}" 2 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/gpg-key.pub" "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub"
cp "${fixtures}/sums-tampered.asc" \
  "${FIXTURE_DIR}/serve/github.com/jdx/mise/releases/download/v${ALT_VERSION}/SHASUMS256.asc"
check "fail on tampered SHASUMS256.asc signature" \
  run_expect_fail "verification failed" 2 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/gpg-key.pub" "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub"
cp "${fixtures}/sums-untrusted.asc" \
  "${FIXTURE_DIR}/serve/github.com/jdx/mise/releases/download/v${ALT_VERSION}/SHASUMS256.asc"
check "fail on SHASUMS256.asc signed by untrusted key" \
  run_expect_fail "verification failed" 2 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/gpg-key.pub" "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub"
cp "${fixtures}/sums-outside.asc" \
  "${FIXTURE_DIR}/serve/github.com/jdx/mise/releases/download/v${ALT_VERSION}/SHASUMS256.asc"
cp "${fixtures}/fake.tar.gz" \
  "${FIXTURE_DIR}/serve/github.com/jdx/mise/releases/download/v${ALT_VERSION}/${archive_name}"
check "ignore entry appended outside signed block" \
  run_expect_fail "checksum verification failed" 2 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/gpg-key.pub" "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub"
cp "${fixtures}/sums-alt.asc" \
  "${FIXTURE_DIR}/serve/github.com/jdx/mise/releases/download/v${ALT_VERSION}/SHASUMS256.asc"
check "fail when archive asset is missing from release" \
  run_expect_fail "${archive_name}" 3 VERSION="${ALT_VERSION}"

reset_serve
cp "${fixtures}/gpg-key.pub" "${FIXTURE_DIR}/serve/mise.jdx.dev/gpg-key.pub"
cp "${fixtures}/sums-alt.asc" \
  "${FIXTURE_DIR}/serve/github.com/jdx/mise/releases/download/v${ALT_VERSION}/SHASUMS256.asc"
cp "${fixtures}/fake.tar.gz" \
  "${FIXTURE_DIR}/serve/github.com/jdx/mise/releases/download/v${ALT_VERSION}/${archive_name}"
check "fail on archive SHA-256 mismatch" \
  run_expect_fail "SHA-256 verification failed" 3 VERSION="${ALT_VERSION}"

# 5. Same-version activateShell toggling without downloading the tarball.
reset_serve
bin_stat_before="$(stat -c '%i %Y' "${MISE_BIN}")"
man_stat_before="$(stat -c '%i %Y' "${MISE_MAN}")"

toggle_check() {
  toggle_mode="$1"
  : >"${FIXTURE_DIR}/requests"
  env PATH="${FIXTURE_DIR}/bin:${PATH}" VERSION="${installed_ver}" ACTIVATESHELL="${toggle_mode}" \
    "${installer}" >/dev/null
  [ "$(wc -l <"${FIXTURE_DIR}/requests" | tr -d ' ')" -eq 0 ] \
    && [ "$(stat -c '%i %Y' "${MISE_BIN}")" = "${bin_stat_before}" ] \
    && [ "$(stat -c '%i %Y' "${MISE_MAN}")" = "${man_stat_before}" ] \
    && profile_snippet_is_valid \
    && no_install_leftovers
}

bash_marker_count_is() {
  [ "$(grep -c ">>> mise-feature >>>" /etc/bash.bashrc)" = "$1" ]
}

check "disabling activateShell on same version skips download and preserves binary/man" toggle_check false
check "bash rc marker block removed when activateShell is false" bash_marker_count_is 0
check "fish activation file removed when activateShell is false" test ! -e "${MISE_FISH_ACTIVATE}"

check "re-enabling activateShell on same version skips download and preserves binary/man" toggle_check true
check "bash rc marker block restored once when activateShell is true" bash_marker_count_is 1
check "fish activation file restored when activateShell is true" fish_activate_is_valid

check "curl stand-in recorded zero transport-flag violations" test ! -s "${FIXTURE_DIR}/violations"

reportResults
