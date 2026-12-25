# Design

## Context

See proposal.md - Why. In this collection, the closest relative of `firecracker` is `libvirt-in-docker` (privileged
container, `init`, root-run entrypoint, start record under `/run`, `postStartCommand` check, named volume persistence),
paired with the checksum-verified release download pattern of `glab`.

Facts verified empirically on 2026-12-25 in throwaway containers on an x86_64 WSL2 Docker-in-Docker daemon
(`6.18.33.2-microsoft-standard-WSL2`, nested VT-x, cgroup v2):

- **Official release assets (`v1.19.0`)**: GitHub Releases publish `firecracker-v<ver>-<arch>.tgz` and
  `firecracker-v<ver>-<arch>.tgz.sha256.txt` for `x86_64` and `aarch64`. The `.sha256.txt` format passes `sha256sum -c`
  directly. All six recent releases (`v1.16.0`–`v1.19.0`) and historical releases checked back to `v1.0.2` follow this
  exact asset naming. Every executable inside `release-v<ver>-<arch>/` is statically linked (`musl`).
- **Extra tools history (`CHANGELOG.md`)**: `seccompiler-bin` arrived in `0.25.0`, `rebase-snap` in `1.1.0` (deprecated
  in `1.6.0` in favor of `snapshot-editor`), `cpu-template-helper` in `1.4.0`, and `snapshot-editor` in `1.5.0`.
- **Privilege matrix (`mcr.microsoft.com/devcontainers/base:ubuntu24.04`)**:
  - Unprivileged: `/dev/kvm`, `/dev/net/tun`, `/dev/vhost-net`, and `/dev/vhost-vsock` are absent.
  - `--device /dev/kvm --device /dev/net/tun --cap-add NET_ADMIN` (without `--privileged`): `/dev/kvm` and `ip tuntap`
    work, but `/proc/sys/net/ipv4/ip_forward` is read-only (`Read-only file system`), blocking NAT forwarding without
    `--sysctl` (which a Dev Container Feature cannot declare).
  - `--privileged --init`: all devices are present and `/proc/sys/net/ipv4/ip_forward` is writable.
- **`/dev/kvm` group mismatch**: The host exposes `/dev/kvm` as `0:991 0660`. Ubuntu 24.04 and Debian 13 ship no `kvm`
  group; Fedora 44 ships `kvm` with GID `36`. Even inside `--privileged`, non-root `vscode` cannot open `/dev/kvm`.
  Running `chgrp kvm /dev/kvm` inside the container grants `vscode` access while leaving the outer host's `/dev/kvm` at
  `0:991` because the container's `/dev` is a separate `tmpfs`.
- **`firecracker` without KVM**: `firecracker --api-sock` still listens without `/dev/kvm`; failure occurs on VM start
  (or `--no-api --config-file`): `os error 2` when `/dev/kvm` is absent, `os error 13` when unreadable.
- **Direct boot & networking**: As non-root `vscode` (with `kvm` group access and a `vscode`-owned TAP device), an
  official CI Ubuntu 24.04 microVM (`vmlinux-6.18.65` + `ubuntu-24.04.ext4`) booted in ~2 seconds under both
  `--enable-pci` and MMIO; `nftables` NAT, SSH into the guest, outbound `ping 1.1.1.1`, DNS resolution, and
  `curl https://example.com` (`HTTP/2 200`) all succeeded.
- **`jailer` behavior**:
  - Fails immediately if `/srv/jailer` does not exist
    (`Failed to canonicalize path /srv/jailer: No such file or
    directory (os error 2)`).
  - Succeeds without `--cgroup` (both default and `--cgroup-version 2`), creating isolated `/dev/kvm` and `/dev/net/tun`
    inside the chroot (`1000:1000 0600`) without modifying outer `/dev/kvm`, and works with `--netns` and
    `--new-pid-ns`.
  - Fails with `--cgroup-version 2 --cgroup memory.max=536870912` because PID 1 and container processes sit in the root
    cgroup (`0::/`): `Failed to write to /sys/fs/cgroup/cgroup.subtree_control: Resource busy (os error 16)`.
  - Succeeds when `--chroot-base-dir` is on a separate Docker named volume (copies the binary rather than failing with
    `EXDEV`; hardlink count is `1`).
- **Base image tool gaps**: `ubuntu24.04` lacks `nft`; `debian:13` lacks `ip`, `nft`, `iptables`, `curl`, `jq`;
  `fedora:44` lacks `ip`, `nft`, `iptables`, `jq`.

Not checked before this change: arm64 runtime execution; hosts without `/dev/kvm` (simulated via unprivileged container
only); container rebuild persistence across `devcontainer up`.

## Goals / Non-Goals

**Constraints and invariants of this approach:**

- All shipped and test scripts use bash with `set -euo pipefail`, following `shell-style.md`. Checked by `shellcheck` in
  `just check`.
- Validate platform, remote user existence, and option format before downloading anything or modifying the image.
  Checked by `fail_*` scenarios that rewrite `/etc/os-release`, pass invalid options, or omit the remote user.
- Download and verify archives inside a temporary directory cleaned up by an `EXIT` trap; never overwrite
  `/usr/local/bin/firecracker` or `/usr/local/bin/jailer` until checksum verification succeeds. Checked by `fail_*`
  scenarios using a stub `curl` returning a mismatched digest or malformed checksum file.
- Keep `start.sh` independent of container environment variables; read settings only from root-owned files under
  `/usr/local/share/firecracker/`. Checked by scenario and review.
- Keep `start.sh` non-blocking and exiting zero so container startup never hangs or breaks the main command; report
  failures in `/run/firecracker/status` and fail inside `check.sh`. Checked by scenarios and review.
- Keep `check.sh` read-only and bounded in its wait for the current PID 1 start record. Checked by review and scenarios.
- Clean package-manager caches after installing prerequisites, leaving no temporary download residue. Checked by
  `test.sh`.

**Non-Goals:**

- Downloading guest kernels (`vmlinux`) or rootfs images, or installing image-building tools (`squashfs-tools`,
  `e2fsprogs`).
- Shipping a daemon, supervisor, or automatic TAP/NAT orchestration scripts.
- Supporting Alpine/musl images in this initial release (deferred so the feature stays bash-only).
- Making `jailer --cgroup` work under cgroup v2 inside a container without systemd.
- Supporting Firecracker releases older than `1.5.0`.

## Decisions

### Feature id and focused scope

The feature id is `firecracker` (matching the upstream project name and requiring no `-in-docker` suffix since no
client-only counterpart exists). Scope stays focused on installing Firecracker/jailer, minimal networking prerequisites,
KVM access setup, and persistent storage — avoiding an opinionated orchestrator or image-builder bundle.

### Options

| Name         | Type    | Default    | Proposals             | Meaning                                                                              |
| ------------ | ------- | ---------- | --------------------- | ------------------------------------------------------------------------------------ |
| `version`    | string  | `"latest"` | `["latest","1.19.0"]` | Release to install (`latest` or `MAJOR.MINOR.PATCH`, optional leading `v`, >= 1.5.0) |
| `extraTools` | boolean | `false`    |                       | Install the other non-`.debug` executables bundled in the release archive            |

- `version` defaults to `"latest"` to match the rest of the collection; minimum `1.5.0` is the first release that
  includes all current helper tools (`snapshot-editor` landed in `1.5.0`, `cpu-template-helper` in `1.4.0`) alongside
  `.tgz.sha256.txt`.
- `extraTools` defaults to `false`: `firecracker` and `jailer` cover nearly all workloads, while the remaining four
  tools (`cpu-template-helper`, `snapshot-editor`, `seccompiler-bin`, and deprecated `rebase-snap`) ship in the same
  archive at zero extra download cost when opted into.
- Rejected: per-tool boolean options (excessive surface for rarely used tools), an `installNetworking` toggle
  (`iproute2` and `nftables` are small and required for basic TAP/NAT usability), and a `failWithoutKvm` option (a
  warning keeps non-KVM developer machines and ARM64 CI runners usable without complicating options).

### Bash dialect and supported images

Matches `libvirt-in-docker`:

| Image                                              | Architectures    | Remote user in tests |
| -------------------------------------------------- | ---------------- | -------------------- |
| `mcr.microsoft.com/devcontainers/base:ubuntu24.04` | `amd64`, `arm64` | `vscode`             |
| `debian:13`                                        | `amd64`, `arm64` | `root`               |
| `fedora:44`                                        | `amd64`, `arm64` | `root`               |

Dropping Alpine from the initial matrix allows idiomatic bash (`set -euo pipefail`, arrays, GNU long options) and the
standard `dev-container-features-test-lib` without maintaining a POSIX `sh` stand-in or working around BusyBox `ip`
lacking `ip tuntap`. Alpine can be added later as a backwards-compatible MINOR change if requested.

### Release source, verification, and `extraTools` handling

Uses official GitHub Releases (`firecracker-microvm/firecracker`) over HTTPS-only redirects, validating the archive
against the companion `.tgz.sha256.txt` file (single matching filename entry). Because upstream does not sign
`.tgz.sha256.txt` or the `latest` redirect, the spec explicitly records TLS-only trust for both. No per-version hash is
embedded in the feature.

When `extraTools` is `true`, the installer installs every executable inside `release-v<version>-<arch>/` that is not
`firecracker`, `jailer`, or `*.debug`, strips the `-v<version>-<arch>` suffix, and records the installed names in
`/usr/local/share/firecracker/extra-tools`. This avoids breaking on future releases if upstream removes the deprecated
`rebase-snap` tool. Switching `extraTools` back to `false` removes only the tools listed in that record.

### Minimal networking prerequisites

Installs only `iproute2` (`iproute` on Fedora) and `nftables` from existing image repositories, plus `curl`,
`ca-certificates`, `tar`, and `gzip` if absent. Rejected: `squashfs-tools`, `e2fsprogs`, `jq`, `iputils-ping`, and
`openssh-client`, which belong to guest image creation or general utilities rather than the VM monitor backend.

### `privileged`, `init`, entrypoint, and non-blocking missing-KVM check

- `privileged: true` is required because features cannot request individual devices (`/dev/kvm`, `/dev/net/tun`) or
  `sysctl` (`net.ipv4.ip_forward=1`).
- `init: true` prevents zombie `firecracker` / `jailer` processes under non-reaping container commands such as
  `sleep infinity`.
- `start.sh` aligns `/dev/kvm` to the container's `kvm` group (`0660`) at every start without mutating the outer host
  device node, ensures `/srv/jailer` and `/var/lib/firecracker` exist, and records status in `/run/firecracker/status`.
- `check.sh` distinguishes two states because Firecracker has no software emulation fallback:
  - `/dev/kvm` exists but is inaccessible to the remote user (or startup failed) → actionable error, exit non-zero.
  - `/dev/kvm` does not exist on the host → clear warning, exit zero, so teams on non-KVM hosts and ARM64 CI runners can
    still open the container and run non-VM tooling or inspect the installed binaries.

### One persistent volume at `/var/lib/firecracker` and ephemeral `/srv/jailer`

Declares `firecracker-data-${devcontainerId}` mounted at `/var/lib/firecracker` so user-managed kernels, rootfs images,
and snapshots survive container rebuilds. Keeps `/srv/jailer` as a plain pre-created directory on the container
filesystem because jailer chroots are ephemeral per-VM runtime state. Rejected: mounting a volume at `/srv/jailer`
(unnecessary persistence of stale chroots and device nodes).

### No cgroup delegation for `jailer`

Mirrors `libvirt-in-docker` and `incus`: cgroup v2 refuses enabling domain controllers in
`/sys/fs/cgroup/cgroup.subtree_control` while container processes remain in the root cgroup. The spec and `NOTES.md`
document that `jailer` works without `--cgroup` (including `--netns` and `--new-pid-ns`), while `--cgroup` fails in
containers without systemd.

### Tests

- `test.sh`: verifies `firecracker`, `jailer`, `ip tuntap` support, `nft`, no `*.debug` or extra tools by default, `kvm`
  group membership, `/srv/jailer`, `/var/lib/firecracker` mount, `privileged`, `init`, `/run/firecracker/status`,
  `check.sh` behavior (passing with KVM or warning without KVM), and clean package caches.
- `duplicate.sh`: installs with an explicit older version and `extraTools: true`, then default options, verifying
  `latest` wins and previously recorded extra tools are removed.
- Scenarios:
  - `test_explicit_version`: installs an explicit version (e.g. `1.18.0`) and checks both `firecracker` and `jailer`.
  - `test_extra_tools`: installs with `extraTools: true` and verifies bundled helper binaries are executable without
    suffixes or `*.debug` files.
  - `test_kvm_absent_or_check`: verifies `check.sh` warning vs failure behavior (using controlled start record /
    permissions inside the scenario script).
  - `test_restart_by_hand`: verifies re-running `start.sh` preserves state and ignores env vars matching option names.
  - `fail_install`: runs `_feature/install.sh` directly for unsupported distro, unsupported arch, missing remote user,
    malformed/below-min version, unusable `latest` redirect, digest mismatch, and malformed checksum file (via stub
    `curl`), asserting non-zero exit and intact prior binaries.
- Local KVM verification (recorded in PR Validation, since CI runners may lack `/dev/kvm`): boot a real microVM as
  non-root `vscode` with `firecracker` and `jailer`, verify `/dev/kvm` alignment does not mutate the host node, and
  verify `/var/lib/firecracker` persistence across container rebuild.

## Risks / Trade-offs

- Privileged container and `kvm` group access grant host-level impact → accepted and stated in the spec and `NOTES.md`.
- Unsigned `.tgz.sha256.txt` and `latest` redirect rely on TLS alone → accepted and stated in the spec.
- Host without `/dev/kvm` cannot boot microVMs even though `check.sh` exits zero → warning clearly calls this out;
  `NOTES.md` explains how to inspect `/run/firecracker/status`.
- `jailer --cgroup` fails under cgroup v2 without systemd → documented in the spec and `NOTES.md`.
- Upstream `nftables` `FORWARD` chain example with `policy drop` can interfere with Docker-in-Docker in the same
  container → documented in `NOTES.md`.
- Stopping the container terminates running microVMs immediately → documented in the spec and `NOTES.md`.

## Open Questions

- Whether CI's amd64 and arm64 runners expose `/dev/kvm`; the first CI run will confirm whether jobs exercise the
  KVM-available or KVM-absent warning path.
- Whether `fedora:44` and `debian:13` on arm64 ship every required package name without adjustments; verified on the
  first CI build.
