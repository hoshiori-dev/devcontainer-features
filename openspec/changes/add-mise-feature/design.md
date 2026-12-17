# Design

## Context

See proposal.md - Why. The feature combines four patterns already established in the collection, and what matches them
is named rather than repeated:

- a release binary installed atomically to `/usr/local/bin`, with `latest` read from GitHub's latest-release redirect
  without following it, as in the `uv`, `lean`, and `opentofu` designs;
- an OpenPGP clearsigned `SHASUMS256` list verified in a temporary directory via `gpg --dearmor` and `gpg --decrypt`
  against a pinned primary fingerprint, as in the `rclone` and `claude-code` designs;
- a per-dev-container named volume made writable through a dedicated system group (`mise`) and initialized/repaired at
  container creation by `onCreateCommand`, as in the `uv` and `lean` designs; and
- offline generation of bash, zsh, and fish completion scripts plus a login-shell `/etc/profile.d` snippet, as in the
  `rclone`, `uv`, and `deno` designs.

The interface was agreed with the maintainer before this change and is recorded in issue #218: feature id `mise`;
options `version` (default `"latest"`) and `activateShell` (default `true`); no build-time tool installation;
`MISE_DATA_DIR`, `MISE_CACHE_DIR`, and `MISE_STATE_DIR` backed by `/var/lib/mise` while leaving `MISE_CONFIG_DIR` and
`MISE_TRUSTED_CONFIG_PATHS` unset; shims prepended to `PATH`; interactive shell activation controlled by
`activateShell`; completions and man page installed; `mise self-update` disabled; and no default editor extension.

Upstream facts this change relies on, verified on 2026-12-16 against `github.com/jdx/mise` (`v2026.9.0`, `v2026.11.16`,
`v2026.12.10`), `https://mise.jdx.dev`, `https://mise.jdx.dev/llms.txt`, and `https://mise.jdx.dev/gpg-key.pub`:

- **Releases and tags:** mise uses CalVer tags `v<YYYY>.<M>.<PATCH>` (for example `v2026.9.0`, `v2026.11.16`,
  `v2026.12.10`) without leading zeros. `https://github.com/jdx/mise/releases/latest` answers `302` to `HEAD` with
  `location: https://github.com/jdx/mise/releases/tag/v2026.12.10`.
- **Signing key and checksums:** `https://mise.jdx.dev/gpg-key.pub` answers `200` directly without redirecting and holds
  one RSA-4096 primary public key (fingerprint `24853EC9F655CE80B48E6C3A8B81C9D17413A06D`, UID
  `mise releases <release@mise.jdx.dev>`, expiring 2028-01-02) with one encryption subkey. Each release at
  `https://github.com/jdx/mise/releases/download/v<version>/` publishes `SHASUMS256.asc` (an OpenPGP clearsigned
  message, `Hash: SHA512`, listing `<64-hex>  ./<asset-name>`) alongside `SHASUMS256.txt`, `SHASUMS256.txt.minisig`, and
  platform archives (`.tar.gz`, `.tar.xz`, `.tar.zst`). GitHub download URLs redirect (`302`) over HTTPS to
  `release-assets.githubusercontent.com`.
- **GnuPG without `gpg-agent`:** As recorded in the `rclone` design, minimal `gpg` packages on Debian and Alpine omit
  `gpg-agent`, causing `gpg --import` to fail; `gpg --show-keys --with-colons`, `gpg --dearmor`, and
  `gpg --no-default-keyring --keyring ... --decrypt` run cleanly without `gpg-agent`. On `v2026.12.10`, GnuPG reports
  `VALIDSIG` with primary fingerprint `24853EC9F655CE80B48E6C3A8B81C9D17413A06D` and decrypts the signed text with
  `./mise-v<version>-<target>.tar.gz` entries.
- **Archives and binaries:** `mise-v2026.12.10-linux-x64.tar.gz` is 66 MB (glibc 2.18+ dynamic executable, ~214 MB
  unpacked) and `mise-v2026.12.10-linux-x64-musl.tar.gz` is 60 MB (static-pie executable). Each `.tar.gz` contains
  `mise/bin/mise`, `mise/bin/mise.d` (a companion directory not needed at runtime for `mise` CLI),
  `mise/man/man1/mise.1`, `mise/share/fish/vendor_conf.d/mise-activate.fish`, `mise/LICENSE`, and `mise/README.md`.
- **Version, target triple, completions, and self-update:**
  - `mise --version` prints `<version> linux-<arch> (<YYYY>-<MM>-<DD>)` for both glibc and musl builds.
  - `mise doctor --json` reports `.build_info.target` (`x86_64-unknown-linux-gnu`, `aarch64-unknown-linux-gnu`,
    `x86_64-unknown-linux-musl`, or `aarch64-unknown-linux-musl`) across `v2026.9.0`, `v2026.11.16`, and `v2026.12.10`.
    Note: plain-text `mise doctor` invokes `mise settings` via `PATH`, so `mise` must be on `PATH` when running plain
    `mise doctor`.
  - When `MISE_OFFLINE=1` and `MISE_DISABLE_UPDATE_WARNING=1` are not set, older releases such as `2026.9.0` check for
    newer releases and emit warnings on stderr during `--version`; every run also initializes
    `$MISE_STATE_DIR/incomplete-installs/.migrated` unless pointed to a temporary directory.
  - Starting in `2026.9.0` (`usage-rs` integration, PR #12221), `mise completion bash`, `mise completion zsh`, and
    `mise completion fish` emit self-contained completion scripts offline without requiring the external `usage` CLI.
  - Installing `/usr/local/lib/mise/mise-self-update-instructions.toml` (resolved relative to `/usr/local/bin/mise`)
    causes `mise doctor --json` to report `self_update_available: false` and `mise self-update` to fail with the
    configured instructions on `v2026.9.0`, `v2026.11.16`, and `v2026.12.10`.
- **System shell startup paths:** Debian and Ubuntu read `/etc/bash.bashrc` and `/etc/zsh/zshrc`; Fedora and AlmaLinux
  read `/etc/bashrc` and `/etc/zshrc`; Arch Linux reads `/etc/bash.bashrc` and `/etc/zsh/zshrc`; openSUSE reads
  `/etc/bash.bashrc` and `/etc/zshrc`; Alpine ships BusyBox `/bin/sh` with `/etc/profile` and `/etc/profile.d/`. As
  documented in the `uv` design, `/etc/profile` on Debian, Alpine, and openSUSE resets `PATH` before sourcing
  `/etc/profile.d/*.sh`. Also `opensuse/leap:16.0` lacks `find`, requiring the `ls` fallback in volume fit checks.

## Goals / Non-Goals

**Goals (constraints and invariants):**

- **`install.sh` is POSIX `#!/bin/sh` with `set -eu`**, since Alpine ships no bash (`shell-style.md`). Checked by
  shellcheck in `just check` and by the `alpine:3.24` compatibility test. The `onCreateCommand` script
  (`scripts/initialize.sh`) is also POSIX `#!/bin/sh` (without `set -e`/`set -u`, matching `src/uv/repair_volume.sh`, so
  non-fatal volume issues warn and exit 0).
- **Validate before any change:** option syntax/minimums, architecture, distribution family, C library (glibc `>= 2.18`
  or musl), remote user existence, group `mise` availability/exclusivity, and target path sanity (failing if any managed
  target is a non-regular file or directory where a regular file is expected) are all validated before running a package
  manager or making any network request. Checked by `fail_contract`.
- **HTTPS-only requests bounded to the URL inventory:** every `curl` call uses `--proto '=https'` (and
  `--proto-redir '=https'` where redirects are expected); `https://github.com/jdx/mise/releases/latest` is read with
  `--head` without following redirects, and `https://mise.jdx.dev/gpg-key.pub` is read without following redirects.
  Checked by code inspection against the URL inventory and by the `curl` stand-in in `fail_contract`.
- **Verify before use:** nothing from an archive is extracted or executed until the fetched key file holds a single
  primary key matching `24853EC9F655CE80B48E6C3A8B81C9D17413A06D`, `gpg --decrypt` against that isolated keyring
  verifies `SHASUMS256.asc` with matching `VALIDSIG` primary fingerprint, the decrypted plaintext holds a single entry
  for the target archive, and the archive's SHA-256 digest matches. Checked by `fail_contract`.
- **Stage everything, then rename:** the extracted `mise` binary (`mise/bin/mise`), `mise.1` man page, completion
  scripts, `/etc/profile.d/mise.sh`, `/usr/local/lib/mise/mise-self-update-instructions.toml`, and
  `/usr/local/share/mise-feature/initialize` are staged beside their destinations and moved atomically over targets only
  after all validations, version checks (`mise --version` under isolated temporary `HOME`/`MISE_*_DIR` and
  `MISE_OFFLINE=1`), and offline completion generation succeed. Checked by `fail_contract` and `duplicate.sh`.
- **Zero home-directory pollution or build-time volume content:** build-time `mise` invocations run with `HOME` and all
  `MISE_*_DIR` variables pointed inside the temporary work directory, `MISE_OFFLINE=1`, and
  `MISE_DISABLE_UPDATE_WARNING=1`; `/var/lib/mise` remains an empty mount point until container creation. Checked by
  `test.sh` before `mise` first runs.
- **Volume isolation and bounded creation-time repair:** `/var/lib/mise` is owned by `${REMOTE_USER}:mise` (`2775`) for
  non-root remote users or `root:root` (`0755`) for root; `initialize` checks fit with `find -P` (or `ls -lnARb`
  fallback when `find` is absent), runs `sudo -n chown -hR -P` only under `/var/lib/mise` without following symlinks,
  and never blocks container startup. Checked by `test_changed_uid` and `test_repair_volume`.

**Non-Goals:**

- Installing dev tools at build time (`installTools` / `preinstallTools`).
- Overriding `MISE_CONFIG_DIR` or setting `MISE_TRUSTED_CONFIG_PATHS`.
- Pre-releases, releases earlier than `2026.9.0`, or partial CalVer selectors (`2026.12`).
- Architectures other than `amd64` (`x86_64`) and `arm64` (`aarch64`).
- Requesting third-party VS Code or JetBrains extensions in `customizations`.
- Installing `bash`, `bash-completion`, `zsh`, `fish`, or `man`, or editing per-user dotfiles under `$HOME`.

## Decisions

### Option interface

| Name            | Type      | Default    | Enum or proposals                   | Meaning                                                                                                               |
| --------------- | --------- | ---------- | ----------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `version`       | `string`  | `"latest"` | proposals `["latest","2026.11.16"]` | The mise release to install: `latest`, or a CalVer release `YYYY.M.PATCH` (`2026.9.0` or newer, optional leading `v`) |
| `activateShell` | `boolean` | `true`     | —                                   | Whether to configure interactive `mise activate` hooks for bash, zsh, and fish                                        |

- **`version` default `"latest"`, second proposal `"2026.11.16"`.** Most consumers want current `mise` registry recipes
  and backends; reproducible setups pin an exact CalVer release. Proposal `2026.11.16` is an older published release so
  `duplicate.sh` exercises upgrading to `latest`. Rejected: `2026.9.0` as proposal (covered by `test_version_floor`; an
  older baseline is a poor README suggestion), or current `2026.12.10` (matches `latest`, leaving the replacement path
  untested in CI).
- **`activateShell` default `true`.** Interactive shells inside a dev container normally expect `mise`'s `cd` hooks,
  `[env]` variables, and shell aliases to work out of the box without editing `~/.bashrc` manually, while `false` lets
  users rely purely on shims and `mise exec`.
- **Rejected option shapes:**
  - `installTools`: mise spans 15+ backends and third-party sources; running arbitrary tool builds as root during image
    build widens the supply-chain surface unnecessarily when project tools belong in `postCreateCommand`
    (`mise install`).
  - `autoTrust` / `trustedPaths`: setting `MISE_TRUSTED_CONFIG_PATHS` weakens mise's trust gate for untrusted repos;
    persisting `MISE_STATE_DIR` avoids repetitive prompts safely.
  - Partial `YYYY.M` selectors or skipping verification: incompatible with reproducible pinning and collection policy.

### Release source, signature, and archive format

Download `SHASUMS256.asc` and `mise-v<version>-<target>.tar.gz` from
`https://github.com/jdx/mise/releases/download/v<version>/`, and fetch the OpenPGP key from
`https://mise.jdx.dev/gpg-key.pub` (rejecting any redirect on the key URL and requiring one primary key with fingerprint
`24853EC9F655CE80B48E6C3A8B81C9D17413A06D`). Extract only `mise/bin/mise` and `mise/man/man1/mise.1`, ignoring
`mise/bin/mise.d` and other archive files.

- **Why `.tar.gz` + OpenPGP (`gpg`):** `tar` and `gzip` are available or trivially packaged on all five Linux families,
  and `SHASUMS256.asc` + `gpg` work uniformly across all five families without installing `minisign` (missing from
  standard RHEL/AlmaLinux repos) or `zstd`/`xz`. Reading checksums only from `gpg --decrypt` stdout ensures lines
  outside the clearsigned block are never trusted.
- **Rejected alternatives:**
  - `curl https://mise.run | sh`: executes an unpinned remote shell script and installs under `~/.local/bin`.
  - Distribution packages (`extrepo`/PPA, COPR, RPM repo, APK, AUR): vary in freshness and pin syntax across families,
    configure third-party repositories inside user images, and cannot easily pin arbitrary upstream releases.
  - `minisign` verification of `SHASUMS256.txt.minisig`: `minisign` is absent from base RHEL/AlmaLinux repositories.
  - `packslip`: introduces an extra external bootstrap tool when standard `gpg` + `sha256sum` already verify upstream's
    signed manifest directly.
  - Bare binary assets (`mise-v<version>-linux-<arch>`): lack the man page (`mise.1`).

### Resolving latest and minimum version `2026.9.0`

- **`latest` resolution:** Perform an HTTPS `HEAD` request to `https://github.com/jdx/mise/releases/latest` without
  following redirects (`--head --output /dev/null --write-out '%{redirect_url}'`), verify the location starts with
  `https://github.com/jdx/mise/releases/tag/`, strip optional query/fragment/trailing slash, and validate the tag as
  `v<YYYY>.<M>.<PATCH>` (no leading zeros) `>= 2026.9.0`. Rejected: GitHub REST API (`/releases/latest`), which is
  subject to anonymous IP rate limits in shared CI runners.
- **Minimum `2026.9.0`:** First release baseline confirmed with `usage-rs` self-contained `mise completion` scripts
  (requiring no external `usage` binary) and `mise-self-update-instructions.toml` support, plus verified
  `SHASUMS256.asc` and all four Linux `.tar.gz` targets.

### Storage, volume, group, and creation-time initialization

- **Volume & `containerEnv`:** Named volume `mise-${devcontainerId}` mounted at `/var/lib/mise`, with
  `MISE_DATA_DIR=/var/lib/mise/data`, `MISE_CACHE_DIR=/var/lib/mise/cache`, and `MISE_STATE_DIR=/var/lib/mise/state`.
  Separating `data`, `cache`, and `state` follows upstream `docs/directories.md` so `mise cache clear` never deletes
  installed tools or trust records. `MISE_CONFIG_DIR` is left unset (preserving `~/.config/mise` for user dotfiles or
  host config mounts), and `MISE_TRUSTED_CONFIG_PATHS` is never set.
- **Group & permissions:** Identical to the `uv` and `lean` designs: for a non-root `_REMOTE_USER`, require/create
  system group `mise` (failing if missing group tools or if another account owns/shares `mise`), add `_REMOTE_USER` to
  `mise`, and set `/var/lib/mise` to `${REMOTE_USER}:mise` mode `2775` (supports `updateRemoteUserUID`). Also handle
  BusyBox `addgroup`/`adduser` on Alpine alongside GNU `groupadd`/`usermod`. For `root`, create no group and keep
  `/var/lib/mise` `root:root` `0755`.
- **Creation hook:** `onCreateCommand` runs `/usr/local/share/mise-feature/initialize` as the remote user. It checks
  volume fit via `find -P /var/lib/mise -mindepth 1 ! -user <uid>` (falling back to `LC_ALL=C ls -lnARb` when `find` is
  absent, as on `opensuse/leap:16.0`), repairs via `sudo -n chown -hR -P <uid>[:<mise_gid>] /var/lib/mise` when needed
  and available, creates `data`, `data/shims`, `cache`, and `state`, and warns on stderr without failing container
  creation if repair or directory creation fails.

### Shims on PATH and interactive shell activation

- **Shims on `PATH`:** Prepend `/var/lib/mise/data/shims` in `containerEnv.PATH` (`"/var/lib/mise/data/shims:${PATH}"`)
  and write `/etc/profile.d/mise.sh` (mode `0644`, owned by root) prepending `/var/lib/mise/data/shims` when missing so
  login shells whose `/etc/profile` resets `PATH` keep shims ahead of system binaries without duplicating them.
  Prepending (unlike `uv`/`deno` appending) ensures mise-managed versions override older distro runtimes, while
  unmanaged commands fall back naturally along `PATH`.
- **Interactive shell activation (`activateShell`):**
  - When `true`: insert or update a single `# >>> mise-feature >>>` … `# <<< mise-feature <<<` block in whichever of
    `/etc/bash.bashrc` and `/etc/bashrc` already exist (running `eval "$(/usr/local/bin/mise activate bash)"` guarded by
    `case "$-" in *i*)`, `[ -n "${BASH_VERSION:-}" ]`, and `[ -x /usr/local/bin/mise ]`), and the corresponding `zsh`
    block in whichever of `/etc/zsh/zshrc` and `/etc/zshrc` already exist; and write
    `/usr/share/fish/vendor_conf.d/mise-activate.fish` (`0644`, guarding `status is-interactive`,
    `test "$MISE_FISH_AUTO_ACTIVATE" != "0"`, and `test -x /usr/local/bin/mise`). Never create absent bash/zsh rc files
    and never edit `$HOME` rc files.
  - When `false`: strip any `# >>> mise-feature >>>` … `# <<< mise-feature <<<` block from those existing bash/zsh rc
    files and remove `/usr/share/fish/vendor_conf.d/mise-activate.fish` if present. Writing the fish vendor file
    directly in `install.sh` lets a same-version `activateShell: false -> true` reinstall succeed without re-downloading
    the tarball.

### Completions, man page, and disabling self-update

- **Completions:** Generate offline during install from the staged (or existing matching) `mise` binary using
  `MISE_OFFLINE=1 MISE_DISABLE_UPDATE_WARNING=1` and temp `HOME`/`MISE_*_DIR` into:
  - `/usr/local/share/bash-completion/completions/mise`
  - `/usr/local/share/zsh/site-functions/_mise`
  - `/usr/share/fish/vendor_completions.d/mise.fish` (matching the `rclone` completion layout, mode `0644`, owned by
    root).
- **Man page:** Install `mise/man/man1/mise.1` from the verified tarball to `/usr/local/share/man/man1/mise.1` (mode
  `0644`, owned by root) alongside binary extraction.
- **Self-update instructions:** Write `/usr/local/lib/mise/mise-self-update-instructions.toml` (mode `0644`, owned by
  root) with a `message` explaining how to update `version` in `devcontainer.json` and rebuild.

### Prerequisites and platforms

Install only missing prerequisites from the image's configured repositories in one transaction, cleaning caches
afterward:

| Family            | Packages                                                                                       |
| ----------------- | ---------------------------------------------------------------------------------------------- |
| Debian and Ubuntu | `curl`, `ca-certificates`, `gpg`, `tar`, `gzip`, `coreutils` (if `sha256sum` missing)          |
| Fedora and RHEL   | `curl`, `ca-certificates`, `gnupg2`, `tar`, `gzip`, `coreutils` (if `sha256sum` missing)       |
| Alpine            | `curl`, `ca-certificates`, `gpg`, `tar`, `gzip`, `coreutils` (if `sha256sum` missing)          |
| openSUSE and SUSE | `curl`, `ca-certificates-mozilla`, `gpg2`, `tar`, `gzip`, `coreutils` (if `sha256sum` missing) |
| Arch Linux        | `curl`, `ca-certificates`, `gnupg`, `tar`, `gzip`, `coreutils`, via `pacman -Syu --needed`     |

On non-musl images (no `/lib/ld-musl-*.so.1`), verify glibc via `getconf GNU_LIBC_VERSION` and reject `< 2.18` or
unidentified C libraries before installing packages or downloading.

### No default editor extension

`hverlin.mise-vscode` and `134130/intellij-mise` are community third-party plugins rather than first-party `jdx`
releases, so `devcontainer-feature.json` declares no `customizations`. `NOTES.md` documents how to opt in via
`customizations` and how editors resolve `/var/lib/mise/data/shims`.

### Tests

- **`test.sh`**, on every compatibility image as its remote user, verifies in order:
  1. Clean home directories (`.config/mise`, `.local/share/mise`, `.local/state/mise`, `.cache/mise`, `.gnupg` absent)
     and empty `/var/lib/mise` aside from the 4 directories `initialize` creates (`data`, `data/shims`, `cache`,
     `state`), before running `mise`;
  2. `command -v mise` -> `/usr/local/bin/mise` (`755 root`), `mise --version` matching latest-release redirect,
     `mise doctor --json` showing matching target triple, `self_update_available: false`, `shims_on_path: true`, and
     expected `dirs` (`config` in `~/.config/mise`); `mise self-update` failing with the feature instructions;
  3. `/etc/profile.d/mise.sh` (`644 root`), shims first on `PATH` without duplicates in non-login and login (`sh -l` /
     `bash -l`) shells, and interactive shell activation (`bash -i`, and `zsh -i` on Ubuntu base) plus no added shells
     where absent;
  4. Completion files (`644 root`) matching `mise completion <shell>`, `mise.1` (`644 root`), and empty package caches /
     no build leftovers;
  5. Group `mise` / mount point ownership & mode, plus `mise` running a real shim/tool or `mise config` check.
- **`duplicate.sh`**, on every compatibility image: installs `version: "2026.11.16"`, `activateShell: false`, then
  defaults (`version: "latest"`, `activateShell: true`). Asserts latest release, updated completions/`mise.1`,
  interactive activation restored, single group membership, and `/var/lib/mise` permissions preserved.
- **Scenarios** (`scenarioArchitectures: ["amd64", "arm64"]`):
  - `test_version_floor` (`alpine:3.24`, `version: "v2026.9.0"`): leading `v`, minimum release, static `-musl` target,
    BusyBox `tar`/group tools, self-contained completions, and disabled self-update.
  - `test_activate_shell_disabled` (`mcr.microsoft.com/devcontainers/base:ubuntu24.04`, `activateShell: false`): shims
    still first on `PATH` in login/non-login shells while `bash -i` / `zsh -i` have no activation hook and no
    `mise-activate.fish` exists.
  - `test_changed_uid` (`build` scenario, `debian:12` with `developer` UID remapped): verifies `mise` group membership
    preserves write access to `/var/lib/mise` and `initialize` creates directories as remapped UID.
  - `test_repair_volume` (`mcr.microsoft.com/devcontainers/base:ubuntu24.04` as `vscode`): fills `/var/lib/mise` with
    foreign UID and root entries, mode `6755` executable, and external symlinks; verifies `initialize` repairs ownership
    inside `/var/lib/mise` without touching external targets or restoring special bits, skips `sudo` when fitting, and
    warns cleanly without failing when `sudo` is unavailable.
  - `fail_contract` (`debian:12`, defaults): runs `install.sh` with `curl`/`uname`/group stand-ins to verify all option
    rejections, bad latest redirect, missing release/target, untrusted/multi-key/bad GPG signatures, entries outside
    signed text, SHA-256 mismatch, unsupported arch/distro/glibc `< 2.18`/missing pm/missing remote user/group
    conflicts, non-regular target paths, failed second-install rollback, and same-version `activateShell` toggling
    without re-downloading the tarball.
- **Manual checks** (recorded once before marking PR ready): container rebuild with `devcontainer up` keeps runtime
  tools and trust state in `/var/lib/mise`; two separate workspaces mount separate volumes.

## Security review

- **Downloads:** All requests go over HTTPS (`--proto '=https'`, `--proto-redir '=https'` where GitHub redirects) to
  `github.com`, `release-assets.githubusercontent.com`, and `mise.jdx.dev`; nothing is piped to a shell.
- **Verification:** `https://mise.jdx.dev/gpg-key.pub` must hold a single primary key matching pinned fingerprint
  `24853EC9F655CE80B48E6C3A8B81C9D17413A06D`; `SHASUMS256.asc` is verified and decrypted via `gpg --decrypt` in an
  isolated keyring; only the decrypted text is checked for a unique `./<archive>` entry; archive SHA-256 is verified
  before selective extraction.
- **Trust and isolation:** `MISE_TRUSTED_CONFIG_PATHS` and `MISE_CONFIG_DIR` are never overridden; project configs still
  require user trust (`mise trust`), and persisted trust state (`MISE_STATE_DIR`) and installed tools (`MISE_DATA_DIR`)
  live on the per-dev-container volume `mise-${devcontainerId}` so one workspace cannot affect another.
- **Execution surfaces:** Build-time `mise` commands run with isolated temporary `HOME` and `MISE_*_DIR`, offline mode,
  and update warnings disabled. Creation-time `initialize` uses `sudo -n` solely for `chown -hR -P` bounded to
  `/var/lib/mise`, adds no sudoers rule, and creates no world-writable file or directory.

## Supported images

Planned `test/mise/compatibility.json` with `"scenarioArchitectures": ["amd64", "arm64"]`:

| Image                                              | Architectures | Why                                                                               |
| -------------------------------------------------- | ------------- | --------------------------------------------------------------------------------- |
| `mcr.microsoft.com/devcontainers/base:ubuntu24.04` | amd64, arm64  | Common dev container base; `remoteUser: "vscode"`, zsh + bash present             |
| `debian:12`                                        | amd64, arm64  | Minimal `apt-get` image missing `curl`, `gpg`, and CA certificates                |
| `fedora:44`                                        | amd64, arm64  | `dnf` family, `/etc/bashrc` path                                                  |
| `almalinux:10`                                     | amd64, arm64  | RHEL derivative via `ID_LIKE`, `/etc/bashrc` path                                 |
| `alpine:3.24`                                      | amd64, arm64  | musl C library, `apk`, BusyBox userland, POSIX `sh` without bash                  |
| `opensuse/leap:16.0`                               | amd64, arm64  | `zypper` family, `ca-certificates-mozilla`, `/etc/profile` resets PATH, no `find` |
| `archlinux:latest`                                 | amd64         | `pacman -Syu` upgrade path; upstream publishes amd64 only                         |

## URL inventory

All network requests made by `install.sh` occur at build time; `scripts/initialize.sh` makes no network request.

| URL                                                                                        | Purpose              | When                                           | Verification                                                                         |
| ------------------------------------------------------------------------------------------ | -------------------- | ---------------------------------------------- | ------------------------------------------------------------------------------------ |
| `https://github.com/jdx/mise/releases/latest`                                              | Resolve `latest` tag | Build, only for `latest` (and in tests)        | TLS; `HEAD` redirect tag must pass CalVer `>= 2026.9.0`                              |
| `https://mise.jdx.dev/gpg-key.pub`                                                         | Upstream OpenPGP key | Build, unless target version already installed | TLS, no redirects; single primary key matching pinned fingerprint                    |
| `https://github.com/jdx/mise/releases/download/v<version>/SHASUMS256.asc`                  | Signed checksum list | Build, unless target version already installed | OpenPGP signature verified via `gpg --decrypt`                                       |
| `https://github.com/jdx/mise/releases/download/v<version>/mise-v<version>-<target>.tar.gz` | Release archive      | Build, unless target version already installed | HTTPS redirect (`release-assets.githubusercontent.com`); SHA-256 against signed list |

## Risks / Trade-offs

- **[Upstream rotates primary OpenPGP key]** → Builds fail verification intentionally until a feature update pins the
  new fingerprint.
- **[Pinned primary key expires on 2028-01-02 unless extended]** → `gpg --decrypt` reports `EXPKEYSIG` and fails builds
  until upstream extends or rotates and the feature follows.
- **[Tampered `releases/latest` redirect]** → Relies on TLS alone (accepted in spec); can only select another signed
  release `>= 2026.9.0`, and users needing reproducibility pin `version`.
- **[Prepending shims overrides system binaries when declared]** → Intended behavior for a version manager; commands not
  configured in mise fall back along `PATH`, and `NOTES.md` explains `activateShell` vs shims.
- **[Tools compiled from source at runtime need compilers/headers]** → The minimal feature does not install
  `build-essential` or language toolchains; `NOTES.md` directs users to add required OS packages or features.
- **[`onCreateCommand` volume repair requires passwordless `sudo` when UID changes]** → Without `sudo -n`, `initialize`
  warns without failing startup and `NOTES.md` shows manual repair.
