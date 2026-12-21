# lefthook Specification

## Purpose

Installs the `lefthook` Git hooks manager CLI from upstream's checksum-verified GitHub releases on `PATH` for every user
with shell completions, ensures `git` is available, and optionally prepares workspace Git hooks at container creation
without creating blank configuration files or overriding `core.hooksPath`.

Upstream sources:

- Project home and source: https://github.com/evilmartians/lefthook
- Documentation root: https://lefthook.dev
- Documentation index: https://lefthook.dev/llms.txt
- Installation guide: https://lefthook.dev/install/
- Configuration reference: https://lefthook.dev/configuration/
- CLI commands reference: https://lefthook.dev/usage/

## Requirements

### Requirement: lefthook on PATH for every user

The feature SHALL install the `lefthook` executable at `/usr/local/bin/lefthook` as a regular file owned by root with
mode `0755`, executable by every user, so that `lefthook` resolves to it on the default `PATH` of the remote user and of
root.

#### Scenario: Default install

- **WHEN** the feature is installed with default options on an image listed in `test/lefthook/compatibility.json`
- **THEN** `command -v lefthook` run as the remote user and as root resolves, following symbolic links, to
  `/usr/local/bin/lefthook`
- **AND** `/usr/local/bin/lefthook` is a regular file owned by root with mode `0755`, and `lefthook version` exits 0

### Requirement: Option version

The feature SHALL accept the option `version` as declared here and install the release it selects, interpreting and
rejecting values as "Lefthook release version selection" and "Lefthook version rejection" state.

| Field   | Value      |
| ------- | ---------- |
| Type    | `string`   |
| Default | `"latest"` |

#### Scenario: Omitted version

- **WHEN** the feature is installed without `version`, or with `version` set to `latest`
- **THEN** `lefthook version` reports the release that the latest-release link redirected to when the image was built

#### Scenario: Explicit version

- **WHEN** the feature is installed with `version` naming an existing release at or above `2.1.15`, such as `2.2.4`
- **THEN** `lefthook version` run as the remote user and as root reports that exact release

#### Scenario: Leading v accepted

- **WHEN** the feature is installed with `version` carrying a leading `v`, such as `v2.2.4`
- **THEN** `lefthook version` reports `2.2.4`

#### Scenario: Version below the minimum

- **WHEN** `version` names a release older than `2.1.15`, such as `2.1.14`
- **THEN** the install fails before downloading anything or running a package manager, with a message naming `2.1.15` as
  the minimum

#### Scenario: Malformed version

- **WHEN** `version` is empty or is neither `latest` nor `MAJOR.MINOR.PATCH` of decimal numbers without leading zeros
  (with optional leading `v`), such as `2.2`, `2.02.4`, `main`, or `2.3.0-rc.1`
- **THEN** the install fails before downloading anything or running a package manager, with a message naming `version`,
  the value, and the accepted forms

#### Scenario: Release that does not exist

- **WHEN** `version` has an accepted form at or above `2.1.15` but names no release upstream published
- **THEN** the install fails with a message naming the requested version, and `/usr/local/bin/lefthook` is left as it
  was before the install

### Requirement: Option installHooks

The feature SHALL accept the option `installHooks` as declared here to control whether the container-creation hook
prepares workspace Git hooks with `lefthook`.

| Field   | Value                 |
| ------- | --------------------- |
| Type    | `string`              |
| Default | `"auto"`              |
| Enum    | `["auto","on","off"]` |

#### Scenario: Omitted installHooks

- **WHEN** the feature is installed without `installHooks`
- **THEN** the container-creation hook behaves as when `installHooks` is `auto`

#### Scenario: Automatic mode

- **WHEN** `installHooks` is `auto` and the container-creation hook runs in a workspace
- **THEN** it installs hooks when a Git repository and Lefthook configuration exist, skips and exits 0 when either is
  absent, and warns to stderr while exiting 0 if `git` safety or `lefthook install` fails

#### Scenario: Strict mode

- **WHEN** `installHooks` is `on` and the container-creation hook runs in a workspace
- **THEN** it installs hooks when a Git repository and Lefthook configuration exist, and exits non-zero without creating
  a blank `lefthook.yml` if `git`, the Git repository, the configuration, or `lefthook install` fails

#### Scenario: Disabled mode

- **WHEN** `installHooks` is `off` and the container-creation hook runs
- **THEN** it exits 0 immediately without inspecting the workspace or invoking `git` or `lefthook`

#### Scenario: Invalid installHooks

- **WHEN** `installHooks` is set to any value outside `auto`, `on`, and `off`
- **THEN** the install fails before downloading anything or running a package manager, with a message naming
  `installHooks`, the value, and the accepted values

### Requirement: Lefthook release version selection

For `version`, `latest` SHALL mean the release that `https://github.com/evilmartians/lefthook/releases/latest` redirects
to at build time, and any other value SHALL be a release version `MAJOR.MINOR.PATCH` of decimal numbers without leading
zeros at or above `2.1.15` (with optional leading `v`).

#### Scenario: Minimum baseline accepted

- **WHEN** the feature is installed with `version` set to `2.1.15` or `v2.1.15`
- **THEN** `lefthook version` reports `2.1.15` and the generated fish completion script contains no `(string=` Go
  default-value syntax

### Requirement: Lefthook version rejection

The feature SHALL reject any `version` outside the accepted forms or below `2.1.15` before running a package manager or
downloading anything, and SHALL fail before downloading any archive or checksum list when `latest` resolves to a tag
outside `v<MAJOR>.<MINOR>.<PATCH>` or below `2.1.15`.

#### Scenario: Unusable latest redirect

- **WHEN** `version` is `latest` and the latest-release redirect fails, leaves
  `https://github.com/evilmartians/lefthook/releases/tag/`, or names a pre-release, malformed tag, or release below
  `2.1.15`
- **THEN** the install fails with a message naming the URL and what was received, and no release archive or checksum
  list is downloaded

### Requirement: Lefthook release assets

For the resolved `<version>` (without leading `v`) and `<arch>` (`x86_64` or `arm64`), the feature SHALL download
`lefthook_<version>_Linux_<arch>.gz` and `lefthook_checksums.txt` from
`https://github.com/evilmartians/lefthook/releases/download/v<version>/` over HTTPS on every hop including redirects.

#### Scenario: Missing release asset

- **WHEN** the requested release does not exist or lacks `lefthook_<version>_Linux_<arch>.gz` or
  `lefthook_checksums.txt`
- **THEN** the install fails naming the missing release or asset, and any prior `/usr/local/bin/lefthook` remains intact

### Requirement: Verified download from the GitHub release

The feature SHALL verify that `lefthook_checksums.txt` holds exactly one entry whose file name equals
`lefthook_<version>_Linux_<arch>.gz` and that the downloaded archive's SHA-256 digest matches that entry before
decompressing it, checking that the binary reports `<version>`, and atomically installing `/usr/local/bin/lefthook`.

#### Scenario: Digest matches

- **WHEN** the archive's SHA-256 digest equals its unique entry in `lefthook_checksums.txt` and the decompressed binary
  reports `<version>` via `lefthook version`
- **THEN** `/usr/local/bin/lefthook` is installed as a regular root-owned file with mode `0755`

#### Scenario: Digest mismatch or ambiguous checksum entry

- **WHEN** `lefthook_checksums.txt` is unreachable, holds zero or multiple entries for the archive, or the archive's
  SHA-256 digest mismatches
- **THEN** the install fails saying verification failed, and any prior `/usr/local/bin/lefthook` remains unchanged

### Requirement: Lefthook release metadata trust

The feature SHALL rely on TLS alone for `lefthook_checksums.txt` and for the `releases/latest` redirect, because
upstream publishes neither a GPG/Sigstore signature nor a GitHub attestation for them; this check confirms integrity
against the published GitHub release rather than independent publisher authenticity.

#### Scenario: Unsigned checksum file accepted over TLS

- **WHEN** `lefthook_checksums.txt` and `lefthook_<version>_Linux_<arch>.gz` are fetched over HTTPS from `github.com`
  and its release download redirects
- **THEN** verification proceeds without requiring an external GPG or Sigstore signature

### Requirement: Shell completions installed

On every successful install, the feature SHALL generate self-contained completion scripts offline from the installed
`lefthook` binary for bash, zsh, and fish and install them at `/usr/local/share/bash-completion/completions/lefthook`,
`/usr/local/share/zsh/site-functions/_lefthook`, and `/usr/share/fish/vendor_completions.d/lefthook.fish` (regular
files, root-owned, mode `0644`), without installing those shells or modifying user startup files.

#### Scenario: Completion files match installed release

- **WHEN** the feature has been installed on an image in `test/lefthook/compatibility.json`
- **THEN** all three completion files exist as regular root-owned files with mode `0644` and match
  `lefthook completion <shell>` output
- **AND** none of `bash-completion`, `zsh`, or `fish` is installed by the feature and no user shell rc file is modified

### Requirement: Soft feature dependencies and git availability

The feature SHALL declare no `dependsOn`, SHALL declare `installsAfter` naming
`ghcr.io/devcontainers/features/common-utils` and `ghcr.io/devcontainers/features/git`, and SHALL make `git` available
by installing it from the image's configured repositories when missing.

#### Scenario: Minimal image without git

- **WHEN** the feature is installed on a supported minimal image lacking `git`
- **THEN** the install succeeds and `git --version` run as the remote user exits 0

### Requirement: Container creation preparation hook

The feature SHALL declare `postCreateCommand` `/usr/local/share/lefthook-feature/prepare.sh`, reading the build-time
`installHooks` value from root-owned `/usr/local/share/lefthook-feature/config` (mode `0644`). It SHALL check `git` and
run `git rev-parse --show-toplevel`, distinguishing `dubious ownership` (`safe.directory`) errors from non-Git
directories, and SHALL never modify global Git configuration.

#### Scenario: Non-Git directory and dubious ownership

- **WHEN** `prepare.sh` runs in a directory outside a Git repository or in a repository failing Git's `safe.directory`
  check
- **THEN** in `auto` mode it exits 0 (warning to stderr with `safe.directory` guidance on dubious ownership) and in `on`
  mode it exits non-zero, without modifying `~/.gitconfig`

### Requirement: Detect Lefthook configuration before installing hooks

Before invoking `lefthook install`, `prepare.sh` SHALL verify a primary Lefthook config file exists so no blank
`lefthook.yml` is created. If `LEFTHOOK_CONFIG` is non-empty, it SHALL check only that path (relative to repo root if
not absolute); else it SHALL check `{lefthook,.lefthook,.config/lefthook}` with extensions `.yml`, `.yaml`, `.json`,
`.jsonc`, or `.toml` at repo root.

#### Scenario: Repository without Lefthook configuration

- **WHEN** `prepare.sh` runs in a Git repository containing no matching Lefthook configuration file
- **THEN** no `lefthook.yml` is created; `auto` mode skips cleanly and exits 0, while `on` mode exits non-zero

#### Scenario: Repository with only a local configuration file

- **WHEN** `prepare.sh` runs in a Git repository containing only a local config such as `lefthook-local.yml` without
  `LEFTHOOK_CONFIG` set
- **THEN** no `lefthook.yml` is created and `lefthook` is not invoked (`auto` exits 0, `on` exits non-zero)
- **AND** setting `LEFTHOOK_CONFIG` to that local file enables hook preparation without creating `lefthook.yml`

#### Scenario: Custom LEFTHOOK_CONFIG override

- **WHEN** `LEFTHOOK_CONFIG` points to an existing config file in or outside the repository root, or to a missing path
- **THEN** an existing file enables hook preparation, while a missing path does not fall back to default names and
  creates no `lefthook.yml`

### Requirement: Install and synchronize workspace hooks safely

When a Git repository and Lefthook configuration exist, `prepare.sh` SHALL run `lefthook check-install` and skip
installation when it exits 0; otherwise it SHALL run plain `lefthook install` without `--force` or `--reset-hooks-path`.
Accepted risk: in a workspace whose config declares `remotes:` or `ai:`, `lefthook install` may fetch declared remote
config repos and generate provider hook files (it does not run hook `run:` commands); setting `installHooks` to `off`
disables this hook.

#### Scenario: Configured repository installs hooks idempotently

- **WHEN** `prepare.sh` runs in a Git repository with a valid `lefthook.yml`
- **THEN** the first run installs the configured Git hooks into the repository's hooks directory and
  `lefthook
  check-install` exits 0
- **AND** a second run observes `lefthook check-install` exiting 0 and skips `lefthook install`

#### Scenario: Custom core.hooksPath conflict

- **WHEN** `prepare.sh` runs in a Git repository where a non-default `core.hooksPath` is set
- **THEN** it never passes `--force` or `--reset-hooks-path`; `auto` mode warns to stderr with remediation guidance and
  exits 0, while `on` mode exits non-zero

### Requirement: Minimal container metadata and clean home directories

The feature SHALL declare no `containerEnv`, `mounts`, `privileged`, `capAdd`, `securityOpt`, `init`, `entrypoint`, or
IDE `customizations`, and SHALL write no file under any user's home directory during build-time installation.

#### Scenario: Clean metadata and home directories after install

- **WHEN** the feature is installed with default options
- **THEN** its metadata declares none of `dependsOn`, `containerEnv`, `mounts`, `privileged`, `capAdd`, `securityOpt`,
  `init`, `entrypoint`, or `customizations`
- **AND** neither the remote user's nor root's home directory contains files created by the install

### Requirement: Non-regular target paths

When `/usr/local/bin/lefthook`, any of the three completion files, `/usr/local/share/lefthook-feature/prepare.sh`, or
`/usr/local/share/lefthook-feature/config` already exists (or is a symbolic link) and is not a regular file, the install
SHALL fail before downloading anything or changing any file, naming the path.

#### Scenario: Existing directory or symlink at target

- **WHEN** `/usr/local/bin/lefthook` or another managed target path exists as a directory or symbolic link
- **THEN** the install fails before any network request or package installation, naming the path

### Requirement: Supported platforms and prerequisites

The feature SHALL support the images and architectures in `test/lefthook/compatibility.json` and fail before any
download or package installation when architecture is neither `x86_64` nor `aarch64`, `/etc/os-release` is missing or
outside the Debian, Ubuntu, Fedora, and Alpine families, or a needed prerequisite lacks that family's package manager
(`apt-get`, `dnf`, or `apk`).

#### Scenario: Unsupported platform

- **WHEN** the architecture, `/etc/os-release`, or required family package manager is unsupported or missing
- **THEN** the install fails before downloading or installing anything, naming what is unsupported or missing

### Requirement: Leave no build residue

The feature SHALL install only missing prerequisites (`curl`, `ca-certificates`, `gzip`, `sha256sum`, `git`) from the
image's configured repositories without modifying repository definitions, run no package manager when nothing is
missing, clean package-manager caches afterward, and leave no temporary directory or staged file on any exit.

#### Scenario: Clean image after install

- **WHEN** the install completes on any image in `test/lefthook/compatibility.json`
- **THEN** `apt`, `dnf`, and `apk` package caches hold no downloaded package or index files, and no temporary directory
  or staged file remains

#### Scenario: Prerequisites already present

- **WHEN** the feature is installed on an image that already provides `curl`, CA certificates, `gzip`, `sha256sum`, and
  `git`
- **THEN** the install runs no package manager

### Requirement: Installing twice

Installing the feature a second time on the same image SHALL succeed and apply later options. When
`/usr/local/bin/lefthook` already reports the resolved version, the second install SHALL leave it untouched and download
no archive while reconciling the prepare hook, configuration file, and completions; otherwise (including unreadable
versions) it SHALL atomically replace `/usr/local/bin/lefthook` and regenerate completions. A failed second install
SHALL leave the prior state intact.

#### Scenario: Same version twice

- **WHEN** the feature is installed twice with the same `version`
- **THEN** both installs succeed, the second downloads no release archive, and `/usr/local/bin/lefthook` keeps its inode
  and modification time

#### Scenario: Different options on second install

- **WHEN** the feature is installed with an older `version` and `installHooks` set to `off`, and then installed again
  with default options (`version` `latest`, `installHooks` `auto`)
- **THEN** `lefthook version` and the three completion files match the newer release, and
  `/usr/local/share/lefthook-feature/config` reflects `auto`

#### Scenario: Failed second install preserves previous state

- **WHEN** a second install fails (for example due to verification failure or an invalid option)
- **THEN** the earlier `/usr/local/bin/lefthook`, completion files, prepare hook, and config file remain unchanged, and
  no temporary or staged file remains

### Requirement: Lefthook usage guidance

`src/lefthook/NOTES.md` SHALL guide developers on pinning `version`, choosing `installHooks` (`auto`, `on`, `off`),
handling `core.hooksPath` and `safe.directory`, using `LEFTHOOK_CONFIG` and config discovery, understanding `remotes:`
and `ai:` behavior during `lefthook install`, and why `lefthook self-update` cannot overwrite the root-owned binary.

#### Scenario: Notes cover required guidance

- **WHEN** a developer reads the generated `src/lefthook/README.md`
- **THEN** it covers `version` pinning, `installHooks`, `core.hooksPath` and `safe.directory`, `LEFTHOOK_CONFIG`,
  `remotes:` / `ai:` during `lefthook install`, and updating via the feature rather than `lefthook self-update`
