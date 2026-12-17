# k3d Specification

## Purpose

Installs the `k3d` CLI from its checksum-verified upstream GitHub releases along with shell completions and a
`k3d-reset` helper command, and manages a clean, isolated local k3s-in-Docker development cluster with an isolated
kubeconfig when a Docker Engine is available.

Upstream sources:

- Project home and source: https://github.com/k3d-io/k3d
- Documentation: https://k3d.io/stable/
- Config file reference: https://k3d.io/stable/usage/configfile/
- Releases and changelog: https://github.com/k3d-io/k3d/releases
- k3s documentation: https://docs.k3s.io/
- Dev Container Features reference: https://containers.dev/implementors/features/

## ADDED Requirements

### Requirement: Option version

The feature SHALL accept `version` to select the `k3d` CLI release installed.

| Field   | Value      |
| ------- | ---------- |
| Type    | `string`   |
| Default | `"latest"` |

#### Scenario: Omitted version

- **WHEN** the feature is installed without `version` or with `version` set to `latest`
- **THEN** `k3d --version` reports the release that the latest-release link pointed to during the build

#### Scenario: Explicit version

- **WHEN** the feature is installed with `version` set to an existing release such as `5.8.3`
- **THEN** `k3d --version` reports `k3d version v5.8.3`

#### Scenario: Leading v accepted

- **WHEN** the feature is installed with `version` set to `v5.8.3`
- **THEN** `k3d --version` reports `k3d version v5.8.3`

#### Scenario: Invalid version

- **WHEN** `version` is empty, malformed, a pre-release such as `5.9.0-rc.0`, or below `5.5.0`
- **THEN** the install fails before downloading anything, with a message naming the accepted forms or minimum version

### Requirement: Option clusterMode

The feature SHALL accept `clusterMode` to control whether the container start hook creates or starts a k3d cluster.

| Field   | Value                 |
| ------- | --------------------- |
| Type    | `string`              |
| Default | `"auto"`              |
| Enum    | `["auto","on","off"]` |

#### Scenario: Omitted clusterMode

- **WHEN** the feature is installed without `clusterMode`
- **THEN** the start hook manages a cluster when Docker is configured and exits 0 with setup guidance when Docker is
  absent

#### Scenario: Explicit clusterMode enabled

- **WHEN** the feature is installed with `clusterMode` set to `on`
- **THEN** the start hook requires a reachable Docker Engine and fails non-zero if Docker is absent or unreachable

#### Scenario: Explicit clusterMode disabled

- **WHEN** the feature is installed with `clusterMode` set to `off`
- **THEN** the start hook exits 0 without checking Docker or creating or starting a cluster

#### Scenario: Invalid clusterMode

- **WHEN** the feature is installed with `clusterMode` set to any value outside `auto`, `on`, and `off`
- **THEN** the install fails before downloading anything, with a message naming the accepted values

### Requirement: Option clusterName

The feature SHALL accept `clusterName` to name the managed k3d cluster, or derive a mode-appropriate default when empty.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted clusterName

- **WHEN** the feature is installed without `clusterName` or with `clusterName` set to `""`
- **THEN** the start hook uses `dev` under Docker-in-Docker and `dev-<8-char-id>` (from the persistent volume ID) under
  Docker-outside-of-Docker

#### Scenario: Explicit clusterName

- **WHEN** the feature is installed with `clusterName` set to a valid lowercase DNS label up to 32 characters
- **THEN** the start hook and `k3d-reset` manage the cluster with that exact name

#### Scenario: Invalid clusterName

- **WHEN** `clusterName` is non-empty and violates lowercase DNS-1123 label rules or exceeds 32 characters
- **THEN** the install fails before downloading anything, with a message naming `clusterName` and the naming rules

### Requirement: Option k3sImage

The feature SHALL accept `k3sImage` to override the node container image passed to `k3d cluster create`.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted k3sImage

- **WHEN** the feature is installed without `k3sImage` or with `k3sImage` set to `""`
- **THEN** cluster creation uses the default k3s image built into the installed `k3d` release

#### Scenario: Explicit k3sImage

- **WHEN** `k3sImage` holds a valid OCI image reference
- **THEN** cluster creation passes `--image <k3sImage>` to `k3d cluster create`

#### Scenario: Invalid k3sImage

- **WHEN** `k3sImage` contains whitespace, control characters, or invalid reference characters
- **THEN** the install fails before downloading anything, with a message naming `k3sImage`

### Requirement: Option servers

The feature SHALL accept `servers` to set the number of k3s server (control-plane) nodes when creating a cluster.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `"1"`    |

#### Scenario: Omitted servers

- **WHEN** the feature is installed without `servers`
- **THEN** cluster creation passes `--servers 1`

#### Scenario: Multiple servers

- **WHEN** `servers` is set to a positive integer such as `"3"`
- **THEN** cluster creation passes `--servers 3`

#### Scenario: Invalid servers

- **WHEN** `servers` is empty, `"0"`, negative, or not a decimal integer
- **THEN** the install fails before downloading anything, with a message naming `servers`

### Requirement: Option agents

The feature SHALL accept `agents` to set the number of k3s agent (worker) nodes when creating a cluster.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `"0"`    |

#### Scenario: Omitted agents

- **WHEN** the feature is installed without `agents`
- **THEN** cluster creation passes `--agents 0`

#### Scenario: Multiple agents

- **WHEN** `agents` is set to a non-negative integer such as `"2"`
- **THEN** cluster creation passes `--agents 2`

#### Scenario: Invalid agents

- **WHEN** `agents` is empty, negative, or not a decimal integer
- **THEN** the install fails before downloading anything, with a message naming `agents`

### Requirement: Option disableComponents

The feature SHALL accept `disableComponents` as a comma-separated list of packaged k3s components to disable on server
nodes.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted disableComponents

- **WHEN** the feature is installed without `disableComponents` or with `""`
- **THEN** no `--disable` k3s argument is added when creating the cluster

#### Scenario: Explicit disableComponents

- **WHEN** `disableComponents` lists valid components such as `"traefik,servicelb"`
- **THEN** cluster creation passes `--k3s-arg "--disable=<component>@server:*"` for each listed component

#### Scenario: Invalid disableComponents

- **WHEN** `disableComponents` contains empty items, whitespace, duplicates, or names outside the supported k3s disable
  allowlist
- **THEN** the install fails before downloading anything, with a message naming the invalid entry and allowed values

### Requirement: Option ports

The feature SHALL accept `ports` as a comma-separated list of k3d port mappings passed to `k3d cluster create`.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted ports

- **WHEN** the feature is installed without `ports` or with `""`
- **THEN** no extra `--port` flag is passed when creating the cluster

#### Scenario: Explicit ports

- **WHEN** `ports` specifies comma-separated mappings such as `"8080:80@loadbalancer,8443:443@loadbalancer"`
- **THEN** cluster creation passes one `--port <spec>` argument per entry

#### Scenario: Invalid ports

- **WHEN** `ports` contains empty items, whitespace, or characters outside valid k3d port mapping syntax
- **THEN** the install fails before downloading anything, with a message naming `ports`

### Requirement: Option localRegistry

The feature SHALL accept `localRegistry` to create and attach a k3d-managed local OCI registry when creating the
cluster.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `false`   |

#### Scenario: Omitted localRegistry

- **WHEN** the feature is installed without `localRegistry` or with `localRegistry` set to `false`
- **THEN** no k3d-managed registry is created by the feature

#### Scenario: Enabled localRegistry

- **WHEN** `localRegistry` is `true`
- **THEN** cluster creation passes `--registry-create <cluster>-registry` so the cluster can pull from
  `k3d-<cluster>-registry`

#### Scenario: Invalid localRegistry

- **WHEN** `localRegistry` is neither `true` nor `false`
- **THEN** the install fails before downloading anything, with a message naming `localRegistry`

### Requirement: Option doodNetworking

The feature SHALL accept `doodNetworking` to control how the container connects to the cluster in
Docker-outside-of-Docker mode.

| Field   | Value                               |
| ------- | ----------------------------------- |
| Type    | `string`                            |
| Default | `"auto"`                            |
| Enum    | `["auto","network","host-gateway"]` |

#### Scenario: Omitted doodNetworking

- **WHEN** the feature is installed without `doodNetworking`
- **THEN** DooD networking uses Docker network integration (reusing a user-defined container network or connecting to
  the cluster network)

#### Scenario: Explicit doodNetworking network

- **WHEN** `doodNetworking` is set to `network`
- **THEN** DooD networking enforces Docker network integration and fails if the container cannot join or resolve the
  cluster endpoint over Docker networking

#### Scenario: Explicit doodNetworking host gateway

- **WHEN** `doodNetworking` is set to `host-gateway`
- **THEN** DooD networking leaves container networking and `/etc/resolv.conf` untouched, injects `host.docker.internal`
  as a k3s TLS SAN, and points kubeconfig at `https://host.docker.internal:<hostPort>`

#### Scenario: Invalid doodNetworking

- **WHEN** `doodNetworking` is set to any value outside `auto`, `network`, and `host-gateway`
- **THEN** the install fails before downloading anything, with a message naming the accepted values

### Requirement: k3d on PATH for every user

The feature SHALL install the `k3d` executable at `/usr/local/bin/k3d` with mode `0755`, executable by every user, so
that `k3d` resolves to it on the default `PATH` of the remote user and of root.

#### Scenario: Default install

- **WHEN** the feature is installed with default options on an image listed in `test/k3d/compatibility.json`
- **THEN** `command -v k3d` run as the remote user resolves, following symbolic links, to `/usr/local/bin/k3d`
- **AND** `k3d --version` run as the remote user exits 0 without a Docker Engine

### Requirement: Shell completions installed

On every successful install the feature SHALL write the completion scripts generated by the installed `k3d` binary for
bash, zsh, and fish to `/usr/local/share/bash-completion/completions/k3d`, `/usr/local/share/zsh/site-functions/_k3d`,
and `/usr/share/fish/vendor_completions.d/k3d.fish`, readable by every user (`0644`), without installing those shells or
modifying user shell startup files.

#### Scenario: Completion files after install

- **WHEN** the feature has been installed on an image listed in `test/k3d/compatibility.json`
- **THEN** all three completion files exist as regular files with mode `0644` and match `k3d completion <shell>` output
- **AND** neither root's nor the remote user's shell rc files are modified

### Requirement: k3d release version selection

The feature SHALL install the release `version` selects: `latest` means the release that
`https://github.com/k3d-io/k3d/releases/latest` redirects to at build time, and any other value is a release version
`MAJOR.MINOR.PATCH` of decimal numbers at or above `5.5.0`, with or without a leading `v`.

#### Scenario: Resolving latest release

- **WHEN** the feature is installed with `version` set to `latest`
- **THEN** the installer reads the redirect target of `https://github.com/k3d-io/k3d/releases/latest` over HTTPS without
  following it and installs that release

### Requirement: k3d version rejection

The feature SHALL reject any `version` value other than `latest` or `v?MAJOR.MINOR.PATCH` at or above `5.5.0` before
downloading anything, and SHALL fail before downloading any binary or checksum list when `latest` resolves to a tag
outside that range or form.

#### Scenario: Version below minimum

- **WHEN** the feature is installed with `version` set to `5.4.9`
- **THEN** the install fails before downloading anything, with a message naming `5.5.0` as the minimum

#### Scenario: Unusable latest tag

- **WHEN** `version` is `latest` and the redirect target tag is a pre-release, malformed, or below `5.5.0`
- **THEN** the install fails before downloading any binary, with a message naming the resolved tag, and leaves any
  existing `/usr/local/bin/k3d` unchanged

### Requirement: k3d release assets

The feature SHALL download the binary from `https://github.com/k3d-io/k3d/releases/download/v<version>/k3d-linux-<arch>`
and its checksum list from `https://github.com/k3d-io/k3d/releases/download/v<version>/checksums.txt`, where `<version>`
has no leading `v` and `<arch>` is `amd64` or `arm64`, over HTTPS only on every hop including redirects.

#### Scenario: Missing release asset

- **WHEN** the requested release does not exist or lacks the asset or `checksums.txt` for `<arch>`
- **THEN** the install fails naming the missing release or asset

### Requirement: Verified download from the GitHub release

The feature SHALL download `checksums.txt` and `k3d-linux-<arch>` into a temporary directory, match one unique entry
with basename `k3d-linux-<arch>`, verify its SHA-256 digest, and atomically install `/usr/local/bin/k3d`. On missing,
duplicate, or mismatched checksums, it SHALL fail and keep any prior `/usr/local/bin/k3d`.

#### Scenario: Digest matches

- **WHEN** the downloaded binary's SHA-256 digest matches the unique entry for `k3d-linux-<arch>` (with optional
  `_dist/` prefix) in `checksums.txt`
- **THEN** `/usr/local/bin/k3d` is installed with mode `0755`

#### Scenario: Digest mismatch or invalid checksum list

- **WHEN** `checksums.txt` cannot be fetched, holds zero or multiple entries for `k3d-linux-<arch>`, or the binary
  digest mismatches
- **THEN** the install fails saying verification failed and leaves any earlier `/usr/local/bin/k3d` untouched

### Requirement: k3d release metadata trust

The feature SHALL rely on TLS alone for `checksums.txt` and for the `releases/latest` redirect, which upstream publishes
unsigned from the same GitHub origin as the release binary; this verification confirms integrity against the published
release rather than publisher authenticity.

#### Scenario: Unsigned checksum file accepted over TLS

- **WHEN** `checksums.txt` and `k3d-linux-<arch>` are fetched over HTTPS from `github.com` and its release redirects
- **THEN** verification proceeds without requiring an external GPG or Cosign signature

### Requirement: Non-regular executable targets

When `/usr/local/bin/k3d` or `/usr/local/bin/k3d-reset` already exists (or is a symbolic link) and is not a regular
file, the install SHALL fail before downloading anything, with a message naming the path, and leave it untouched.

#### Scenario: Existing directory or symlink at target

- **WHEN** `/usr/local/bin/k3d` or `/usr/local/bin/k3d-reset` exists as a directory or symbolic link
- **THEN** the install fails before any network request, naming the path

### Requirement: Supported platforms

The feature SHALL support the images and architectures in `test/k3d/compatibility.json` (`x86_64`/`amd64` and
`aarch64`/`arm64` across Debian, Ubuntu, Fedora, and Alpine families with `apt-get`, `dnf`, or `apk`) and SHALL fail
before downloading or installing anything when the architecture, `/etc/os-release`, or matched family package manager is
unsupported or missing.

#### Scenario: Unsupported platform

- **WHEN** the machine architecture is neither `x86_64` nor `aarch64`, `/etc/os-release` is missing or outside the
  supported families, or the family's package manager is missing
- **THEN** the install fails before downloading or installing anything, with a message naming what is unsupported

### Requirement: Leave no build residue

The feature SHALL install only missing prerequisites (`curl`, `ca-certificates`) from the image's configured
repositories without modifying repository definitions, clean package-manager metadata caches afterwards, remove
temporary and staging files on every exit (success or failure), and pull no container images and start no containers at
build time.

#### Scenario: Clean image after install

- **WHEN** the install completes on any image in `test/k3d/compatibility.json`
- **THEN** package-manager metadata caches (`apt`, `dnf`, `apk`) hold no files, no temporary staging artifacts remain,
  and no container image was pulled or container started during build

### Requirement: Soft feature dependencies

The feature SHALL declare no `dependsOn`, SHALL NOT install Docker, `docker`, `kubectl`, `helm`, or `minikube`, and
SHALL declare `installsAfter` naming `ghcr.io/devcontainers/features/common-utils`,
`ghcr.io/devcontainers/features/docker-in-docker`, `ghcr.io/devcontainers/features/docker-outside-of-docker`, and
`ghcr.io/devcontainers/features/kubectl-helm-minikube`.

#### Scenario: Installed without Docker or Kubernetes clients

- **WHEN** the feature is installed alone on an image without Docker or Kubernetes client tools
- **THEN** the build succeeds and `docker`, `kubectl`, `helm`, and `minikube` are not installed by this feature

### Requirement: Container metadata and documentation

The feature SHALL declare no `privileged`, `capAdd`, `securityOpt`, `init`, `entrypoint`, or IDE `customizations`; SHALL
declare one volume mount (`k3d-${devcontainerId}` at `/var/lib/k3d`), `KUBECONFIG=/var/lib/k3d/kubeconfig.yaml` in
`containerEnv`, and `postStartCommand` `/usr/local/share/k3d-feature/start.sh`. `NOTES.md` SHALL guide users on choosing
DinD vs DooD and pairing `kubectl-helm-minikube`.

#### Scenario: Unprivileged metadata and guided docs

- **WHEN** a container is built with only this feature
- **THEN** the container carries no `privileged`, `capAdd`, `securityOpt`, `init`, or IDE `customizations` from this
  feature
- **AND** `NOTES.md` documents `docker-in-docker:4` vs `docker-outside-of-docker:1` and `kubectl-helm-minikube:1` with
  `minikube` disabled

### Requirement: Cluster name and node count validation

Before downloading anything, `install.sh` SHALL validate `clusterName` (empty or lowercase DNS-1123 label
`^[a-z0-9]([a-z0-9-]*[a-z0-9])?$` of length at most 32), `servers` (decimal integer >= 1), and `agents` (decimal integer

> = 0), failing non-zero with a message naming the invalid option on violation.

#### Scenario: Invalid clusterName, servers, or agents

- **WHEN** `clusterName` violates lowercase DNS-1123 rules or exceeds 32 characters, `servers` is below `1`, or `agents`
  is non-numeric or negative
- **THEN** `install.sh` exits non-zero before any download or package installation, naming the invalid option

### Requirement: Cluster image, component, and port validation

Before downloading anything, `install.sh` SHALL validate `k3sImage` (empty or valid OCI image ref without whitespace or
shell metacharacters), `disableComponents` (empty or unique items from `coredns`, `servicelb`, `traefik`,
`local-storage`, `metrics-server`, `runtimes`, `gateway-api-crd`), and `ports` (empty or valid k3d port specs). Accepted
risk: node images pulled at runtime rely on registry TLS without build-time verification.

#### Scenario: Invalid k3sImage, disableComponents, or ports

- **WHEN** `k3sImage` holds whitespace or invalid characters, `disableComponents` repeats or names an unsupported item,
  or `ports` has invalid syntax
- **THEN** `install.sh` exits non-zero before any download or package installation, naming the invalid option

### Requirement: Isolated state volume and permissions

The feature SHALL keep runtime state inside `/var/lib/k3d` (backed by `k3d-${devcontainerId}`). At runtime, `start.sh`
and `k3d-reset` SHALL ensure `/var/lib/k3d` belongs to the remote user with mode `0700` (using `sudo -n` only if repair
is needed) and create an 8-hex-character `/var/lib/k3d/cluster-id` once when absent.

#### Scenario: Volume ownership repaired and cluster ID persisted

- **WHEN** `/var/lib/k3d` is initially owned by root in a non-root container and `start.sh` runs
- **THEN** `/var/lib/k3d` is owned by the remote user with mode `0700` and `/var/lib/k3d/cluster-id` holds 8 lowercase
  hex characters that persist across runs

### Requirement: Isolated kubeconfig output

The feature SHALL set `KUBECONFIG=/var/lib/k3d/kubeconfig.yaml` via `containerEnv`, write `/var/lib/k3d/kubeconfig.yaml`
atomically with mode `0600`, and pass `--kubeconfig-update-default=false` so user `~/.kube/config` is never created or
modified. A developer's `remoteEnv` override of `KUBECONFIG` takes precedence and SHALL be documented in `NOTES.md`.

#### Scenario: Host or user kubeconfig untouched

- **WHEN** a container with an existing `~/.kube/config` starts a cluster managed by this feature
- **THEN** `~/.kube/config` remains byte-identical, `/var/lib/k3d/kubeconfig.yaml` is created with mode `0600` owned by
  the remote user, and `KUBECONFIG` points to `/var/lib/k3d/kubeconfig.yaml`

### Requirement: Custom k3d configuration file

When `DEVCONTAINER_K3D_CONFIG_FILE` is non-empty, `start.sh` and `k3d-reset` SHALL resolve relative paths against the
working directory, verify an existing readable regular `.yaml`/`.yml` file before changing any cluster, and pass
`--config <file>` to `k3d cluster create` (adding the resolved cluster name only when `clusterName` was explicitly set
or the config omits `metadata.name`).

#### Scenario: Missing custom config file

- **WHEN** `DEVCONTAINER_K3D_CONFIG_FILE` names a missing, non-regular, or unreadable file
- **THEN** `start.sh` and `k3d-reset` exit non-zero naming the path without modifying any existing cluster

### Requirement: Custom configuration file trust

When `DEVCONTAINER_K3D_CONFIG_FILE` is set, the feature SHALL pass that file directly to `k3d cluster create --config`
without filtering `$VAR`/`${VAR}` expansion or `volumes`/`files` mounts (host paths under DooD). Accepted risk:
developers explicitly opt in via `devcontainer.json`, documented in `NOTES.md`.

#### Scenario: Custom config overrides option defaults

- **WHEN** `DEVCONTAINER_K3D_CONFIG_FILE` points to a valid `k3d.yaml`
- **THEN** cluster creation uses `--config` with that file instead of synthesizing option flags

### Requirement: Start hook Docker readiness

`/usr/local/share/k3d-feature/start.sh` SHALL read build options from a root-owned file under
`/usr/local/share/k3d-feature/`. On `clusterMode` `off`, it SHALL exit 0 immediately; without Docker (`docker` CLI or
socket/`DOCKER_HOST`), `auto` SHALL exit 0 with guidance while `on` exits non-zero; when Docker is configured, it SHALL
wait up to 60 seconds for `docker info`.

#### Scenario: Missing Docker under auto vs on

- **WHEN** the container starts without Docker configured
- **THEN** `start.sh` exits 0 with setup guidance naming `docker-in-docker` and `docker-outside-of-docker` when
  `clusterMode` is `auto`, and exits non-zero when `clusterMode` is `on`

### Requirement: Cluster create, resume, and verify

When Docker is ready, `start.sh` SHALL create the cluster (`--wait`, `--kubeconfig-update-default=false`, and configured
options or custom config) if absent, run `k3d cluster start <name> --wait` if stopped, preserve workloads if already
running, write `/var/lib/k3d/kubeconfig.yaml`, and verify HTTPS reachability using the kubeconfig's CA certificate.
Manual re-runs SHALL be idempotent.

#### Scenario: Idempotent repeated start

- **WHEN** `start.sh` runs a second time while the cluster is already running
- **THEN** it exits 0 without recreating the cluster, preserves existing Kubernetes resources, and keeps a valid
  verified kubeconfig

### Requirement: Default cluster naming by runtime

When `clusterName` is `""`, `start.sh` and `k3d-reset` SHALL name the cluster `dev` under DinD (local daemon where the
container is not found) and `dev-<8-char-id>` (from `/var/lib/k3d/cluster-id`) under DooD (when the container is found
on the daemon); an explicit `clusterName` SHALL override this in all modes.

#### Scenario: Default cluster naming differs between DinD and DooD

- **WHEN** `clusterName` is `""`
- **THEN** a DinD container creates cluster `dev` and a DooD container creates `dev-<8-char-id>`

### Requirement: DinD and host-network DooD endpoint

Under DinD or DooD with `--network=host`, `start.sh` and `k3d-reset` SHALL perform no `docker network connect` and SHALL
keep the loopback Kubernetes API endpoint exported by `k3d` in `/var/lib/k3d/kubeconfig.yaml`.

#### Scenario: Loopback endpoint preserved in DinD

- **WHEN** the cluster runs under `docker-in-docker`
- **THEN** `/var/lib/k3d/kubeconfig.yaml` points at `127.0.0.1` and passes the HTTPS CA reachability check

### Requirement: DooD Docker network integration

In DooD (`doodNetworking` `auto` or `network`) without `--network=host`, the hook SHALL reuse the container's
user-defined Docker bridge network via `--network` on creation when present (and custom config sets none), or attach the
container via `docker network connect`, setting kubeconfig `server` to `https://k3d-<cluster>-serverlb:6443` (or
`server-0:6443` without LB). Accepted risk: connecting from default `bridge` adds an interface and makes Docker set
`/etc/resolv.conf` to `127.0.0.11`.

#### Scenario: DooD connects over Docker network

- **WHEN** `doodNetworking` is `auto` or `network` in a bridge-networked DooD container
- **THEN** the container reaches `https://k3d-<cluster>-serverlb:6443` (or `server-0:6443`) using the verified CA from
  `/var/lib/k3d/kubeconfig.yaml`

### Requirement: DooD host-gateway mode

In DooD with `doodNetworking` `host-gateway`, the hook SHALL not touch container networking or `/etc/resolv.conf`, SHALL
verify `host.docker.internal` resolves before cluster creation (failing with `--add-host` guidance if not), SHALL inject
`--k3s-arg "--tls-san=host.docker.internal@server:*"`, and SHALL point kubeconfig at
`https://host.docker.internal:<hostPort>`. Accepted risk: host API port binds `0.0.0.0`.

#### Scenario: DooD host-gateway failure when host alias missing

- **WHEN** `doodNetworking` is `host-gateway` in a DooD container where `host.docker.internal` does not resolve
- **THEN** `start.sh` exits non-zero naming `host.docker.internal` and `--add-host=host.docker.internal:host-gateway`
  before creating a cluster

### Requirement: Remote Docker host handling

When `DOCKER_HOST` targets a remote daemon where the current container is not found and no local daemon socket applies,
the hook SHALL fail clearly in `auto` or `network` mode unless a custom config specifies a reachable `kubeAPI.host` that
passes the HTTPS CA reachability check.

#### Scenario: Remote Docker host rejected without reachable config host

- **WHEN** `DOCKER_HOST` points to a remote daemon where the container ID is absent and no reachable `kubeAPI.host` is
  configured
- **THEN** `start.sh` fails clearly explaining why automatic DooD networking cannot determine the API address

### Requirement: Clean cluster reset interface

The feature SHALL install `/usr/local/bin/k3d-reset` with mode `0755` on `PATH` for every user. `k3d-reset` SHALL accept
only `--help` and `--delete-only`, reject unknown arguments non-zero, and require a reachable Docker Engine (even when
`clusterMode` is `off`).

#### Scenario: Help and invalid arguments

- **WHEN** the remote user runs `k3d-reset --help` or passes an unknown flag
- **THEN** `--help` prints usage and exits 0, and an unknown flag exits non-zero before touching any cluster

### Requirement: Clean cluster reset teardown and recreation

`k3d-reset` SHALL resolve the managed cluster name and networking mode like `start.sh`, disconnect the dev container
from any k3d-managed network in DooD (never disconnecting a shared Compose/external network), delete the cluster and any
orphaned `k3d-<cluster>-registry` container, remove `/var/lib/k3d/kubeconfig.yaml`, and recreate a fresh cluster unless
`--delete-only` is passed.

#### Scenario: Full reset recreates a clean cluster

- **WHEN** the remote user runs `k3d-reset` against an existing cluster
- **THEN** the old cluster is deleted (with no leftover DooD network attachment blocking network deletion) and a fresh
  clean cluster and verified `/var/lib/k3d/kubeconfig.yaml` are created

#### Scenario: Delete-only reset

- **WHEN** the remote user runs `k3d-reset --delete-only`
- **THEN** the managed cluster and `/var/lib/k3d/kubeconfig.yaml` are removed and no new cluster is created

### Requirement: Installing twice

A second install SHALL succeed and apply the later options (`version`, `clusterMode`, `clusterName`, `k3sImage`,
`servers`, `agents`, `disableComponents`, `ports`, `localRegistry`, `doodNetworking`). Matching `version` SHALL keep
`/usr/local/bin/k3d` untouched; mismatched or unreadable binaries SHALL be replaced (preserving the old binary on
failure); scripts, completions, and config SHALL be overwritten cleanly without touching existing clusters.

#### Scenario: Same version twice

- **WHEN** the feature is installed twice with the same `version`
- **THEN** both installs succeed and the second leaves `/usr/local/bin/k3d` untouched

#### Scenario: Different options on second install

- **WHEN** the feature is installed a second time with a different `version` and updated cluster options
- **THEN** both installs succeed, `k3d --version` and completion files reflect the second version, and the start
  configuration reflects the second install's options
