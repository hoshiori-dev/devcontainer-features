# firecracker Specification

## Purpose

Installs Firecracker and its `jailer` (and optionally the bundled helper binaries) from upstream's checksum-verified
releases, adds minimal networking prerequisites, and prepares KVM access and persistent VM storage in a privileged dev
container so the remote user can run Firecracker microVMs inside the container.

Upstream sources:

- Project home and README: https://github.com/firecracker-microvm/firecracker
- Website: https://firecracker-microvm.github.io/
- Documentation: https://github.com/firecracker-microvm/firecracker/tree/main/docs
- Releases and changelog: https://github.com/firecracker-microvm/firecracker/releases
- Dev Container Features reference: https://containers.dev/implementors/features/

## ADDED Requirements

### Requirement: Option version

The feature SHALL accept the option `version` as declared here and install the release it selects, as stated in
"Firecracker release version selection".

| Field   | Value      |
| ------- | ---------- |
| Type    | `string`   |
| Default | `"latest"` |

#### Scenario: Omitted version

- **WHEN** the feature is installed without `version`, or with `version` set to `latest`
- **THEN** `firecracker --version` and `jailer --version` report the release that the latest-release link pointed to
  during the build

#### Scenario: Explicit version

- **WHEN** the feature is installed with `version` set to an existing release such as `1.19.0`
- **THEN** `firecracker --version` and `jailer --version` report `1.19.0`

#### Scenario: Leading v accepted

- **WHEN** the feature is installed with `version` set to `v1.19.0`
- **THEN** `firecracker --version` and `jailer --version` report `1.19.0`

#### Scenario: Version below minimum

- **WHEN** the feature is installed with `version` set to `1.4.1`
- **THEN** the install fails before downloading any archive, with a message naming `1.5.0` as the minimum

#### Scenario: Malformed version

- **WHEN** the feature is installed with `version` set to a value such as `1.19`, `main`, or `1.19.0-rc1`
- **THEN** the install fails before downloading any archive, with a message naming the accepted forms

#### Scenario: Permanent link to unusable tag

- **WHEN** the feature is installed with `version` set to `latest` and the latest-release link redirects to a tag that
  is not a release version at or above `1.5.0`, such as a pre-release tag
- **THEN** the install fails before downloading any archive, with a message naming the tag, and any previously installed
  binaries are left untouched

#### Scenario: Nonexistent release

- **WHEN** the feature is installed with `version` set to a well-formed version that has no release
- **THEN** the install fails with a message naming the version, and any previously installed binaries are left untouched

### Requirement: Option extraTools

The feature SHALL accept the option `extraTools` as declared here: `true` installs the additional non-debug executable
binaries bundled in the selected release archive alongside `firecracker` and `jailer`, and `false` installs only
`firecracker` and `jailer` and removes any extra tools recorded by an earlier install.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `false`   |

#### Scenario: Omitted extraTools

- **WHEN** the feature is installed without `extraTools`, or with `extraTools` set to `false`
- **THEN** `/usr/local/bin/firecracker` and `/usr/local/bin/jailer` are installed and no bundled helper tool is
  installed

#### Scenario: extraTools enabled

- **WHEN** the feature is installed with `extraTools` set to `true`
- **THEN** the additional non-debug executables bundled in that release (`cpu-template-helper`, `snapshot-editor`,
  `seccompiler-bin`, and `rebase-snap` when present in the archive) are installed in `/usr/local/bin/` without the
  `-v<version>-<arch>` suffix and are executable by every user

#### Scenario: extraTools disabled after earlier install

- **WHEN** the feature is installed with `extraTools` set to `true` and then installed again with `extraTools` set to
  `false`
- **THEN** the extra tools recorded by the first install are removed from `/usr/local/bin/`, while `firecracker` and
  `jailer` remain installed

### Requirement: Supported platforms

The feature SHALL support the images and architectures listed in `test/firecracker/compatibility.json`. Before
downloading or installing anything, it SHALL reject any unsupported architecture, missing or unsupported
`/etc/os-release` family, or missing family package manager, naming what is unsupported.

#### Scenario: Supported image

- **WHEN** the feature is installed on an image listed in `test/firecracker/compatibility.json`
- **THEN** the build succeeds, `firecracker` and `jailer` run, and the entrypoint and `postStartCommand` scripts exist
  and are executable

#### Scenario: Unsupported architecture

- **WHEN** the feature is installed on a machine whose architecture is neither `x86_64` nor `aarch64`
- **THEN** the install fails with a message naming the architecture, and nothing is downloaded or installed

#### Scenario: Unsupported distribution

- **WHEN** the feature is installed on an image whose `/etc/os-release` is missing or identifies none of the supported
  families
- **THEN** the install fails with a message naming the distribution (or saying `/etc/os-release` is missing), and
  nothing is downloaded or installed

#### Scenario: Supported family without its package manager

- **WHEN** the feature is installed on an image whose `/etc/os-release` matches a supported family but which lacks that
  family's package manager
- **THEN** the install fails with a message naming the distribution and the missing package manager, and nothing is
  downloaded or installed

### Requirement: Firecracker release version selection

For `version`, `latest` SHALL mean the release that https://github.com/firecracker-microvm/firecracker/releases/latest
redirects to at build time, read over HTTPS without following the redirect. Any other value SHALL be a release version
`MAJOR.MINOR.PATCH` of decimal numbers at or above `1.5.0`, with or without a leading `v`. The feature SHALL reject any
other value before downloading any archive, and SHALL fail before downloading any archive when `latest` resolves to a
tag of any other form.

#### Scenario: Unsupported version form

- **WHEN** `version` is malformed or below `1.5.0`, or `latest` resolves to a tag that is not a release version at or
  above `1.5.0`
- **THEN** the install fails before downloading any archive

### Requirement: Verified download from the GitHub release

The feature SHALL download
`https://github.com/firecracker-microvm/firecracker/releases/download/v<version>/firecracker-v<version>-<arch>.tgz` and
its `.sha256.txt` companion (`<version>` without leading `v`, `<arch>` in `x86_64`/`aarch64`) over HTTPS on every hop.
It SHALL install only when the checksum file holds one matching entry whose SHA-256 equals the archive's digest.

#### Scenario: Digest matches

- **WHEN** the archive's SHA-256 digest equals the single matching entry in `.tgz.sha256.txt`
- **THEN** the feature installs the selected binaries from that archive

#### Scenario: Digest mismatch

- **WHEN** the archive's SHA-256 digest differs from `.tgz.sha256.txt`
- **THEN** the install fails with a message saying verification failed, and previously installed binaries are left as
  they were before the install

#### Scenario: Missing or malformed checksum file

- **WHEN** `.tgz.sha256.txt` cannot be downloaded, is empty, or holds zero or more than one entry naming the archive
- **THEN** the install fails with a message saying verification failed, and previously installed binaries are left as
  they were before the install

### Requirement: Release metadata trust

The feature SHALL rely on TLS alone for `.tgz.sha256.txt` and for the `latest` redirect, because upstream publishes both
unsigned from GitHub releases. Checksum verification therefore proves integrity against the published release, not a
detached signature.

#### Scenario: Latest resolved via redirect

- **WHEN** `version` is `latest`
- **THEN** the feature reads the redirect of the latest-release link over HTTPS without following it

### Requirement: Installed binaries

The feature SHALL install `firecracker` and `jailer` to `/usr/local/bin/` with mode `0755`, stripping the
`-v<version>-<arch>` suffix and excluding `*.debug` files. When `extraTools` is `true`, it SHALL install every other
non-`.debug` executable from `release-v<version>-<arch>/` the same way and record those names in a root-owned file under
`/usr/local/share/firecracker/`. When `extraTools` is `false`, it SHALL remove any recorded extra tools and clear the
record.

#### Scenario: Debug symbols excluded

- **WHEN** the feature is installed with `extraTools` set to `false` or `true`
- **THEN** no `*.debug` file from the release archive is installed in `/usr/local/bin/`

#### Scenario: Binaries executable by every user

- **WHEN** the feature has been installed
- **THEN** `/usr/local/bin/firecracker` and `/usr/local/bin/jailer` are executable by the remote user and by root

### Requirement: Networking and build prerequisites

The feature SHALL install `iproute2` (`iproute` on Fedora) and `nftables` from the package repositories already
configured in the image, with package-manager signature verification active, and SHALL install `curl`,
`ca-certificates`, `tar`, and `gzip` only when missing. It SHALL NOT add any package repository or signing key.

#### Scenario: Networking tools present

- **WHEN** the feature has been installed on an image listed in `test/firecracker/compatibility.json`
- **THEN** `ip` (supporting `ip tuntap`) and `nft` run, and the image's repository and signing key configuration is
  unchanged

#### Scenario: Package verification fails

- **WHEN** the package manager rejects a package or repository signature during the install
- **THEN** the build fails and the feature does not retry with verification disabled

### Requirement: Privileged container

The feature SHALL declare the container privileged: Firecracker microVMs require `/dev/kvm` and `/dev/net/tun`, NAT
forwarding requires writable `/proc/sys/net/ipv4/ip_forward`, and a Dev Container Feature cannot request single devices
or sysctls. A privileged container can take over its host. The feature SHALL accept this risk, since running microVMs
inside the container is its purpose and the setting is visible in its metadata, and `NOTES.md` SHALL state it.

#### Scenario: Metadata of a built container

- **WHEN** a container is built with only this feature
- **THEN** it is privileged

### Requirement: Init process

The feature SHALL declare `init`, so that the container's first process collects ended background `firecracker` and
`jailer` processes. Without a reaping PID 1, a container command such as `sleep infinity` leaves ended processes as
zombies. `NOTES.md` SHALL state that the container requires an init process.

#### Scenario: Container command that collects nothing

- **WHEN** a container built with the feature keeps a command that does not collect ended processes
- **THEN** the container's first process is the init requested by the feature

### Requirement: Access for the remote user

Before changing the image, the feature SHALL fail with a message naming the remote user if `_REMOTE_USER` does not exist
in the image. It SHALL ensure a system group named `kvm` exists and add the remote user to `kvm` when that user is not
root. Direct read/write access to `/dev/kvm` inside a privileged container grants host-level virtualization impact; the
feature SHALL accept this risk for the remote user who develops in the container, and `NOTES.md` SHALL state it.

#### Scenario: Remote user missing

- **WHEN** the remote user named by `_REMOTE_USER` does not exist in the image
- **THEN** the build fails before installing packages or downloading anything, with a message naming the user

#### Scenario: Non-root remote user in kvm group

- **WHEN** the feature is installed with a non-root remote user
- **THEN** the `kvm` group exists and the remote user is a member of `kvm`

#### Scenario: Root remote user

- **WHEN** the feature is installed with `root` as the remote user
- **THEN** the build succeeds and no extra membership is required for `root`

### Requirement: Runtime directories and persistent volume

The feature SHALL declare exactly one mount: the named volume `firecracker-data-${devcontainerId}` at
`/var/lib/firecracker`. It SHALL pre-create `/srv/jailer` on the container filesystem (not a volume) so `jailer` can
canonicalize its default chroot base directory. Existing non-empty volumes SHALL keep their contents across stops,
rebuilds, and upgrades without recursive modification.

#### Scenario: Persistent volume mounted

- **WHEN** a container is built with only this feature
- **THEN** its single declared mount is the named volume `firecracker-data-${devcontainerId}` at `/var/lib/firecracker`

#### Scenario: Rebuild keeps VM data

- **WHEN** a file is written into `/var/lib/firecracker` and the dev container is rebuilt
- **THEN** the file is still present in `/var/lib/firecracker` after the rebuild

#### Scenario: Default jailer directory exists

- **WHEN** the container starts with this feature
- **THEN** `/srv/jailer` exists as a directory

### Requirement: Start preparation in the entrypoint

At every container start as root, `/usr/local/share/firecracker/start.sh` SHALL ignore option env vars, read settings
only from root-owned files under `/usr/local/share/firecracker/`, ensure `/srv/jailer` and `/var/lib/firecracker` exist
(root:`kvm`, `02775` on the directory only when root-owned), and set `/dev/kvm` to group `kvm`, mode `0660` when
present. It SHALL be safe to re-run, always exit zero, and do nothing when non-root.

#### Scenario: KVM device group aligned on start

- **WHEN** the container starts as root with `/dev/kvm` exposed under a different host GID
- **THEN** `/dev/kvm` inside the container belongs to the container's `kvm` group with mode `0660`, the outer host's
  `/dev/kvm` ownership is unchanged, and `/run/firecracker/status` reports `kvm=available`

#### Scenario: Host without KVM

- **WHEN** the container starts as root without `/dev/kvm`
- **THEN** `/run/firecracker/status` reports `result=started` and `kvm=absent`, and the container's command runs

#### Scenario: Environment does not change start behavior

- **WHEN** the container environment sets variables matching option names
- **THEN** the entrypoint ignores them and behaves as built

#### Scenario: Run again by hand

- **WHEN** root runs `/usr/local/share/firecracker/start.sh` in a running container while a microVM is active
- **THEN** the microVM keeps running and permissions remain aligned

### Requirement: Start record

When run as root, `start.sh` SHALL write `/run/firecracker/status` (world-readable, root-writable) recording the current
PID 1 start time, `result` (`started` or `failed`), `reason`, `kvm` (`available`, `absent`, or `unusable`), and `tun`
(`available` or `absent`).

#### Scenario: Record permissions

- **WHEN** the container starts as root
- **THEN** `/run/firecracker/status` is readable by the remote user and not writable by a non-root user

### Requirement: Start check

As `postStartCommand`, `/usr/local/share/firecracker/check.sh` SHALL run as the remote user, wait a bounded time for the
current PID 1 start's `/run/firecracker/status`, and verify `firecracker --version` and `jailer --version`. It SHALL
change nothing, exit zero with a summary when `/dev/kvm` is usable, exit zero with a warning when `/dev/kvm` is absent,
and exit non-zero otherwise.

#### Scenario: Check passes with usable KVM

- **WHEN** `/dev/kvm` exists, the entrypoint aligned permissions, and the remote user can read and write `/dev/kvm`
- **THEN** the start check prints the Firecracker version and KVM availability and exits zero

#### Scenario: Check warns without KVM

- **WHEN** `/dev/kvm` does not exist in the container and the start record reports `result=started`
- **THEN** the start check prints a warning stating Firecracker requires KVM and exits zero

#### Scenario: Check fails when KVM exists but is inaccessible

- **WHEN** `/dev/kvm` exists in the container but the remote user lacks read or write permission to it
- **THEN** the start check prints an actionable error naming `/dev/kvm` and exits non-zero

#### Scenario: Stale or missing start record

- **WHEN** `/run/firecracker/status` belongs to an earlier container start or is absent while PID 1 is not root
- **THEN** the start check fails with an actionable message and exits non-zero

### Requirement: Container metadata

The feature SHALL declare `privileged`, `init`, the single mount of Requirement: Runtime directories and persistent
volume, `entrypoint`, `postStartCommand`, and `installsAfter` naming exactly
`ghcr.io/devcontainers/features/common-utils`. It SHALL declare no `capAdd`, `securityOpt`, `containerEnv`, or
`dependsOn`.

#### Scenario: Metadata matches specification

- **WHEN** `src/firecracker/devcontainer-feature.json` is inspected
- **THEN** it declares `privileged`, `init`, one mount, `entrypoint`, `postStartCommand`, and `installsAfter` naming
  only `ghcr.io/devcontainers/features/common-utils`, and none of `capAdd`, `securityOpt`, `containerEnv`, or
  `dependsOn`

### Requirement: Installing twice

Installing twice SHALL succeed. When installed `firecracker` and `jailer` already match the requested version and
`extraTools` state, the second install SHALL skip downloading and converge group membership, directories, and scripts.
Otherwise, the later options SHALL win (removing extra tools when `extraTools` becomes `false`). A failed second install
SHALL leave earlier binaries intact, and earlier remote users stay in `kvm`.

#### Scenario: Same options twice

- **WHEN** the feature is installed twice with the same options
- **THEN** both installs succeed, the second skips downloading, and the binaries, group membership, and scripts match
  one install

#### Scenario: Different options the second time

- **WHEN** the feature is installed with one version and `extraTools` set to `true`, and then with another version and
  `extraTools` set to `false`
- **THEN** both installs succeed, `firecracker` and `jailer` report the second version, and the previously recorded
  extra tools are removed

#### Scenario: Failed second install

- **WHEN** a second install fails during download or checksum verification
- **THEN** the binaries installed by the first install remain intact and runnable

### Requirement: Leave no build residue

The feature SHALL clean `apt-get` lists on Debian and Ubuntu and `dnf` caches on Fedora after installing packages, and
SHALL remove its temporary download and extraction directory on every exit (success or failure).

#### Scenario: No build residue left

- **WHEN** an install finishes, successfully or not
- **THEN** no temporary download directory remains and package-manager caches are empty

### Requirement: Documented limits and persistence

`NOTES.md` SHALL document: the privileged container and `kvm` group risk; that Firecracker requires KVM with no software
fallback and how `/run/firecracker/status` reports it; that `jailer --cgroup` fails under cgroup v2 without systemd;
that stopping the container ends running microVMs immediately; that `init` cannot be turned off; that
`/var/lib/firecracker` persists while `/srv/jailer` does not; and the `nftables` `FORWARD` `policy drop` caveat with
Docker-in-Docker.

#### Scenario: Notes document limits and persistence

- **WHEN** a developer reads `src/firecracker/NOTES.md`
- **THEN** each statement listed in this requirement is present
