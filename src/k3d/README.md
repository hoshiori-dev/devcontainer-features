
# k3d (k3d)

Installs the checksum-verified k3d CLI, shell completions, and k3d-reset, and manages a clean, isolated local k3s Kubernetes cluster with an isolated kubeconfig when Docker is available.

## Example Usage

```json
"features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/k3d:1": {}
}
```

## Options

| Options Id | Description | Type | Default Value |
|-----|-----|-----|-----|
| version | k3d release to install: 'latest', or an exact MAJOR.MINOR.PATCH release such as 5.9.0 (a leading 'v' is accepted; 5.5.0 or later). | string | latest |
| clusterMode | Whether container start creates or resumes the k3d cluster: 'auto' (when Docker is configured), 'on' (require Docker), or 'off' (CLI only). | string | auto |
| clusterName | Cluster name (lowercase DNS-1123 label up to 32 characters). Empty uses 'dev' in Docker-in-Docker and 'dev-<8-char-id>' in Docker-outside-of-Docker. | string | - |
| k3sImage | Optional OCI image reference overriding the k3s node image passed via --image on cluster creation. | string | - |
| servers | Number of k3s server (control-plane) nodes when creating the cluster (decimal integer >= 1). | string | 1 |
| agents | Number of k3s agent (worker) nodes when creating the cluster (decimal integer >= 0). | string | 0 |
| disableComponents | Comma-separated k3s packaged components to disable (allowed: coredns, servicelb, traefik, local-storage, metrics-server, runtimes, gateway-api-crd). | string | - |
| ports | Comma-separated k3d port mappings passed via --port when creating the cluster (for example '8080:80@loadbalancer'). | string | - |
| localRegistry | Create and attach a k3d-managed local OCI registry container (k3d-<cluster>-registry). | boolean | false |
| doodNetworking | How the container connects to the cluster API in Docker-outside-of-Docker mode: 'auto', 'network', or 'host-gateway'. | string | auto |

## Docker Engine and Kubernetes clients

This feature installs only `k3d`, `k3d-reset`, shell completions, and the start hook. It declares no `dependsOn`,
`privileged`, `capAdd`, `securityOpt`, `init`, or `entrypoint`, and installs no Docker Engine, `docker` CLI, `kubectl`,
`helm`, or `minikube`. It orders softly after first-party Docker and Kubernetes client features via `installsAfter` so
you choose the container topology and client tools explicitly.

### Docker-in-Docker (DinD) — isolated cluster inside the dev container

Recommended when you want full isolation per dev container (`clusterName` defaults to `dev` and
`/var/lib/k3d/kubeconfig.yaml` points at `127.0.0.1`):

```jsonc
"features": {
  "ghcr.io/devcontainers/features/docker-in-docker:4": {},
  "ghcr.io/devcontainers/features/kubectl-helm-minikube:1": {
    "minikube": "none"
  },
  "ghcr.io/hoshiori-dev/devcontainer-features/k3d:1": {}
}
```

### Docker-outside-of-Docker (DooD) — cluster containers on the host Docker daemon

Recommended when you do not want a privileged DinD container (note that `clusterName` defaults to `dev-<8-char-id>` from
`/var/lib/k3d/cluster-id` to prevent cluster name collisions across dev containers sharing one host daemon):

```jsonc
"features": {
  "ghcr.io/devcontainers/features/docker-outside-of-docker:1": {},
  "ghcr.io/devcontainers/features/kubectl-helm-minikube:1": {
    "minikube": "none"
  },
  "ghcr.io/hoshiori-dev/devcontainer-features/k3d:1": {}
}
```

- Set `"minikube": "none"` on `kubectl-helm-minikube:1` so you get `kubectl` and `helm` without pulling `minikube`.
- Without Docker configured, `clusterMode: "auto"` (the default) prints setup guidance and exits `0` so CLI-only usage
  like `k3d --version` still succeeds; set `clusterMode: "on"` to fail container start when Docker is unavailable, or
  `"off"` to skip start-time cluster management.

## Isolated kubeconfig and state volume

- The feature mounts a per-devcontainer named volume (`k3d-${devcontainerId}`) at `/var/lib/k3d` and sets
  `KUBECONFIG=/var/lib/k3d/kubeconfig.yaml` via `containerEnv`.
- `k3d` is always invoked with `--kubeconfig-update-default=false`, so host or user `~/.kube/config` files are never
  created or modified.
- Because `containerEnv` has lower precedence than `remoteEnv`, setting `KUBECONFIG` in your `devcontainer.json`
  `remoteEnv` (or in your shell profile) overrides `/var/lib/k3d/kubeconfig.yaml` for interactive sessions.

## Resetting the cluster (`k3d-reset`)

Run `k3d-reset` whenever you want a clean cluster:

```sh
k3d-reset               # tears down the managed cluster and recreates a fresh one
k3d-reset --delete-only # deletes the managed cluster and /var/lib/k3d/kubeconfig.yaml without recreating
```

In DooD mode, `k3d-reset` disconnects the dev container from the `k3d-<cluster>` network before calling
`k3d cluster delete` (never disconnecting a shared Compose or external network) and removes any orphaned
`k3d-<cluster>-registry` container. `k3d-reset` requires a reachable Docker Engine even when `clusterMode` is `"off"`.

## Custom k3d configuration (`DEVCONTAINER_K3D_CONFIG_FILE`)

Set `DEVCONTAINER_K3D_CONFIG_FILE` (for example in `containerEnv` or `remoteEnv`) to a readable `.yaml` or `.yml`
[k3d configuration file](https://k3d.io/stable/usage/configfile/) (relative paths resolve against the working
directory). When set, `start.sh` and `k3d-reset` validate the file before changing any cluster and pass `--config` to
`k3d cluster create` instead of synthesizing option flags (`servers`, `agents`, `k3sImage`, `disableComponents`,
`ports`, `localRegistry`).

> [!NOTE]
> The custom configuration file is passed directly to `k3d cluster create --config` without filtering `$VAR`/`${VAR}`
> expansion or `volumes`/`files` mounts (which resolve on the host under DooD). Only enable
> `DEVCONTAINER_K3D_CONFIG_FILE` with trusted repository configuration.

## Networking and security considerations

- **Release verification**: `install.sh` resolves `latest` and downloads `k3d-linux-<arch>` and `checksums.txt` over
  HTTPS from `github.com/k3d-io/k3d/releases`, verifying a unique SHA-256 entry before installing `/usr/local/bin/k3d`.
  Upstream signs neither `checksums.txt` nor the `releases/latest` redirect, so build-time verification relies on TLS to
  confirm integrity against the published release rather than publisher authenticity.
- **Runtime node images**: `rancher/k3s` and registry images pulled by `k3d`/Docker at container start rely on container
  registry TLS without build-time hash verification.
- **DooD Docker network mode (`auto` / `network`)**: If the dev container already runs on a user-defined Docker bridge
  network (such as a Docker Compose network), `k3d` reuses it directly without altering container interfaces or DNS. If
  the container is on Docker's default `bridge`, connecting it to `k3d-<cluster>` adds an interface and causes Docker's
  embedded DNS (`127.0.0.11`) to update `/etc/resolv.conf`.
- **DooD `host-gateway` mode**: Leaves container networking and `/etc/resolv.conf` untouched, injects
  `--k3s-arg "--tls-san=host.docker.internal@server:*"`, and rewrites kubeconfig to
  `https://host.docker.internal:<hostPort>`. The container must resolve `host.docker.internal` (add
  `"runArgs": ["--add-host=host.docker.internal:host-gateway"]` on Linux when needed), and the host's mapped API port
  binds `0.0.0.0`.
- **Remote `DOCKER_HOST`**: Automatic DooD networking cannot determine the cluster endpoint on a remote daemon where the
  current container is absent; use `DEVCONTAINER_K3D_CONFIG_FILE` with a reachable `kubeAPI.host`.

## Versions and repeat installation

- Minimum supported `k3d` release is `5.5.0` (earlier releases do not publish `checksums.txt`); pre-releases are
  rejected. A leading `v` (such as `v5.8.3`) is accepted.
- Installing the feature a second time applies the later install's options (`version`, `clusterMode`, `clusterName`,
  `k3sImage`, `servers`, `agents`, `disableComponents`, `ports`, `localRegistry`, `doodNetworking`) and overwrites
  scripts, completions, and configuration cleanly without touching existing clusters. When `version` matches the
  installed binary, `/usr/local/bin/k3d` is kept untouched.

## OS support

Supports `amd64` and `arm64` images in the Debian, Ubuntu, Fedora, and Alpine families tested in
[test/k3d/compatibility.json](../../test/k3d/compatibility.json).


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/hoshiori-dev/devcontainer-features/blob/main/src/k3d/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
