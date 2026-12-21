# just Specification

## Purpose

Installs the `just` command runner at `/usr/local/bin/just` for every user of a dev container from checksum-verified
GitHub release archives, together with its manual page and optional shell completion scripts for bash, zsh, and fish.

Upstream sources:

- Home: https://github.com/casey/just
- Manual: https://just.systems/man/en/
- Releases and changelog: https://github.com/casey/just/releases
- Editor support: https://just.systems/man/en/editor-support.html

## ADDED Requirements

### Requirement: just on PATH for every user

The feature SHALL install the `just` executable at `/usr/local/bin/just` as a regular file owned by root with mode
`0755`, so that `just` runs by name for the remote user and for root.

#### Scenario: Remote user and root

- **WHEN** the feature is installed with default options on an image listed in `test/just/compatibility.json`
- **THEN** `command -v just` run as the remote user and as root resolves, following symbolic links, to
  `/usr/local/bin/just`
- **AND** `/usr/local/bin/just` is a regular file owned by root with mode `0755`, and `just --version` exits 0

### Requirement: Option version

The feature SHALL accept the option `version` as declared here and install that upstream `just` release for every user,
as "Select a just release" states.

| Field   | Value      |
| ------- | ---------- |
| Type    | `string`   |
| Default | `"latest"` |

#### Scenario: Omitted version

- **WHEN** the feature is installed without `version`, or with `version` set to `latest`
- **THEN** `just --version`, run as the remote user, reports the release that the latest-release redirect pointed to
  during the build

#### Scenario: Explicit version

- **WHEN** the feature is installed with `version` naming a published release at or above `1.37.0`, such as `1.59.0`
- **THEN** `just --version` run as the remote user and as root reports `just <version>`

#### Scenario: Leading v accepted

- **WHEN** the feature is installed with `version` carrying a single leading `v`, such as `v1.59.0`
- **THEN** `just --version` reports `just 1.59.0`

#### Scenario: Version below minimum

- **WHEN** `version` names a release older than `1.37.0`, such as `1.36.0`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming `1.37.0` as
  the minimum

#### Scenario: Malformed version

- **WHEN** `version` is empty or is neither `latest` nor `MAJOR.MINOR.PATCH` of decimal numbers without leading zeros
  (with optional single leading `v`), such as `1.59`, `1.09.0`, `main`, or `1.59.0-rc.1`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming `version`,
  the value, and the accepted forms

#### Scenario: Release does not exist

- **WHEN** `version` has the accepted form at or above `1.37.0` but names no release upstream published
- **THEN** the build fails with a message naming the requested version, and `/usr/local/bin/just` is left as it was
  before this install

### Requirement: Option installCompletions

The feature SHALL accept the option `installCompletions` as declared here to control whether system shell completion
scripts for bash, zsh, and fish are installed, as "Shell completions" states.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `true`    |

#### Scenario: Omitted installCompletions

- **WHEN** the feature is installed without `installCompletions`
- **THEN** shell completion scripts are installed as when `installCompletions` is `true`

#### Scenario: Disabled installCompletions

- **WHEN** the feature is installed with `installCompletions` set to `false`
- **THEN** none of the three shell completion files exists afterward
- **AND** `/usr/local/bin/just` and `/usr/local/share/man/man1/just.1` are still installed

#### Scenario: Invalid installCompletions

- **WHEN** `installCompletions` is neither `true` nor `false`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming
  `installCompletions` and the value

### Requirement: Select a just release

The feature SHALL accept for `version` either `latest` or a release `MAJOR.MINOR.PATCH` of decimal numbers without
leading zeros (with an optional single leading `v`) that is `1.37.0` or later, the first upstream release publishing
`SHA256SUMS`. It SHALL reject any other value before running a package manager or making any network request.

#### Scenario: Rejected version before any network call

- **WHEN** `version` is outside the accepted forms or below `1.37.0`
- **THEN** the build fails before any package manager runs or any network request is made

### Requirement: Resolve the latest just release

For `latest`, the feature SHALL read the `HEAD` redirect of `https://github.com/casey/just/releases/latest` over HTTPS
without following it, accepting only a tag under `https://github.com/casey/just/releases/tag/` matching bare
`MAJOR.MINOR.PATCH` at or above `1.37.0`. Because upstream publishes no signature for that redirect, TLS alone is relied
on; this risk is accepted because it yields only a version verified against `SHA256SUMS`.

#### Scenario: Unusable latest redirect

- **WHEN** `version` is `latest` and `https://github.com/casey/just/releases/latest` fails, does not redirect under
  `https://github.com/casey/just/releases/tag/`, or names a tag that is malformed, carries a leading `v`, or is below
  `1.37.0`
- **THEN** the build fails with a message naming the URL and what was received, and no `SHA256SUMS` or release archive
  is downloaded

### Requirement: Download just release assets

For the resolved `<version>` (without a leading `v`) and `<arch>` (`x86_64` on amd64, `aarch64` on arm64), the feature
SHALL download `SHA256SUMS` and `just-<version>-<arch>-unknown-linux-musl.tar.gz` from
`https://github.com/casey/just/releases/download/<version>/` over HTTPS on every hop, including redirects. It SHALL run
no upstream installer script.

#### Scenario: Release without an archive for the architecture

- **WHEN** the requested release publishes no archive for the container's architecture
- **THEN** the build fails before installing anything, leaving any earlier `/usr/local/bin/just` unchanged

### Requirement: Verify just archive checksum

Before extraction, the feature SHALL verify that `SHA256SUMS` holds one entry for
`just-<version>-<arch>-unknown-linux-musl.tar.gz` matching the archive's SHA-256 digest. Upstream publishes no signature
or attestation for `SHA256SUMS`, so TLS alone is relied on; this risk is accepted because it verifies integrity against
the published release over HTTPS without bootstrapping an unverified verifier.

#### Scenario: Digest matches

- **WHEN** `SHA256SUMS` holds one entry for the target archive and the archive's SHA-256 digest equals that entry
- **THEN** the feature proceeds to extract and verify the `just` binary

#### Scenario: Digest mismatch or missing checksum entry

- **WHEN** `SHA256SUMS` cannot be downloaded, holds zero or more than one entry for the target archive, or the archive's
  SHA-256 digest differs from that entry
- **THEN** the build fails with a message saying verification failed, and nothing is extracted or installed

### Requirement: Extract and verify just binary

After checksum verification, the feature SHALL extract only `just` and `just.1` from the archive into a temporary
directory and verify that the extracted `just --version` reports `just <version>` before staging or replacing any target
file.

#### Scenario: Extracted binary version mismatch

- **WHEN** the extracted `just` executable fails to run or reports a version other than `just <version>`
- **THEN** the build fails with a message naming the expected and reported versions, and no target file is changed

### Requirement: Shell completions

When `installCompletions` is `true`, the feature SHALL generate offline completions from the verified `just` binary
(`--completions`) at `/usr/local/share/bash-completion/completions/just`, `/usr/local/share/zsh/site-functions/_just`,
and `/usr/share/fish/vendor_completions.d/just.fish` (root, `0644`), without installing those shells or
`bash-completion`. When `false`, it SHALL install none and remove any that already exist.

#### Scenario: Completion files match installed release

- **WHEN** the feature is installed with `installCompletions` set to `true` on an image with or without
  `bash-completion`, `zsh`, or `fish`
- **THEN** the three completion files exist as regular files owned by root with mode `0644`, each equals what
  `just --completions <shell>` prints for the installed release, and none of `bash-completion`, `zsh`, or `fish` is
  installed

#### Scenario: Existing completions removed when disabled

- **WHEN** the three completion files exist and the feature is installed with `installCompletions` set to `false`
- **THEN** all three completion files are removed, while `/usr/local/bin/just` and `/usr/local/share/man/man1/just.1`
  remain

### Requirement: Manual page

On every successful install, regardless of `installCompletions`, the feature SHALL ensure
`/usr/local/share/man/man1/just.1` exists as a regular file owned by root with mode `0644`, matching `just --man` for
the installed release, without installing `man`.

#### Scenario: Manual page installed without man package

- **WHEN** the feature is installed on an image with or without `man`, with `installCompletions` set to `true` or
  `false`
- **THEN** `/usr/local/share/man/man1/just.1` exists as a regular file owned by root with mode `0644`, matches
  `just --man`, and `man` is not installed

### Requirement: No extra environment, configuration, or default editor extension

The feature SHALL set no `containerEnv` variables, add no mounts or lifecycle hooks, declare no `customizations` (such
as VS Code or JetBrains extensions), install no companion tools such as `fzf` or `just-lsp`, write no file under any
user's home directory, and edit no shell startup files.

#### Scenario: Clean environment, home directories, and metadata after install

- **WHEN** the feature is installed with default options
- **THEN** neither the remote user's home nor `/root` holds any file or directory created by the install
- **AND** no environment variable starting with `JUST_` is set in the remote user's environment
- **AND** the feature metadata declares no `containerEnv`, `mounts`, `onCreateCommand`, `dependsOn`, or `customizations`

### Requirement: Install just prerequisites from configured repositories

The feature SHALL install only missing `curl`, CA certificates, `tar`, `gzip`, and `sha256sum` from the image's
configured repositories using the family's package manager (`apt-get`, `dnf`, `apk`, `zypper`, or `pacman`), adding no
repository or signing key and leaving no repository metadata or downloaded package in the package manager's cache. When
nothing is missing, it SHALL run no package manager.

#### Scenario: Minimal image prerequisites

- **WHEN** the feature is installed on a supported minimal image lacking `curl`, CA certificates, `tar`, `gzip`, or
  `sha256sum`
- **THEN** the install succeeds, all prerequisites are present, and the package manager cache holds no package index or
  downloaded package

#### Scenario: Prerequisites already present

- **WHEN** the feature is installed on an image that already provides all prerequisites
- **THEN** the install runs no package manager

### Requirement: Upgrade Arch Linux packages with a missing just prerequisite

On Arch Linux, whose package manager supports installing a package only together with a full system upgrade, installing
a missing download prerequisite SHALL also upgrade the image's packages.

#### Scenario: Missing prerequisite on Arch Linux

- **WHEN** the feature is installed on an Arch Linux image that lacks a prerequisite
- **THEN** the prerequisite is installed together with an upgrade of the image's packages, and the image's package
  repository configuration and signing keys remain unchanged

### Requirement: just usage guidance

`src/just/NOTES.md` SHALL cover the installed files and `installCompletions`, OS support, version pinning (`1.37.0` or
newer, optional leading `v`), using `just --choose` with an externally installed `fzf` or `JUST_CHOOSER`, global
justfiles, and optional third-party editor integrations (VS Code, JetBrains, and `just-lsp`).

#### Scenario: Notes cover required guidance

- **WHEN** a developer reads the generated `src/just/README.md`
- **THEN** it covers installed paths and `installCompletions`, OS support, version pinning (`1.37.0` or newer with
  optional leading `v`), `--choose` with `fzf` or `JUST_CHOOSER`, global justfiles, and optional editor integrations

### Requirement: Installing twice

A second install SHALL succeed and apply the later options. If `/usr/local/bin/just` already reports `just <version>`,
it SHALL skip downloading, leave the binary untouched, create `just.1` via `--man` if missing, and reconcile
completions. Otherwise (including unreadable version output), it SHALL download, verify, and atomically replace
`/usr/local/bin/just` and `just.1`, and reconcile completions.

#### Scenario: Same version twice

- **WHEN** the feature is installed twice with the same `version`
- **THEN** both installs succeed, the second downloads no archive, and `/usr/local/bin/just` keeps its inode and
  modification time

#### Scenario: Different options on second install

- **WHEN** the feature is installed with an explicit older `version` and `installCompletions` set to `false`, and then
  installed again with defaults (`version` set to `latest`, `installCompletions` set to `true`)
- **THEN** `just --version` reports the newer release, `/usr/local/share/man/man1/just.1` matches it, and the three
  completion files exist and match the newer release

#### Scenario: Toggling installCompletions on same version

- **WHEN** the feature is installed with `installCompletions` set to `true` and then installed again with the same
  `version` and `installCompletions` set to `false` (or vice versa)
- **THEN** the second install downloads no archive, leaves `/usr/local/bin/just` unchanged, and removes (or installs)
  the three completion files to match the later option

#### Scenario: Unreadable installed version

- **WHEN** `/usr/local/bin/just` exists as a regular file but exits non-zero or prints no recognizable version, and the
  feature is installed
- **THEN** the install succeeds and replaces it, and `just --version` reports `just <version>`

### Requirement: Failed installation keeps the previous state

When an installation fails, the feature SHALL leave any existing `/usr/local/bin/just`,
`/usr/local/share/man/man1/just.1`, and completion files untouched, and SHALL leave no temporary directory or staged
file behind. Prerequisite packages installed before the failure MAY remain, with their package manager caches cleaned.

#### Scenario: Failure over an existing installation

- **WHEN** a second install fails (for example due to an invalid option, checksum mismatch, missing release, or a
  non-regular file at a managed target path)
- **THEN** the earlier installed `just` binary, manual page, and completion files remain intact, and no temporary
  directory or staged file remains

### Requirement: Supported platforms

The feature SHALL support the images and architectures listed in `test/just/compatibility.json` and fail before making
any change on unsupported platforms, as "just platform gate" states.

#### Scenario: Unsupported architecture

- **WHEN** the feature is installed on a machine whose architecture is neither `x86_64` nor `aarch64`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming the
  architecture

#### Scenario: Unsupported distribution or missing package manager

- **WHEN** `/etc/os-release` is missing, names an unsupported distribution, or a needed prerequisite cannot be installed
  because the family's package manager is absent
- **THEN** the build fails before downloading anything, with a message naming what is missing or unsupported

### Requirement: just platform gate

Before running a package manager or downloading anything, the feature SHALL fail naming the problem when architecture is
not `x86_64` or `aarch64`, `/etc/os-release` is missing or matches no supported family (`apt-get`, `dnf`, `apk`,
`zypper`, `pacman`), the family's package manager is absent for a missing prerequisite, or any managed target path
exists as a directory or non-regular file (excluding a symlink to a regular file).

#### Scenario: Unsupported platform or non-regular target rejected early

- **WHEN** any of those preconditions fails
- **THEN** the build fails before any package manager runs or any network request is made, naming the problem
