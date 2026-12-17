# Tasks

## 1. Scaffold & Metadata

- [ ] 1.1 Scaffold `src/mise/` and `test/mise/` with `just new-feature mise --posix`.
- [ ] 1.2 Configure `src/mise/devcontainer-feature.json` at version `1.0.0` with `version` (`"latest"`, proposals
      `["latest", "2026.11.16"]`) and `activateShell` (`true`), `containerEnv` (`MISE_DATA_DIR`, `MISE_CACHE_DIR`,
      `MISE_STATE_DIR`, `PATH` prepending `/var/lib/mise/data/shims`), named volume mount `mise-${devcontainerId}` at
      `/var/lib/mise`, `installsAfter` (`common-utils`), and `onCreateCommand`
      (`/usr/local/share/mise-feature/initialize`), with no `customizations`.
- [ ] 1.3 Configure `test/mise/compatibility.json` with `"scenarioArchitectures": ["amd64", "arm64"]` and the seven
      supported images (`ubuntu24.04` with `remoteUser: "vscode"`, `debian:12`, `fedora:44`, `almalinux:10`,
      `alpine:3.24`, `opensuse/leap:16.0`, and amd64-only `archlinux:latest`), and verify `just spec-check` and
      `just validate`.

## 2. Installer, Creation Script & Core Tests

- [ ] 2.1 Implement `src/mise/scripts/initialize.sh` (`#!/bin/sh`, mode `0755`) to check `/var/lib/mise` volume fit via
      `find -P` (with `LC_ALL=C ls -lnARb` fallback), repair ownership via `sudo -n chown -hR -P` bounded to
      `/var/lib/mise` when needed, ensure `data`, `data/shims`, `cache`, and `state` exist, and warn cleanly to stderr
      on failure without blocking startup.
- [ ] 2.2 Implement `src/mise/install.sh` (`#!/bin/sh`, `set -eu`, mode `0755`) with pre-flight validation of options
      (`version` `latest` or CalVer `>= 2026.9.0`, `activateShell`), platform/architecture/distro/C-library
      (`glibc >= 2.18` or `musl`), remote user, `mise` group exclusivity, and target paths before running package
      managers or network calls; single-transaction prerequisite installation with cache cleanup; TLS-only `latest`
      redirect resolution; OpenPGP key fingerprint pinning (`24853EC9F655CE80B48E6C3A8B81C9D17413A06D`),
      `SHASUMS256.asc` decryption, and archive SHA-256 verification; selective extraction of `mise/bin/mise` and
      `mise/man/man1/mise.1`; atomic installation of binary, man page, offline completions, self-update instructions,
      `/etc/profile.d/mise.sh`, `initialize`, and guarded interactive shell activation hooks (or cleanup when disabled);
      and `/var/lib/mise` group/mode setup.
- [ ] 2.3 Verify `just lint` passes cleanly on all shell and script files.
- [ ] 2.4 Author `test/mise/checks.sh`, `test/mise/test.sh`, and `test/mise/duplicate.sh` covering clean homes, empty
      volume state prior to runtime, `/var/lib/mise` permissions/group, `mise --version` & `mise doctor --json`,
      disabled self-update, `/etc/profile.d/mise.sh` and login/non-login `PATH` order, interactive vs non-interactive
      shell activation, completions & man page, clean caches/no leftovers, user `~/.config/mise` resolution, and
      two-pass upgrade/toggling idempotency.
- [ ] 2.5 Run `just test mise` and verify all seven compatibility images pass.

## 3. Scenarios & Contract Tests

- [ ] 3.1 Implement `test/mise/scenarios.json` and scenario test scripts: `test_version_floor`,
      `test_activate_shell_disabled`, `test_changed_uid` (with `Dockerfile`), `test_repair_volume` (covering foreign
      UID/root files, `6755` executable, external symlink isolation, no-op when fitting, `ls` fallback when `find` is
      absent, and no-sudo warning path), and `fail_contract` (recording `curl` stand-in,
      option/platform/user/group/target rejections, bad latest redirect, missing asset, GPG key/signature/signed-block
      tampering, SHA-256 mismatch, failed second-install rollback, and same-version `activateShell` toggling without
      re-downloading).
- [ ] 3.2 Run `just test-scenarios mise` and verify all five scenarios pass.

## 4. Documentation

- [ ] 4.1 Write `src/mise/NOTES.md` covering version pinning vs disabled `mise self-update`, `postCreateCommand`
      (`mise install`) and runtime build dependencies, `/var/lib/mise` layout (`data`, `cache`, `state`),
      `mise cache clear`/`mise prune`, and manual volume repair, keeping `MISE_CONFIG_DIR` unset for dotfiles and
      `MISE_STATE_DIR` trust persistence without auto-trust, shims vs `activateShell` (`MISE_FISH_AUTO_ACTIVATE=0`), and
      optional editor integration (`hverlin.mise-vscode`); verify documented commands inside a test container.
- [ ] 4.2 Run `just docs` to generate `src/mise/README.md` and update the root `README.md` feature list, add the Chinese
      feature row to `README.zh.md`, and verify `just docs-check`.

## 5. Integration & Validation

- [ ] 5.1 Run full `just check`, `just test mise`, and `just test-scenarios mise`.
- [ ] 5.2 Run manual `devcontainer up` checks verifying rebuild persistence of runtime tools, cache, and `mise trust`
      state on `/var/lib/mise` and volume isolation across two separate workspaces, cleaning up temporary containers and
      volumes afterward.
- [ ] 5.3 Verify `openspec/changes/add-mise-feature/{.openspec.yaml,proposal.md,design.md,specs/mise/spec.md}` remain
      unchanged, tick all completed tasks, push to the branch, verify CI passes on amd64 and arm64 for PR #219, update
      PR #219 description, verify `spec:approved` via `just pr-labels 219`, and mark PR #219 ready (stopping before
      archive).
