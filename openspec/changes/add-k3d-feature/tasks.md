# Tasks

## 1. Feature metadata and build-time installer

- [x] 1.1 Create `src/k3d/devcontainer-feature.json` at version `1.0.0` with all 10 options, `installsAfter`, `mounts`,
      `containerEnv`, and `postStartCommand`, and verify `just spec-check` accepts the option definitions
- [x] 1.2 Implement `src/k3d/install.sh` in POSIX `sh` (`0755`) validating options, platform, and target paths before
      network/package actions, downloading checksum-verified `k3d`, writing bash/zsh/fish completions, installing
      runtime scripts and config, and supporting idempotent re-installs; verify with `shellcheck` and
      `fail_options_and_platform` / `duplicate.sh`

## 2. Runtime cluster management and reset helper

- [x] 2.1 Implement `src/k3d/scripts/lib.sh` (`0644`), `src/k3d/scripts/start.sh` (`0755`), and
      `src/k3d/scripts/k3d-reset.sh` (`0755`) in POSIX `sh` for config loading, `/var/lib/k3d` ownership/cluster-id
      persistence, `DEVCONTAINER_K3D_CONFIG_FILE` handling, Docker readiness polling, DinD/DooD/remote topology
      detection, kubeconfig rewriting + HTTPS CA reachability check, and `k3d-reset` (`--help`, `--delete-only`), and
      verify with `shellcheck` and the cluster lifecycle scenarios

## 3. Documentation and feature lists

- [x] 3.1 Author `src/k3d/NOTES.md` covering DinD vs DooD selection, pairing `kubectl-helm-minikube`
      (`minikube: "none"`), `k3d-reset`, `KUBECONFIG` isolation and `remoteEnv` overrides,
      `DEVCONTAINER_K3D_CONFIG_FILE` trust, TLS/network trade-offs, versions, and OS support
- [x] 3.2 Run `just docs` to generate `src/k3d/README.md` and update `README.md`, add the matching Chinese feature row
      to `README.zh.md`, and verify `just docs-check` passes

## 4. Test suite and compatibility coverage

- [x] 4.1 Create `test/k3d/compatibility.json` (Ubuntu 24.04, Debian 12, Debian 13, Alpine 3.24, Fedora 44 on `amd64`
      and `arm64`), `test/k3d/checks.sh`, `test/k3d/test.sh`, and `test/k3d/duplicate.sh` in POSIX `sh`, and verify
      `just test k3d` passes on all compatibility images
- [x] 4.2 Create `test/k3d/scenarios.json`, `test/k3d/fixture_curl.sh`, and scenario scripts
      (`fail_options_and_platform`, `test_version_explicit`, `test_version_leading_v`,
      `test_cluster_mode_on_without_docker`, `test_dind_cluster_lifecycle`, `test_dind_custom_options_and_config`,
      `test_dood_networking`), and verify `just test-scenarios k3d` passes

## 5. Final verification and pull request readiness

- [x] 5.1 Run `just check`, `just test k3d`, `just test-scenarios k3d`, and `just affected` locally and verify all
      checks and container scenarios pass
- [x] 5.2 Push to PR #221, verify all CI checks pass, record the Validation results and commit permalinks in PR #221,
      and mark PR #221 ready for review
