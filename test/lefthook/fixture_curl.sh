#!/bin/sh
# Curl stand-in for fail_contract: records every URL requested and flags used, enforces HTTPS-only flags (--proto =https
# everywhere, --proto-redir =https on redirected requests) and --fail, enforces --head without --location for latest,
# and serves fixtures or redirect targets from ${FIXTURE_DIR}/serve/<host>/<path>.
set -eu

output=""
url=""
proto=""
proto_redir=""
write_out=""
head_only="false"
location="false"
fail_flag="false"
arguments="$*"

while [ "$#" -gt 0 ]; do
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
    --write-out)
      write_out="$2"
      shift 2
      ;;
    --retry) shift 2 ;;
    --head)
      head_only="true"
      shift
      ;;
    --location)
      location="true"
      shift
      ;;
    --fail)
      fail_flag="true"
      shift
      ;;
    --silent | --show-error) shift ;;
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
printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/curl_args"

if [ "${proto}" != "=https" ] || [ "${fail_flag}" != "true" ]; then
  printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
  echo 'curl stand-in: missing --proto =https or --fail' >&2
  exit 2
fi
if [ "${location}" = "true" ] && [ "${proto_redir}" != "=https" ]; then
  printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
  echo 'curl stand-in: missing --proto-redir =https on redirected download' >&2
  exit 2
fi

case "${url}" in
  */releases/latest)
    if [ "${head_only}" != "true" ] || [ "${location}" != "false" ]; then
      printf '%s\n' "${arguments}" >>"${FIXTURE_DIR}/violations"
      echo 'curl stand-in: releases/latest must use --head without --location' >&2
      exit 2
    fi
    ;;
esac

path="${FIXTURE_DIR}/serve/${url#https://}"
if [ "${head_only}" = "true" ] && [ "${location}" = "false" ]; then
  if [ -f "${path}.fail" ] || [ ! -f "${path}.redirect" ]; then
    echo 'curl: (22) The requested URL returned error: 404' >&2
    exit 22
  fi
  if [ "${write_out}" = "%{redirect_url}" ]; then
    cat "${path}.redirect"
  fi
  exit 0
fi

if [ ! -f "${path}" ]; then
  echo 'curl: (22) The requested URL returned error: 404' >&2
  exit 22
fi
if [ -n "${output}" ]; then
  cp "${path}" "${output}"
else
  cat "${path}"
fi
if [ "${write_out}" = "%{url_effective}" ]; then
  printf '%s' "${url}"
fi
