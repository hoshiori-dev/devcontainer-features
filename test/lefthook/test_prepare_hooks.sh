#!/bin/sh
# Scenario test_prepare_hooks: mcr.microsoft.com/devcontainers/base:ubuntu24.04 with defaults. Exercises all 7
# prepare.sh cases: non-Git dir, repo without config, configured repo idempotency, LEFTHOOK_CONFIG override,
# non-default core.hooksPath conflict, dubious ownership (safe.directory), and installHooks=off.
set -eu

# The path is computed from $0 at run time, so shellcheck cannot follow it.
# shellcheck source=/dev/null
. "$(dirname "$0")/checks.sh"

work_dir="$(mktemp -d)"
orig_config="${work_dir}/orig_config"
as_root cp -p "${LEFTHOOK_CONFIG_FILE}" "${orig_config}"
gitconfig_path="${HOME}/.gitconfig"
had_gitconfig="false"
if [ -e "${gitconfig_path}" ] || [ -L "${gitconfig_path}" ]; then
  had_gitconfig="true"
  cp -p "${gitconfig_path}" "${work_dir}/orig_gitconfig"
fi

# Wraps lefthook to log every invocation so tests can assert check-install skip and absence of --force/--reset.
stub_dir="${work_dir}/stub_bin"
mkdir -p "${stub_dir}"
lefthook_log="${work_dir}/lefthook.log"
: >"${lefthook_log}"
cat >"${stub_dir}/lefthook" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"${lefthook_log}"
exec "${LEFTHOOK_TARGET}" "\$@"
EOF
chmod 0755 "${stub_dir}/lefthook"

# Failing stubs for installHooks=off verification.
off_stub_dir="${work_dir}/off_stub_bin"
mkdir -p "${off_stub_dir}"
off_log="${work_dir}/off.log"
: >"${off_log}"
for off_cmd in git lefthook; do
  cat >"${off_stub_dir}/${off_cmd}" <<EOF
#!/bin/sh
printf '${off_cmd} %s\n' "\$*" >>"${off_log}"
exit 99
EOF
  chmod 0755 "${off_stub_dir}/${off_cmd}"
done

restore() {
  as_root install -o 0 -g 0 -m 0644 "${orig_config}" "${LEFTHOOK_CONFIG_FILE}"
  if [ -d "${work_dir}/foreign_repo" ]; then as_root rm -rf "${work_dir}/foreign_repo"; fi
  rm -rf "${work_dir}"
}
trap restore EXIT

set_mode() {
  mode_tmp="${work_dir}/mode_config"
  printf 'installHooks=%s\n' "$1" >"${mode_tmp}"
  as_root install -o 0 -g 0 -m 0644 "${mode_tmp}" "${LEFTHOOK_CONFIG_FILE}"
}

run_prepare() {
  run_dir="$1"
  shift
  run_out="${work_dir}/run.out"
  run_err="${work_dir}/run.err"
  set +e
  (cd "${run_dir}" && env "$@" "${LEFTHOOK_PREPARE}") >"${run_out}" 2>"${run_err}"
  run_rc="$?"
  set -e
}

gitconfig_unchanged() {
  if [ "${had_gitconfig}" = "false" ]; then
    [ ! -e "${gitconfig_path}" ] && [ ! -L "${gitconfig_path}" ]
  else
    cmp -s "${work_dir}/orig_gitconfig" "${gitconfig_path}"
  fi
}

# Case 1: non-Git directory.
case_non_git_dir() {
  non_git="${work_dir}/non_git"
  mkdir -p "${non_git}"

  set_mode auto
  run_prepare "${non_git}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  auto mode failed in non-Git dir (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi

  set_mode on
  run_prepare "${non_git}"
  if [ "${run_rc}" -eq 0 ]; then
    echo '  on mode exited 0 in non-Git dir'
    return 1
  fi
}
check "non-Git directory exits 0 in auto mode and non-zero in on mode" case_non_git_dir

# Case 2: Git repo with no Lefthook config.
case_repo_without_config() {
  no_cfg="${work_dir}/no_cfg"
  mkdir -p "${no_cfg}"
  git init --quiet "${no_cfg}"

  set_mode auto
  run_prepare "${no_cfg}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  auto mode failed in repo without config (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  if [ -e "${no_cfg}/lefthook.yml" ]; then
    echo '  auto mode created lefthook.yml'
    return 1
  fi

  set_mode on
  run_prepare "${no_cfg}"
  if [ "${run_rc}" -eq 0 ]; then
    echo '  on mode exited 0 in repo without config'
    return 1
  fi
  if [ -e "${no_cfg}/lefthook.yml" ]; then
    echo '  on mode created lefthook.yml'
    return 1
  fi
}
check "Git repo without config creates no lefthook.yml; auto exits 0, on exits non-zero" case_repo_without_config

# Case 2b: Git repo with only lefthook-local.yml must not invoke lefthook or create lefthook.yml unless LEFTHOOK_CONFIG
# selects it explicitly.
case_local_only_config() {
  local_repo="${work_dir}/local_only"
  mkdir -p "${local_repo}"
  git init --quiet "${local_repo}"
  cat >"${local_repo}/lefthook-local.yml" <<'EOF'
pre-commit:
  commands:
    noop:
      run: "true"
EOF

  set_mode auto
  : >"${lefthook_log}"
  run_prepare "${local_repo}" PATH="${stub_dir}:${PATH}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  auto mode failed in local-only repo (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  if [ -e "${local_repo}/lefthook.yml" ]; then
    echo '  auto mode created lefthook.yml for local-only config'
    return 1
  fi
  if [ -e "${local_repo}/.git/hooks/pre-commit" ]; then
    echo '  auto mode installed hooks for local-only config without LEFTHOOK_CONFIG'
    return 1
  fi
  if [ -s "${lefthook_log}" ]; then
    printf '  auto mode unexpectedly invoked lefthook:\n%s\n' "$(cat "${lefthook_log}")"
    return 1
  fi

  set_mode on
  run_prepare "${local_repo}" PATH="${stub_dir}:${PATH}"
  if [ "${run_rc}" -eq 0 ]; then
    echo '  on mode exited 0 in local-only repo without LEFTHOOK_CONFIG'
    return 1
  fi
  if [ -e "${local_repo}/lefthook.yml" ]; then
    echo '  on mode created lefthook.yml for local-only config'
    return 1
  fi

  run_prepare "${local_repo}" LEFTHOOK_CONFIG="lefthook-local.yml"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  on mode failed with explicit LEFTHOOK_CONFIG=lefthook-local.yml (rc=%s): %s\n' \
      "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  [ -x "${local_repo}/.git/hooks/pre-commit" ] || {
    echo '  pre-commit hook not installed when LEFTHOOK_CONFIG=lefthook-local.yml'
    return 1
  }
  if [ -e "${local_repo}/lefthook.yml" ]; then
    echo '  explicit LEFTHOOK_CONFIG=lefthook-local.yml created lefthook.yml'
    return 1
  fi
}
check "local-only config creates no lefthook.yml unless LEFTHOOK_CONFIG selects it" case_local_only_config

# Case 3: Git repo with lefthook.yml installs hooks idempotently and skips reinstall on second run.
case_configured_repo_idempotent() {
  cfg_repo="${work_dir}/cfg_repo"
  mkdir -p "${cfg_repo}"
  git init --quiet "${cfg_repo}"
  cat >"${cfg_repo}/lefthook.yml" <<'EOF'
pre-commit:
  commands:
    noop:
      run: "true"
EOF

  set_mode auto
  : >"${lefthook_log}"
  run_prepare "${cfg_repo}" PATH="${stub_dir}:${PATH}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  first auto run failed (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  [ -x "${cfg_repo}/.git/hooks/pre-commit" ] || {
    echo '  pre-commit hook was not installed'
    return 1
  }
  (cd "${cfg_repo}" && lefthook check-install >/dev/null) || {
    echo '  lefthook check-install failed after first run'
    return 1
  }
  hook_before="$(stat -c '%i:%Y' "${cfg_repo}/.git/hooks/pre-commit")"

  : >"${lefthook_log}"
  run_prepare "${cfg_repo}" PATH="${stub_dir}:${PATH}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  second auto run failed (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  if ! grep -qx 'check-install' "${lefthook_log}"; then
    printf '  expected check-install in second run log, got:\n%s\n' "$(cat "${lefthook_log}")"
    return 1
  fi
  if grep -Eq '^install([[:space:]]|$)' "${lefthook_log}"; then
    printf '  second run should skip lefthook install, got:\n%s\n' "$(cat "${lefthook_log}")"
    return 1
  fi
  hook_after="$(stat -c '%i:%Y' "${cfg_repo}/.git/hooks/pre-commit")"
  if [ "${hook_before}" != "${hook_after}" ]; then
    printf '  pre-commit hook changed on second run: %s -> %s\n' "${hook_before}" "${hook_after}"
    return 1
  fi

  set_mode on
  run_prepare "${cfg_repo}" PATH="${stub_dir}:${PATH}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  on mode failed on configured repo (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
}
check "configured repo installs hooks, check-install passes, and second run skips install" \
  case_configured_repo_idempotent

# Case 4: LEFTHOOK_CONFIG pointing to existing file works; missing file does not fall back or create lefthook.yml.
case_lefthook_config_override() {
  # Existing custom config outside repo root.
  custom_repo="${work_dir}/custom_repo"
  mkdir -p "${custom_repo}"
  git init --quiet "${custom_repo}"
  ext_cfg="${work_dir}/external-lefthook.yml"
  cat >"${ext_cfg}" <<'EOF'
pre-commit:
  commands:
    noop:
      run: "true"
EOF
  set_mode on
  run_prepare "${custom_repo}" LEFTHOOK_CONFIG="${ext_cfg}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  on mode failed with existing LEFTHOOK_CONFIG (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  [ -x "${custom_repo}/.git/hooks/pre-commit" ] || {
    echo '  pre-commit hook not installed for existing LEFTHOOK_CONFIG'
    return 1
  }
  (cd "${custom_repo}" && LEFTHOOK_CONFIG="${ext_cfg}" lefthook check-install >/dev/null) || {
    echo '  lefthook check-install failed for existing LEFTHOOK_CONFIG'
    return 1
  }

  # Existing custom config relative to repo root.
  rel_repo="${work_dir}/rel_repo"
  mkdir -p "${rel_repo}/configs"
  git init --quiet "${rel_repo}"
  cp "${ext_cfg}" "${rel_repo}/configs/hooks.yml"
  run_prepare "${rel_repo}" LEFTHOOK_CONFIG="configs/hooks.yml"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  on mode failed with relative LEFTHOOK_CONFIG (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  [ -x "${rel_repo}/.git/hooks/pre-commit" ] || {
    echo '  pre-commit hook not installed for relative LEFTHOOK_CONFIG'
    return 1
  }

  # Missing LEFTHOOK_CONFIG does not fall back even when lefthook.yml exists.
  fallback_repo="${work_dir}/fallback_repo"
  mkdir -p "${fallback_repo}"
  git init --quiet "${fallback_repo}"
  cp "${ext_cfg}" "${fallback_repo}/lefthook.yml"
  set_mode auto
  run_prepare "${fallback_repo}" LEFTHOOK_CONFIG="missing.yml"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  auto mode failed for missing LEFTHOOK_CONFIG (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  if [ -e "${fallback_repo}/.git/hooks/pre-commit" ]; then
    echo '  missing LEFTHOOK_CONFIG fell back to lefthook.yml'
    return 1
  fi
  set_mode on
  run_prepare "${fallback_repo}" LEFTHOOK_CONFIG="missing.yml"
  if [ "${run_rc}" -eq 0 ]; then
    echo '  on mode exited 0 for missing LEFTHOOK_CONFIG'
    return 1
  fi

  # Missing LEFTHOOK_CONFIG in repo without lefthook.yml creates no lefthook.yml.
  empty_missing="${work_dir}/empty_missing"
  mkdir -p "${empty_missing}"
  git init --quiet "${empty_missing}"
  set_mode on
  run_prepare "${empty_missing}" LEFTHOOK_CONFIG="missing.yml"
  if [ "${run_rc}" -eq 0 ]; then
    echo '  on mode exited 0 for missing LEFTHOOK_CONFIG without lefthook.yml'
    return 1
  fi
  if [ -e "${empty_missing}/lefthook.yml" ]; then
    echo '  missing LEFTHOOK_CONFIG created lefthook.yml'
    return 1
  fi
}
check "LEFTHOOK_CONFIG enables existing file and missing path never falls back or creates lefthook.yml" \
  case_lefthook_config_override

# Case 5: non-default core.hooksPath conflict.
case_custom_hooks_path() {
  hp_repo="${work_dir}/hp_repo"
  mkdir -p "${hp_repo}/.custom-hooks"
  git init --quiet "${hp_repo}"
  git -C "${hp_repo}" config core.hooksPath .custom-hooks
  cat >"${hp_repo}/lefthook.yml" <<'EOF'
pre-commit:
  commands:
    noop:
      run: "true"
EOF

  set_mode auto
  : >"${lefthook_log}"
  run_prepare "${hp_repo}" PATH="${stub_dir}:${PATH}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  auto mode failed on core.hooksPath conflict (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  if [ ! -s "${run_err}" ]; then
    echo '  auto mode did not warn to stderr on core.hooksPath conflict'
    return 1
  fi
  if [ "$(git -C "${hp_repo}" config --get core.hooksPath)" != ".custom-hooks" ]; then
    echo '  auto mode modified core.hooksPath'
    return 1
  fi
  if grep -Eq -- '--force|--reset-hooks-path' "${lefthook_log}"; then
    printf '  prepare.sh passed forbidden flag:\n%s\n' "$(cat "${lefthook_log}")"
    return 1
  fi

  set_mode on
  : >"${lefthook_log}"
  run_prepare "${hp_repo}" PATH="${stub_dir}:${PATH}"
  if [ "${run_rc}" -eq 0 ]; then
    echo '  on mode exited 0 on core.hooksPath conflict'
    return 1
  fi
  if [ "$(git -C "${hp_repo}" config --get core.hooksPath)" != ".custom-hooks" ]; then
    echo '  on mode modified core.hooksPath'
    return 1
  fi
  if grep -Eq -- '--force|--reset-hooks-path' "${lefthook_log}"; then
    printf '  prepare.sh passed forbidden flag in on mode:\n%s\n' "$(cat "${lefthook_log}")"
    return 1
  fi
}
check "non-default core.hooksPath warns in auto, fails in on, and never forces or resets" case_custom_hooks_path

# Case 6: foreign-owned repository triggering dubious ownership.
case_dubious_ownership() {
  foreign_repo="${work_dir}/foreign_repo"
  as_root mkdir -p "${foreign_repo}"
  as_root git init --quiet "${foreign_repo}"
  as_root chown -R 0:0 "${foreign_repo}"

  set +e
  probe_err="$(git -C "${foreign_repo}" rev-parse --show-toplevel 2>&1)"
  probe_rc="$?"
  set -e
  if [ "${probe_rc}" -eq 0 ] || ! printf '%s\n' "${probe_err}" | grep -q 'dubious ownership'; then
    printf '  precondition failed: expected dubious ownership, got rc=%s err=%s\n' "${probe_rc}" "${probe_err}"
    return 1
  fi

  set_mode auto
  run_prepare "${foreign_repo}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  auto mode failed on dubious ownership (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  if ! grep -q 'safe.directory' "${run_err}"; then
    printf '  auto mode warning missing safe.directory hint, got stderr:\n%s\n' "$(cat "${run_err}")"
    return 1
  fi
  if ! gitconfig_unchanged; then
    echo '  auto mode modified ~/.gitconfig'
    return 1
  fi

  set_mode on
  run_prepare "${foreign_repo}"
  if [ "${run_rc}" -eq 0 ]; then
    echo '  on mode exited 0 on dubious ownership'
    return 1
  fi
  if ! gitconfig_unchanged; then
    echo '  on mode modified ~/.gitconfig'
    return 1
  fi
}
check "dubious ownership warns with safe.directory in auto, fails in on, leaves ~/.gitconfig untouched" \
  case_dubious_ownership

# Case 7: installHooks=off skips workspace checks and invokes neither git nor lefthook.
case_install_hooks_off() {
  off_dir="${work_dir}/off_dir"
  mkdir -p "${off_dir}"
  set_mode off
  : >"${off_log}"
  run_prepare "${off_dir}" PATH="${off_stub_dir}:${PATH}"
  if [ "${run_rc}" -ne 0 ]; then
    printf '  off mode failed (rc=%s): %s\n' "${run_rc}" "$(cat "${run_err}")"
    return 1
  fi
  if [ -s "${off_log}" ]; then
    printf '  off mode unexpectedly invoked tools:\n%s\n' "$(cat "${off_log}")"
    return 1
  fi
}
check "installHooks=off exits 0 immediately without invoking git or lefthook" case_install_hooks_off

reportResults
