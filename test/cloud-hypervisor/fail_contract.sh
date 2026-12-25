#!/usr/bin/env bash
# Scenario "fail_contract": debian:13 with default options.
# Uses local curl/uname stand-ins to exercise option validation, version rules, platform checks, target-path guards,
# redirect/download rejections, version-output verification, empty firmware rejection, and rollback on failed second
# installs. Restores original files and /etc/os-release on exit.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh"

case "$(uname -m)" in
  x86_64)
    ch_asset="cloud-hypervisor-static"
    remote_asset="ch-remote-static"
    fw_asset="CLOUDHV.fd"
    ;;
  aarch64)
    ch_asset="cloud-hypervisor-static-aarch64"
    remote_asset="ch-remote-static-aarch64"
    fw_asset="CLOUDHV_EFI.fd"
    ;;
  *)
    printf 'unsupported test arch: %s\n' "$(uname -m)" >&2
    exit 1
    ;;
esac

readonly CH_ASSET="${ch_asset}"
readonly REMOTE_ASSET="${remote_asset}"
readonly FW_ASSET="${fw_asset}"
readonly FW_TARGET="${CH_SHARE}/${FW_ASSET}"
readonly BASE_PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
readonly CH_DL_PREFIX="https://github.com/cloud-hypervisor/cloud-hypervisor/releases/download"
readonly EDK2_DL_PREFIX="https://github.com/cloud-hypervisor/edk2/releases/download"

installed_ver="$(installed_ch_version)"
if [[ "${installed_ver}" == "54.2" ]]; then
  alt_version="53.0"
else
  alt_version="54.2"
fi
readonly INSTALLED_VER="${installed_ver}"
readonly ALT_VERSION="${alt_version}"
readonly EDK2_TAG="ch-97eeb7b09"

fixture_dir="$(mktemp -d)"
export FIXTURE_DIR="${fixture_dir}"
installer="$(cd "$(dirname "$0")" && pwd)/_feature/install.sh"
mkdir -p "${fixture_dir}/bin" "${fixture_dir}/uname" "${fixture_dir}/no-pm" "${fixture_dir}/orig"

# Backup original binaries, firmware, settings, and /etc/os-release for restoration on exit.
cp -p "${CH_BIN}" "${fixture_dir}/orig/cloud-hypervisor"
cp -p "${CH_REMOTE_BIN}" "${fixture_dir}/orig/ch-remote"
cp -p "${FW_TARGET}" "${fixture_dir}/orig/${FW_ASSET}"
cp -p "${CH_SETTINGS}" "${fixture_dir}/orig/settings"
if [[ -L /etc/os-release ]]; then
  readlink /etc/os-release >"${fixture_dir}/os-release.link"
else
  cp -p /etc/os-release "${fixture_dir}/os-release.file"
fi

restore_os_release() {
  if [[ -f "${fixture_dir}/os-release.link" ]]; then
    as_root rm -rf /etc/os-release
    as_root ln -s "$(cat "${fixture_dir}/os-release.link")" /etc/os-release
  elif [[ -f "${fixture_dir}/os-release.file" ]]; then
    as_root rm -rf /etc/os-release
    as_root cp -p "${fixture_dir}/os-release.file" /etc/os-release
  fi
}

restore_targets() {
  as_root rm -rf "${CH_BIN}" "${CH_REMOTE_BIN}" "${FW_TARGET}"
  as_root cp -p "${fixture_dir}/orig/cloud-hypervisor" "${CH_BIN}"
  as_root cp -p "${fixture_dir}/orig/ch-remote" "${CH_REMOTE_BIN}"
  as_root cp -p "${fixture_dir}/orig/${FW_ASSET}" "${FW_TARGET}"
  as_root cp -p "${fixture_dir}/orig/settings" "${CH_SETTINGS}"
}

cleanup() {
  restore_os_release || true
  restore_targets || true
  rm -rf "${fixture_dir}" || true
}

trap cleanup EXIT

# Inline curl stand-in enforcing HTTPS transport flags and serving local fixtures.
cat <<'EOF' >"${fixture_dir}/bin/curl"
#!/usr/bin/env bash
set -euo pipefail

output=""
url=""
proto=""
proto_redir=""
max_redirs=""
write_out=""
dump_header=""
location=false
fail_flag=false
head_flag=false
arguments="$*"

while (($# > 0)); do
  case "$1" in
    --output)
      output="$2"
      shift 2
      ;;
    --proto)
      proto="$2"
      shift 2
      ;;
    --proto-redir)
      proto_redir="$2"
      shift 2
      ;;
    --max-redirs)
      max_redirs="$2"
      shift 2
      ;;
    --write-out)
      write_out="$2"
      shift 2
      ;;
    --dump-header)
      dump_header="$2"
      shift 2
      ;;
    --retry | --retry-delay | --connect-timeout | --max-time)
      shift 2
      ;;
    --location)
      location=true
      shift
      ;;
    --location-trusted)
      printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
      echo 'curl stand-in: --location-trusted is forbidden' >&2
      exit 2
      ;;
    --fail)
      fail_flag=true
      shift
      ;;
    --head)
      head_flag=true
      shift
      ;;
    --silent | --show-error | --tlsv1.2 | --retry-all-errors)
      shift
      ;;
    -*)
      printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
      printf 'curl stand-in: unexpected option %s\n' "$1" >&2
      exit 2
      ;;
    *)
      url="$1"
      shift
      ;;
  esac
done

printf '%s\n' "${url}" >>"${FIXTURE_DIR}/requests"

if [[ "${proto}" != "=https" || "${fail_flag}" != "true" ]]; then
  printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
  echo 'curl stand-in: request missing --proto =https or --fail' >&2
  exit 2
fi

answer_redirect() {
  local redirect_file="$1"
  if [[ "${head_flag}" != "true" ]]; then
    printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
    echo 'curl stand-in: latest resolution must use --head' >&2
    exit 2
  fi
  if [[ "${location}" == "true" && "${max_redirs}" != "0" ]]; then
    printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
    echo 'curl stand-in: latest resolution must not follow redirects' >&2
    exit 2
  fi
  if [[ ! -f "${redirect_file}" ]]; then
    echo 'curl: (22) The requested URL returned error: 404' >&2
    exit 22
  fi
  local target
  target="$(cat "${redirect_file}")"
  if [[ "${write_out}" == "%{redirect_url}" ]]; then
    printf '%s' "${target}"
  fi
  if [[ -n "${dump_header}" ]]; then
    if [[ "${dump_header}" == "-" ]]; then
      printf 'HTTP/2 302 \r\nlocation: %s\r\n\r\n' "${target}"
    else
      printf 'HTTP/2 302 \r\nlocation: %s\r\n\r\n' "${target}" >"${dump_header}"
    fi
  fi
  exit 0
}

case "${url}" in
  "https://github.com/cloud-hypervisor/cloud-hypervisor/releases/latest")
    answer_redirect "${FIXTURE_DIR}/ch_redirect"
    ;;
  "https://github.com/cloud-hypervisor/edk2/releases/latest")
    answer_redirect "${FIXTURE_DIR}/edk2_redirect"
    ;;
  "https://github.com/cloud-hypervisor/cloud-hypervisor/releases/download/"* | \
    "https://github.com/cloud-hypervisor/edk2/releases/download/"*)
    if [[ "${proto_redir}" != "=https" || "${location}" != "true" ]]; then
      printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
      echo 'curl stand-in: download must use --proto-redir =https and --location' >&2
      exit 2
    fi
    if [[ -f "${FIXTURE_DIR}/non_https_download" ]]; then
      echo 'curl: (1) Protocol "http" not supported or disabled in libcurl' >&2
      exit 1
    fi
    ;;
  *)
    printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
    echo "curl stand-in: unexpected URL ${url}" >&2
    exit 22
    ;;
esac

path="${FIXTURE_DIR}/serve/${url#https://}"
if [[ ! -f "${path}" ]]; then
  echo 'curl: (22) The requested URL returned error: 404' >&2
  exit 22
fi
if [[ -n "${output}" ]]; then
  cp "${path}" "${output}"
else
  cat "${path}"
fi
EOF

# Stand-in uname reporting unsupported architecture riscv64.
cat <<'EOF' >"${fixture_dir}/uname/uname"
#!/usr/bin/env bash
if [[ "${1-}" == "-m" || "${1-}" == "--machine" ]]; then
  echo riscv64
else
  exec /usr/bin/uname "$@"
fi
EOF

# PATH without apt-get or curl to exercise the missing package manager check.
for p_dir in /usr/local/sbin /usr/local/bin /usr/sbin /usr/bin /sbin /bin; do
  [[ -d "${p_dir}" ]] || continue
  for p_bin in "${p_dir}"/*; do
    [[ -e "${p_bin}" ]] || continue
    p_name="${p_bin##*/}"
    case "${p_name}" in
      apt-get | curl) continue ;;
    esac
    if [[ ! -e "${fixture_dir}/no-pm/${p_name}" ]]; then
      ln -s "${p_bin}" "${fixture_dir}/no-pm/${p_name}"
    fi
  done
done

chmod +x "${fixture_dir}/bin/curl" "${fixture_dir}/uname/uname"
: >"${fixture_dir}/requests"
: >"${fixture_dir}/violations"

reset_requests() {
  : >"${fixture_dir}/requests"
  rm -rf "${fixture_dir}/serve" "${fixture_dir}/ch_redirect" "${fixture_dir}/edk2_redirect" \
    "${fixture_dir}/non_https_download"
}

run_with_path() {
  local path_val="$1"
  shift
  as_root env -i PATH="${path_val}" HOME=/root FIXTURE_DIR="${fixture_dir}" "$@" bash "${installer}" 2>&1
}

run_case() {
  local path_val="$1"
  shift
  last_status=0
  last_output="$(run_with_path "${path_val}" "$@")" || last_status=$?
  printf '%s\n' "${last_output}"
}

originals_intact() {
  binary_reports_version "${CH_BIN}" cloud-hypervisor "${INSTALLED_VER}" \
    && binary_reports_version "${CH_REMOTE_BIN}" ch-remote "${INSTALLED_VER}" \
    && cmp -s "${fixture_dir}/orig/${FW_ASSET}" "${FW_TARGET}"
}

make_fake_binary() {
  local dest="$1"
  local label="$2"
  mkdir -p "$(dirname "${dest}")"
  printf '#!/usr/bin/env bash\nprintf "%s\\n"\n' "${label}" >"${dest}"
  chmod +x "${dest}"
}

# 1. Invalid firmware option values.
for bad_fw in maybe 1 ""; do
  reset_requests
  run_case "${fixture_dir}/bin:${BASE_PATH}" FIRMWARE="${bad_fw}"
  check "invalid firmware='${bad_fw}' fails before any download" \
    bash -c "(( ${last_status} != 0 )) && [[ ! -s '${fixture_dir}/requests' ]]"
done

# 2. Version below minimum (40.0).
for low_ver in 39.0 v39.0; do
  reset_requests
  run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${low_ver}"
  check "version='${low_ver}' fails before download and names 40.0" \
    bash -c "(( ${last_status} != 0 )) && [[ ! -s '${fixture_dir}/requests' ]]"
  check "version='${low_ver}' message mentions 40.0" grep -qF '40.0' <<<"${last_output}"
done

# 3. Malformed versions.
for bad_ver in 55 55.0.1 main 55.0-rc1 vv54.2 040.0 ""; do
  reset_requests
  run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${bad_ver}"
  check "malformed version='${bad_ver}' fails before any download" \
    bash -c "(( ${last_status} != 0 )) && [[ ! -s '${fixture_dir}/requests' ]]"
done

# 4. Unsupported architecture.
reset_requests
run_case "${fixture_dir}/uname:${fixture_dir}/bin:${BASE_PATH}"
check "unsupported architecture fails before download" \
  bash -c "(( ${last_status} != 0 )) && [[ ! -s '${fixture_dir}/requests' ]]"
check "unsupported architecture message names riscv64" grep -qF 'riscv64' <<<"${last_output}"

# 5. Unsupported distribution (ID=alpine). Remove first so tee never follows /etc/os-release symlink.
reset_requests
as_root rm -f /etc/os-release
printf '%s\n' 'ID=alpine' 'VERSION_ID=3.22' | as_root tee /etc/os-release >/dev/null
run_case "${fixture_dir}/bin:${BASE_PATH}"
restore_os_release
check "unsupported distribution fails before download" \
  bash -c "(( ${last_status} != 0 )) && [[ ! -s '${fixture_dir}/requests' ]]"
check "unsupported distribution message names alpine" grep -qF 'alpine' <<<"${last_output}"

# 6. Missing /etc/os-release.
reset_requests
as_root rm -f /etc/os-release
run_case "${fixture_dir}/bin:${BASE_PATH}"
restore_os_release
check "missing /etc/os-release fails before download" \
  bash -c "(( ${last_status} != 0 )) && [[ ! -s '${fixture_dir}/requests' ]]"
check "missing /etc/os-release message names /etc/os-release" grep -qF '/etc/os-release' <<<"${last_output}"

# 7. Missing package manager when curl is absent.
reset_requests
run_case "${fixture_dir}/no-pm"
check "missing package manager fails before download" \
  bash -c "(( ${last_status} != 0 )) && [[ ! -s '${fixture_dir}/requests' ]]"
check "missing package manager message names apt-get" grep -qF 'apt-get' <<<"${last_output}"

# 8. Missing remote user.
reset_requests
run_case "${fixture_dir}/bin:${BASE_PATH}" _REMOTE_USER=no-such-ch-user
check "missing remote user fails before download" \
  bash -c "(( ${last_status} != 0 )) && [[ ! -s '${fixture_dir}/requests' ]]"
check "missing remote user message names no-such-ch-user" grep -qF 'no-such-ch-user' <<<"${last_output}"

# 9. Non-regular target paths (directories and a valid symlink to a regular file).
for target_path in "${CH_BIN}" "${CH_REMOTE_BIN}" "${FW_TARGET}"; do
  reset_requests
  as_root rm -f "${target_path}"
  as_root mkdir -p "${target_path}"
  run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${ALT_VERSION}" FIRMWARE=true
  dir_kept=false
  if [[ -d "${target_path}" ]]; then dir_kept=true; fi
  restore_targets
  check "non-regular target ${target_path} fails before download and stays a directory" \
    bash -c "(( ${last_status} != 0 )) && [[ '${dir_kept}' == true && ! -s '${fixture_dir}/requests' ]]"
  check "non-regular target ${target_path} message names the path" grep -qF "${target_path}" <<<"${last_output}"
done

symlink_backing="${fixture_dir}/symlink-target"
: >"${symlink_backing}"
reset_requests
as_root rm -f "${CH_REMOTE_BIN}"
as_root ln -s "${symlink_backing}" "${CH_REMOTE_BIN}"
run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${ALT_VERSION}" FIRMWARE=true
symlink_kept=false
if [[ -L "${CH_REMOTE_BIN}" && "$(readlink "${CH_REMOTE_BIN}")" == "${symlink_backing}" ]]; then
  symlink_kept=true
fi
restore_targets
check "symlinked target ${CH_REMOTE_BIN} fails before download and stays intact" \
  bash -c "(( ${last_status} != 0 )) && [[ '${symlink_kept}' == true && ! -s '${fixture_dir}/requests' ]]"
check "symlinked target ${CH_REMOTE_BIN} message names the path" grep -qF "${CH_REMOTE_BIN}" <<<"${last_output}"

# 10. Unusable cloud-hypervisor releases/latest redirects.
reset_requests
run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION=latest
check "missing CH latest redirect fails and preserves existing binaries" \
  bash -c "(( ${last_status} != 0 ))"
check "existing files intact after missing CH latest redirect" originals_intact

for bad_redir in \
  "http://github.com/cloud-hypervisor/cloud-hypervisor/releases/tag/v${ALT_VERSION}" \
  "https://github.com/cloud-hypervisor/cloud-hypervisor/releases/tag/${ALT_VERSION}" \
  "https://github.com/cloud-hypervisor/cloud-hypervisor/releases/tag/v39.0" \
  "https://github.com/cloud-hypervisor/cloud-hypervisor/releases/tag/v55.0.1"; do
  reset_requests
  printf '%s' "${bad_redir}" >"${fixture_dir}/ch_redirect"
  run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION=latest
  check "unusable CH latest redirect (${bad_redir}) fails without downloading binaries" \
    bash -c "(( ${last_status} != 0 )) && ! grep -q '/releases/download/' '${fixture_dir}/requests'"
  check "existing files intact after unusable CH latest redirect" originals_intact
done

# 11. Release that does not exist.
reset_requests
run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION=99.0 FIRMWARE=false
check "non-existent release 99.0 fails" test "${last_status}" -ne 0
check "non-existent release message names 99.0" grep -qF '99.0' <<<"${last_output}"
check "existing files intact after non-existent release" originals_intact

# 12. Non-HTTPS redirect rejected on download.
reset_requests
touch "${fixture_dir}/non_https_download"
run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${ALT_VERSION}" FIRMWARE=false
check "non-HTTPS download redirect fails" test "${last_status}" -ne 0
check "existing files intact after non-HTTPS download redirect" originals_intact

# 13. Binary version output mismatch before replacement (wrong version, non-.0 patch, trailing text on line 1).
for bad_out in \
  "cloud-hypervisor v99.8" \
  "cloud-hypervisor v${ALT_VERSION}.1" \
  "cloud-hypervisor v${ALT_VERSION}-rc1"; do
  reset_requests
  make_fake_binary "${fixture_dir}/serve/${CH_DL_PREFIX#https://}/v${ALT_VERSION}/${CH_ASSET}" \
    "${bad_out}"
  make_fake_binary "${fixture_dir}/serve/${CH_DL_PREFIX#https://}/v${ALT_VERSION}/${REMOTE_ASSET}" \
    "ch-remote v${ALT_VERSION}"
  run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${ALT_VERSION}" FIRMWARE=false
  check "version output mismatch (${bad_out}) fails before replacement" test "${last_status}" -ne 0
  check "existing binaries and firmware preserved on version mismatch (${bad_out})" originals_intact
done

# 14. Unusable downloaded binary (fails to execute).
reset_requests
mkdir -p "${fixture_dir}/serve/${CH_DL_PREFIX#https://}/v${ALT_VERSION}"
printf 'not-an-elf-binary\n' >"${fixture_dir}/serve/${CH_DL_PREFIX#https://}/v${ALT_VERSION}/${CH_ASSET}"
printf 'not-an-elf-binary\n' >"${fixture_dir}/serve/${CH_DL_PREFIX#https://}/v${ALT_VERSION}/${REMOTE_ASSET}"
run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${ALT_VERSION}" FIRMWARE=false
check "non-executing binary fails before replacement" test "${last_status}" -ne 0
check "existing binaries and firmware preserved on non-executing binary" originals_intact

# 15. Unusable EDK2 latest redirects (missing, non-HTTPS, bad tag).
# Provide valid ALT_VERSION binaries so fetch_binaries completes and fetch_firmware runs without skip_fw_download.
seed_alt_binaries() {
  make_fake_binary "${fixture_dir}/serve/${CH_DL_PREFIX#https://}/v${ALT_VERSION}/${CH_ASSET}" \
    "cloud-hypervisor v${ALT_VERSION}"
  make_fake_binary "${fixture_dir}/serve/${CH_DL_PREFIX#https://}/v${ALT_VERSION}/${REMOTE_ASSET}" \
    "ch-remote v${ALT_VERSION}"
}

reset_requests
seed_alt_binaries
run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${ALT_VERSION}" FIRMWARE=true
check "missing EDK2 latest redirect fails" test "${last_status}" -ne 0
check "existing binaries and firmware preserved after missing EDK2 latest redirect" originals_intact

for bad_edk2 in \
  "http://github.com/cloud-hypervisor/edk2/releases/tag/${EDK2_TAG}" \
  "https://github.com/cloud-hypervisor/edk2/releases/tag/edk2-stable202405"; do
  reset_requests
  seed_alt_binaries
  printf '%s' "${bad_edk2}" >"${fixture_dir}/edk2_redirect"
  run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${ALT_VERSION}" FIRMWARE=true
  check "unusable EDK2 redirect (${bad_edk2}) fails" test "${last_status}" -ne 0
  check "existing binaries and firmware preserved after unusable EDK2 redirect" originals_intact
done

# 16. Empty firmware download.
reset_requests
seed_alt_binaries
printf 'https://github.com/cloud-hypervisor/edk2/releases/tag/%s' "${EDK2_TAG}" >"${fixture_dir}/edk2_redirect"
mkdir -p "${fixture_dir}/serve/${EDK2_DL_PREFIX#https://}/${EDK2_TAG}"
: >"${fixture_dir}/serve/${EDK2_DL_PREFIX#https://}/${EDK2_TAG}/${FW_ASSET}"
run_case "${fixture_dir}/bin:${BASE_PATH}" VERSION="${ALT_VERSION}" FIRMWARE=true
check "empty firmware download fails" test "${last_status}" -ne 0
check "existing binaries and firmware preserved after empty download" originals_intact

# 17. Transport invariants and no residue.
check "curl stand-in recorded zero HTTPS/redirect violations" test ! -s "${fixture_dir}/violations"
check "no install leftovers remain after failed runs" no_install_leftovers

reportResults
