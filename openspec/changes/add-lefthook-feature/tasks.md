# Tasks

## 1. Feature metadata and installation script

- [x] 1.1 Create `src/lefthook/devcontainer-feature.json` (version `1.0.0`, options `version` and `installHooks`,
      `installsAfter` for `common-utils` and `git`, `postCreateCommand` pointing to
      `/usr/local/share/lefthook-feature/prepare.sh`, no `dependsOn`, `containerEnv`, `mounts`, privileges, or
      `customizations`) and verify `just spec-check` accepts the option definitions
- [x] 1.2 Implement POSIX `src/lefthook/install.sh` (option validation, platform/arch/target checks, missing-only
      prerequisite install with cache cleanup, HTTPS-only `latest` redirect check, same-version skip preserving
      inode/mtime, SHA-256 verification before decompression, version check, offline bash/zsh/fish completion
      generation, atomic staging and cleanup traps) and verify `shellcheck src/lefthook/install.sh` passes
- [x] 1.3 Implement POSIX `src/lefthook/scripts/prepare.sh` (safe `config` parsing, `off` fast-exit, `git` and
      `safe.directory` detection without editing `~/.gitconfig`, `LEFTHOOK_CONFIG` and primary/local config discovery
      before invoking `lefthook`, `check-install` before plain `lefthook install` without `--force` or
      `--reset-hooks-path`, `auto` vs `on` exit semantics) and verify `shellcheck src/lefthook/scripts/prepare.sh`
      passes

## 2. User documentation and README updates

- [x] 2.1 Write `src/lefthook/NOTES.md` covering `version` pinning, `installHooks` modes, `core.hooksPath` and
      `safe.directory` handling, `LEFTHOOK_CONFIG` and config discovery, `remotes:` / `ai:` behavior during
      `lefthook install`, why `lefthook self-update` cannot overwrite `/usr/local/bin/lefthook`, release verification
      trust notes, and OS support; verify all required topics from `specs/lefthook/spec.md` are present
- [x] 2.2 Run `just docs` to generate `src/lefthook/README.md` and update the feature table in `README.md`, add the
      matching translated row for `lefthook` in `README.zh.md`, and verify `just docs-check` passes

## 3. Compatibility list and tests

- [x] 3.1 Create `test/lefthook/compatibility.json` with `mcr.microsoft.com/devcontainers/base:ubuntu24.04`,
      `debian:12`, `alpine:3.24`, and `fedora:44` and `"scenarioArchitectures": ["amd64", "arm64"]`, and verify
      `just validate` accepts it
- [x] 3.2 Implement `test/lefthook/checks.sh`, `test/lefthook/test.sh`, and `test/lefthook/duplicate.sh` covering
      `/usr/local/bin/lefthook` permissions/ownership, `lefthook version`, `git --version`, matching completions without
      `(string=`, no shells/rc files modified, clean `$HOME`, `config` and `prepare.sh` state, clean package caches, no
      temp/staged residue, and upgrade from `2.2.4` + `on` to defaults; verify shellcheck passes on all scripts
- [x] 3.3 Implement `test/lefthook/scenarios.json` and scenario scripts (`test_version_floor`, `test_prepare_hooks`,
      `fail_contract`) covering the `v2.1.15` floor on Alpine, all `prepare.sh` modes/edge cases, and all `install.sh`
      failure/reinstall contracts; verify shellcheck passes on all scripts

## 4. Integration validation

- [ ] 4.1 Run `just check`, `just test lefthook`, and `just test-scenarios lefthook`, and verify all checks and
      container tests pass with results recorded in PR #225's Validation section
