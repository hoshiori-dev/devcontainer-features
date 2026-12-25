# Tasks

## 1. Metadata, installer, and documentation

- [x] 1.1 Update `src/dnf-packages/devcontainer-feature.json` to bump `version` from `1.1.0` to `1.2.0` and add the
      boolean `allowErasing` option (default `false`); verify `just spec-check` and `just validate` pass
- [x] 1.2 Implement `allowErasing` validation and `--allowerasing` argument handling (only when `true`, placed after
      `install` and before `--`) in `src/dnf-packages/install.sh`; verify `shellcheck` passes
- [x] 1.3 Update `src/dnf-packages/NOTES.md` to document `allowErasing`, its erasure scope, `protected_packages`, and
      why pinned-version downgrades have no toggle, then regenerate `src/dnf-packages/README.md` with `just docs`;
      verify `just docs-check` passes and root `README.md` / `README.zh.md` are unchanged

## 2. Tests and scenarios

- [x] 2.1 Keep `test/dnf-packages/test.sh` and `test/dnf-packages/compatibility.json` unchanged and update
      `test/dnf-packages/duplicate.sh` to verify `ALLOWERASING=true` on the first run and `ALLOWERASING__DEFAULT=false`
      on the second; verify with `just test dnf-packages`
- [x] 2.2 Extend `test/dnf-packages/fail_without_network_{0,1,2}.sh` with invalid `allowErasing` values and valid
      empty-list checks (including without `dnf` on `PATH`); verify those scenarios pass
- [x] 2.3 Extend `test/dnf-packages/test_solver_controls_{0,1,2}.sh` to assert `--allowerasing` is omitted by default
      and when `false`, passed after `install` and before `--` when `true`, and `--skip-broken` / `protected_packages`
      never appear; verify those scenarios pass
- [x] 2.4 Extend `test/dnf-packages/fail_unresolvable_entries_{0,1,2}.sh` to assert explicit `allowErasing=false` fails
      on base-image conflicts and `allowErasing=true` resolves them (`curl-minimal` to `curl` on EL9, `coreutils` to
      `coreutils-single` on Fedora) without altering DNF configuration; verify those scenarios pass
- [x] 2.5 Extend `test/dnf-packages/test_second_install_{0,1,2}.sh` to assert `allowErasing=true` does not carry over to
      a second invocation and that a second invocation with `allowErasing=true` resolves a conflict with an earlier
      feature installation; verify those scenarios pass

## 3. Verification

- [x] 3.1 Run `just check`, `just test dnf-packages`, and the modified `just test-scenarios dnf-packages` scenarios
      locally, push and confirm CI is green, and record every Acceptance item, scenario, and CI run link in PR #231's
      Validation section
