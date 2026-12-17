# Design

## Context

See [proposal.md](proposal.md) for the problem and end state, and [specs/k3d/spec.md](specs/k3d/spec.md) for the
normative contract. Within this collection, `k3d` draws on four precedents:

- `act`: POSIX `sh` build-time installer for broad image support including Alpine, SHA-256 verification against GitHub
  release `checksums.txt`, TLS-only trust for unsigned GitHub release metadata, and soft ordering (`installsAfter`)
  after first-party Docker features instead of forcing `privileged` via `dependsOn`.
- `rclone`: generating shell completions from the verified binary into standard system locations without installing the
  shells or editing user rc files.
- `slurm`: `postStartCommand` cluster/daemon management using a named volume and an optional runtime configuration file
  (`DEVCONTAINER_<ID>_CONFIG_FILE`) outside the image options.
- `libvirt-outside-of-docker` and `gcloud-cli`: graceful `auto` startup when an optional external runtime is absent,
  paired with bounded volume permission repair (`sudo -n` only when needed).

Upstream facts verified against `k3d-io/k3d`, `k3s-io/k3s`, `moby/moby`, and `devcontainers/features`:

- **k3d releases and checksums**: Upstream publishes static Linux binaries (`k3d-linux-amd64`, `k3d-linux-arm64`) and
  `checksums.txt` on GitHub Releases starting at `v5.5.0` (verified across releases through `v5.9.0`; `v5.4.9` and
  earlier publish no `checksums.txt`). `checksums.txt` lines use `<sha256>  _dist/k3d-linux-<arch>`. No GPG or Cosign
  signature is published.
- **k3d CLI version & completions**: `k3d --version` prints `k3d version v<version>` and default k3s image tag
  (`v1.35.5-k3s1` on `v5.9.0`). `cmd/root.go` runs `initRuntime()`, which creates the Docker runtime client struct and
  silently ignores `runtime.Info()` errors when no daemon is reachable, so `k3d --version` and
  `k3d completion
  bash|zsh|fish` run cleanly without a Docker daemon or `docker` CLI.
- **Cluster naming and TLS SANs**: `pkg/client/clusterName.go` enforces RFC 1123 hostname syntax and
  `DefaultClusterNameMaxLength = 32`. `pkg/client/node.go` automatically passes `--tls-san k3d-<cluster>-serverlb` when
  the loadbalancer is enabled (the default), and `pkg/client/cluster.go` uses `k3d-<cluster>-server-0:6443` internally.
- **k3s disable items**: `k3s` `DisableItems` (`pkg/cli/cmds/stage.go`) defines `coredns`, `servicelb`, `traefik`,
  `local-storage`, `metrics-server`, `runtimes`, and `gateway-api-crd`.
- **k3d cluster deletion**: `ClusterDelete` removes cluster nodes and `k3d-<cluster>-registry` (when not attached to
  other networks), and deletes `k3d-<cluster>` only when `!cluster.Network.External` and no other container remains
  attached (`ErrRuntimeNetworkNotEmpty` logs a warning and leaves the network behind).
- **Moby DNS on `docker network connect`**: When a container on Docker's default `bridge` joins a user-defined bridge
  network, `libnetwork` starts the embedded DNS resolver (`127.0.0.11`) and rewrites `/etc/resolv.conf` (`startResolver`
  / `rebuildDNS` in `daemon/libnetwork/sandbox_dns_unix.go`).
- **Dev Container spec constraints**: `${devcontainerId}` expands in `mounts`, `entrypoint`, and `customizations`, not
  in `containerEnv`. Feature options are limited to `string` and `boolean`. First-party feature majors verified
  upstream: `docker-in-docker:4`, `docker-outside-of-docker:1`, `kubectl-helm-minikube:1`.

## Goals / Non-Goals

**Constraints and invariants:**

- **POSIX `sh` everywhere in `src/k3d/`** (with `set -eu`), so Alpine Linux works without installing `bash`. Checked by
  `shellcheck` in `just check` and building/running on Alpine.
- **Validate before acting**: architecture, `/etc/os-release`, matched package manager, target path types, and all 10
  option values are validated before any network request or package installation. Checked by `fail_*` scenarios using
  invalid options, rewritten `/etc/os-release`, and stubbed `uname`.
- **Official HTTPS-only downloads & digest verification**: only `github.com/k3d-io/k3d/releases/...` (and its HTTPS
  redirects) plus image-configured repositories are queried; `--proto '=https' --proto-redir '=https'` is enforced;
  `checksums.txt` must match exactly one `_dist/k3d-linux-<arch>` or `k3d-linux-<arch>` entry. Checked by download
  review and stubbed-`curl` `fail_*` scenarios.
- **Zero forced privileges or dependencies**: `devcontainer-feature.json` declares no `dependsOn`, `privileged`,
  `capAdd`, `securityOpt`, `init`, `entrypoint`, or `customizations`, and installs no `docker`, `kubectl`, `helm`, or
  `minikube`. Checked by inspecting built container metadata and running `test.sh` on images without Docker.
- **Isolated kubeconfig & bounded runtime scripts**: `start.sh` and `k3d-reset` never touch `~/.kube/config`, read
  build-time options from root-owned config under `/usr/local/share/k3d-feature/`, bound Docker readiness polling to 60
  seconds, and verify API reachability via `curl --cacert` against the kubeconfig CA rather than trusting process exit
  codes alone. Checked by DinD/DooD scenarios and `k3d-reset` tests.

**Non-Goals:**

- Installing Docker, Podman, `kubectl`, `helm`, `minikube`, or Kubernetes IDE extensions.
- Running a background `socat` port-forwarding sidecar in DooD mode.
- Managing multiple simultaneous clusters per dev container, or supporting `k3d` versions below `5.5.0`.
- Verifying k3s/registry container images at build time or pulling node images into the feature layer.

## Decisions

### Soft dependencies and feature metadata

Only `installsAfter` is declared (`common-utils`, `docker-in-docker`, `docker-outside-of-docker`,
`kubectl-helm-minikube`), keeping `dependsOn` empty and omitting `privileged` and IDE `customizations`.

- **Rejected:** `dependsOn` pointing to `docker-in-docker` (would force privileged containers on all consumers and break
  Alpine/DooD setups) or `kubectl-helm-minikube` (would pull `minikube` and force specific client choices). Soft
  dependencies preserve user choice while guaranteeing feature install and hook ordering whenever users add them.

### Options

| Name                | Type      | Default  | Enum / Proposals                                | Meaning                                                              |
| ------------------- | --------- | -------- | ----------------------------------------------- | -------------------------------------------------------------------- |
| `version`           | `string`  | `latest` | Proposals: `latest`, `5.9.0`, `5.8.3`           | `k3d` release: `latest` or `v?MAJOR.MINOR.PATCH` >= `5.5.0`          |
| `clusterMode`       | `string`  | `auto`   | Enum: `auto`, `on`, `off`                       | Start-hook cluster behavior (`auto` skips gracefully without Docker) |
| `clusterName`       | `string`  | `""`     | Proposals: `""`, `dev`                          | Managed cluster name (`""` -> `dev` in DinD, `dev-<id>` in DooD)     |
| `k3sImage`          | `string`  | `""`     | Proposals: `""`, `rancher/k3s:v1.35.5-k3s1`     | Optional k3s node image passed via `--image`                         |
| `servers`           | `string`  | `1`      | Proposals: `1`, `3`                             | Control-plane node count (`>= 1`)                                    |
| `agents`            | `string`  | `0`      | Proposals: `0`, `1`, `2`                        | Worker node count (`>= 0`)                                           |
| `disableComponents` | `string`  | `""`     | Proposals: `""`, `traefik`, `traefik,servicelb` | Comma-separated k3s `--disable` items from upstream allowlist        |
| `ports`             | `string`  | `""`     | Proposals: `""`, `8080:80@loadbalancer`         | Comma-separated k3d `--port` mappings                                |
| `localRegistry`     | `boolean` | `false`  |                                                 | Create and attach a `k3d-<cluster>-registry` container               |
| `doodNetworking`    | `string`  | `auto`   | Enum: `auto`, `network`, `host-gateway`         | How the container reaches the cluster API under DooD                 |

Default rationales and rejected shapes:

- `version: "latest"` matches the collection default; `5.5.0` is the floor because older releases lack `checksums.txt`.
- `clusterMode: "auto"` lets the feature degrade cleanly to CLI-only when Docker is absent while delivering zero-config
  cluster startup when DinD or DooD is present; `on` enforces fail-fast CI/dev checks; `off` disables start-time cluster
  management.
- `clusterName: ""` prevents sibling-container name collisions across multiple dev containers on a shared DooD host
  (`dev-<8-char-id>` from the persistent `/var/lib/k3d/cluster-id`) while keeping `"dev"` concise inside isolated DinD.
  Rejected: always using `"dev"` (collides in DooD) or always hashing in DinD (unnecessary noise).
- `servers: "1"` and `agents: "0"` start a minimal single-node cluster fast with low memory overhead; `string` is
  required by the Dev Container feature option schema.
- `disableComponents: ""` preserves upstream k3s defaults (`traefik` and `servicelb` active) and uses a strict allowlist
  instead of an unconstrained `k3sArgs` option. Rejected: raw `k3sArgs` / `extraArgs` string option (hard to validate
  safely without risking argument injection or `sh -c` surprises; advanced k3s flags belong in
  `DEVCONTAINER_K3D_CONFIG_FILE`).
- `ports: ""` avoids host port conflicts when running multiple containers in DooD.
- `localRegistry: false` avoids extra containers by default while keeping one-boolean local image push support.
- `doodNetworking: "auto"` prioritizes out-of-the-box cross-platform operation (Linux, macOS, Windows, rootless) via
  Docker networking while giving users `host-gateway` when they want untouched `/etc/resolv.conf` or matching host
  ports.

### Release download and verification

`install.sh` fetches `https://github.com/k3d-io/k3d/releases/latest` (HEAD without `--location`, parsing the redirect
tag) or uses the normalized explicit version, downloads `checksums.txt` and `k3d-linux-<arch>` over HTTPS, matches
exactly one entry for `k3d-linux-<arch>` (accepting optional `_dist/` prefix), runs `sha256sum`, and atomically renames
the staged binary onto `/usr/local/bin/k3d`. Rejected: piping upstream `install.sh` into `bash` (unnecessary shell
execution and breaks Alpine / direct verification rules) and `go install` (unpinned build toolchain).

### Isolated state volume, kubeconfig, and persistent cluster ID

A single named volume `k3d-${devcontainerId}` is mounted at `/var/lib/k3d`, and `containerEnv` sets
`KUBECONFIG=/var/lib/k3d/kubeconfig.yaml`. Because `${devcontainerId}` does not expand inside `containerEnv`, keeping a
stable path inside the mount gives every tool (`kubectl`, `helm`, terminals, tasks) a clean kubeconfig without touching
`~/.kube/config`. On first start, the hook creates an 8-hex-character `/var/lib/k3d/cluster-id` (using `/dev/urandom`
via `od`), giving DooD containers a stable per-devcontainer cluster name suffix across container recreates and rebuilds.

### Start lifecycle and custom config file

Cluster startup uses `postStartCommand` (`/usr/local/share/k3d-feature/start.sh`) rather than `entrypoint` (avoids
racing or chaining `docker-init.sh` from DinD/DooD) or `postCreateCommand` (which does not re-start stopped DinD
containers after container stop/start). `DEVCONTAINER_K3D_CONFIG_FILE` mirrors `slurm`'s config override pattern for
advanced topologies (`volumes`, `files`, `registries.config`, custom `kubeAPI`, `hostAliases`).

### DinD and DooD detection and networking

At runtime, the helper compares the container's own container ID (from `/proc/self/mountinfo` / `/proc/self/cgroup` /
`HOSTNAME`) against `docker inspect` on the active Docker daemon:

1. **Self not found + local daemon (`DOCKER_HOST` unset or local unix socket)**: treated as **DinD**; no network
   connect, loopback kubeconfig (`127.0.0.1:<port>`).
2. **Self found + `NetworkMode == "host"`**: treated as **DooD host-networked**; no network connect, loopback
   kubeconfig.
3. **Self found + user-defined bridge network (e.g. Docker Compose)**: under `doodNetworking` `auto` or `network`,
   creates the cluster on that same network (`--network <net>`, unless custom config specifies one), avoiding any
   modification to the dev container's interfaces or `/etc/resolv.conf`, and points kubeconfig at
   `https://k3d-<cluster>-serverlb:6443` (or `server-0:6443` with `--no-lb`).
4. **Self found + Docker default `bridge`**: under `auto`/`network`, attaches the dev container to the cluster network
   (`docker network connect`) and rewrites kubeconfig to `k3d-<cluster>-serverlb:6443`; under `host-gateway`, validates
   `host.docker.internal` DNS resolution, adds `--tls-san=host.docker.internal@server:*`, and rewrites kubeconfig to
   `https://host.docker.internal:<hostPort>`.
5. **Self not found + remote `DOCKER_HOST`**: fails clearly unless a custom config supplies a reachable `kubeAPI.host`.

Kubeconfig rewriting parses YAML fields cleanly (without requiring `kubectl` or `yq`, using awk/POSIX tools over
`k3d kubeconfig get` output) and validates API connectivity by extracting the cluster CA from the generated kubeconfig
and running `curl --cacert <ca> https://<host>:<port>/readyz` (accepting TLS-verified HTTP 200 or 401/403 from the API
server).

Rejected: running a `socat` forwarder daemon in DooD (extra unmanaged background process and port conflicts).

### Clean reset helper (`k3d-reset`)

Installed at `/usr/local/bin/k3d-reset`, sharing library logic with `start.sh` under `/usr/local/share/k3d-feature/`.
Before calling `k3d cluster delete`, `k3d-reset` inspects `k3d-<cluster>` and disconnects the dev container container if
it joined that k3d-managed network (avoiding k3d's `ErrRuntimeNetworkNotEmpty` leftover network), cleans any orphaned
`k3d-<cluster>-registry` left behind, removes `/var/lib/k3d/kubeconfig.yaml`, and recreates a clean cluster unless
`--delete-only` is passed.

### Supported images

| Image                                              | Architectures    | Remote user in tests |
| -------------------------------------------------- | ---------------- | -------------------- |
| `mcr.microsoft.com/devcontainers/base:ubuntu24.04` | `amd64`, `arm64` | `vscode`             |
| `debian:12`                                        | `amd64`, `arm64` | root                 |
| `debian:13`                                        | `amd64`, `arm64` | root                 |
| `alpine:3.24`                                      | `amd64`, `arm64` | root                 |
| `fedora:44`                                        | `amd64`, `arm64` | root                 |

`scenarioArchitectures` stays at the default (`["amd64"]`) unless arm64-specific scenario checks warrant expansion.

### Tests

- `test.sh` (runs on all 5 compatibility images without Docker): verifies `/usr/local/bin/k3d` and
  `/usr/local/bin/k3d-reset` on `PATH`, `k3d --version`, shell completions, `KUBECONFIG`, `/var/lib/k3d`
  mount/permissions, no `~/.kube/config`, and `start.sh` gracefully exiting 0 under `clusterMode=auto`.
- `duplicate.sh`: installs explicit options (`version: "5.8.3"`, `clusterMode: "off"`, non-default flags) followed by
  defaults, verifying the second install updates binary, completions, and start config cleanly.
- Scenarios (`test_*` and `fail_*`):
  - `fail_options_and_platform`: tests invalid values for all options, below-minimum version, non-regular target paths,
    unsupported arch/distro via stubbed `uname` and rewritten `/etc/os-release`, and stubbed `curl` for checksum
    mismatch, missing/duplicate checksum entry, and unusable `latest` redirect.
  - `test_version_explicit` / `test_version_leading_v` (on `alpine:3.24` and `ubuntu24.04`): verifies version pinning
    and leading `v`.
  - `test_cluster_mode_on_without_docker`: verifies `clusterMode=on` exits non-zero when Docker is absent, and
    `k3d-reset --help` / invalid-arg rejection.
  - `test_dind_cluster_lifecycle` (with `ghcr.io/devcontainers/features/docker-in-docker:4` and
    `ghcr.io/devcontainers/features/kubectl-helm-minikube:1`): verifies cluster creation (`dev`), `kubectl get nodes`
    Ready using isolated `KUBECONFIG`, `~/.kube/config` untouched, idempotent second `start.sh` run preserving a
    workload, and `k3d-reset` + `k3d-reset --delete-only` cleanly rebuilding and deleting.
  - `test_dind_custom_options_and_config` (with DinD + `kubectl-helm-minikube`): verifies `clusterName`,
    `disableComponents`, `localRegistry`, `DEVCONTAINER_K3D_CONFIG_FILE`, and missing-config failure.
  - `test_dood_networking` (simulated DooD or nested socket scenario if reproducible inside container test, plus local
    manual verification with `devcontainer up` on DooD bridge, Compose network, and `host-gateway` recorded in the PR
    Validation section).

## Risks / Trade-offs

- [TLS-only trust on GitHub release metadata] `checksums.txt` and `releases/latest` redirect are unsigned → documented
  in the spec and `NOTES.md`.
- [DooD default-bridge DNS side effect] Connecting a container on Docker's default `bridge` to `k3d-<cluster>` switches
  `/etc/resolv.conf` to Docker's `127.0.0.11` → mitigated by reusing existing user-defined Compose networks when present
  and offering `doodNetworking: "host-gateway"`.
- [Container-in-container test runtime weight] DinD scenarios pull `rancher/k3s` images and boot k3s inside the CI
  runner; timeouts and nested cgroup constraints could show on the first CI run → keep DinD scenarios consolidated so
  checks share preparation, and monitor the first CI run for k3s image/cgroup quirks.
- [Multi-start / DooD host-socket scenarios] Container rebuild persistence and real host-socket DooD cannot be expressed
  directly in single-container `devcontainer features test` scenarios → verify locally with `devcontainer up` during
  implementation and record the results in Validation.

## Open Questions

- Whether CI runners inside GitHub Actions run DinD k3s smoothly without extra cgroup adjustments (`k3s` v1.35 inside
  `docker-in-docker:4` on Ubuntu runners); the first CI scenario run during implementation will verify this.
