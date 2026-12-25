# Design

## Context

See `proposal.md` - Why. The feature follows two established collection patterns:

- static binary installation from GitHub Releases using `HEAD` redirects without following them and atomic staging, as
  in `just` and `mise` (adapted to the absence of upstream checksum files here); and
- zero-privilege metadata with a root-run entrypoint that aligns the remote user with a host-provided GID without
  mutating the host-backed object, paired with a start record and `postStartCommand` check, as in
  `libvirt-outside-of-docker`.

Empirical rehearsal findings verified on 2026-12-25 in Docker containers on an `amd64` Linux `6.18.33.2` WSL2 host
running Docker `29.10.2`:

- **Static binaries and cross-distro compatibility:** `cloud-hypervisor-static` and `ch-remote-static` (`v55.0`,
  `static-pie` linked, ~7.4 MB and ~1.1 MB) executed cleanly on `mcr.microsoft.com/devcontainers/base:ubuntu24.04`,
  `debian:13`, and `fedora:44`.
- **Distribution packages:** None of Ubuntu 24.04, Debian 13, or Fedora 44 ships `cloud-hypervisor` in its official
  repositories. Only Fedora 44 ships `libvirt-daemon-driver-ch` (`12.0.0-6.fc44`). All three ship `virtiofsd`,
  `qemu-img`/`qemu-utils`, `swtpm`, `libcap`, `iproute2`/`iproute`, `iptables`/`nftables`, and `acl`.
- **Release tags and redirects:**
  - `cloud-hypervisor/cloud-hypervisor` tags follow `vMAJOR.MINOR` (for example `v40.0`, `v54.2`, `v55.0`).
    `HEAD https://github.com/cloud-hypervisor/cloud-hypervisor/releases/latest` answers `302` with
    `location: https://github.com/cloud-hypervisor/cloud-hypervisor/releases/tag/v55.0`. Releases from `v40.0` onward
    ship all four static assets (`cloud-hypervisor-static`, `ch-remote-static`, `cloud-hypervisor-static-aarch64`,
    `ch-remote-static-aarch64`).
  - `cloud-hypervisor/edk2` tags follow `ch-<hex>` (for example `ch-97eeb7b09`).
    `HEAD https://github.com/cloud-hypervisor/edk2/releases/latest` answers `302` with
    `location: https://github.com/cloud-hypervisor/edk2/releases/tag/ch-97eeb7b09`, shipping `CLOUDHV.fd` (4.0 MB,
    `amd64`) and `CLOUDHV_EFI.fd` (3.0 MB, `arm64`).
- **Upstream verification assets:** Neither `cloud-hypervisor/cloud-hypervisor` nor `cloud-hypervisor/edk2` publishes
  checksum files, OpenPGP signatures, or GitHub Artifact Attestations (attestations API returns `404` for `v55.0`).
  Older releases such as `v40.0` and `rust-hypervisor-firmware` `0.5.0` also have `digest: null` on the GitHub REST API.
- **Build-time `setcap` pitfall:** Setting `setcap cap_net_admin+ep /usr/local/bin/cloud-hypervisor` during image build
  causes even `cloud-hypervisor --version` to fail with `Operation not permitted` (exit `126`) in containers launched
  without `CAP_NET_ADMIN` in the bounding set.
- **`/dev/kvm` GID mismatch pitfall:** On the rehearsal host, `/dev/kvm` (as well as `/dev/vhost-net` and
  `/dev/vhost-vsock`) is `crw-rw---- 1 root 991`, while the container's `kvm` group had GID `1001`. Adding `vscode` to
  the container's `kvm` group still failed with `CreateHypervisor(VmCreate(Permission denied (os error 13)))` until the
  user gained access to GID `991`.
- **Upstream `--version` output format across `v40.0`–`v55.0`:**
  - `v40.0`–`v50.0` print `cloud-hypervisor v<MAJOR>.<MINOR>.0` and `ch-remote v<MAJOR>.<MINOR>.0`.
  - `v51.0`, `v52.0`, `v54.0`, `v54.2`, and `v55.0` print `cloud-hypervisor v<MAJOR>.<MINOR>` and
    `ch-remote v<MAJOR>.<MINOR>`.
  - `v53.0` prints two lines for `cloud-hypervisor --version` (`cloud-hypervisor v53.0` followed by
    `Migration Protocol Versions: 0`) and `ch-remote v53.0`.
  - Binary verification and same-version skip detection therefore match the first line against `<tool> v<version>` or
    `<tool> v<version>.0`.
- **Other runtime behavior confirmed empirically:**
  - Docker's default seccomp profile blocks `io_uring`, but Cloud Hypervisor logs a warning
    (`io_uring runtime probe failed for RAW, trying next backend`) and falls back cleanly without crashing; in
    `--privileged` containers `io_uring` runs directly.
  - `--memory size=512M,shared=on` succeeds in containers with Docker's default 64 MB `/dev/shm` (`memfd_create`
    bypasses `/dev/shm`).
  - `raw` disks with `direct=on` on container overlayfs and native read-write `qcow2` disks work in `v55.0`.
  - Both `CLOUDHV.fd` (`--firmware`) and `hypervisor-fw` (`--kernel` or `--firmware`) boot to UEFI/PVH output.
  - On Ubuntu 24.04, `virtiofsd` installs at `/usr/libexec/virtiofsd` (not on `PATH`), and running it as non-root with
    default `--sandbox=namespace` fails without `newuidmap`/`uidmap`; `--sandbox=none` works as non-root and
    `--sandbox=namespace` works as root end-to-end with `--fs` and `--memory shared=on`.
  - No hardware KVM fallback exists (unlike QEMU TCG).

## Goals / Non-Goals

**Goals (constraints and invariants):**

- **`install.sh` and shipped scripts are bash with `set -euo pipefail`**, matching `libvirt-outside-of-docker` and
  `shell-style.md`; every supported image ships bash. Checked by shellcheck in `just check`.
- **Validate before any change:** option syntax and minimum (`>= 40.0`), architecture (`amd64`/`arm64`), distribution
  family (`/etc/os-release`), package manager presence, `_REMOTE_USER` existence, and non-regular target checks all run
  before any package manager call or network request. Checked by `fail_contract`.
- **HTTPS-only requests bounded to the URL inventory:** every `curl` call sets `--proto '=https'` (and
  `--proto-redir '=https'` on asset downloads); `releases/latest` is read with `--head` without following redirects.
  Checked by code inspection against the URL inventory and by the `curl` stand-in in `fail_contract`.
- **Atomic staging and rollback:** downloaded binaries are verified with `--version` before replacing targets under
  `/usr/local/bin/`; firmware is checked non-empty before replacing `/usr/local/share/cloud-hypervisor/<filename>`. A
  failed second install preserves existing files. Checked by `fail_contract` and `duplicate.sh`.
- **Zero elevated privileges and no `setcap`:** metadata declares no `privileged`, `capAdd`, `securityOpt`, `mounts`,
  `init`, `containerEnv`, `dependsOn`, or `customizations`, and no binary receives file capabilities. Checked by
  `test.sh` (including `getcap` and metadata inspection).
- **Non-mutating `/dev/kvm` alignment:** `align_kvm_group.sh` reads settings only from root-owned
  `/usr/local/share/cloud-hypervisor/settings`, never touches `/dev/kvm` permissions or ownership, never renumbers any
  group other than `kvm-host`, and always exits `0`. Checked by `test_kvm_alignment`.
- **Bounded start scripts:** `check.sh` waits a bounded time for the current start's record (skipping the wait when PID
  1 is not root) and changes nothing. Checked by `test_kvm_alignment` and `test.sh`.
- **Clean build state:** package-manager caches fetched by the install are cleaned and temporary files removed on exit.
  Checked by `test.sh` and `fail_contract`.

**Non-Goals:**

- Alpine Linux support (excluded by design decision; `compatibility.json` targets Ubuntu 24.04, Debian 13, and Fedora
  44).
- libvirt integration or installing `libvirt-daemon-driver-ch`.
- Declaring `privileged`, `capAdd`, `securityOpt`, `mounts`, `init`, or running `setcap`.
- Installing optional companion tools (`virtiofsd`, `qemu-img`, `swtpm`, `iproute2`/`iproute`, `iptables`, `nftables`,
  `acl`), `rust-hypervisor-firmware`, or prebuilt guest kernels.
- Persistent named volumes (Cloud Hypervisor is daemonless and takes disk/socket paths per invocation).

## Decisions

### Option interface

| Name       | Type      | Default    | Enum or proposals              | Meaning                                                                                                                  |
| ---------- | --------- | ---------- | ------------------------------ | ------------------------------------------------------------------------------------------------------------------------ |
| `version`  | `string`  | `"latest"` | proposals `["latest", "54.2"]` | Cloud Hypervisor release to install: `latest`, or `MAJOR.MINOR` (`40.0` or newer, optional leading `v`)                  |
| `firmware` | `boolean` | `true`     | —                              | Install the architecture's EDK2 UEFI firmware (`CLOUDHV.fd` or `CLOUDHV_EFI.fd`) to `/usr/local/share/cloud-hypervisor/` |

- **`version` default `"latest"`, second proposal `"54.2"`.** Most developers want current upstream features and
  security fixes; reproducible setups pin an explicit release. Proposal `"54.2"` is an older published release distinct
  from `v55.0`, allowing `duplicate.sh` to verify upgrading cleanly. Optional single leading `v` is accepted for
  consistency with other features in the collection.
- **`firmware` default `true`.** Standard cloud images and Windows guests require UEFI firmware, the asset is small (3–4
  MB), and disabling it stays easy for direct-kernel-boot or `ch-remote`-only containers.
- **Rejected option shapes:**
  - `firmwareVersion`: `cloud-hypervisor/edk2` tags are commit hashes (`ch-97eeb7b09`), unreadable as user-facing pins.
  - `rustFirmware`: `rust-hypervisor-firmware` `0.5.0` has no upstream checksum and `digest: null`; users needing PVH
    firmware can fetch it per `NOTES.md`.
  - `virtiofsd` / `qemuImg` / `swtpm` / `guestKernel`: distro packages or large workload-dependent kernels; documenting
    them in `NOTES.md` keeps this backend feature minimal and fast.
  - `setcap` / `tapSupport`: cannot grant `CAP_NET_ADMIN` without widening container metadata, and setting `setcap` on
    unprivileged containers breaks even `--version`.

### Upstream source and verification

Install official static binaries (`cloud-hypervisor-static`, `ch-remote-static`, and `-aarch64` variants) from
`https://github.com/cloud-hypervisor/cloud-hypervisor/releases` and EDK2 firmware from
`https://github.com/cloud-hypervisor/edk2/releases`, resolving `latest` via HTTPS `HEAD` redirect without following
redirects.

- **Why TLS-only GitHub Releases:** Upstream publishes no `.sha256` list, OpenPGP signature, or attestation, and the
  collection forbids per-version hardcoded hashes (`feature-authoring.md`) and avoids depending on the rate-limited
  GitHub REST API for optional platform digests. The accepted risk is recorded explicitly in
  `specs/cloud-hypervisor/spec.md` (Direct download verification boundary).
- **Rejected alternatives:**
  - Upstream Open Build Service (`home:cloud-hypervisor`) repository: third-party build host relative to GitHub
    Releases, adds a pinned GPG key and extra repo maintenance per distro version, and cannot pin arbitrary historical
    versions cleanly.
  - Building from source with Rust: slow and requires installing Rust, musl tools, and C build dependencies.
  - Fetching platform-computed `digest` via GitHub REST API: hits anonymous rate limits on shared CI runners and older
    releases omit it (`digest: null`).

### Zero-privilege metadata and `/dev/kvm` group alignment

Declare no `privileged`, `capAdd`, `securityOpt`, `mounts`, `init`, or `containerEnv`. Install
`/usr/local/share/cloud-hypervisor/align_kvm_group.sh` as `entrypoint` and `/usr/local/share/cloud-hypervisor/check.sh`
as `postStartCommand`, mirroring `libvirt-outside-of-docker`'s design:

- `install.sh` records `remoteUser=<name>` in root-owned `/usr/local/share/cloud-hypervisor/settings` (`0644`).
- `installsAfter` names `ghcr.io/devcontainers/features/common-utils` so a remote user created by `common-utils` exists
  when `install.sh` validates `_REMOTE_USER`.
- At container start, `align_kvm_group.sh` inspects `/dev/kvm` without modifying it. If it is a character device with
  group read/write (`0060`), not world read/write (`0006`), and GID != `0`, it adds the non-root remote user to the
  existing group with that GID or creates/renumbers `kvm-host` to that GID. It writes `/run/cloud-hypervisor/status`
  (`0644`, root-owned, atomic rename) with PID-1 start time, result, reason, `remoteUser`, `kvm`, `deviceGid`,
  `deviceMode`, and `group`.
- `check.sh` runs as the remote user, waits a bounded time for the current start's record (unless PID 1 is not root),
  and exits `0` with `--device=/dev/kvm` guidance when `/dev/kvm` is absent; when `/dev/kvm` is present it verifies
  read/write open access (via `sg` if the group was added concurrently).
- **Rejected alternatives:**
  - `privileged: true` + build-time `setcap`: forces every consumer container to run as host-equivalent root.
  - `capAdd: ["NET_ADMIN"]` + build-time `setcap`: still cannot map `/dev/kvm` via feature metadata, so users must add
    `runArgs` anyway, while unnecessarily adding `NET_ADMIN` to every consumer.
  - `setfacl`/`chgrp` on `/dev/kvm`: requires installing `acl` or mutating device node metadata.
  - Named volume in `mounts`: Cloud Hypervisor has no fixed daemon state directory.

### Minimum supported version `40.0`

All four static release assets exist across checked releases from `v40.0` onward (`v40.0` through `v55.0`), keeping the
version gate simple and aligned with modern Cloud Hypervisor releases.

### Supported images

Planned `test/cloud-hypervisor/compatibility.json` with `"scenarioArchitectures": ["amd64", "arm64"]`:

| Image                                              | Architectures | Remote user in tests |
| -------------------------------------------------- | ------------- | -------------------- |
| `mcr.microsoft.com/devcontainers/base:ubuntu24.04` | amd64, arm64  | `vscode`             |
| `debian:13`                                        | amd64, arm64  | root                 |
| `fedora:44`                                        | amd64, arm64  | root                 |

Matches `libvirt-in-docker` and `libvirt-outside-of-docker`. Alpine is explicitly out of scope.

### Planned tests

- **`test.sh`**, on every compatibility image as its remote user:
  - `cloud-hypervisor` and `ch-remote` resolve to `/usr/local/bin/` (`0755`, root-owned, no file capabilities via
    `getcap` when available); `--version` succeeds and matches latest redirect;
  - architecture-matching firmware file exists under `/usr/local/share/cloud-hypervisor/` (`0644`, root-owned,
    non-empty);
  - no `virtiofsd`, `qemu-img`, or `swtpm` was installed by the feature;
  - `/run/cloud-hypervisor/status` is present and readable, not writable by non-root remote user;
  - `check.sh` succeeds (exiting `0` with `--device=/dev/kvm` guidance when `/dev/kvm` is absent);
  - clean package-manager caches and no temporary files left behind.
- **`duplicate.sh`**, on every compatibility image: installs `version: "54.2"`, `firmware: false`, then defaults
  (`latest`, `firmware: true`). Asserts `latest` version and firmware file intact.
- **Scenarios** (`scenarioArchitectures: ["amd64", "arm64"]`):
  - `test_version_floor` (`debian:13`, `version: "v40.0"`, `firmware: false`): leading `v`, minimum release, firmware
    absent.
  - `test_firmware_toggle` (`mcr.microsoft.com/devcontainers/base:ubuntu24.04`, `firmware: true`): installs twice via
    `_feature/install.sh` — checks `firmware: false` removes firmware file, same-version reinstall preserves binary
    inode/mtime without downloading, `firmware: true` restores firmware file.
  - `test_kvm_alignment` (`mcr.microsoft.com/devcontainers/base:ubuntu24.04`, defaults): tests `align_kvm_group.sh` and
    `check.sh` against controlled device nodes (or mock/loop checks), verifying unused GID (`kvm-host`), existing GID,
    changed GID, GID `0`, world-writable, missing group rw, root user, env-override ignored, device metadata untouched,
    and `check.sh` verdicts.
  - `fail_contract` (`debian:13`, defaults): runs `_feature/install.sh` with `curl`/`uname` stand-ins to verify invalid
    options, `< 40.0`, malformed versions, unusable redirects (CH and EDK2), non-HTTPS redirects, version output
    mismatch, empty firmware download, unsupported arch/distro/missing package manager, missing remote user, non-regular
    target paths, and failed second-install rollback.

### Local end-to-end test

CI runners may not expose `/dev/kvm`, so real VM boot cannot be guaranteed in CI. During implementation, run one local
end-to-end test in a container built from this checkout with `--device=/dev/kvm` (as non-root `vscode`, no
`--privileged`), verifying `align_kvm_group.sh`, `check.sh`, and booting a guest VM with `cloud-hypervisor` and
`ch-remote`, and record the result in the PR's Validation section and `NOTES.md`.

## Security review

- **Downloads:** Every `curl` call enforces HTTPS (`--proto '=https'`, `--proto-redir '=https'` on redirects) to
  `github.com` and `release-assets.githubusercontent.com`; no script is piped to a shell.
- **Verification boundary:** Upstream publishes no checksums, signatures, or attestations for `cloud-hypervisor` or
  `edk2`, and `releases/latest` redirects are unsigned; TLS-only verification is explicitly accepted in
  `specs/cloud-hypervisor/spec.md`.
- **Container privileges:** Zero elevated metadata (`privileged`, `capAdd`, `securityOpt`, `mounts`, `init`,
  `containerEnv`, `customizations`) and no build-time `setcap`.
- **Runtime group alignment:** Never modifies `/dev/kvm` or non-`kvm-host` group GIDs; never adds the remote user to GID
  `0`; accepts existing-group GID collision risk explicitly in `specs/cloud-hypervisor/spec.md` and records the aligned
  group in `/run/cloud-hypervisor/status`.

## URL inventory

All network requests made by `install.sh` occur at build time.

| URL                                                                                             | Purpose                     | When                                         | Verification                                                                     |
| ----------------------------------------------------------------------------------------------- | --------------------------- | -------------------------------------------- | -------------------------------------------------------------------------------- |
| `https://github.com/cloud-hypervisor/cloud-hypervisor/releases/latest`                          | Resolve latest CH tag       | Build, only for `latest`                     | TLS; `HEAD` redirect tag must be `vMAJOR.MINOR >= 40.0`                          |
| `https://github.com/cloud-hypervisor/cloud-hypervisor/releases/download/v<version>/<asset>`     | CH & `ch-remote` binaries   | Build, unless target version already matches | HTTPS redirect (`release-assets.githubusercontent.com`); TLS + `--version` check |
| `https://github.com/cloud-hypervisor/edk2/releases/latest`                                      | Resolve latest EDK2 tag     | Build, only when `firmware` is `true`        | TLS; `HEAD` redirect tag must match `ch-<hex>`                                   |
| `https://github.com/cloud-hypervisor/edk2/releases/download/<tag>/<CLOUDHV.fd\|CLOUDHV_EFI.fd>` | Prebuilt EDK2 UEFI firmware | Build, only when `firmware` is `true`        | HTTPS redirect (`release-assets.githubusercontent.com`); TLS + non-empty check   |

## Risks / Trade-offs

- **[No upstream checksums/signatures on GitHub Releases]** → Relies on TLS alone (accepted in
  `specs/cloud-hypervisor/spec.md`); users needing stricter pinning specify an explicit `version`.
- **[No `privileged` or `setcap` means TAP networking needs extra user config]** → Documented clearly in `NOTES.md` with
  exact `runArgs` and the build-time `setcap` pitfall.
- **[`kvm-host` or existing group alignment grants group permissions inside the container]** → Accepted risk documented
  in `specs/cloud-hypervisor/spec.md` and recorded in `/run/cloud-hypervisor/status`.
- **[CI cannot guarantee real `/dev/kvm`]** → Local end-to-end KVM test verified before marking PR ready, and `NOTES.md`
  states this test boundary.
- **[`arm64` not rehearsed locally]** → `compatibility.json` and `scenarioArchitectures` run natively on `arm64` CI
  runners to verify the `aarch64` static assets and `CLOUDHV_EFI.fd`.
