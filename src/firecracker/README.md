
# Firecracker (firecracker)

Installs Firecracker and jailer (and optionally bundled helper tools) from checksum-verified GitHub releases, adds minimal networking prerequisites, and prepares KVM access and persistent VM storage in a privileged dev container.

## Example Usage

```json
"features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/firecracker:1": {}
}
```

## Options

| Options Id | Description | Type | Default Value |
|-----|-----|-----|-----|
| version | Firecracker release to install (latest, or a release version such as 1.19.0 at or above 1.5.0, with or without a leading v). | string | latest |
| extraTools | Install the other non-debug executable binaries bundled in the release archive (such as cpu-template-helper, snapshot-editor, seccompiler-bin, and rebase-snap when present). | boolean | false |

## What it does

Installs `firecracker` and `jailer` (and, when `extraTools` is `true`, the other non-debug executables bundled in the
same release archive) from official GitHub releases, verified against the release's `.tgz.sha256.txt` file. It also
installs minimal networking prerequisites (`iproute2` / `iproute` and `nftables`), ensures a `kvm` system group exists
with the remote user as a member, creates `/srv/jailer`, and declares a persistent named volume at
`/var/lib/firecracker`.

The full behavior is specified in [openspec/specs/firecracker/spec.md](../../openspec/specs/firecracker/spec.md).

```sh
firecracker --version
jailer --version
```

## Security

- **The container is privileged.** Firecracker microVMs require `/dev/kvm` and `/dev/net/tun`, NAT forwarding requires
  writable `/proc/sys/net/ipv4/ip_forward`, and a Dev Container Feature cannot request single devices or sysctls. A
  privileged container can take over its host.
- **Membership in the `kvm` group grants host-level virtualization impact inside a privileged container.** The feature
  adds the non-root remote user to `kvm` and aligns `/dev/kvm` inside the container to group `kvm` with mode `0660` at
  every start (without changing the outer host's `/dev/kvm` ownership).

Use this feature only for dev containers whose users you would trust with root on the host.

## What happens at every start

- The container runs with an init process as PID 1 (the feature sets `init`), which collects ended background
  `firecracker` and `jailer` processes so they do not become zombies under commands such as `sleep infinity`.
- The entrypoint `/usr/local/share/firecracker/start.sh` runs as root, ignores option environment variables, ensures
  `/srv/jailer` and `/var/lib/firecracker` exist (setting `root:kvm` and `02775` on `/var/lib/firecracker` only when
  owned by root, without modifying files inside), aligns `/dev/kvm` to group `kvm` (`0660`) when present, and writes the
  outcome atomically to `/run/firecracker/status`. It always exits zero and is safe to re-run with
  `sudo /usr/local/share/firecracker/start.sh`.
- The `postStartCommand` `/usr/local/share/firecracker/check.sh` runs read-only as the remote user, checks
  `/run/firecracker/status` for the current PID 1 start time, verifies `firecracker --version` and `jailer --version`,
  prints a summary when `/dev/kvm` is usable, warns and exits zero when `/dev/kvm` is absent, and exits non-zero if
  startup failed or `/dev/kvm` exists without read/write access.

## KVM requirement

Firecracker requires hardware virtualization via KVM (`/dev/kvm`) and has **no software emulation fallback**. When the
host does not expose `/dev/kvm`, the container still starts cleanly and `check.sh` prints a warning and exits zero, but
microVMs cannot boot.

Inspect the `kvm=` line of `/run/firecracker/status`:

- `kvm=available`: `/dev/kvm` is present and accessible to the container's `kvm` group.
- `kvm=absent`: `/dev/kvm` is not exposed by the host.
- `kvm=unusable`: `/dev/kvm` exists, but permissions or group alignment failed.

## What persists

One named volume per dev container survives rebuilds:

| Volume                               | Mounted at             | Holds                                      |
| ------------------------------------ | ---------------------- | ------------------------------------------ |
| `firecracker-data-${devcontainerId}` | `/var/lib/firecracker` | User-managed kernels, rootfs images, state |

- `/var/lib/firecracker` persists across container stops, rebuilds, and upgrades; existing contents are never modified
  recursively.
- `/srv/jailer` is a plain directory on the container filesystem and **does not persist** across rebuilds.

## Limits

- **`jailer --cgroup` fails under cgroup v2 without systemd.** Container processes sit in the root cgroup, so `jailer`
  refuses to enable controllers in `/sys/fs/cgroup/cgroup.subtree_control`. Run `jailer` without `--cgroup` (`--netns`
  and `--new-pid-ns` continue to work).
- **Stopping the container ends running microVMs immediately**, as a power cut would; a feature has no stop hook.
- **`init` cannot be turned off from `devcontainer.json`**: a dev container tool turns it on whenever any feature asks
  for it. An image whose own command must be PID 1, such as systemd, does not work with this feature.
- **`nftables` `FORWARD` `policy drop` with Docker-in-Docker:** Upstream's example `nftables` ruleset sets `policy drop`
  on the `FORWARD` chain, which can block forwarded traffic for Docker-in-Docker containers running in the same dev
  container. Allow Docker bridge traffic explicitly if you combine the two.

## OS support

See [test/firecracker/compatibility.json](../../test/firecracker/compatibility.json).


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/hoshiori-dev/devcontainer-features/blob/main/src/firecracker/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
