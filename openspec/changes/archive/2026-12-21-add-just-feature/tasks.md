# Tasks

## 1. Feature Metadata and Compatibility Configuration

- [x] 1.1 Create `src/just/devcontainer-feature.json` at version `1.0.0` with options `version` (default `"latest"`,
      proposals `["latest", "1.59.0"]`) and `installCompletions` (default `true`), and no `containerEnv`, `mounts`,
      `onCreateCommand`, `installsAfter`, `dependsOn`, `customizations`, `privileged`, `capAdd`, `securityOpt`, `init`,
      or `entrypoint`; verify `just spec-check` and `just validate` accept the metadata
- [x] 1.2 Create `test/just/compatibility.json` with `"scenarioArchitectures": ["amd64", "arm64"]` and the seven
      supported images from `design.md` (`mcr.microsoft.com/devcontainers/base:ubuntu24.04` with `remoteUser: "vscode"`,
      `debian:12`, `fedora:44`, `almalinux:10`, `alpine:3.24`, `opensuse/leap:16.0`, and amd64-only `archlinux:latest`);
      verify `just validate` and `just affected` report `just` with the expected image matrix

## 2. Build-Time Installer and Documentation

- [x] 2.1 Implement `src/just/install.sh` (`#!/bin/sh`, `set -eu`, mode `0755`) covering pre-flight option validation
      (`version` `latest` or `MAJOR.MINOR.PATCH >= 1.37.0` with optional single leading `v`, `installCompletions`),
      platform/architecture/distro and non-regular target path checks before package or network actions,
      single-transaction prerequisite installation with cache cleanup across all five Linux families, HTTPS-only
      `releases/latest` `HEAD` redirect resolution, `SHA256SUMS` single-entry and SHA-256 archive verification,
      selective extraction and `just --version` verification of `just` and `just.1`, offline completion generation,
      same-version skip and option reconciliation, and atomic staging/rename with full cleanup on failure; verify with
      `shellcheck src/just/install.sh`
- [x] 2.2 Write `src/just/NOTES.md` covering installed paths and `installCompletions`, OS support (including Arch Linux
      prerequisite upgrades), version pinning (`1.37.0` or newer, optional leading `v`), `just --choose` with `fzf` or
      `JUST_CHOOSER`, global justfiles, and optional third-party editor integrations (VS Code, JetBrains, `just-lsp`)
- [x] 2.3 Run `just docs` to generate `src/just/README.md` and update the root `README.md` feature list, add the
      matching Chinese row to `README.zh.md`, and verify `just docs-check` passes

## 3. Test Suite and Scenarios

- [x] 3.1 Author `test/just/checks.sh`, `test/just/test.sh`, and `test/just/duplicate.sh` (`#!/bin/sh`, `set -eu`, mode
      `0755`) verifying `/usr/local/bin/just` (`0755`, root), `just --version` against the latest redirect, executing a
      temporary `justfile`, `/usr/local/share/man/man1/just.1` (`0644`, root), the three completion files (`0644`,
      root), clean `$HOME` and `/root`, no `JUST_*` variables, clean package-manager caches, and two-pass upgrade and
      completion reconciliation; verify `shellcheck test/just/*.sh` and `just test just` pass on all seven compatibility
      images
- [x] 3.2 Author `test/just/scenarios.json` and scenario scripts (`test_version_floor`, `test_completions_disabled`, and
      `fail_contract` covering every option, redirect, checksum, version, platform, target-path, rollback, same-version
      skip, completion toggle, missing `just.1`, and unreadable binary requirement); verify `just test-scenarios just`
      passes

## 4. Final Verification and Pull Request Readiness

- [x] 4.1 Run `just check`, `just test just`, `just test-scenarios just`, and `just affected` locally and confirm every
      check, compatibility image, and scenario passes while `proposal.md`, `design.md`, and `specs/just/spec.md` remain
      unchanged
- [x] 4.2 Commit and push the implementation to PR #223, wait for all GitHub Actions CI jobs (including amd64 and arm64
      matrices) to pass, update PR #223 with commit permalinks and complete Validation results, verify `spec:approved`
      via `just pr-labels 223`, and mark PR #223 ready for review
