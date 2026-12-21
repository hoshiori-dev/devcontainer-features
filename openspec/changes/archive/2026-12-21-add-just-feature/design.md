# Design

## Context

See `proposal.md` - Why. The feature follows established collection patterns:

- a release binary installed atomically to `/usr/local/bin`, with `latest` read from GitHub's latest-release redirect
  without following it, as in `uv`, `betterleaks`, and `mise`;
- a `SHA256SUMS` file downloaded beside the archive and checked for a single matching entry over HTTPS/TLS, as in `glab`
  and `betterleaks`;
- offline generation of bash, zsh, and fish completions plus a manual page at system paths without installing shells,
  `bash-completion`, or `man`, as in `mise`; and
- POSIX `#!/bin/sh` (`set -eu`) supporting all five Linux families (`apt-get`, `dnf`, `apk`, `zypper`, `pacman`).

Upstream facts verified on 2026-12-21 against `casey/just` (`1.37.0`, `1.59.0`, `1.60.0`) and
`https://just.systems/man/en/`:

- **Tags and `latest` redirect:** Release tags have no leading `v` (for example `1.37.0`, `1.59.0`, `1.60.0`).
  `https://github.com/casey/just/releases/latest` answers `302` to `HEAD` with
  `location: https://github.com/casey/just/releases/tag/1.60.0`.
- **Release archives and checksums:** Each release from `1.37.0` onward publishes `SHA256SUMS` (`<64-hex>  <filename>`)
  alongside statically linked musl archives (`just-<version>-x86_64-unknown-linux-musl.tar.gz` and
  `just-<version>-aarch64-unknown-linux-musl.tar.gz`). Releases `1.36.0` and earlier do not publish `SHA256SUMS`. No GPG
  signature, Sigstore bundle, or GitHub Artifact Attestation exists (the GitHub attestations API returns `404` for the
  `1.60.0` `x86_64` archive). GitHub release asset URLs redirect over HTTPS to `release-assets.githubusercontent.com`.
- **Archive layout and offline generation:** Both `1.37.0` and `1.60.0` tarballs contain `just`, `just.1`, and
  `completions/just.{bash,zsh,fish,elvish,nu,powershell}`. Verified on `1.59.0` that `just --completions bash`,
  `just --completions zsh`, `just --completions fish`, and `just --man` are byte-for-byte identical to the corresponding
  files inside the archive. Generating completions from the verified binary also allows toggling `installCompletions`
  from `false` to `true` on the same installed version without re-downloading the archive.
- **No glibc requirement:** Because upstream ships static musl builds for Linux, the same archive runs on both glibc and
  musl distributions without probing `getconf GNU_LIBC_VERSION`.
- **Editor integrations:** The VS Code extension (`nefrob.vscode-just-syntax`), JetBrains plugin (`18658-just`), and
  `just-lsp` listed in upstream's editor support docs are community-maintained rather than first-party `casey/just`
  releases.

## Goals / Non-Goals

**Goals (constraints and invariants):**

- **`install.sh` is POSIX `#!/bin/sh` with `set -eu`**, since Alpine ships no bash (`shell-style.md`). Checked by
  shellcheck in `just check` and by the `alpine:3.24` compatibility test.
- **Validate before any change:** option syntax and minimum (`>= 1.37.0`), architecture (`x86_64`/`aarch64`),
  distribution family (`/etc/os-release`), and non-regular target path checks all run before any package manager call or
  network request. Checked by `fail_contract`.
- **HTTPS-only requests bounded to the URL inventory:** every `curl` invocation sets `--proto '=https'` (and
  `--proto-redir '=https'` where GitHub redirects); `releases/latest` is read with `--head` without following redirects.
  Checked by code inspection against the URL inventory and by the `curl` stand-in in `fail_contract`.
- **Verify before use:** nothing is extracted or executed until `SHA256SUMS` holds one entry for the target archive and
  the archive's SHA-256 digest matches; the extracted `just` binary must report `just <version>` before staging any
  target file. Checked by `fail_contract`.
- **Stage everything, then rename:** `/usr/local/bin/just`, `/usr/local/share/man/man1/just.1`, and (when enabled) the
  three completion files are staged beside their destinations and moved atomically into place only after verification
  and generation succeed; disabling `installCompletions` removes the completion files only after target checks pass.
  Checked by `fail_contract` and `duplicate.sh`.
- **Stateless and minimal:** no `containerEnv`, no `mounts`, no `onCreateCommand`, no `dependsOn`, no `customizations`,
  no writes under `$HOME`, and no edits to `/etc/*rc`. Checked by `test.sh` and metadata inspection.

**Non-Goals:**

- Installing `fzf`, `just-lsp`, or other companion tools.
- Declaring third-party VS Code or JetBrains extensions in `customizations`.
- Setting `JUST_*` environment variables, creating a persistent volume, or modifying user dotfiles.
- Installing completions for `elvish`, `nushell`, or `powershell` (not standard Linux dev container shells).
- Releases earlier than `1.37.0`, pre-releases, or architectures other than `amd64` and `arm64`.

## Decisions

### Option interface

| Name                 | Type      | Default    | Enum or proposals               | Meaning                                                                                                   |
| -------------------- | --------- | ---------- | ------------------------------- | --------------------------------------------------------------------------------------------------------- |
| `version`            | `string`  | `"latest"` | proposals `["latest","1.59.0"]` | The `just` release to install: `latest`, or `MAJOR.MINOR.PATCH` (`1.37.0` or newer, optional leading `v`) |
| `installCompletions` | `boolean` | `true`     | —                               | Whether to install bash, zsh, and fish completion scripts                                                 |

- **`version` default `"latest"`, second proposal `"1.59.0"`.** Most developers want current `just` syntax and features;
  reproducible setups pin an exact release. Proposal `1.59.0` is an older published release (and differs from current
  `latest`, `1.60.0`), so `duplicate.sh` exercises upgrading to `latest` cleanly. Optional single leading `v` is
  accepted and stripped for consistency with `glab`, `betterleaks`, and `mise`, even though upstream tags omit `v`.
- **`installCompletions` default `true`.** System completion files are tiny, lazy-loaded, require no extra packages, and
  improve interactive DX; setting `false` lets minimal images skip or remove them.
- **Rejected option shapes:**
  - `installFzf` / `installLsp`: adds unrelated upstream dependencies and supply-chain surface when `NOTES.md` can
    direct users who want `--choose` or LSP support.
  - `installEditorExtensions`: Feature options cannot conditionally alter `customizations`, and no first-party editor
    extension exists.
  - `globalJustfile` / `chooser` / `shell`: user- or project-specific configuration that belongs in dotfiles or
    `justfile` settings, not an image feature.
  - Partial `MAJOR.MINOR` selectors or skipping checksum verification: incompatible with reproducible pinning and
    collection policy.

### Release source, verification, and static musl archive

Download `SHA256SUMS` and `just-<version>-<arch>-unknown-linux-musl.tar.gz` from
`https://github.com/casey/just/releases/download/<version>/` over HTTPS. Verify that `SHA256SUMS` contains one entry
matching the archive filename and that the SHA-256 digest equals it before extracting only `just` and `just.1`.

- **Why static musl `.tar.gz` + `SHA256SUMS`:** Works identically on glibc and musl images across all five Linux
  families with zero runtime C-library dependencies, requires only standard CLI tools (`curl`, `tar`, `gzip`,
  `sha256sum`), and avoids third-party repositories or unverified install scripts.
- **Rejected alternatives:**
  - `curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh | bash`: runs an unpinned remote shell script.
  - Distro packages (`apt`, `dnf`, `apk`, `zypper`, `pacman`): inconsistent versions across distros and cannot pin an
    arbitrary upstream release.
  - `cargo install just` / `pipx install rust-just`: requires a Rust toolchain or Python runtime not guaranteed in
    minimal images, and is much slower than fetching the prebuilt static binary.
  - Relying on GitHub's asset `digest` API field: requires querying the rate-limited REST API and is optional rather
    than replacing `SHA256SUMS` (`feature-authoring.md`).

### Resolving `latest` and minimum version `1.37.0`

- **`latest` resolution:** Send an HTTPS `HEAD` request to `https://github.com/casey/just/releases/latest` without
  following redirects (`--head --output /dev/null --write-out '%{redirect_url}'`), verify the location starts with
  `https://github.com/casey/just/releases/tag/`, strip optional query/fragment/trailing slash, and require a bare
  `MAJOR.MINOR.PATCH` tag (no leading `v`, no leading zeros) at or above `1.37.0`. Rejected: GitHub REST API, which hits
  anonymous rate limits on shared CI runners.
- **Minimum `1.37.0`:** First upstream release publishing `SHA256SUMS` alongside both `x86_64` and `aarch64` static musl
  archives.

### Completions and manual page

- **Completions (`installCompletions`):** When `true`, generate offline via `/usr/local/bin/just --completions <shell>`
  (or the staged binary when installing a new version) and install mode `0644` owned by root to:
  - `/usr/local/share/bash-completion/completions/just`
  - `/usr/local/share/zsh/site-functions/_just`
  - `/usr/share/fish/vendor_completions.d/just.fish` Matches the `mise` and `rclone` system completion layout.
    Generating from the binary keeps `installCompletions:
  false -> true` on the same version download-free, and
    verified on `1.59.0` to be byte-for-byte identical to the archive's `completions/just.{bash,zsh,fish}`.
- **Manual page:** Extract `just.1` from the verified tarball on fresh/replacement installs, or generate via
  `/usr/local/bin/just --man` on a same-version reinstall if missing, and install as `/usr/local/share/man/man1/just.1`
  (`0644`, root) regardless of `installCompletions`.

### Prerequisites and platforms

Install only missing prerequisites from the image's configured repositories in a single transaction, cleaning caches
afterward:

| Family            | Packages                                                                               |
| ----------------- | -------------------------------------------------------------------------------------- |
| Debian and Ubuntu | `curl`, `ca-certificates`, `tar`, `gzip`, `coreutils` (if `sha256sum` missing)         |
| Fedora and RHEL   | `curl`, `ca-certificates`, `tar`, `gzip`, `coreutils` (if `sha256sum` missing)         |
| Alpine            | `curl`, `ca-certificates`, `tar`, `gzip`, `coreutils` (if `sha256sum` missing)         |
| openSUSE and SUSE | `curl`, `ca-certificates-mozilla`, `tar`, `gzip`, `coreutils` (if `sha256sum` missing) |
| Arch Linux        | `curl`, `ca-certificates`, `tar`, `gzip`, `coreutils`, via `pacman -Syu --needed`      |

No `gpg` package is needed because upstream publishes no OpenPGP signature.

### No default editor extension

Because `nefrob.vscode-just-syntax`, JetBrains plugin `18658-just`, and `just-lsp` are community-maintained rather than
first-party `casey/just` releases, `devcontainer-feature.json` declares no `customizations` (matching `mise` and
`2026-10-21-improve-editor-customizations`). `NOTES.md` briefly lists them as optional project choices.

### Planned tests

- **`test.sh`**, on every compatibility image as its remote user:
  - `command -v just` resolves to `/usr/local/bin/just` (regular file, `755 root`), `just --version` matches the
    latest-release redirect, and running a temporary `justfile` succeeds;
  - `/usr/local/share/man/man1/just.1` (`644 root`) matches `just --man`, and the three completion files (`644 root`)
    match `just --completions <shell>`;
  - clean `$HOME` and `/root`, no `JUST_*` environment variables, and clean package-manager caches / no build leftovers.
- **`duplicate.sh`**, on every compatibility image: installs `version: "1.59.0"`, `installCompletions: false`, then
  defaults (`version: "latest"`, `installCompletions: true`). Asserts `latest` version, updated `just.1`, and all three
  completion files present and matching `latest`.
- **Scenarios** (`scenarioArchitectures: ["amd64", "arm64"]`):
  - `test_version_floor` (`alpine:3.24`, `version: "v1.37.0"`): leading `v`, minimum release, BusyBox userland,
    `just.1`, and completions.
  - `test_completions_disabled` (`mcr.microsoft.com/devcontainers/base:ubuntu24.04`, `installCompletions: false`): all
    three completion files absent while `just` and `just.1` are installed.
  - `fail_contract` (`debian:12`, defaults): runs `install.sh` with `curl`/`uname` stand-ins to verify invalid option
    rejections (`version`, `installCompletions`), version below `1.37.0`, malformed/non-tag/`v`-prefixed `latest`
    redirects, missing release/archive, missing/duplicate/mismatched `SHA256SUMS`, binary version mismatch, unsupported
    architecture/distro/missing package manager, non-regular target paths, failed second-install rollback, same-version
    skip preserving inode/mtime, same-version `installCompletions` toggling without download, missing `just.1`
    regeneration, and unreadable existing binary replacement.

## Security review

- **Downloads:** All requests use HTTPS (`--proto '=https'`, `--proto-redir '=https'` on redirects) to `github.com` and
  `release-assets.githubusercontent.com`; no script is piped to a shell.
- **Verification:** `SHA256SUMS` must hold a single entry for the target archive and match its SHA-256 digest before
  extraction; only `just` and `just.1` are extracted and `just --version` is checked before staging. Both the
  `releases/latest` redirect and unsigned `SHA256SUMS` rely on TLS alone (accepted risks documented in
  `specs/just/spec.md`).
- **Isolation:** The feature sets no environment variables, creates no mounts or lifecycle hooks, touches no user home
  directories or shell rc files, and installs no companion binaries or editor extensions.
- **Runtime note:** `just` executes user-authored `justfile` recipes; this feature neither adds nor runs any `justfile`
  at build time.

## Supported images

Planned `test/just/compatibility.json` with `"scenarioArchitectures": ["amd64", "arm64"]`:

| Image                                              | Architectures | Why                                                              |
| -------------------------------------------------- | ------------- | ---------------------------------------------------------------- |
| `mcr.microsoft.com/devcontainers/base:ubuntu24.04` | amd64, arm64  | Common dev container base; `remoteUser: "vscode"`                |
| `debian:12`                                        | amd64, arm64  | Minimal `apt-get` image missing `curl` and CA certificates       |
| `fedora:44`                                        | amd64, arm64  | `dnf` family                                                     |
| `almalinux:10`                                     | amd64, arm64  | RHEL derivative via `ID_LIKE`                                    |
| `alpine:3.24`                                      | amd64, arm64  | musl C library, `apk`, BusyBox userland, POSIX `sh` without bash |
| `opensuse/leap:16.0`                               | amd64, arm64  | `zypper` family, `ca-certificates-mozilla`                       |
| `archlinux:latest`                                 | amd64         | `pacman -Syu` upgrade path; upstream publishes amd64 only        |

## URL inventory

All network requests made by `install.sh` occur at build time.

| URL                                                                                                         | Purpose              | When                                           | Verification                                                              |
| ----------------------------------------------------------------------------------------------------------- | -------------------- | ---------------------------------------------- | ------------------------------------------------------------------------- |
| `https://github.com/casey/just/releases/latest`                                                             | Resolve `latest` tag | Build, only for `latest` (and in tests)        | TLS; `HEAD` redirect tag must be bare `MAJOR.MINOR.PATCH >= 1.37.0`       |
| `https://github.com/casey/just/releases/download/<version>/SHA256SUMS`                                      | Archive checksums    | Build, unless target version already installed | TLS; unsigned (accepted in spec)                                          |
| `https://github.com/casey/just/releases/download/<version>/just-<version>-<arch>-unknown-linux-musl.tar.gz` | Release archive      | Build, unless target version already installed | HTTPS redirect (`release-assets.githubusercontent.com`); SHA-256 verified |

## Risks / Trade-offs

- **[Unsigned `SHA256SUMS` and `releases/latest` redirect]** → Relies on TLS alone (accepted in `specs/just/spec.md`);
  users requiring strict reproducibility pin an exact `version`.
- **[Upstream changes completion syntax or `--completions` output]** → Generating completions offline from the verified
  binary keeps them matched to the installed release.
- **[`just --choose` requires an external chooser]** → `fzf` is not installed by this feature; `NOTES.md` explains
  installing `fzf` or setting `JUST_CHOOSER`.
- **[Arch Linux missing-prerequisite upgrade]** → Documented in `specs/just/spec.md` and `NOTES.md`; unchanged from `uv`
  and `mise`.
