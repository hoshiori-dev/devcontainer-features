# Proposal

Implements [#220](https://github.com/hoshiori-dev/devcontainer-features/issues/220).

## Why

Developers building or testing Kubernetes workloads inside a dev container need a lightweight, disposable, single- or
multi-node Kubernetes cluster that starts cleanly and keeps `kubectl` pointed at an isolated cluster rather than a host
or production kubeconfig. Today they install `k3d` manually, wire up Docker-in-Docker or Docker-outside-of-Docker
networking differences by hand, and risk colliding on cluster names or mutating `~/.kube/config`.

## What Changes

- Add a new feature `k3d` (initial version `1.0.0`) that installs the `k3d` CLI from its checksum-verified official
  GitHub release, installs shell completions for bash, zsh, and fish, and installs a `k3d-reset` helper command on
  `PATH`.
- Declare soft ordering (`installsAfter`) after the first-party `common-utils`, `docker-in-docker`,
  `docker-outside-of-docker`, and `kubectl-helm-minikube` features without declaring `dependsOn`, container privileges,
  or IDE extensions; `NOTES.md` guides developers on choosing DinD vs DooD and pairing `kubectl-helm-minikube`.
- Bind an isolated per-devcontainer named volume at `/var/lib/k3d` and set `KUBECONFIG=/var/lib/k3d/kubeconfig.yaml` so
  host or user kubeconfigs under `~/.kube` are never modified.
- Add a `postStartCommand` hook that, when enabled and a Docker Engine is available, creates or resumes a clean k3d
  cluster, adapts networking and kubeconfig endpoints automatically for DinD and DooD topologies, and verifies HTTPS
  reachability to the Kubernetes API server.
- Support explicit configuration options (`version`, `clusterMode`, `clusterName`, `k3sImage`, `servers`, `agents`,
  `disableComponents`, `ports`, `localRegistry`, `doodNetworking`), a runtime `DEVCONTAINER_K3D_CONFIG_FILE` override,
  clean reset via `k3d-reset`, and idempotent repeat installation.
- Add `test/k3d/` (`compatibility.json`, `test.sh`, `duplicate.sh`, and scenarios) and update the generated feature list
  in `README.md` with its matching Chinese rows in `README.zh.md`.

## Capabilities

### New Capabilities

- `k3d`: installation and checksum verification of the `k3d` CLI and shell completions; soft dependencies on Docker and
  Kubernetes client features; isolated kubeconfig and volume management; automatic clean cluster startup, DinD/DooD
  networking, and `k3d-reset`; and repeat installation.

### Modified Capabilities

None.

## Impact

- Feature id touched: `k3d`, new at version `1.0.0`. No existing feature changes or bumps its version.
- Files added or updated on implementation: `src/k3d/` (`devcontainer-feature.json`, `install.sh`, helper scripts,
  `NOTES.md`, generated `README.md`), `test/k3d/` (`compatibility.json`, `test.sh`, `duplicate.sh`, `scenarios.json`,
  scenario scripts), `openspec/specs/k3d/spec.md` (at archive), and the feature lists in `README.md` and `README.zh.md`.
- Metadata declared: `installsAfter`, one named volume `mounts` entry (`/var/lib/k3d`), `containerEnv` (`KUBECONFIG`),
  and `postStartCommand`. No `dependsOn`, `privileged`, `capAdd`, `securityOpt`, `init`, `entrypoint`, or
  `customizations`.
- Network reach: at build time, `github.com` (with its HTTPS release download redirects) and the image's configured OS
  package repositories; at container start (when creating or starting a cluster), the configured Docker Engine,
  container registries used by `k3d`/Docker for node images, and the local Kubernetes API endpoint.
- Security: build-time binary downloads rely on TLS for upstream's unsigned `checksums.txt` and `releases/latest`
  redirect; optional DooD modes carry documented container-network (`/etc/resolv.conf`) or host-binding trade-offs
  stated in the delta specification.
- `tasks.md` is withheld until this approval package receives `spec:approved` on the pull request.

## Acceptance

**Becomes true:**

- Every scenario in `specs/k3d/spec.md` that a container build, a non-Docker container run, or a DinD/DooD container
  scenario can exercise holds across `test/k3d/compatibility.json`, `test.sh`, `duplicate.sh`, and the scenario suite;
  every remaining scenario holds under the checks listed in `design.md` (`Tests`).
- `test/k3d/compatibility.json` lists the supported images and architectures recorded in `design.md`
  (`Supported images`).
- `src/k3d/devcontainer-feature.json` declares version `1.0.0` and options matching `specs/k3d/spec.md`.
- `src/k3d/NOTES.md` documents choosing DinD vs DooD, pairing `kubectl-helm-minikube` (`minikube: "none"`), `k3d-reset`,
  isolated `KUBECONFIG` overrides, custom config files, and all documented risks and limits; `src/k3d/README.md` and
  `README.md` match `just docs`, and `README.zh.md` includes the translated row.
- `just check`, `just test k3d`, `just test-scenarios k3d`, and the PR's CI checks pass, with results recorded in the
  PR's Validation section.

**Stays true:**

- The feature never weakens TLS, checksum, or signature checking, embeds no per-version hash, and fetches only from
  official upstream URLs or configured image repositories.
- The feature installs no Docker daemon, `docker` CLI, `kubectl`, `helm`, or `minikube`, and declares no `dependsOn`,
  `privileged`, `capAdd`, `securityOpt`, `init`, `entrypoint`, or IDE `customizations`.
- Existing features keep their options, behavior, metadata, and versions unchanged.
- No files outside `src/k3d/`, `test/k3d/`, `README.md`, `README.zh.md`, and this OpenSpec change are modified when
  implementing this feature.
- `just check` passes throughout.
