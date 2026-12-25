# cloud-hypervisor Specification

## Purpose

Installs the Cloud Hypervisor virtual machine monitor (`cloud-hypervisor`), its remote control client (`ch-remote`), and
optionally the prebuilt EDK2 UEFI firmware for the container's architecture, and aligns `/dev/kvm` group access for the
remote user at every container start without requesting elevated container privileges.

Upstream sources:

- Project home: https://www.cloudhypervisor.org/
- Documentation: https://www.cloudhypervisor.org/docs/prologue/introduction/
- Source and README: https://github.com/cloud-hypervisor/cloud-hypervisor
- EDK2 fork: https://github.com/cloud-hypervisor/edk2
- Dev Container Features reference: https://containers.dev/implementors/features/

## Requirements

### Requirement: cloud-hypervisor and ch-remote on PATH for every user

The feature SHALL install `cloud-hypervisor` at `/usr/local/bin/cloud-hypervisor` and `ch-remote` at
`/usr/local/bin/ch-remote` as root-owned regular files with mode `0755` and no Linux file capabilities (`setcap`), so
both resolve on `PATH` for the remote user and root, including without `CAP_NET_ADMIN` or `/dev/kvm`.

#### Scenario: Default install

- **WHEN** the feature is installed with default options on an image listed in
  `test/cloud-hypervisor/compatibility.json`
- **THEN** `command -v cloud-hypervisor` resolves to `/usr/local/bin/cloud-hypervisor` and `command -v ch-remote`
  resolves to `/usr/local/bin/ch-remote` for the remote user
- **AND** both binaries are root-owned regular files with mode `0755` and carry no file capabilities
- **AND** `cloud-hypervisor --version` and `ch-remote --version` exit 0 in a container without `/dev/kvm` or
  `CAP_NET_ADMIN`

### Requirement: Option version

The feature SHALL accept the option `version` as declared here and install the Cloud Hypervisor release it selects.

| Field   | Value      |
| ------- | ---------- |
| Type    | `string`   |
| Default | `"latest"` |

#### Scenario: Omitted version

- **WHEN** the feature is installed without `version`, or with `version` set to `latest`
- **THEN** `cloud-hypervisor --version` and `ch-remote --version` report the release that GitHub's latest-release
  redirect reported during the build

#### Scenario: Explicit version

- **WHEN** the feature is installed with `version` set to a published release such as `54.2`
- **THEN** `cloud-hypervisor --version` prints `cloud-hypervisor v54.2` and `ch-remote --version` prints
  `ch-remote v54.2`

#### Scenario: Leading v accepted

- **WHEN** the feature is installed with `version` set to `v54.2`
- **THEN** `cloud-hypervisor --version` prints `cloud-hypervisor v54.2` and `ch-remote --version` prints
  `ch-remote v54.2`

#### Scenario: Version below the minimum

- **WHEN** the feature is installed with `version` set to a release below `40.0`, such as `39.0`
- **THEN** the install fails before downloading anything, with a message naming `40.0` as the minimum

#### Scenario: Malformed version

- **WHEN** the feature is installed with `version` set to a value such as `55`, `55.0.1`, `main`, or `55.0-rc1`
- **THEN** the install fails before downloading anything, with a message naming the accepted forms

#### Scenario: Release that does not exist

- **WHEN** the feature is installed with `version` set to a well-formed version that has no release
- **THEN** the install fails with a message naming the version, and no binary is installed

### Requirement: Option firmware

The feature SHALL accept the option `firmware` as declared here: `true` installs the architecture's prebuilt EDK2 UEFI
firmware (`CLOUDHV.fd` on `amd64`, `CLOUDHV_EFI.fd` on `arm64`) at `/usr/local/share/cloud-hypervisor/`, mode `0644`
owned by root; `false` skips or removes this feature's copy.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `true`    |

#### Scenario: Omitted firmware

- **WHEN** the feature is installed without `firmware`
- **THEN** `/usr/local/share/cloud-hypervisor/CLOUDHV.fd` (on `amd64`) or
  `/usr/local/share/cloud-hypervisor/CLOUDHV_EFI.fd` (on `arm64`) exists as a non-empty root-owned regular file with
  mode `0644`

#### Scenario: Firmware disabled

- **WHEN** the feature is installed with `firmware` set to `false`
- **THEN** neither `/usr/local/share/cloud-hypervisor/CLOUDHV.fd` nor `/usr/local/share/cloud-hypervisor/CLOUDHV_EFI.fd`
  exists

### Requirement: Cloud Hypervisor release version selection

The feature SHALL resolve `latest` via an HTTPS `HEAD` request to
`https://github.com/cloud-hypervisor/cloud-hypervisor/releases/latest` without following redirects, requiring a
`location` ending in `/releases/tag/v<MAJOR>.<MINOR>` (decimal, no leading zeros, `>= 40.0`). Explicit values SHALL
accept only `MAJOR.MINOR` with at most one leading `v` (`>= 40.0`).

#### Scenario: Resolving latest

- **WHEN** the feature is installed with `version` set to `latest`
- **THEN** it reads the redirect target over HTTPS without following the redirect and installs the release that tag
  names

#### Scenario: Unusable latest redirect

- **WHEN** the `releases/latest` response carries no redirect, redirects to a non-HTTPS URL, or names a tag that is not
  `vMAJOR.MINOR` at or above `40.0`
- **THEN** the install fails before downloading any binary, with a message naming what was received

### Requirement: Cloud Hypervisor release assets

The feature SHALL download static assets from
`https://github.com/cloud-hypervisor/cloud-hypervisor/releases/download/v<version>/` over HTTPS on every hop:
`cloud-hypervisor-static` and `ch-remote-static` on `amd64`, or the `-aarch64` variants on `arm64`.

#### Scenario: Non-HTTPS redirect rejected

- **WHEN** a download URL redirects to a non-HTTPS URL
- **THEN** the install fails without following the redirect, and existing binaries are left unchanged

### Requirement: Binary version verification before replacement

Before moving either staged binary into `/usr/local/bin/`, the feature SHALL execute each staged binary with `--version`
and confirm its first output line equals `<tool> v<version>` or `<tool> v<version>.0`.

#### Scenario: Version output mismatch

- **WHEN** a downloaded binary fails to execute or its first output line is neither `<tool> v<version>` nor
  `<tool> v<version>.0`
- **THEN** the install fails before replacing any existing binary under `/usr/local/bin/`

### Requirement: EDK2 UEFI firmware release assets

When `firmware` is `true`, the feature SHALL resolve the latest tag via HTTPS `HEAD` to
`https://github.com/cloud-hypervisor/edk2/releases/latest` without following redirects, requiring `ch-<hex>`, and
download `CLOUDHV.fd` (`amd64`) or `CLOUDHV_EFI.fd` (`arm64`) from
`https://github.com/cloud-hypervisor/edk2/releases/download/<tag>/` over HTTPS on every hop.

#### Scenario: Unusable firmware redirect

- **WHEN** `firmware` is `true` and the EDK2 `releases/latest` response carries no redirect, redirects to a non-HTTPS
  URL, or names a tag that does not match `ch-<hex>`
- **THEN** the install fails and leaves any previously installed firmware file unchanged

#### Scenario: Empty firmware download

- **WHEN** `firmware` is `true` and the downloaded firmware file is empty
- **THEN** the install fails and leaves any previously installed firmware file unchanged

### Requirement: Direct download verification boundary

Upstream publishes no checksum file, signature, or attestation for `cloud-hypervisor` or `edk2` releases, and GitHub
`releases/latest` redirects are unsigned. The feature SHALL rely on HTTPS/TLS alone without querying GitHub's REST API
for platform digests. This risk is accepted because upstream provides no stronger independent verification.

#### Scenario: Release installed over HTTPS without upstream checksums

- **WHEN** the feature installs `cloud-hypervisor`, `ch-remote`, or the EDK2 firmware from GitHub Releases
- **THEN** every request enforces HTTPS on the initial hop and all redirects, and no GitHub REST API call is made

### Requirement: Prerequisites from configured repositories

The feature SHALL install `curl` and `ca-certificates` only when missing, from the image's configured repositories
(`apt-get` or `dnf`) with signature verification enabled. It SHALL add no repository or signing key, invoke no package
manager when both are present, and install no VM companion packages (`virtiofsd`, `qemu-img`, `swtpm`, `iproute2`,
`iptables`, `nftables`, `acl`).

#### Scenario: Minimal image missing prerequisites

- **WHEN** the feature is installed on an image that lacks `curl` or CA certificates
- **THEN** the missing prerequisite packages are installed from the image's configured repositories and the install
  succeeds

#### Scenario: Prerequisites already present

- **WHEN** the feature is installed on an image that already has `curl` and CA certificates
- **THEN** no package manager is invoked

#### Scenario: No companion packages installed

- **WHEN** the feature has been installed with default options on an image that lacks `virtiofsd`, `qemu-img`, and
  `swtpm`
- **THEN** none of those packages is installed

### Requirement: Supported platforms

The feature SHALL support the images and architectures in `test/cloud-hypervisor/compatibility.json`. Before changing
anything, it SHALL fail naming what is unsupported when architecture is not `amd64`/`arm64`, `/etc/os-release` is
missing or not Debian/Ubuntu/Fedora, its package manager (`apt-get` or `dnf`) is missing, or `_REMOTE_USER` does not
exist.

#### Scenario: Unsupported architecture

- **WHEN** the feature is installed on a machine whose architecture is neither `amd64` nor `arm64`
- **THEN** the install fails before changing anything, with a message naming the detected architecture

#### Scenario: Unsupported distribution

- **WHEN** the feature is installed on an image whose `/etc/os-release` is missing or does not identify Debian, Ubuntu,
  or Fedora
- **THEN** the install fails before changing anything, with a message naming the detected distribution or missing file

#### Scenario: Missing remote user

- **WHEN** the remote user named by `_REMOTE_USER` does not exist in the image
- **THEN** the install fails before changing anything, with a message naming that user

### Requirement: KVM device group alignment at every start

At every start, `/usr/local/share/cloud-hypervisor/align_kvm_group.sh` SHALL run as root, read only root-owned
`/usr/local/share/cloud-hypervisor/settings`, and inspect `/dev/kvm`. When `/dev/kvm` is a character device with group
read/write, not world read/write, and non-zero GID, it SHALL add the non-root remote user to a group holding that GID
(creating or renumbering `kvm-host` if none does). It SHALL never alter `/dev/kvm` or any other group and always exit 0.

#### Scenario: Unused GID on /dev/kvm

- **WHEN** `/dev/kvm` is a group-read/write character device with a non-zero GID belonging to no group of the container
- **THEN** after the start the group `kvm-host` has that GID and the remote user is a member

#### Scenario: Existing group matches /dev/kvm GID

- **WHEN** `/dev/kvm` has a non-zero GID that already belongs to a container group
- **THEN** the remote user is added to that group and no group is created or renumbered

#### Scenario: Host GID changed between starts

- **WHEN** a container that previously created `kvm-host` starts again with `/dev/kvm` having a different unused GID
- **THEN** `kvm-host` has the new GID and the remote user is a member

#### Scenario: /dev/kvm absent or left alone

- **WHEN** `/dev/kvm` does not exist, is world-read/writable, belongs to GID `0`, or lacks group read/write permission
- **THEN** no group is created or changed and the start record states why

#### Scenario: Root remote user or non-root entrypoint

- **WHEN** the recorded remote user is root, or the entrypoint itself does not run as root
- **THEN** no group is created or changed and the container command runs

#### Scenario: Environment does not change start settings

- **WHEN** the container environment sets a variable such as `REMOTE_USER` or `_REMOTE_USER`
- **THEN** the entrypoint still uses the remote user recorded at build time in
  `/usr/local/share/cloud-hypervisor/settings`

### Requirement: Membership in an existing group is accepted

Adding the remote user to a container group sharing `/dev/kvm`'s numeric GID also grants that group's in-container
permissions. The feature SHALL accept this risk because the developer explicitly exposed `/dev/kvm` to run virtual
machines, and SHALL record the group name and GID in `/run/cloud-hypervisor/status`.

#### Scenario: Start record names aligned group

- **WHEN** the remote user is added to an existing container group matching `/dev/kvm`'s GID
- **THEN** the start record names that group and its GID

### Requirement: Start record

Each start whose entrypoint runs as root SHALL atomically write `/run/cloud-hypervisor/status` (mode `0644`, owned by
root) recording the PID-1 start time, result (`aligned`, `unchanged`, or `failed`), reason, `remoteUser`, `kvm`
(`available` or `unavailable`), device GID/mode when present, and aligned group. Non-root entrypoints write no record.

#### Scenario: Remote user reads the record

- **WHEN** the remote user reads `/run/cloud-hypervisor/status`
- **THEN** it names the PID-1 start time, result, reason, KVM availability, and group state, and writing to it is denied

### Requirement: Start check

As `postStartCommand`, `/usr/local/share/cloud-hypervisor/check.sh` SHALL run as the remote user, wait a bounded time
for the current start's record (unless PID 1 is not root), and change nothing. Absent `/dev/kvm`, it SHALL print the
version and `--device=/dev/kvm` guidance and exit 0. Present `/dev/kvm`, it SHALL verify read/write open access (via
`sg` if needed), printing a summary and exiting 0, or printing the reason and record and exiting non-zero.

#### Scenario: No /dev/kvm device

- **WHEN** the container starts without `/dev/kvm`
- **THEN** the start check prints the installed version and notes `"runArgs": ["--device=/dev/kvm"]`, and exits zero

#### Scenario: Usable /dev/kvm device

- **WHEN** the container starts with `/dev/kvm` accessible to the remote user
- **THEN** the start check prints a one-line summary naming the `cloud-hypervisor` version and KVM availability, and
  exits zero

#### Scenario: Unusable /dev/kvm device

- **WHEN** `/dev/kvm` exists in the container but the remote user cannot open it for reading and writing
- **THEN** the start check prints the failure reason and the start record, and exits non-zero

#### Scenario: Run by hand

- **WHEN** the developer runs `/usr/local/share/cloud-hypervisor/check.sh` again from a shell
- **THEN** it reports the same verdict and changes no group, file, or start record

### Requirement: Container metadata

The feature SHALL declare `entrypoint`, `postStartCommand`, and `installsAfter` naming
`ghcr.io/devcontainers/features/common-utils`. It SHALL NOT declare `privileged`, `capAdd`, `securityOpt`, `mounts`,
`init`, `containerEnv`, `dependsOn`, or `customizations`.

#### Scenario: Metadata of a built container

- **WHEN** a container is built with only this feature
- **THEN** it is not privileged, has no added capability, no security option override, no feature-declared mount, and no
  feature-declared container environment variable

### Requirement: Installing twice

A second install SHALL succeed and let later options win: matching `version` skips binary re-downloads, different
`version` replaces both atomically (preserving prior binaries on failure), `firmware: false` removes the firmware file,
`firmware: true` installs it, and the later remote user is recorded in `settings`.

#### Scenario: Same options twice

- **WHEN** the feature is installed twice with the same options
- **THEN** the second install succeeds without re-downloading `cloud-hypervisor` or `ch-remote` and leaves the binaries
  and firmware unchanged

#### Scenario: Different options the second time

- **WHEN** the feature is installed with an older explicit `version` and `firmware` `true`, and then with default
  options (`latest`, `firmware` `true`) or with `firmware` `false`
- **THEN** the second install replaces the binaries with the newer version or removes the firmware file accordingly, and
  leaves no duplicate files

#### Scenario: Failed second install preserves existing binaries

- **WHEN** a second install with a different `version` fails during download or verification
- **THEN** the previously installed `/usr/local/bin/cloud-hypervisor` and `/usr/local/bin/ch-remote` continue to report
  the first version

### Requirement: Non-regular target paths rejected

If `/usr/local/bin/cloud-hypervisor`, `/usr/local/bin/ch-remote`, or the architecture's firmware target path exists as a
non-regular file (such as a directory), the install SHALL fail before downloading anything, naming that path and leaving
it untouched.

#### Scenario: Non-regular target path

- **WHEN** a target path such as `/usr/local/bin/cloud-hypervisor`, `/usr/local/bin/ch-remote`, or the firmware path
  exists as a directory
- **THEN** the install fails before downloading anything, naming that path, and leaves it untouched

### Requirement: Leave no build residue

The feature SHALL clean any package-manager index or downloaded package that its own install fetched, and SHALL leave no
temporary directory or staged file after an install, whether it succeeds or fails.

#### Scenario: Clean image after install

- **WHEN** an install finishes, successfully or not
- **THEN** no temporary directory or staged file of the install remains, and apt or dnf caches fetched by the install
  are cleaned

### Requirement: Documented usage and optional capabilities

`NOTES.md` SHALL document `/run/cloud-hypervisor/status`, adding `"runArgs": ["--device=/dev/kvm"]` (and why no `mounts`
or `privileged` are declared), hardware KVM requirement with no software fallback, accepted `/dev/kvm` and
group-alignment risks, libvirt decoupling, and CI test boundaries.

#### Scenario: Notes cover core guidance

- **WHEN** a developer reads `src/cloud-hypervisor/NOTES.md`
- **THEN** each item listed in this requirement is present

### Requirement: Documented optional tools and pitfalls

`NOTES.md` SHALL document user-managed setup for TAP networking (including why build-time `setcap` breaks unprivileged
containers), `io_uring` under default Docker seccomp, `virtiofsd` (`/usr/libexec/virtiofsd` path on Ubuntu and
`--sandbox=none`), `qemu-img`, `swtpm`, `rust-hypervisor-firmware`, prebuilt guest kernels, optional disk volumes, and
`/dev/hugepages`.

#### Scenario: Notes cover optional setup

- **WHEN** a developer reads `src/cloud-hypervisor/NOTES.md`
- **THEN** each optional tool and container pitfall listed in this requirement is present
