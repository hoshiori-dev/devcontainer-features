# Tasks

## 1. Feature Metadata and Compatibility Configuration

- [x] 1.1 Create `src/typst/devcontainer-feature.json` at version `1.0.0` with options `version` (default `"latest"`,
      proposals `["latest", "0.15.0"]`), `installTinymist` (default `true`), `tinymistVersion` (default `"latest"`,
      proposals `["latest", "0.15.12"]`), `installCjkFonts` (default `true`), and `installCompletions` (default `true`),
      `customizations.vscode.extensions` containing `["myriad-dreamin.tinymist"]`, and no `containerEnv`, `mounts`,
      `onCreateCommand`, `postCreateCommand`, `dependsOn`, `installsAfter`, `privileged`, `capAdd`, `securityOpt`,
      `init`, or `entrypoint`; verify `just spec-check` and `just validate` accept the metadata
- [x] 1.2 Create `test/typst/compatibility.json` with `"scenarioArchitectures": ["amd64", "arm64"]` and the five
      supported images from `design.md` (`mcr.microsoft.com/devcontainers/base:ubuntu24.04` with `remoteUser: "vscode"`,
      `debian:12`, `fedora:44`, `almalinux:10`, and amd64-only `archlinux:latest`); verify `just validate` and
      `just affected` report `typst` with the expected image matrix

## 2. Build-Time Installer and Documentation

- [x] 2.1 Implement `src/typst/install.sh` (`#!/usr/bin/env bash`, `set -euo pipefail`, mode `0755`) covering pre-flight
      validation of all five options (including `tinymistVersion` when `installTinymist` is `false`, exact
      `MAJOR.MINOR.PATCH >= 0.14.0` without leading zeros and optional single leading `v`),
      architecture/distro/musl/Arch ARM, missing package manager when packages are needed, and non-regular target path
      checks before any package or network action, single-transaction install of missing prerequisites and requested
      Noto CJK fonts (with `pacman --sync --refresh --sysupgrade --noconfirm --needed` on Arch Linux) and cache cleanup,
      HTTPS-only `releases/latest` `HEAD` redirect resolution for `typst/typst` and `Myriad-Dreamin/tinymist`, Typst
      archive extraction and `--version` verification, Tinymist `.sha256` single-entry and digest verification before
      extraction and `-V` verification, offline completion generation and reconciliation, same-version skip preserving
      inode/mtime, removal of `tinymist` and completions when disabled, and atomic stage-then-rename with full cleanup
      on failure; verify with `shellcheck src/typst/install.sh`
- [x] 2.2 Write `src/typst/NOTES.md` covering installed paths, options, version pinning (`0.14.0` or newer, optional
      leading `v`, variable-font threshold on AlmaLinux 10), why non-root `typst update` fails, CJK font selection and
      default Japanese fallback, `TYPST_FONT_PATHS` and `tinymist.fontPaths`, `TYPST_PACKAGE_CACHE_PATH` and
      `TYPST_PACKAGE_PATH`, `TYPST_CERT`, Tinymist extension exclusion and CLI/LSP/built-in `typstyle` formatting, Arch
      Linux upgrades, and supported glibc Linux images; verify it clearly distinguishes automatic setup from user
      configuration
- [x] 2.3 Run `just docs` to generate `src/typst/README.md` and update the root `README.md` feature list, add the
      matching Chinese row to `README.zh.md`, and verify `just docs-check` passes

## 3. Test Suite and Scenarios

- [x] 3.1 Author `test/typst/checks.sh`, `test/typst/test.sh`, and `test/typst/duplicate.sh` (`#!/usr/bin/env bash`,
      `set -euo pipefail`, mode `0755`) verifying `/usr/local/bin/typst` and `/usr/local/bin/tinymist` (`0755`, root)
      against latest-release redirects for both remote user and root, Noto CJK Sans and Serif discovery via
      `typst fonts` and compilation of CJK and BibTeX documents, all six completion files (`0644`, root) matching binary
      output, clean `$HOME` and `/root`, no `TYPST_*` or `TINYMIST_*` variables, clean package-manager caches, and
      two-pass upgrade and completion reconciliation; verify `shellcheck test/typst/*.sh` and `just test typst` pass on
      all five compatibility images
- [x] 3.2 Author `test/typst/scenarios.json`, `test/typst/test_minimal.sh`, `test/typst/test_version_floor.sh`,
      `test/typst/fail_contract.sh`, and `test/typst/fixture_curl.sh` covering minimal disabled options, leading `v` at
      `0.14.0` with AlmaLinux 10 variable Noto Serif CJK discovery, and every invalid option, redirect, missing release,
      Tinymist checksum, binary version mismatch, unsupported platform, non-regular target path, rollback, same-version
      skip, disabling `installTinymist`, toggling `installCompletions`, and unreadable binary replacement requirement;
      verify `just test-scenarios typst` passes

## 4. Final Verification and Pull Request Readiness

- [x] 4.1 Run `just check`, `just affected`, `just test typst`, and `just test-scenarios typst` locally and confirm
      every check, compatibility image, and scenario passes while `proposal.md`, `design.md`, and `specs/typst/spec.md`
      remain unchanged
- [x] 4.2 Commit and push the implementation to PR #233, wait for all GitHub Actions CI jobs (including amd64 and arm64
      matrices) to pass, update PR #233 with commit permalinks and complete Validation results, verify `spec:approved`
      via `just pr-labels 233`, and mark PR #233 ready for review
