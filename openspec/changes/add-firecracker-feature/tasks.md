# Tasks

## 1. Feature metadata and installer

- [x] 1.1 Create `src/firecracker/devcontainer-feature.json` with version `1.0.0`, options `version` and `extraTools`,
      `privileged`, `init`, the `firecracker-data-${devcontainerId}` volume mount at `/var/lib/firecracker`,
      `entrypoint`, `postStartCommand`, and `installsAfter` naming only `ghcr.io/devcontainers/features/common-utils`;
      verify against `specs/firecracker/spec.md` with `just spec-check`
- [x] 1.2 Implement `src/firecracker/install.sh` with platform/architecture/user/option validation before side effects,
      minimal prerequisite installation (`iproute2`/`iproute`, `nftables`, and missing
      `curl`/`ca-certificates`/`tar`/`gzip`), HTTPS-only release resolution and single-entry SHA-256 verification,
      atomic binary staging with `*.debug` excluded, `extraTools` tracking and cleanup, idempotent skip logic, `kvm`
      group setup, `/srv/jailer` and `/var/lib/firecracker` creation, root-owned settings file, runtime script
      installation, and cache/temp cleanup; verify with `shellcheck src/firecracker/install.sh`

## 2. Container startup scripts and user documentation

- [x] 2.1 Implement `src/firecracker/scripts/start.sh` and `src/firecracker/scripts/check.sh` to align `/dev/kvm` to
      group `kvm` (`0660`), ensure runtime directories exist non-recursively, atomically write `/run/firecracker/status`
      (always exiting `0`, ignoring option env vars, no-op when non-root), and check readiness with bounded wait,
      warning on absent KVM and failing on unusable/inaccessible KVM or missing/stale/failed start record; verify with
      `shellcheck src/firecracker/scripts/*.sh`
- [x] 2.2 Write `src/firecracker/NOTES.md` covering all required limits, accepted risks, persistence behavior,
      `jailer --cgroup` limitation, and `nftables` `FORWARD` `policy drop` caveat; regenerate
      `src/firecracker/README.md` and the root `README.md` feature list with `just docs`, and add the translated Chinese
      row to `README.zh.md`

## 3. Tests

- [x] 3.1 Create `test/firecracker/compatibility.json`, `test/firecracker/helpers.sh`, `test/firecracker/test.sh`,
      `test/firecracker/duplicate.sh`, `test/firecracker/scenarios.json`, and scenario scripts covering explicit
      version, `extraTools`, manual restart/env isolation/`check.sh` behavior, and `fail_install` negative paths; verify
      with `shellcheck test/firecracker/*.sh` and `deno fmt --check test/firecracker/`

## 4. Verification

- [x] 4.1 Run `just check` and verify it exits `0` with no drift, spec, formatting, or shellcheck errors
- [x] 4.2 Run `just test firecracker` and `just test-scenarios firecracker` sequentially and verify every image and
      scenario passes
- [x] 4.3 Run local KVM verification (host `/dev/kvm` unchanged, non-root `vscode` direct boot,
      `jailer --cgroup-version 2` boot without `--cgroup`, and `/var/lib/firecracker` persistence across rebuild), clean
      up temporary containers/volumes, and record all results in the PR Validation section
