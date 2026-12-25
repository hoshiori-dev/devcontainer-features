# Tasks

## 1. Feature Metadata and Scripts

- [x] 1.1 Create `src/cloud-hypervisor/devcontainer-feature.json` at version `1.0.0` with options `version` and
      `firmware`, `entrypoint`, `postStartCommand`, `installsAfter` naming
      `ghcr.io/devcontainers/features/common-utils`, and zero elevated metadata (`privileged`, `capAdd`, `securityOpt`,
      `mounts`, `init`, `containerEnv`, `dependsOn`, `customizations`); verify `just spec-check` accepts the options
- [x] 1.2 Create executable `src/cloud-hypervisor/install.sh` implementing pre-change validation, minimal prerequisite
      installation (`curl`, `ca-certificates`) with cache cleanup, HTTPS-only redirect resolution and downloads,
      `--version` and non-empty firmware checks before atomic replacement, same-version skip, `firmware: false` removal,
      and settings/script installation; verify `shellcheck src/cloud-hypervisor/install.sh` passes
- [x] 1.3 Create executable `src/cloud-hypervisor/scripts/align_kvm_group.sh` and
      `src/cloud-hypervisor/scripts/check.sh` implementing non-mutating `/dev/kvm` group alignment,
      `/run/cloud-hypervisor/status` atomic recording, bounded start-record wait, and read/write verification with `sg`
      fallback; verify `shellcheck src/cloud-hypervisor/scripts/*.sh` passes

## 2. Documentation

- [x] 2.1 Write `src/cloud-hypervisor/NOTES.md` covering every item required by
      `Documented usage and optional capabilities` and `Documented optional tools and pitfalls` (including
      `/run/cloud-hypervisor/status`, `"runArgs": ["--device=/dev/kvm"]`, accepted risks, libvirt decoupling, CI test
      boundaries, and all optional tools/pitfalls); verify each required item is present
- [x] 2.2 Run `just docs` to generate `src/cloud-hypervisor/README.md` and update the root `README.md` feature list, and
      add the translated Chinese row for `cloud-hypervisor` in `README.zh.md`; verify formatting matches repository
      conventions

## 3. Tests

- [x] 3.1 Create `test/cloud-hypervisor/compatibility.json` with Ubuntu 24.04, Debian 13, and Fedora 44 on `amd64` and
      `arm64`, and `scenarioArchitectures: ["amd64", "arm64"]`; verify it matches `design.md` (Supported images)
- [x] 3.2 Create `test/cloud-hypervisor/test.sh` and `test/cloud-hypervisor/duplicate.sh` covering binary
      paths/permissions/no `setcap`, firmware file, absent companion packages, start record and `check.sh`, clean
      caches, and second-install upgrade from `54.2` to `latest`; verify `shellcheck test/cloud-hypervisor/*.sh` passes
- [x] 3.3 Create `test/cloud-hypervisor/scenarios.json` and scenario scripts (`test_version_floor`,
      `test_firmware_toggle`, `test_kvm_alignment`, `fail_contract`) covering the scenarios in
      `specs/cloud-hypervisor/spec.md`; verify `shellcheck test/cloud-hypervisor/*.sh` passes

## 4. Verification and PR Validation

- [x] 4.1 Run one local end-to-end KVM VM boot test in a container built from this checkout with `--device=/dev/kvm` as
      non-root `vscode` (without `--privileged`), and record the verified results in `src/cloud-hypervisor/NOTES.md`
- [x] 4.2 Run `just check`, `just test cloud-hypervisor`, and `just test-scenarios cloud-hypervisor` locally and verify
      all pass
- [ ] 4.3 Record all Acceptance items, scenario results, and the local KVM end-to-end result in the PR Validation
      section and confirm PR CI checks pass on `amd64` and `arm64`
