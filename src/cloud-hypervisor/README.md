
# Cloud Hypervisor (cloud-hypervisor)

Installs Cloud Hypervisor and ch-remote from GitHub Releases with optional EDK2 UEFI firmware, and aligns the remote user's group with /dev/kvm at container start without elevated privileges.

## Example Usage

```json
"features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/cloud-hypervisor:1": {}
}
```

## Options

| Options Id | Description | Type | Default Value |
|-----|-----|-----|-----|
| version | Cloud Hypervisor release to install: "latest", or MAJOR.MINOR (40.0 or newer, optional leading "v"). | string | latest |
| firmware | Install the architecture's prebuilt EDK2 UEFI firmware (CLOUDHV.fd on amd64, CLOUDHV_EFI.fd on arm64) to /usr/local/share/cloud-hypervisor/. | boolean | true |

## What it does

Installs the statically linked [Cloud Hypervisor](https://www.cloudhypervisor.org/) virtual machine monitor
(`/usr/local/bin/cloud-hypervisor`), its remote control client (`/usr/local/bin/ch-remote`), and optionally the
container architecture's prebuilt EDK2 UEFI firmware (`CLOUDHV.fd` on `amd64`, `CLOUDHV_EFI.fd` on `arm64`) under
`/usr/local/share/cloud-hypervisor/`.

This feature is a standalone VMM backend decoupled from libvirt, avoiding N×M coupling between management frontends and
hypervisor backends. If you want libvirt instead, use [libvirt-in-docker](../libvirt-in-docker/README.md) or
[libvirt-outside-of-docker](../libvirt-outside-of-docker/README.md).

The full behavior is specified in
[openspec/specs/cloud-hypervisor/spec.md](../../openspec/specs/cloud-hypervisor/spec.md).

## Passing `/dev/kvm`

The feature declares no `privileged`, `capAdd`, `securityOpt`, `mounts`, `init`, or `containerEnv`, and sets no file
capabilities (`setcap`) on the installed binaries. This keeps containers that only build guest configs or use
`ch-remote` unprivileged and avoids forcing `CAP_NET_ADMIN` or host-equivalent root on every consumer.

To run virtual machines, expose your host's KVM device in `devcontainer.json`:

```json
"runArgs": ["--device=/dev/kvm"]
```

Cloud Hypervisor requires hardware KVM acceleration; there is **no software emulation fallback** (unlike QEMU TCG). On
hosts or CI runners without `/dev/kvm`, the start check prints `runArgs` guidance and exits `0`, and
`cloud-hypervisor --version` / `ch-remote --version` still work.

## What happens at every start

- The entrypoint `/usr/local/share/cloud-hypervisor/align_kvm_group.sh` runs as root, reads only
  `/usr/local/share/cloud-hypervisor/settings`, and inspects `/dev/kvm` without modifying the device node.
- When `/dev/kvm` is a character device with group read/write permission (`060`), not world read/write (`006`), and a
  non-zero GID, the entrypoint adds the non-root remote user to a group holding that GID (creating or renumbering
  `kvm-host` if no existing group owns it). It never alters `/dev/kvm` or any other group and always exits `0`.
- The outcome is atomically recorded in `/run/cloud-hypervisor/status` (`0644`, owned by root) with fields `start`,
  `result` (`aligned`, `unchanged`, or `failed`), `reason`, `remoteUser`, `kvm` (`available` or `unavailable`),
  `deviceGid`, `deviceMode`, and `group`.
- The `postStartCommand` `/usr/local/share/cloud-hypervisor/check.sh` runs as the remote user. When `/dev/kvm` is
  absent, it prints the installed version and `"runArgs": ["--device=/dev/kvm"]` guidance and exits `0`. When `/dev/kvm`
  is present, it waits up to 30 seconds for the current start's record (unless PID 1 is not root) and checks read/write
  access to `/dev/kvm` (via `sg` if the group was added after `check.sh` started). Run it again by hand at any time; it
  changes nothing.

The group is aligned at container start only; restart the container after changing host `/dev/kvm` permissions or GID.

## Accepted risks

- **Direct download verification:** Upstream publishes no checksum file, OpenPGP signature, or GitHub Artifact
  Attestation for `cloud-hypervisor` or `edk2` releases, and GitHub's `releases/latest` redirect is unsigned. This
  feature relies on HTTPS/TLS alone without querying the GitHub REST API for platform digests. Specify an explicit
  `version` when you need a pinned release tag.
- **Host `/dev/kvm` group alignment:** Passing `--device=/dev/kvm` exposes host KVM virtualization to the container.
  When the remote user is added to an existing container group sharing `/dev/kvm`'s numeric GID, the user also gains
  that group's in-container permissions. The aligned group name and GID are recorded in `/run/cloud-hypervisor/status`.

## Optional tools and container pitfalls

This feature intentionally does not install VM companion tools, extra firmware, or guest kernels. Install or configure
what your workload needs:

- **TAP networking and build-time `setcap`:** Setting `setcap cap_net_admin+ep /usr/local/bin/cloud-hypervisor` at image
  build time causes even `cloud-hypervisor --version` to fail with `Operation not permitted` (exit `126`) in containers
  started without `CAP_NET_ADMIN` in the bounding set. For TAP networking, add `"capAdd": ["NET_ADMIN"]` and
  `"runArgs": ["--device=/dev/kvm", "--device=/dev/net/tun"]` in `devcontainer.json`, install `iproute2` (Debian/Ubuntu)
  or `iproute` (Fedora) (plus `iptables`/`nftables` if NAT is needed), and create the TAP interface before launching the
  VM (or apply `setcap` only inside a container that carries `CAP_NET_ADMIN`).
- **`io_uring` under default Docker seccomp:** Docker's default seccomp profile blocks `io_uring`. Cloud Hypervisor logs
  `io_uring runtime probe failed for RAW, trying next backend` and falls back cleanly without crashing; it uses
  `io_uring` directly only when the container's seccomp profile permits it.
- **`virtiofsd`:** Install the `virtiofsd` package from your distribution. On Ubuntu 24.04 it installs at
  `/usr/libexec/virtiofsd` (not on `PATH`). Running as a non-root user with the default `--sandbox=namespace` fails
  without `newuidmap` (`uidmap` on Debian/Ubuntu, `shadow-utils` on Fedora); pass `--sandbox=none` when running as
  non-root, or run `--sandbox=namespace` as root, and boot the guest with `--memory shared=on` and `--fs`.
- **`qemu-img`:** Install `qemu-utils` (Debian/Ubuntu) or `qemu-img` (Fedora) to create or convert disk images. Cloud
  Hypervisor supports both `raw` disks with `direct=on` and native read-write `qcow2` disks.
- **`swtpm`:** Install `swtpm` from your distribution when guests require an emulated TPM 2.0 device.
- **`rust-hypervisor-firmware`:** Not bundled because upstream publishes no checksum and older releases lack platform
  digests. Download `hypervisor-fw` from
  [`cloud-hypervisor/rust-hypervisor-firmware`](https://github.com/cloud-hypervisor/rust-hypervisor-firmware/releases)
  yourself if you need PVH boot instead of EDK2 (`CLOUDHV.fd` / `CLOUDHV_EFI.fd`).
- **Prebuilt guest kernels:** Not bundled because kernels are large and workload-specific. Supply your own kernel with
  `--kernel` for direct kernel boot, or boot standard cloud images via
  `--firmware /usr/local/share/cloud-hypervisor/CLOUDHV.fd` (or `CLOUDHV_EFI.fd` on `arm64`).
- **Optional disk volumes:** Cloud Hypervisor is daemonless and takes disk and socket paths per invocation, so the
  feature declares no `mounts`. Add a named volume under `mounts` in `devcontainer.json` if you want guest disks to
  persist across container rebuilds.
- **`/dev/hugepages`:** Standard `--memory size=512M,shared=on` works with Docker's default 64 MB `/dev/shm` because
  Cloud Hypervisor uses `memfd_create`. For hugepage-backed guest memory, mount the host's `/dev/hugepages` in
  `devcontainer.json`.

## How this feature is tested

CI runners may not expose `/dev/kvm`, so CI covers installation, firmware toggling, version validation and failure
contracts, installing twice, `/dev/kvm` group alignment (against controlled device nodes), `check.sh` behavior, and
container metadata across all supported images and architectures. CI does **not** guarantee booting a real guest VM on
hardware KVM.

This feature was tested end-to-end with real hardware KVM once locally on 2026-12-25 (`amd64` Linux
`6.18.33.2-microsoft-standard-WSL2`, Docker `29.10.2-3`) in a non-privileged
`mcr.microsoft.com/devcontainers/base:ubuntu24.04` container built with defaults (`cloud-hypervisor v55.0`,
`_REMOTE_USER=vscode`) and started with only `--device=/dev/kvm` (no `--privileged`, no `--cap-add`, no `setcap`):

- `align_kvm_group.sh` aligned `vscode` to `kvm-host` (GID `991`), recorded `result=aligned`, `remoteUser=vscode`,
  `kvm=available`, `deviceGid=991`, `deviceMode=660`, and `group=kvm-host` in `/run/cloud-hypervisor/status`, and left
  host `/dev/kvm` unchanged (`crw-rw---- 1 root 991`).
- `check.sh` run as `vscode` exited `0` (`cloud-hypervisor v55.0; /dev/kvm is available and read/writable`).
- Booting [`cloud-hypervisor/linux`](https://github.com/cloud-hypervisor/linux/releases) `ch-release-v7.2.8-20261223`
  (`bzImage-x86_64`) with a minimal `alpine:3.21` `busybox-static` initramfs as non-root `vscode`
  (`--cpus boot=1 --memory size=256M --serial tty --console off
  --api-socket /tmp/ch.sock`) succeeded:
  `ch-remote --api-socket /tmp/ch.sock ping` returned `build_version: "v55.0"` (exit `0`), the guest printed
  `CH_E2E_BOOT_OK` and powered down cleanly, and `cloud-hypervisor` exited `0`.

Not tested locally: `arm64` hardware KVM, SELinux-enforcing hosts, or rootless Docker.

## OS support

See [test/cloud-hypervisor/compatibility.json](../../test/cloud-hypervisor/compatibility.json).


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/hoshiori-dev/devcontainer-features/blob/main/src/cloud-hypervisor/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
