#!/usr/bin/env bash
# Install-twice test: runs with non-default options derived from metadata first, then defaults.
# Option values arrive as <OPTION> and <OPTION>__DEFAULT.
set -euo pipefail

# shellcheck source=/dev/null
source dev-container-features-test-lib
# shellcheck source=/dev/null
source "$(dirname "$0")/checks.sh"

# Verify the second install used every default value and the first used non-default values.
if [[ "${VERSION__DEFAULT-}" != "latest" \
  || "${INSTALLTINYMIST__DEFAULT-}" != "true" \
  || "${TINYMISTVERSION__DEFAULT-}" != "latest" \
  || "${INSTALLCJKFONTS__DEFAULT-}" != "true" \
  || "${INSTALLCOMPLETIONS__DEFAULT-}" != "true" ]]; then
  printf 'unexpected duplicate.sh default options: version=%s->%s installTinymist=%s->%s ' \
    "${VERSION-}" "${VERSION__DEFAULT-}" "${INSTALLTINYMIST-}" "${INSTALLTINYMIST__DEFAULT-}" >&2
  printf 'tinymistVersion=%s->%s installCjkFonts=%s->%s installCompletions=%s->%s\n' \
    "${TINYMISTVERSION-}" "${TINYMISTVERSION__DEFAULT-}" \
    "${INSTALLCJKFONTS-}" "${INSTALLCJKFONTS__DEFAULT-}" \
    "${INSTALLCOMPLETIONS-}" "${INSTALLCOMPLETIONS__DEFAULT-}" >&2
  exit 1
fi

if [[ "${VERSION-}" != "0.15.0" || "${TINYMISTVERSION-}" != "0.15.12" ]]; then
  printf 'unexpected duplicate.sh first-install versions: version=%s tinymistVersion=%s\n' \
    "${VERSION-}" "${TINYMISTVERSION-}" >&2
  exit 1
fi

# Computed at run time: the second install resolves whatever /releases/latest points to.
latest_typst="$(latest_typst_release)"
latest_tinymist="$(latest_tinymist_release)"

if [[ "${latest_typst}" == "${VERSION}" ]]; then
  printf 'replace path would not run because latest typst matches %s\n' "${VERSION}" >&2
  exit 1
fi
if [[ "${INSTALLTINYMIST-}" == "true" && "${latest_tinymist}" == "${TINYMISTVERSION}" ]]; then
  printf 'replace path would not run because latest tinymist matches %s\n' "${TINYMISTVERSION}" >&2
  exit 1
fi

if [[ "${INSTALLTINYMIST-}" == "true" ]]; then
  tinymist_action="upgraded"
else
  tinymist_action="installed"
fi

printf 'first install: version=%s installTinymist=%s tinymistVersion=%s installCjkFonts=%s installCompletions=%s\n' \
  "${VERSION}" "${INSTALLTINYMIST-}" "${TINYMISTVERSION}" "${INSTALLCJKFONTS-}" "${INSTALLCOMPLETIONS-}"
printf 'second install: version=%s installTinymist=%s tinymistVersion=%s installCjkFonts=%s installCompletions=%s ' \
  "${VERSION__DEFAULT}" "${INSTALLTINYMIST__DEFAULT}" "${TINYMISTVERSION__DEFAULT}" \
  "${INSTALLCJKFONTS__DEFAULT}" "${INSTALLCOMPLETIONS__DEFAULT}"
printf '(resolved typst=%s tinymist=%s)\n' "${latest_typst}" "${latest_tinymist}"

check "neither the remote user's nor root's home holds files created by the installs" no_feature_files_in_homes
check "no environment variable starting with TYPST_ or TINYMIST_ is set" no_feature_env_vars
check "command -v typst resolves to /usr/local/bin/typst (0755 root)" typst_resolves_to_usr_local_bin
check "command -v tinymist resolves to /usr/local/bin/tinymist (0755 root)" tinymist_resolves_to_usr_local_bin
check "typst --version reports upgraded latest release (${latest_typst})" typst_reports_version "${latest_typst}"
check "tinymist -V reports ${tinymist_action} latest release (${latest_tinymist})" \
  tinymist_reports_version "${latest_tinymist}"

if can_sudo_root; then
  check "root also resolves /usr/local/bin/typst and runs typst --version (${latest_typst})" \
    root_resolves_typst "${latest_typst}"
  check "root also resolves /usr/local/bin/tinymist and runs tinymist -V (${latest_tinymist})" \
    root_resolves_tinymist "${latest_tinymist}"
fi

check "typst fonts lists Noto Sans CJK and Noto Serif CJK (SC and JP)" cjk_fonts_listed
check "CJK document using Noto Serif CJK SC and Noto Sans CJK JP compiles to nonempty PDF" compiles_cjk_pdf
check "BibTeX bibliography document compiles to nonempty PDF" compiles_bibtex_pdf
check "all six completion files (0644 root) are present and match installed releases" completions_match
check "package manager caches are clean" package_caches_clean
check "no staged or temporary leftovers remain after second install" no_install_leftovers

reportResults
