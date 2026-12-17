# mise Specification

## Purpose

Installs the `mise` (mise-en-place) CLI for every user of a dev container from upstream's OpenPGP-verified GitHub
releases, keeps mise's installed tools, caches, and trust state on a per-dev-container volume that survives rebuilds,
exposes mise shims on `PATH`, optionally enables interactive shell activation, installs shell completions and the manual
page, and disables `mise self-update`.

Upstream sources:

- Home: https://mise.jdx.dev
- Source and README: https://github.com/jdx/mise
- LLM documentation index: https://mise.jdx.dev/llms.txt
- Installation guide: https://mise.jdx.dev/installing-mise.html
- Directories reference: https://mise.jdx.dev/directories.html
- Shell setup: https://mise.jdx.dev/shell-setup.html
- Shims: https://mise.jdx.dev/dev-tools/shims.html
- Packaging guide: https://mise.jdx.dev/packaging.html
- IDE integration: https://mise.jdx.dev/ide-integration.html
- Security overview: https://mise.jdx.dev/security.html
- Changelog: https://github.com/jdx/mise/blob/main/CHANGELOG.md
- Dev Container `updateRemoteUserUID`: https://containers.dev/implementors/json_reference/
- Dev Container Feature lifecycle hooks: https://containers.dev/implementors/features/
- Docker volumes: https://docs.docker.com/engine/storage/volumes/

## Requirements

### Requirement: mise on PATH for every user

The feature SHALL install the `mise` executable at `/usr/local/bin/mise`, executable by every user (mode `0755`, owned
by root), so that `mise` runs by name for the remote user, for root, and for features installed after this one in the
same build along with the container environment variables this feature sets.

#### Scenario: Remote user and root

- **WHEN** the feature is installed with default options on an image listed in `test/mise/compatibility.json`
- **THEN** `command -v mise` run as the remote user and as root resolves, following symbolic links, to
  `/usr/local/bin/mise`
- **AND** `/usr/local/bin/mise` is a regular file owned by root with mode `0755`, and `mise --version` exits 0

#### Scenario: Later feature runs mise

- **WHEN** a feature that installs after this one runs `mise --version` during its own install
- **THEN** the command succeeds and `MISE_DATA_DIR`, `MISE_CACHE_DIR`, and `MISE_STATE_DIR` resolve to the feature's
  locations under `/var/lib/mise`

### Requirement: Option version

The feature SHALL accept `version` and install that upstream mise release for every user, as "Select a mise release"
states.

| Field   | Value      |
| ------- | ---------- |
| Type    | `string`   |
| Default | `"latest"` |

#### Scenario: Omitted version

- **WHEN** the feature is installed without `version`, or with `version` set to `latest`
- **THEN** `mise --version`, run as the remote user, reports the release that
  `https://github.com/jdx/mise/releases/latest` redirected to when the image was built

#### Scenario: Explicit version

- **WHEN** the feature is installed with `version` naming an existing release at or above `2026.9.0`, such as
  `2026.11.16`
- **THEN** `mise --version` run as the remote user and as root reports that exact release

#### Scenario: Leading v accepted

- **WHEN** the feature is installed with `version` carrying a leading `v`, such as `v2026.11.16`
- **THEN** `mise --version` reports `2026.11.16`

#### Scenario: Version below the minimum

- **WHEN** `version` names a release older than `2026.9.0`, such as `2026.8.9`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming `2026.9.0` as
  the minimum

#### Scenario: Malformed version

- **WHEN** `version` is empty or is neither `latest` nor `YYYY.M.PATCH` of decimal numbers without leading zeros (with
  optional leading `v`), such as `2026.11`, `2026.09.0`, `main`, or `2026.11.0-alpha`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming `version`,
  the value, and the accepted forms

#### Scenario: Release that does not exist

- **WHEN** `version` has the accepted form at or above `2026.9.0` but names no release upstream published
- **THEN** the build fails with a message naming the requested version, and `/usr/local/bin/mise` is left as it was
  before this install

### Requirement: Option activateShell

The feature SHALL accept `activateShell` to control whether interactive shell activation is configured for bash, zsh,
and fish, as "Activate mise in interactive shells when enabled" states.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `true`    |

#### Scenario: Omitted activateShell

- **WHEN** the feature is installed without `activateShell`
- **THEN** interactive shell activation is enabled as when `activateShell` is `true`

#### Scenario: Disabled activateShell

- **WHEN** the feature is installed with `activateShell` set to `false`
- **THEN** no interactive shell activation hook is left in system bash, zsh, or fish configuration files
- **AND** `/etc/profile.d/mise.sh` and `containerEnv.PATH` still keep `/var/lib/mise/data/shims` on `PATH`

#### Scenario: Invalid activateShell

- **WHEN** `activateShell` is neither `true` nor `false`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming
  `activateShell` and the value

### Requirement: Select a mise release

The feature SHALL accept for `version` either `latest` or one CalVer release `YYYY.M.PATCH` of decimal numbers without
leading zeros (with optional leading `v`) that is `2026.9.0` or later, the first release baseline providing
self-contained completions and `mise-self-update-instructions.toml` without external tools. It SHALL reject any other
value before installing packages or downloading anything.

#### Scenario: Rejected version before any network call

- **WHEN** `version` is outside the accepted forms or below `2026.9.0`
- **THEN** the build fails before any package manager runs or any network request is made

### Requirement: Resolve the latest mise release

For `latest`, the feature SHALL read the redirect of `https://github.com/jdx/mise/releases/latest` over HTTPS without
following it and accept only `v<YYYY>.<M>.<PATCH>` at or above `2026.9.0` under
`https://github.com/jdx/mise/releases/tag/`. Relying on TLS alone for this unsigned redirect is accepted because it
yields only a tag name, and the release itself is still verified against its signed checksum list.

#### Scenario: Unusable latest redirect

- **WHEN** `version` is `latest` and `https://github.com/jdx/mise/releases/latest` fails, does not redirect to a tag
  under `https://github.com/jdx/mise/releases/tag/`, or names a tag outside `v<YYYY>.<M>.<PATCH>` or below `2026.9.0`
- **THEN** the build fails with a message naming the URL and what was received, and no release checksum list or archive
  is downloaded

### Requirement: Select the release build for the platform

The feature SHALL install the release build matching the container's CPU architecture (`x86_64` or `aarch64`) and C
library: the glibc build (`linux-x64` or `linux-arm64`) where the image uses glibc (requiring glibc `2.18` or newer),
and the statically linked musl build (`linux-x64-musl` or `linux-arm64-musl`) where the image uses musl.

#### Scenario: glibc image

- **WHEN** the feature is installed on a glibc-based image with glibc `2.18` or newer
- **THEN** `mise doctor` (including `mise doctor --json`) reports the matching `<arch>-unknown-linux-gnu` target triple

#### Scenario: musl image

- **WHEN** the feature is installed on a musl-based image
- **THEN** `mise doctor` (including `mise doctor --json`) reports the matching `<arch>-unknown-linux-musl` target triple

#### Scenario: glibc below minimum or unidentified C library

- **WHEN** the feature is installed on a non-musl image whose glibc is older than `2.18` or whose C library cannot be
  identified
- **THEN** the build fails before downloading anything or running a package manager, with a message naming the C library
  requirement

### Requirement: Download mise release assets

For the resolved `<version>` (without leading `v`) and `<target>` (`linux-x64`, `linux-x64-musl`, `linux-arm64`, or
`linux-arm64-musl`), the feature SHALL download `SHASUMS256.asc` and `mise-v<version>-<target>.tar.gz` from
`https://github.com/jdx/mise/releases/download/v<version>/` over HTTPS on every hop including redirects. It SHALL run no
upstream installer script.

#### Scenario: Release without an archive for the target

- **WHEN** the requested release publishes no archive for the container's platform target
- **THEN** the build fails before installing anything, leaving any earlier `/usr/local/bin/mise` unchanged

### Requirement: mise release signing key

The feature SHALL fetch upstream's OpenPGP public key from `https://mise.jdx.dev/gpg-key.pub` over HTTPS without
following redirects and accept it only when it holds one primary key with fingerprint
`24853EC9F655CE80B48E6C3A8B81C9D17413A06D`. Fetching the key relies on TLS alone; this risk is accepted because only the
pinned primary fingerprint is accepted and a key rotation intentionally fails until updated.

#### Scenario: Key file rejected on mismatch or extra primary keys

- **WHEN** `https://mise.jdx.dev/gpg-key.pub` cannot be fetched, holds zero or more than one primary key, or has a
  primary fingerprint other than `24853EC9F655CE80B48E6C3A8B81C9D17413A06D`
- **THEN** the build fails with a message naming the URL or fingerprint, and nothing is extracted or installed

### Requirement: Verify mise release signature

The feature SHALL verify and decrypt `SHASUMS256.asc` using GnuPG in an isolated temporary keyring and `GNUPGHOME`
without weakening any check, SHALL fail on any `BADSIG`, `ERRSIG`, `EXPSIG`, `EXPKEYSIG`, or `REVKEYSIG` status or any
`VALIDSIG` whose primary fingerprint differs from `24853EC9F655CE80B48E6C3A8B81C9D17413A06D`, and SHALL read checksums
only from the decrypted plaintext emitted by GnuPG.

#### Scenario: Signature by pinned key succeeds

- **WHEN** `SHASUMS256.asc` carries a valid signature by `24853EC9F655CE80B48E6C3A8B81C9D17413A06D`
- **THEN** only the decrypted plaintext emitted by GnuPG is used for archive verification

#### Scenario: Untrusted, tampered, or missing signature

- **WHEN** `SHASUMS256.asc` is unavailable, altered after signing, or signed by a key whose primary fingerprint differs
  from `24853EC9F655CE80B48E6C3A8B81C9D17413A06D`
- **THEN** the build fails with a message saying verification failed, and nothing is extracted or installed

#### Scenario: Entry outside signed text

- **WHEN** an archive entry is appended outside the OpenPGP signed message block of `SHASUMS256.asc`
- **THEN** it is ignored and the build fails verification

### Requirement: Verify mise archive checksum and extract

The feature SHALL verify that the decrypted checksum text holds one SHA-256 entry matching
`./mise-v<version>-<target>.tar.gz` and that the downloaded archive's SHA-256 digest equals that entry before extracting
only `mise/bin/mise` and `mise/man/man1/mise.1` into a temporary directory, ignoring `mise/bin/mise.d` and all other
archive members.

#### Scenario: Digest matches

- **WHEN** the archive's SHA-256 digest equals its single entry in the decrypted checksum text
- **THEN** `mise` is extracted, verified to report `<version>` before installation, and `mise/man/man1/mise.1` is
  installed while `mise/bin/mise.d` is ignored

#### Scenario: Archive digest mismatch or ambiguous entry

- **WHEN** the archive's SHA-256 digest differs from its entry, or the decrypted text holds zero or more than one entry
  for `./mise-v<version>-<target>.tar.gz`
- **THEN** the build fails with a message saying verification failed, and nothing is extracted or installed

### Requirement: Disable mise self-update

On every successful install, the feature SHALL install `/usr/local/lib/mise/mise-self-update-instructions.toml` (regular
file, mode `0644`, owned by root) containing update instructions directing users to change the feature's `version`
option in `devcontainer.json` and rebuild the container. Because mise resolves that file relative to
`/usr/local/bin/mise`, `mise self-update` and automatic self-updates SHALL be disabled by default and SHALL report those
instructions.

#### Scenario: Self-update disabled in container

- **WHEN** the feature is installed
- **THEN** `/usr/local/lib/mise/mise-self-update-instructions.toml` is a regular file owned by root with mode `0644`
- **AND** `mise doctor --json` reports `self_update_available` as `false`, and `mise self-update` exits non-zero while
  printing the instructions and leaving `/usr/local/bin/mise` unchanged

### Requirement: Persist mise data, cache, and state per dev container

The feature SHALL mount a named volume `mise-${devcontainerId}`, one per dev container, at `/var/lib/mise`, and set in
`containerEnv`: `MISE_DATA_DIR=/var/lib/mise/data`, `MISE_CACHE_DIR=/var/lib/mise/cache`, and
`MISE_STATE_DIR=/var/lib/mise/state`. It SHALL leave `MISE_CONFIG_DIR` and `MISE_TRUSTED_CONFIG_PATHS` unset, and write
nothing inside `/var/lib/mise` at build time.

#### Scenario: Environment variables and volume isolation

- **WHEN** two different dev containers install this feature
- **THEN** each mounts its own volume at `/var/lib/mise`, `/var/lib/mise` holds nothing written at image build time,
  `MISE_DATA_DIR`, `MISE_CACHE_DIR`, and `MISE_STATE_DIR` point under `/var/lib/mise`, and `MISE_CONFIG_DIR` and
  `MISE_TRUSTED_CONFIG_PATHS` are unset

#### Scenario: Tools, cache, and trust state survive rebuilds

- **WHEN** the remote user installs a tool and trusts a project configuration at runtime, and the dev container is
  rebuilt with the same volume
- **THEN** the installed tool, cached metadata, and trust record in `/var/lib/mise` survive the rebuild without
  re-installing

#### Scenario: User global config remains active

- **WHEN** a user provides `~/.config/mise/config.toml` (for example via dotfiles or a home mount)
- **THEN** `mise config` and `mise doctor --json` resolve global config from `~/.config/mise`

### Requirement: Expose mise shims on PATH

The feature SHALL prepend `/var/lib/mise/data/shims` to `PATH` in `containerEnv` and SHALL write
`/etc/profile.d/mise.sh` (regular file, mode `0644`, owned by root) to prepend `/var/lib/mise/data/shims` to `PATH` only
when not already present, so that mise-managed shims remain first on `PATH` in non-interactive shells, scripts, editors,
and login shells whose `/etc/profile` resets `PATH`, without duplicating the entry.

#### Scenario: Shims on PATH in login and non-login shells

- **WHEN** the remote user opens a non-login shell or a login shell (including on an image whose `/etc/profile` resets
  `PATH`)
- **THEN** `/var/lib/mise/data/shims` appears first on `PATH`, without duplication, and `mise doctor --json` reports
  `shims_on_path` as `true`

### Requirement: Activate mise in interactive shells when enabled

When `activateShell` is `true`, the feature SHALL add a `# >>> mise-feature >>>` … `# <<< mise-feature <<<` hook running
`eval "$(/usr/local/bin/mise activate <shell>)"` (guarded to interactive shells and executable `mise`) to existing
`/etc/bash.bashrc` or `/etc/bashrc`, and `/etc/zsh/zshrc` or `/etc/zshrc`, and write
`/usr/share/fish/vendor_conf.d/mise-activate.fish` (`0644`, root, guarded by `status is-interactive` and
`MISE_FISH_AUTO_ACTIVATE`), creating no absent rc files or shells.

#### Scenario: Interactive shells activated by default

- **WHEN** the feature is installed with `activateShell` `true` on an image that has bash, zsh, or fish
- **THEN** an interactive shell of each present shell has `mise` activated (`mise doctor --json` reports `activated` as
  `true`), while non-interactive shells (`bash -c`, `sh -c`) do not run the interactive activation hook

#### Scenario: Absent rc files and shells not created or installed

- **WHEN** the feature is installed on a minimal image lacking zsh, fish, or a system bashrc file
- **THEN** none of `zsh`, `fish`, `/etc/bash.bashrc`, `/etc/bashrc`, `/etc/zsh/zshrc`, or `/etc/zshrc` is created or
  installed

#### Scenario: Fish auto-activation opt-out

- **WHEN** `activateShell` is `true` and a user sets `MISE_FISH_AUTO_ACTIVATE=0` in fish
- **THEN** `/usr/share/fish/vendor_conf.d/mise-activate.fish` skips interactive activation

### Requirement: Remove interactive shell activation when disabled

When `activateShell` is `false`, the feature SHALL write no interactive activation hook, SHALL strip any existing
`# >>> mise-feature >>>` … `# <<< mise-feature <<<` block from existing `/etc/bash.bashrc`, `/etc/bashrc`,
`/etc/zsh/zshrc`, and `/etc/zshrc` files, and SHALL remove `/usr/share/fish/vendor_conf.d/mise-activate.fish` if
present.

#### Scenario: Existing hooks removed when activateShell is false

- **WHEN** `activateShell` is set to `false` on a fresh or repeat install
- **THEN** no `# >>> mise-feature >>>` block remains in existing system bash/zsh rc files and
  `/usr/share/fish/vendor_conf.d/mise-activate.fish` is absent

### Requirement: Shell completions

On every successful install, the feature SHALL generate self-contained completions offline from the installed `mise`
binary (with isolated temporary `HOME`/`MISE_*_DIR`, `MISE_OFFLINE=1`, and `MISE_DISABLE_UPDATE_WARNING=1`) to
`/usr/local/share/bash-completion/completions/mise`, `/usr/local/share/zsh/site-functions/_mise`, and
`/usr/share/fish/vendor_completions.d/mise.fish` (mode `0644`, owned by root), without installing `bash`,
`bash-completion`, `zsh`, or `fish`.

#### Scenario: Completion files match installed release

- **WHEN** the feature is installed on an image with or without `bash-completion`, `zsh`, or `fish`
- **THEN** the three completion files exist as regular files owned by root with mode `0644`, each equals what
  `mise completion <shell>` prints for the installed release, and none of `bash-completion`, `zsh`, or `fish` is
  installed

### Requirement: Manual page

When extracting a release archive, the feature SHALL install `mise/man/man1/mise.1` to
`/usr/local/share/man/man1/mise.1` as a regular file owned by root with mode `0644`, without installing `man`.

#### Scenario: Manual page installed without man package

- **WHEN** the feature is installed on an image with or without `man`
- **THEN** `/usr/local/share/man/man1/mise.1` exists as a regular file owned by root with mode `0644` and `man` is not
  installed

### Requirement: Use the group mise for non-root write access

When the remote user is not root, the feature SHALL add that user to a system group `mise`, creating it when absent. It
SHALL reuse an existing `mise` group (keeping its GID) only when no other account belongs to it as a listed member or
primary group; otherwise the build SHALL fail before downloading anything or installing packages.

#### Scenario: Non-root remote user in group mise

- **WHEN** the feature is installed for a non-root remote user
- **THEN** the remote user is a member of `mise`

#### Scenario: Existing group belongs to another account or is primary group

- **WHEN** the feature is installed for a non-root remote user on an image where `mise` is that user's primary group or
  another account is a member of `mise` or uses it as its primary group
- **THEN** the build fails before downloading anything or installing packages, with a message naming the conflict

### Requirement: Set mise volume mount permissions

When the remote user is not root, `/var/lib/mise` SHALL belong to `${REMOTE_USER}:mise` with mode `2775` (nothing
world-writable), preserving write access if Dev Container tooling changes that user's UID. When the remote user is root,
the feature SHALL create no group `mise` and `/var/lib/mise` SHALL belong to `root:root` with mode `0755`.

#### Scenario: Remote user UID remapped after build

- **WHEN** Dev Container tooling changes the non-root remote user's UID to match a host user
- **THEN** the remote user retains group `mise` membership and writes into a newly mounted `/var/lib/mise` volume
  without elevated privileges

#### Scenario: Root remote user

- **WHEN** the feature is installed for remote user `root`
- **THEN** no group `mise` is created, and `/var/lib/mise` is owned by `root:root` with mode `0755`

### Requirement: Prepare mise volume directories at container creation

The feature SHALL declare `onCreateCommand` `/usr/local/share/mise-feature/initialize` running as the remote user before
user creation commands, ensuring `/var/lib/mise/data`, `/var/lib/mise/data/shims`, `/var/lib/mise/cache`, and
`/var/lib/mise/state` exist. If directory creation fails, it SHALL warn to stderr naming `/var/lib/mise` and the reason,
and exit `0`.

#### Scenario: New volume initialized

- **WHEN** a dev container is created with a new volume at `/var/lib/mise`
- **THEN** `/var/lib/mise/data`, `/var/lib/mise/data/shims`, `/var/lib/mise/cache`, and `/var/lib/mise/state` exist and
  the remote user writes to each without elevated privileges

### Requirement: Repair non-fitting mise volume ownership

At each container creation, `initialize` SHALL skip root and otherwise verify `/var/lib/mise` fits the current UID
(writable and all entries below owned by that UID without following symlinks, falling back to `ls` if `find` is absent).
When non-fitting and passwordless `sudo` works, it SHALL run `chown -hR -P <uid>[:<mise_gid>]` bounded to
`/var/lib/mise` without restoring cleared executable special bits or adding sudoers rules; otherwise it SHALL warn
naming `/var/lib/mise` and exit `0`.

#### Scenario: Volume filled under another UID repaired

- **WHEN** a dev container is created whose volume holds files written by another UID or root (including a `6755`
  executable or symbolic links pointing outside `/var/lib/mise`) and the remote user has passwordless `sudo`
- **THEN** after creation the remote user owns everything inside `/var/lib/mise`, nothing outside `/var/lib/mise`
  changes, cleared setuid/setgid bits on executables are not restored, and `sudo` is not run when the volume already
  fits

#### Scenario: No passwordless sudo on non-fitting volume

- **WHEN** a dev container is created whose volume does not fit the remote user and `sudo` is absent or requires a
  password
- **THEN** creation succeeds, a warning naming `/var/lib/mise` and the reason is printed to stderr, and existing
  ownership inside the volume is left unchanged

### Requirement: No build-time tool installation or default editor extension

The feature SHALL install no dev tools at build time, SHALL declare no `customizations` (such as VS Code or JetBrains
extensions), and SHALL write no file under any user's home directory (`~/.config/mise`, `~/.local/share/mise`,
`~/.gnupg`, `~/.bashrc`, `~/.zshrc`, etc.) during build-time installation.

#### Scenario: Clean home directories and metadata after install

- **WHEN** the feature is installed with default options
- **THEN** neither the remote user's home nor `/root` contains `.config/mise`, `.local/share/mise`, `.local/state/mise`,
  `.cache/mise`, or `.gnupg` created by the install
- **AND** the feature metadata declares no `customizations`

### Requirement: Install mise prerequisites from configured repositories

The feature SHALL install only missing `curl`, CA certificates, GnuPG, `tar`, `gzip`, and `sha256sum` from the image's
configured repositories using the family's package manager (`apt-get`, `dnf`, `apk`, `zypper`, or `pacman`), adding no
repository or key and cleaning package caches afterward. When nothing is missing, it SHALL run no package manager.

#### Scenario: Minimal image prerequisites

- **WHEN** the feature is installed on a supported minimal image lacking `curl`, CA certificates, `gpg`, `tar`, `gzip`,
  or `sha256sum`
- **THEN** the install succeeds, all prerequisites are present, and the package manager cache holds no package index or
  downloaded package

#### Scenario: Prerequisites already present

- **WHEN** the feature is installed on an image that already provides all prerequisites
- **THEN** the install runs no package manager

### Requirement: Upgrade Arch Linux packages with a missing mise prerequisite

On Arch Linux, whose package manager supports installing a package only together with a full system upgrade, installing
a missing download prerequisite SHALL also upgrade the image's packages.

#### Scenario: Missing prerequisite on Arch Linux

- **WHEN** the feature is installed on an Arch Linux image that lacks a prerequisite
- **THEN** the prerequisite is installed together with an upgrade of the image's packages, and the image's package
  repository configuration and signing keys remain unchanged

### Requirement: mise usage guidance

`src/mise/NOTES.md` SHALL explain version pinning and updating via `version`, running `mise install` in
`postCreateCommand` plus runtime build deps, the `/var/lib/mise` layout (`data`, `cache`, `state`) and manual ownership
repair, leaving `MISE_CONFIG_DIR` for dotfiles, why `MISE_STATE_DIR` persists trust without auto-trust, shims vs
`activateShell`, and optional editor integration (`hverlin.mise-vscode`).

#### Scenario: Notes cover required guidance

- **WHEN** a developer reads the generated `src/mise/README.md`
- **THEN** it covers pinning `version` vs `mise self-update`, `postCreateCommand` and runtime build dependencies,
  `mise cache clear`/`mise prune` and volume repair, `MISE_CONFIG_DIR`, `mise trust`, shims vs `activateShell`
  (`MISE_FISH_AUTO_ACTIVATE=0`), and optional `hverlin.mise-vscode`

### Requirement: Installing twice

Installing the feature a second time on the same image SHALL succeed and apply later options. If `/usr/local/bin/mise`
already reports the resolved version, it SHALL keep `/usr/local/bin/mise` and `mise.1` untouched without downloading the
archive while reconciling `activateShell`, completions, profile snippet, self-update instructions, `initialize`, and
permissions; otherwise it SHALL atomically replace `/usr/local/bin/mise` and `mise.1` and regenerate completions.

#### Scenario: Same version twice

- **WHEN** the feature is installed twice with the same `version`
- **THEN** both installs succeed, the second install downloads no release archive, and `/usr/local/bin/mise` keeps its
  inode and modification time

#### Scenario: Different options on second install

- **WHEN** the feature is installed with an explicit older `version` and `activateShell` `false`, and then installed
  again with defaults (`version` `latest`, `activateShell` `true`)
- **THEN** `mise --version` reports the newer release, completion files and `mise.1` match the newer release, and
  interactive shell activation hooks are active

#### Scenario: Disabling activateShell on second install

- **WHEN** the feature is installed with `activateShell` `true` and then installed again with the same `version` and
  `activateShell` `false`
- **THEN** the second install skips downloading the archive, removes the marker blocks from existing bash/zsh rc files
  and removes `/usr/share/fish/vendor_conf.d/mise-activate.fish`, while keeping `/usr/local/bin/mise` and
  `/etc/profile.d/mise.sh`

### Requirement: Reject different non-root remote user on second install

A second install for the same remote user SHALL create no duplicate group or membership; a second install for a
different non-root remote user SHALL fail before downloading anything or installing packages because group `mise`
belongs to the first user.

#### Scenario: Different non-root remote user on second install

- **WHEN** the feature is installed for one non-root remote user and then installed again for a different non-root
  remote user
- **THEN** the second install fails before downloading anything with a message naming the existing `mise` group conflict

### Requirement: Failed installation keeps the previous state

When an installation fails, the feature SHALL leave any existing `/usr/local/bin/mise`, completions, manual page,
`/etc/profile.d/mise.sh`, self-update instructions, initialization script, and existing shell rc marker blocks
untouched, and SHALL leave no temporary directory, keyring, or staged file behind. Prerequisite packages installed
before the failure MAY remain, with their package manager caches cleaned.

#### Scenario: Failure over an existing installation

- **WHEN** a second install fails (for example due to verification failure, an invalid option, or a non-regular file at
  a target path such as `/usr/local/bin/mise` being a directory)
- **THEN** the earlier installed `mise` binary and files remain intact and no temporary directory, keyring, or staged
  file remains

### Requirement: Supported platforms

The feature SHALL support the images and architectures listed in `test/mise/compatibility.json` and fail before any
change on unsupported platforms, as "mise platform gate" states.

#### Scenario: Unsupported architecture

- **WHEN** the feature is installed on a machine whose architecture is neither `x86_64` nor `aarch64`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming the
  architecture

#### Scenario: Unsupported distribution or missing package manager

- **WHEN** `/etc/os-release` is missing, names an unsupported distribution, or a needed prerequisite cannot be installed
  because the family's package manager is absent
- **THEN** the build fails before downloading anything, with a message naming what is missing or unsupported

### Requirement: mise platform gate

The feature SHALL fail before downloading anything or installing packages, naming the problem, when architecture is not
`x86_64` or `aarch64`, `/etc/os-release` matches no supported family (`apt-get`, `dnf`, `apk`, `zypper`, `pacman`), the
family's package manager is missing when a prerequisite is missing, a non-musl image lacks glibc `2.18`+, the remote
user is missing, or the `mise` group cannot be used or created.

#### Scenario: Unsupported platform or missing remote user rejected early

- **WHEN** any of those preconditions fails
- **THEN** the build fails before any package manager runs or any network request is made, naming the problem
