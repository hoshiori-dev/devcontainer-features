# Design

## Context

See `proposal.md` for motivation and scope. The feature combines three patterns already established in this collection:

- a static release binary installed atomically to `/usr/local/bin`, with `latest` read from GitHub's latest-release
  redirect without following it and verified against upstream's SHA-256 checksum list, as in the `betterleaks` and `k3d`
  designs;
- offline shell completion generation for bash, zsh, and fish into system directories without installing shells or
  modifying user rc files, as in the `k3d` and `mise` designs; and
- a lightweight lifecycle hook reading build-time options from a root-owned file under `/usr/local/share/<id>-feature/`,
  as in the `k3d` design.

Upstream facts this change relies on, verified on 2026-12-21 against `github.com/evilmartians/lefthook` (`v2.1.15`,
`v2.2.4`, `v2.3.3`) and `https://lefthook.dev/llms.txt`:

- **Releases and tags:** Lefthook publishes SemVer tags `v<MAJOR>.<MINOR>.<PATCH>` (latest observed `v2.3.3`).
  `https://github.com/evilmartians/lefthook/releases/latest` redirects over HTTPS to
  `https://github.com/evilmartians/lefthook/releases/tag/v<version>`.
- **Assets and checksums:** Each release at `https://github.com/evilmartians/lefthook/releases/download/v<version>/`
  publishes `lefthook_checksums.txt` (SHA-256, `<64-hex>  <filename>`) alongside gzip-compressed static Go binaries
  (`CGO_ENABLED=0` in `.goreleaser.yml`): `lefthook_<version>_Linux_x86_64.gz` (~5.9 MB) and
  `lefthook_<version>_Linux_arm64.gz` (~5.3 MB), plus raw binaries (~14–15 MB) and `.deb`/`.rpm`/`.apk` packages. GitHub
  release downloads redirect over HTTPS to `release-assets.githubusercontent.com`. Upstream publishes no GPG signature,
  Sigstore bundle, or GitHub attestation for `lefthook_checksums.txt`.
- **Packaging build tags vs release binary:** Upstream's `.goreleaser.yml` compiles `.deb`/`.rpm`/`.apk` with
  `-tags no_self_update,no_telemetry`, while the standalone Linux binaries omit those tags. Telemetry remains strictly
  opt-in (`telemetry.metrics` defaults to `false`; `OTEL_*` variables alone do not enable it), and
  `/usr/local/bin/lefthook` is root-owned (`0755`), preventing non-root `lefthook self-update` from overwriting it.
- **Version output:** `cmd/version.go` and `internal/version/version.go` print `<MAJOR>.<MINOR>.<PATCH>` (without a
  leading `v`) for `lefthook version`.
- **Shell completions and `2.1.15` baseline:** `cmd/lefthook.go` enables `urfave/cli/v3` `EnableShellCompletion`
  (`lefthook completion bash|zsh|fish`). Commit `c465ca8` (`cmd/completion_test.go`, regression for
  `evilmartians/lefthook#1430` / `#1527`), included starting in `v2.1.15`, guards against invalid `(string=` Go
  default-value syntax in generated fish completions.
- **Config discovery (`internal/config/loader.go`, `FindPrimary`):** If `LEFTHOOK_CONFIG` is non-empty, Lefthook checks
  only that path (relative to repo root when not absolute) and does not fall back when missing. Otherwise it searches
  repo root for `lefthook`, `.lefthook`, `.config/lefthook`, then `lefthook-local`, `.lefthook-local`,
  `.config/lefthook-local`, across extensions `.yml`, `.yaml`, `.json`, `.jsonc`, and `.toml`.
- **`lefthook install` and `check-install` behavior (`internal/command/install.go`, `check_install.go`):**
  - If no primary config exists and `LEFTHOOK_CONFIG` is empty, `lefthook install` automatically creates a blank
    `lefthook.yml`.
  - If a non-default local or global `core.hooksPath` is configured, plain `lefthook install` refuses and prints
    instructions for `--force` or `--reset-hooks-path`.
  - `lefthook install` also syncs declared `remotes:` repositories and generates declared `ai:` provider hook files.
  - `lefthook check-install` exits `0` when config exists and hooks are synchronized, `1` otherwise.

## Goals / Non-Goals

**Goals (constraints and invariants):**

- **POSIX `sh` for shipped scripts:** `install.sh` (`#!/bin/sh`, `set -eu`) and `scripts/prepare.sh` (`#!/bin/sh`,
  `set -eu`) run on Alpine without bash (`shell-style.md`). Checked by shellcheck in `just check` and the `alpine:3.24`
  test job.
- **Validate before changing the image:** Option syntax and minimums, architecture (`x86_64` / `aarch64`), distribution
  family, matched package manager when a prerequisite is missing, and regular-file sanity of all managed target paths
  are checked before running a package manager or making any network call. Checked by `fail_contract`.
- **HTTPS-only bounded downloads:** Every `curl` invocation uses `--proto '=https'` (and `--proto-redir '=https'` on
  redirected asset downloads); `releases/latest` is read via `HEAD` without following redirects. Checked by inspection
  and by the `curl` stand-in in `fail_contract`.
- **Verify before decompressing or installing:** Require exactly one entry matching `lefthook_<version>_Linux_<arch>.gz`
  in `lefthook_checksums.txt`, verify its SHA-256 digest, confirm `lefthook version` matches `<version>`, and stage
  before atomic move so failures leave prior state untouched. Checked by `fail_contract`.
- **Never trigger blank config creation or force hook paths:** `prepare.sh` checks `git rev-parse --show-toplevel` and
  matches Lefthook's config discovery rules before invoking `lefthook`, runs `lefthook check-install` before plain
  `lefthook install`, and never passes `--force` or `--reset-hooks-path` or modifies `~/.gitconfig`. Checked by
  `test_prepare_hooks`.
- **Zero `$HOME` writes or extra container privileges at build time:** No `dependsOn`, `containerEnv`, `mounts`,
  `privileged`, `capAdd`, `securityOpt`, `init`, `entrypoint`, or IDE `customizations`. Checked by `test.sh` and
  metadata inspection.

**Non-Goals:**

- Pre-releases, releases earlier than `2.1.15`, or partial version selectors (`2.2`).
- Architectures other than `amd64` (`x86_64`) and `arm64` (`aarch64`).
- Linux distribution families outside Debian/Ubuntu (`apt-get`), Fedora (`dnf`), and Alpine (`apk`).
- Automated `--force` or `--reset-hooks-path` handling for `core.hooksPath` conflicts.
- Automated `git config --global --add safe.directory` updates.
- Multi-repository or subdirectory workspace hook discovery.
- Setting `LEFTHOOK*` environment variables or bundling third-party editor extensions.

## Decisions

### Option interface

| Name           | Type     | Default    | Enum or proposals              | Meaning                                                                                                                  |
| -------------- | -------- | ---------- | ------------------------------ | ------------------------------------------------------------------------------------------------------------------------ |
| `version`      | `string` | `"latest"` | proposals `["latest","2.2.4"]` | Lefthook release to install: `latest`, or an exact `MAJOR.MINOR.PATCH` release (`2.1.15` or later, optional leading `v`) |
| `installHooks` | `string` | `"auto"`   | enum `["auto","on","off"]`     | Whether `postCreateCommand` prepares workspace Git hooks: `auto` (skip/warn), `on` (require), or `off` (CLI only)        |

- **`version` default `"latest"`, second proposal `"2.2.4"`.** Consumers normally want the latest stable release;
  `2.2.4` is an older published v2 release so `duplicate.sh` exercises upgrading to `latest` while staying above the
  `2.1.15` floor. Rejected: `2.1.15` as proposal (covered by `test_version_floor`; an older baseline is a weaker README
  suggestion), or `2.3.3` (matches `latest`, leaving the replacement path untested).
- **`installHooks` default `"auto"`, enum `["auto","on","off"]`.** Matches the `k3d` feature's `clusterMode` pattern:
  workspaces with a Lefthook config get hooks automatically, non-Git or unconfigured workspaces exit `0` cleanly, `on`
  lets strict teams fail creation when setup is broken, and `off` gives CLI-only installs.
- **Rejected option shapes:**
  - `autoInstall` (`boolean`): cannot distinguish strict failure (`on`) from best-effort workspace preparation (`auto`).
  - `hooksPathAction` (`none`/`reset`/`force`): silently overriding or deleting a repository's or user's
    `core.hooksPath` can break other hook managers; conflicts should fail or warn visibly for the developer to resolve.
  - `safeDirectory` (`boolean`): widening global Git trust automatically in `postCreateCommand` weakens Git's ownership
    protection across repositories.

### Release source, asset format, and verification

Download `lefthook_<version>_Linux_<arch>.gz` (`x86_64` or `arm64`) and `lefthook_checksums.txt` from
`https://github.com/evilmartians/lefthook/releases/download/v<version>/`.

- **Why `.gz` static binary + `lefthook_checksums.txt`:** One single `CGO_ENABLED=0` static Go binary works on both
  glibc (Debian, Ubuntu, Fedora) and musl (Alpine), avoiding separate package-manager paths, third-party repositories,
  and per-distro version lag. The `.gz` asset is ~2.6× smaller than the raw binary while requiring only `gzip`.
- **Rejected alternatives:**
  - Distribution `.deb`/`.rpm`/`.apk` assets: require separate install/uninstall and downgrade paths per distro family
    and do not simplify idempotent version checks.
  - `npm` / `gem` / `pip` / `go install`: introduce language-runtime dependencies unrelated to Lefthook's single-binary
    distribution.
  - GitHub REST API for `latest` resolution: subject to unauthenticated IP rate limits on shared CI runners; `HEAD`
    redirect on `releases/latest` avoids API quotas.
- **Trust note:** Upstream publishes `lefthook_checksums.txt` without GPG/Sigstore signatures or GitHub attestations, so
  checksum verification relies on TLS to GitHub origins (recorded as an accepted risk in `specs/lefthook/spec.md`).

### Workspace preparation hook (`postCreateCommand`)

- **Why `postCreateCommand` over `postStartCommand`:** Runs once after the workspace, dotfiles, and user environment are
  ready. Re-running on every container start would re-install hooks after a developer intentionally runs
  `lefthook uninstall` and adds startup latency on configs using `remotes:`. In normal use, Lefthook itself keeps hooks
  synchronized on Git hook execution unless `no_auto_install` is set.
- **Guard ordering in `prepare.sh`:**
  1. Read `INSTALL_HOOKS` from `/usr/local/share/lefthook-feature/config` (root-owned `0644`); exit `0` if `off`.
  2. Verify `git` is available and capture `git rev-parse --show-toplevel` (distinguishing `dubious ownership` /
     `safe.directory` from non-Git directory).
  3. Match upstream `FindPrimary` rules before calling `lefthook`: honor `LEFTHOOK_CONFIG` exclusively when non-empty
     (resolving relative paths against repo root); otherwise check the six primary/local base names across the five
     extensions at repo root.
  4. Run `lefthook check-install`; skip `lefthook install` if exit `0`.
  5. Otherwise run plain `lefthook install` without `--force` or `--reset-hooks-path`.
- **Error policy:** Missing `git`, non-Git dir, or missing config logs and exits `0` in `auto` and exits non-zero in
  `on`. `safe.directory` errors or `lefthook install` failures warn to stderr with remediation guidance and exit `0` in
  `auto`, and exit non-zero in `on`.

### Prerequisites and platforms

Install only missing prerequisites from the image's configured repositories in a single transaction and clean caches
afterward:

| Family            | Packages                                                                       |
| ----------------- | ------------------------------------------------------------------------------ |
| Debian and Ubuntu | `curl`, `ca-certificates`, `gzip`, `coreutils` (if `sha256sum` missing), `git` |
| Fedora            | `curl`, `ca-certificates`, `gzip`, `coreutils` (if `sha256sum` missing), `git` |
| Alpine            | `curl`, `ca-certificates`, `gzip`, `coreutils` (if `sha256sum` missing), `git` |

### Dependencies

Declare `installsAfter: ["ghcr.io/devcontainers/features/common-utils", "ghcr.io/devcontainers/features/git"]` and no
`dependsOn`. Soft ordering lets users pair `devcontainers/features/git` when they want a specific Git version while
keeping minimal images working via the distro `git` package when absent.

### Tests

- **`test.sh`** (every compatibility image as its remote user): `command -v lefthook` -> `/usr/local/bin/lefthook`
  (`0755 root`), `lefthook version` matches the latest-release redirect, `git --version` succeeds, all three completion
  files (`0644 root`) match `lefthook completion <shell>` and fish completion lacks `(string=`, no `bash-completion`,
  `zsh`, or `fish` installed by the feature, clean `$HOME` directories, `/usr/local/share/lefthook-feature/config` holds
  `auto`, `prepare.sh` is executable (`0755 root`), empty package caches, and no temp/staged residue.
- **`duplicate.sh`** (every compatibility image): installs `version: "2.2.4"` and `installHooks: "off"`, then defaults
  (`version: "latest"`, `installHooks: "auto"`). Asserts newer version, matching completions, and config updated to
  `auto`.
- **Scenarios** (`scenarioArchitectures: ["amd64", "arm64"]`):
  - `test_version_floor` (`alpine:3.24`, `version: "v2.1.15"`): leading `v`, minimum baseline, static arm64/amd64 binary
    on musl, valid fish completion without `(string=`.
  - `test_prepare_hooks` (`mcr.microsoft.com/devcontainers/base:ubuntu24.04`, defaults): exercises `prepare.sh` across:
    1. non-Git directory (`auto` exits `0`, `on` exits non-zero);
    2. Git repo with no config (`auto` exits `0`, `on` exits non-zero, **no** `lefthook.yml` created);
    3. Git repo with `lefthook.yml` (installs hook, `lefthook check-install` exits `0`, second run skips reinstall);
    4. `LEFTHOOK_CONFIG` pointing to existing file (works) and missing file (does not fall back, creates no
       `lefthook.yml`);
    5. non-default `core.hooksPath` (`auto` warns and exits `0`, `on` exits non-zero, path untouched);
    6. repository owned by another user triggering `dubious ownership` (`auto` warns with `safe.directory` hint and
       exits `0`, `on` exits non-zero, `~/.gitconfig` untouched);
    7. `installHooks: "off"` skips workspace checks and exits `0`.
  - `fail_contract` (`debian:12`, defaults): uses `curl`/`uname` stand-ins to test invalid/below-floor/malformed
    `version`, invalid `installHooks`, bad `latest` redirect, missing asset/checksums, duplicate or missing checksum
    entry, SHA-256 mismatch, version mismatch in extracted binary, unsupported arch/distro/missing pm, non-regular
    target paths, failed second-install rollback, and same-version reinstall skipping download while keeping binary
    inode/mtime and updating `config`.

## Security review

- **Downloads:** HTTPS only (`--proto '=https'`, `--proto-redir '=https'`) from `github.com` and
  `release-assets.githubusercontent.com`; no remote script execution.
- **Verification:** Single unique SHA-256 match in `lefthook_checksums.txt` before decompression and version check
  before atomic move. Upstream provides no signature/attestation, so TLS integrity is documented as an accepted risk in
  `specs/lefthook/spec.md`.
- **Workspace execution boundary:** `prepare.sh` runs only on explicit container creation as the remote user (never as
  root at build time), never creates blank configs, never forces `core.hooksPath`, never loosens `safe.directory`, and
  can be disabled with `installHooks: "off"`. Because `lefthook install` can fetch `remotes:` and emit `ai:` hook files
  declared in a repo's config, that behavior is stated as an accepted risk in `specs/lefthook/spec.md`.
- **Root-owned artifacts:** Binary (`0755`), completions (`0644`), `prepare.sh` (`0755`), and `config` (`0644`) are
  owned by root, preventing unprivileged `lefthook self-update` or tampering with the feature's build-time mode.

## Supported images

Planned `test/lefthook/compatibility.json` with `"scenarioArchitectures": ["amd64", "arm64"]`:

| Image                                              | Architectures | Why                                                                |
| -------------------------------------------------- | ------------- | ------------------------------------------------------------------ |
| `mcr.microsoft.com/devcontainers/base:ubuntu24.04` | amd64, arm64  | Common dev container base; `remoteUser: "vscode"`, `git` present   |
| `debian:12`                                        | amd64, arm64  | Minimal `apt-get` image missing `curl`, CA certificates, and `git` |
| `alpine:3.24`                                      | amd64, arm64  | musl C library, `apk`, BusyBox userland, POSIX `sh` without bash   |
| `fedora:44`                                        | amd64, arm64  | `dnf` family                                                       |

## URL inventory

All network requests made by `install.sh` occur at build time; `scripts/prepare.sh` makes no direct HTTP requests
(though `lefthook install` may contact repositories declared in a workspace's `remotes:`).

| URL                                                                                                        | Purpose              | When                                           | Verification                                                                          |
| ---------------------------------------------------------------------------------------------------------- | -------------------- | ---------------------------------------------- | ------------------------------------------------------------------------------------- |
| `https://github.com/evilmartians/lefthook/releases/latest`                                                 | Resolve `latest` tag | Build, only for `latest` (and in tests)        | TLS; `HEAD` redirect tag must match `v<MAJOR>.<MINOR>.<PATCH>` `>= 2.1.15`            |
| `https://github.com/evilmartians/lefthook/releases/download/v<version>/lefthook_checksums.txt`             | SHA-256 checksums    | Build, unless target version already installed | TLS (unsigned upstream; accepted risk in spec)                                        |
| `https://github.com/evilmartians/lefthook/releases/download/v<version>/lefthook_<version>_Linux_<arch>.gz` | Release binary       | Build, unless target version already installed | HTTPS redirect (`release-assets.githubusercontent.com`); SHA-256 + `lefthook version` |

## Risks / Trade-offs

- **[Unsigned `lefthook_checksums.txt` and `releases/latest` redirect]** → Relies on TLS to GitHub origins (accepted in
  spec); users needing deterministic builds pin `version`.
- **[Standalone release binary lacks `no_self_update`/`no_telemetry` build tags]** → Telemetry is strictly opt-in and
  off by default; root ownership of `/usr/local/bin/lefthook` prevents unprivileged `self-update`. Documented in
  `NOTES.md`.
- **[`lefthook install` can fetch `remotes:` or generate `ai:` provider hook files]** → Standard upstream behavior when
  a workspace explicitly configures them; hook `run:` commands are not executed during install, and
  `installHooks: "off"` disables preparation completely.
- **[`postCreateCommand` runs once and does not re-run after manual `uninstall` or later clones]** → Intentional to
  respect developer changes; `NOTES.md` documents running `lefthook install` manually when needed.
