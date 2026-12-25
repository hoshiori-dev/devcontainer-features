#!/usr/bin/env bash
# Stands in for curl in the fail_contract scenario: records every requested URL, enforces strict HTTPS transport
# flags per endpoint, and answers from ${FIXTURE_DIR}/serve/<host>/<path> or per-repo redirect files.
set -euo pipefail

output=""
url=""
proto=""
proto_redir=""
max_redirs=""
write_out=""
location=false
fail_flag=false
head_flag=false
arguments="$*"

while [[ "$#" -gt 0 ]]; do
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
    --retry | --retry-delay | --connect-timeout | --max-time)
      shift 2
      ;;
    --write-out)
      write_out="$2"
      shift 2
      ;;
    --location)
      location=true
      shift
      ;;
    --fail)
      fail_flag=true
      shift
      ;;
    --head)
      head_flag=true
      shift
      ;;
    --silent | --show-error | --tlsv1.2)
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

serve_latest_redirect() {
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
  if [[ "${write_out}" == "%{redirect_url}" ]]; then
    cat "${redirect_file}"
  fi
  exit 0
}

case "${url}" in
  "https://github.com/typst/typst/releases/latest")
    serve_latest_redirect "${FIXTURE_DIR}/typst_latest_redirect"
    ;;
  "https://github.com/Myriad-Dreamin/tinymist/releases/latest")
    serve_latest_redirect "${FIXTURE_DIR}/tinymist_latest_redirect"
    ;;
  "https://github.com/typst/typst/releases/download/"* | \
    "https://github.com/Myriad-Dreamin/tinymist/releases/download/"*)
    if [[ "${proto_redir}" != "=https" || "${location}" != "true" ]]; then
      printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
      echo 'curl stand-in: download must use --proto-redir =https and --location' >&2
      exit 2
    fi
    ;;
  *)
    printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
    printf 'curl stand-in: unexpected URL %s\n' "${url}" >&2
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
  if [[ "${write_out}" == "%{url_effective}" ]]; then
    printf '%s' "${url}"
  fi
else
  cat "${path}"
fi
