#!/usr/bin/env bash
# Scenario "fail_install": the CLI installed firecracker on debian:13 with default options. Runs _feature/install.sh
# directly with invalid platform/user/option/network/checksum inputs, asserting each fails with the expected message
# while leaving earlier binaries intact and no temp download directories behind. Also verifies same-options skip and
# extraTools true -> false removal.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

readonly SYS_PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
work_dir="$(mktemp -d)"
os_release_backup="${work_dir}/os-release"
cp /etc/os-release "${os_release_backup}"

restore_os_release() {
  if [[ -f "${os_release_backup}" ]]; then
    as_root cp "${os_release_backup}" /etc/os-release || true
  fi
  rm -rf "${work_dir}"
}
trap restore_os_release EXIT

# Checks that ${output} contains every given fixed/regex pattern without interpolating output into a shell string.
output_matches_all() {
  local pattern
  for pattern in "$@"; do
    grep -q -- "${pattern}" <<<"${output}" || return 1
  done
}

run_with_path() {
  local custom_path="$1"
  shift
  as_root env -i PATH="${custom_path}" HOME=/root "$@" bash "$(dirname "$0")/_feature/install.sh" 2>&1
}

write_stub_curl() {
  mkdir -p "${work_dir}/curl-stub"
  cat >"${work_dir}/curl-stub/curl"
  chmod 0755 "${work_dir}/curl-stub/curl"
  chmod a+rx "${work_dir}" "${work_dir}/curl-stub"
}

fc_before="$(cat "${FC_SETTINGS}")"
fc_ver_before="$(firecracker --version | head -n 1)"
jl_ver_before="$(jailer --version | head -n 1)"
fc_hash_before="$(sha256sum "${FC_BIN_DIR}/firecracker")"
jl_hash_before="$(sha256sum "${FC_BIN_DIR}/jailer")"
installed_ver="$(settings_field version)"
# Pick a well-formed version distinct from the installed release so install.sh does not take its skip path.
other_ver="1.17.0"
if [[ "${installed_ver}" == "${other_ver}" ]]; then other_ver="1.18.0"; fi

# 1. Unsupported distribution (/etc/os-release)
printf '%s\n' 'ID=alpine' 'VERSION_ID=3.22' | as_root tee /etc/os-release >/dev/null
status=0
output="$(run_installer)" || status=$?
printf '%s\n' "${output}"
as_root cp "${os_release_backup}" /etc/os-release
check "unsupported distribution fails the install" test "${status}" -ne 0
check "unsupported distribution failure names the distribution" \
  grep -q 'unsupported distribution "alpine"' <<<"${output}"

# 1b. Missing /etc/os-release
as_root rm -f /etc/os-release
status=0
output="$(run_installer)" || status=$?
printf '%s\n' "${output}"
as_root cp "${os_release_backup}" /etc/os-release
check "missing /etc/os-release fails the install" test "${status}" -ne 0
check "missing /etc/os-release failure says it is missing" grep -q '/etc/os-release is missing' <<<"${output}"

# 1c. Supported family without its package manager (Fedora on debian:13, which has no dnf)
printf '%s\n' 'ID=fedora' 'VERSION_ID=44' | as_root tee /etc/os-release >/dev/null
status=0
output="$(run_installer)" || status=$?
printf '%s\n' "${output}"
as_root cp "${os_release_backup}" /etc/os-release
check "supported family without its package manager fails the install" test "${status}" -ne 0
check "missing package manager failure names fedora and dnf" output_matches_all 'fedora' 'dnf'

# 2. Unsupported architecture (stub uname)
mkdir -p "${work_dir}/uname-stub"
printf '#!/bin/sh\necho riscv64\n' >"${work_dir}/uname-stub/uname"
chmod 0755 "${work_dir}/uname-stub/uname"
chmod a+rx "${work_dir}" "${work_dir}/uname-stub"
status=0
output="$(run_with_path "${work_dir}/uname-stub:${SYS_PATH}")" || status=$?
printf '%s\n' "${output}"
check "unsupported architecture fails the install" test "${status}" -ne 0
check "unsupported architecture failure names riscv64" grep -q 'unsupported architecture "riscv64"' <<<"${output}"

# 3. Missing remote user
status=0
output="$(run_installer _REMOTE_USER=nonexistent-fc-user)" || status=$?
printf '%s\n' "${output}"
check "missing remote user fails the install" test "${status}" -ne 0
check "missing remote user failure names the user" \
  grep -q 'remote user "nonexistent-fc-user" does not exist' <<<"${output}"

# 4. Malformed versions
for bad_ver in "1.19" "main" "1.19.0-rc1"; do
  status=0
  output="$(run_installer "VERSION=${bad_ver}")" || status=$?
  printf '%s\n' "${output}"
  check "malformed version ${bad_ver} fails the install" test "${status}" -ne 0
  check "malformed version ${bad_ver} failure names accepted forms" \
    grep -q 'MAJOR.MINOR.PATCH' <<<"${output}"
done

# 5. Version below minimum (1.4.1)
status=0
output="$(run_installer VERSION=1.4.1)" || status=$?
printf '%s\n' "${output}"
check "version 1.4.1 fails the install" test "${status}" -ne 0
check "version 1.4.1 failure names 1.5.0 as minimum" grep -q 'minimum 1.5.0' <<<"${output}"

# 6. Invalid extraTools value
status=0
output="$(run_installer EXTRATOOLS=yes)" || status=$?
printf '%s\n' "${output}"
check "invalid extraTools fails the install" test "${status}" -ne 0
check "invalid extraTools failure names true or false" grep -q 'use true or false' <<<"${output}"

# 7. Unusable latest redirect (pre-release tag)
write_stub_curl <<'EOF'
#!/bin/sh
printf 'https://github.com/firecracker-microvm/firecracker/releases/tag/v1.19.0-rc1'
EOF
status=0
output="$(run_with_path "${work_dir}/curl-stub:${SYS_PATH}" VERSION=latest)" || status=$?
printf '%s\n' "${output}"
check "unusable latest redirect fails the install" test "${status}" -ne 0
check "unusable latest redirect failure names the tag" grep -q 'v1.19.0-rc1' <<<"${output}"

# 8. Nonexistent release (stub curl returns 22, like --fail on HTTP 404)
write_stub_curl <<'EOF'
#!/bin/sh
echo "curl: (22) The requested URL returned error: 404" >&2
exit 22
EOF
status=0
output="$(run_with_path "${work_dir}/curl-stub:${SYS_PATH}" VERSION=9.99.99)" || status=$?
printf '%s\n' "${output}"
check "nonexistent release fails the install" test "${status}" -ne 0
check "nonexistent release failure names the version and verification failed" \
  output_matches_all 'verification failed' '9.99.99'

# 9. Checksum helper cases: empty, malformed/zero match, duplicate entries, and digest mismatch
arch="$(uname -m)"
archive="firecracker-v${other_ver}-${arch}.tgz"

# 9a. Empty checksum file
write_stub_curl <<'EOF'
#!/bin/sh
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --output) out="$2"; shift 2 ;;
    *) shift ;;
  esac
done
: >"${out}"
printf 'https://stub.invalid/checksum'
EOF
status=0
output="$(run_with_path "${work_dir}/curl-stub:${SYS_PATH}" "VERSION=${other_ver}")" || status=$?
printf '%s\n' "${output}"
check "empty checksum file fails the install" test "${status}" -ne 0
check "empty checksum file failure says verification failed and is empty" \
  output_matches_all 'verification failed' 'is empty'

# 9b. Malformed / zero matching entry
write_stub_curl <<'EOF'
#!/bin/sh
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --output) out="$2"; shift 2 ;;
    *) shift ;;
  esac
done
printf 'not-a-sha256  other-file.tgz\n' >"${out}"
printf 'https://stub.invalid/checksum'
EOF
status=0
output="$(run_with_path "${work_dir}/curl-stub:${SYS_PATH}" "VERSION=${other_ver}")" || status=$?
printf '%s\n' "${output}"
check "malformed checksum file fails the install" test "${status}" -ne 0
check "malformed checksum file failure specifies single SHA-256 entry requirement" \
  output_matches_all 'verification failed' 'must contain exactly one SHA-256 entry'

# 9c. Duplicate matching entries
fake_sha="0000000000000000000000000000000000000000000000000000000000000000"
write_stub_curl <<EOF
#!/bin/sh
out=""
while [ \$# -gt 0 ]; do
  case "\$1" in
    --output) out="\$2"; shift 2 ;;
    *) shift ;;
  esac
done
printf '%s  %s\n%s  %s\n' '${fake_sha}' '${archive}' '${fake_sha}' '${archive}' >"\${out}"
printf 'https://stub.invalid/checksum'
EOF
status=0
output="$(run_with_path "${work_dir}/curl-stub:${SYS_PATH}" "VERSION=${other_ver}")" || status=$?
printf '%s\n' "${output}"
check "duplicate checksum entries fail the install" test "${status}" -ne 0
check "duplicate checksum entries failure specifies single SHA-256 entry requirement" \
  output_matches_all 'verification failed' 'must contain exactly one SHA-256 entry'

# 9d. Digest mismatch
write_stub_curl <<EOF
#!/bin/sh
out=""
url=""
while [ \$# -gt 0 ]; do
  case "\$1" in
    --output) out="\$2"; shift 2 ;;
    http*) url="\$1"; shift ;;
    *) shift ;;
  esac
done
case "\${url}" in
  *.sha256.txt) printf '%s  %s\n' '${fake_sha}' '${archive}' >"\${out}" ;;
  *) printf 'corrupted archive payload\n' >"\${out}" ;;
esac
printf 'https://stub.invalid/file'
EOF
status=0
output="$(run_with_path "${work_dir}/curl-stub:${SYS_PATH}" "VERSION=${other_ver}")" || status=$?
printf '%s\n' "${output}"
check "digest mismatch fails the install" test "${status}" -ne 0
check "digest mismatch failure specifies verification failed and does not match" \
  output_matches_all 'verification failed' 'does not match'

# Verify earlier binaries, settings, and no leftovers after all failed runs.
check "earlier firecracker binary is intact and runnable" \
  bash -c "test \"\$(sha256sum ${FC_BIN_DIR}/firecracker)\" = '${fc_hash_before}' && \
test \"\$(firecracker --version | head -n 1)\" = '${fc_ver_before}'"
check "earlier jailer binary is intact and runnable" \
  bash -c "test \"\$(sha256sum ${FC_BIN_DIR}/jailer)\" = '${jl_hash_before}' && \
test \"\$(jailer --version | head -n 1)\" = '${jl_ver_before}'"
check "settings are unchanged by failed runs" test "$(cat "${FC_SETTINGS}")" = "${fc_before}"
check "no temporary download or staging directories remain after failed runs" no_install_leftovers

# 10. Same-options idempotent re-run skips downloading (stub curl fails if called).
write_stub_curl <<'EOF'
#!/bin/sh
echo "stub curl should not have been called on same-options re-run" >&2
exit 99
EOF
status=0
output="$(run_with_path "${work_dir}/curl-stub:${SYS_PATH}" "VERSION=${installed_ver}" EXTRATOOLS=false)" || status=$?
printf '%s\n' "${output}"
check "same-options re-run succeeds without calling curl" test "${status}" -eq 0
check "same-options re-run logs skipping download" grep -q 'skipping download' <<<"${output}"

# 11. extraTools true -> false removal at the same version (fake recorded tool without network).
printf 'stub-extra-tool\n' | as_root tee "${FC_EXTRA_TOOLS_FILE}" >/dev/null
printf '#!/bin/sh\nexit 0\n' | as_root tee "${FC_BIN_DIR}/stub-extra-tool" >/dev/null
as_root chmod 0755 "${FC_BIN_DIR}/stub-extra-tool"
as_root sed -i 's/^extraTools=.*/extraTools=true/' "${FC_SETTINGS}"
status=0
output="$(run_with_path "${work_dir}/curl-stub:${SYS_PATH}" "VERSION=${installed_ver}" EXTRATOOLS=false)" || status=$?
printf '%s\n' "${output}"
check "switching extraTools true to false succeeds without downloading" test "${status}" -eq 0
check "previously recorded extra tool is removed" bash -c "! test -e '${FC_BIN_DIR}/stub-extra-tool'"
check "extra-tools record is cleared" bash -c "test -f '${FC_EXTRA_TOOLS_FILE}' && ! test -s '${FC_EXTRA_TOOLS_FILE}'"
check "settings record extraTools=false" test "$(settings_field extraTools)" = false
check "firecracker and jailer remain intact after extraTools removal" \
  bash -c "test \"\$(sha256sum ${FC_BIN_DIR}/firecracker)\" = '${fc_hash_before}' && \
test \"\$(sha256sum ${FC_BIN_DIR}/jailer)\" = '${jl_hash_before}'"
check "no temporary download or staging directories remain after tests 10 and 11" no_install_leftovers

reportResults
