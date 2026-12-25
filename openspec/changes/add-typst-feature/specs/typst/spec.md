## Purpose

Installs the Typst CLI and, by default, the Tinymist CLI (LSP, preview server, lint, and built-in `typstyle` formatter),
Noto CJK system fonts, offline shell completions, and the Tinymist VS Code extension on glibc Linux dev containers.

Upstream sources:

- Typst home: https://github.com/typst/typst
- Typst documentation: https://typst.app/docs/
- Tinymist home: https://github.com/Myriad-Dreamin/tinymist
- Tinymist documentation: https://myriad-dreamin.github.io/tinymist/

## ADDED Requirements

### Requirement: typst on PATH for every user

The feature SHALL install the `typst` executable at `/usr/local/bin/typst` as a regular file owned by root with mode
`0755`, so that `typst` runs by name for the remote user and for root.

#### Scenario: Remote user and root

- **WHEN** the feature is installed with default options on an image listed in `test/typst/compatibility.json`
- **THEN** `command -v typst` run as the remote user and as root resolves, following symbolic links, to
  `/usr/local/bin/typst`
- **AND** `/usr/local/bin/typst` is a regular file owned by root with mode `0755`, and `typst --version` exits 0

### Requirement: Option version

The feature SHALL accept the option `version` as declared here and install that upstream `typst` release for every user,
as "Select a typst release" states.

| Field   | Value      |
| ------- | ---------- |
| Type    | `string`   |
| Default | `"latest"` |

#### Scenario: Omitted version

- **WHEN** the feature is installed without `version`, or with `version` set to `latest`
- **THEN** `typst --version`, run as the remote user, reports the release that the latest-release redirect pointed to
  during the build

#### Scenario: Explicit version

- **WHEN** the feature is installed with `version` naming a published stable release at or above `0.14.0`, with or
  without a single leading `v`
- **THEN** `typst --version` run as the remote user and as root reports `typst <version>` (without a leading `v`)

#### Scenario: Rejected version

- **WHEN** `version` is empty, malformed, a prerelease, or below `0.14.0`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming `version`,
  the value, and the accepted form and minimum

#### Scenario: Release does not exist

- **WHEN** `version` has the accepted form at or above `0.14.0` but names no release upstream published
- **THEN** the build fails with a message naming the requested version, leaving any earlier `/usr/local/bin/typst`
  unchanged

### Requirement: Option installTinymist

The feature SHALL accept the option `installTinymist` as declared here to control whether the `tinymist` CLI binary is
installed at `/usr/local/bin/tinymist` as a regular file owned by root with mode `0755`.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `true`    |

#### Scenario: Omitted installTinymist

- **WHEN** the feature is installed without `installTinymist`
- **THEN** `tinymist` is installed at `/usr/local/bin/tinymist` as when `installTinymist` is `true`, and
  `command -v
  tinymist` resolves to it for the remote user and for root

#### Scenario: Disabled installTinymist

- **WHEN** the feature is installed with `installTinymist` set to `false`
- **THEN** `/usr/local/bin/tinymist` and its three completion files do not exist afterward
- **AND** `/usr/local/bin/typst` is still installed

#### Scenario: Invalid installTinymist

- **WHEN** `installTinymist` is neither `true` nor `false`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming
  `installTinymist` and the value

### Requirement: Option tinymistVersion

The feature SHALL accept the option `tinymistVersion` as declared here and install that upstream `tinymist` release when
`installTinymist` is `true`, as "Select a tinymist release" states. The value SHALL be validated even when
`installTinymist` is `false`.

| Field   | Value      |
| ------- | ---------- |
| Type    | `string`   |
| Default | `"latest"` |

#### Scenario: Omitted tinymistVersion

- **WHEN** the feature is installed with `installTinymist` enabled and without `tinymistVersion`, or with
  `tinymistVersion` set to `latest`
- **THEN** the first line of `tinymist --version`, run as the remote user, equals `tinymist v<version>` for the release
  that the latest-release redirect pointed to during the build

#### Scenario: Explicit tinymistVersion

- **WHEN** the feature is installed with `installTinymist` enabled and `tinymistVersion` naming a published stable
  release at or above `0.14.0`, with or without a single leading `v`
- **THEN** the first line of `tinymist --version` run as the remote user and as root equals `tinymist v<version>`

#### Scenario: Rejected tinymistVersion

- **WHEN** `tinymistVersion` is empty, malformed, a prerelease, or below `0.14.0`, whether `installTinymist` is `true`
  or `false`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming
  `tinymistVersion`, the value, and the accepted form and minimum

#### Scenario: Tinymist release does not exist

- **WHEN** `installTinymist` is `true` and `tinymistVersion` has the accepted form at or above `0.14.0` but names no
  release upstream published
- **THEN** the build fails with a message naming the requested version, leaving any earlier `/usr/local/bin/tinymist`
  unchanged

### Requirement: Option installCjkFonts

The feature SHALL accept the option `installCjkFonts` as declared here to control whether Noto CJK system fonts (Sans
and Serif) are installed from the image's configured signed repositories, as "CJK system fonts" states.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `true`    |

#### Scenario: Omitted installCjkFonts

- **WHEN** the feature is installed without `installCjkFonts`
- **THEN** Noto CJK Sans and Serif fonts are installed as when `installCjkFonts` is `true`

#### Scenario: Disabled installCjkFonts

- **WHEN** the feature is installed with `installCjkFonts` set to `false` on a fresh image
- **THEN** no CJK font package is requested or installed

#### Scenario: Invalid installCjkFonts

- **WHEN** `installCjkFonts` is neither `true` nor `false`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming
  `installCjkFonts` and the value

### Requirement: Option installCompletions

The feature SHALL accept the option `installCompletions` as declared here to control whether system shell completion
scripts for bash, zsh, and fish are installed for `typst` and, when `installTinymist` is `true`, for `tinymist`, as
"Shell completions" states.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `true`    |

#### Scenario: Omitted installCompletions

- **WHEN** the feature is installed without `installCompletions`
- **THEN** shell completion scripts are installed as when `installCompletions` is `true`

#### Scenario: Disabled installCompletions

- **WHEN** the feature is installed with `installCompletions` set to `false`
- **THEN** none of the completion files managed by this feature exists afterward
- **AND** `/usr/local/bin/typst` (and `/usr/local/bin/tinymist` when enabled) are still installed

#### Scenario: Invalid installCompletions

- **WHEN** `installCompletions` is neither `true` nor `false`
- **THEN** the build fails before downloading anything or running a package manager, with a message naming
  `installCompletions` and the value

### Requirement: Select a typst release

The feature SHALL accept for `version` either `latest` or a release `MAJOR.MINOR.PATCH` of decimal numbers without
leading zeros (with an optional single leading `v`) that is `0.14.0` or later, the first upstream release supporting
variable fonts needed by distribution Noto CJK font packages. It SHALL reject any other value before running a package
manager or making any network request.

#### Scenario: Rejected typst version before any network call

- **WHEN** `version` is outside the accepted forms or below `0.14.0`
- **THEN** the build fails before any package manager runs or any network request is made

### Requirement: Resolve the latest typst release

For `version` set to `latest`, the feature SHALL read the `HEAD` redirect of
`https://github.com/typst/typst/releases/latest` over HTTPS without following it, accepting only a tag under
`https://github.com/typst/typst/releases/tag/` matching `v<MAJOR.MINOR.PATCH>` at or above `0.14.0`. Because upstream
publishes no signature for that redirect, TLS alone is relied on; this risk is accepted because no independent signed
release index exists upstream.

#### Scenario: Unusable latest typst redirect

- **WHEN** `version` is `latest` and `https://github.com/typst/typst/releases/latest` fails, does not redirect under
  `https://github.com/typst/typst/releases/tag/`, or names a tag that is malformed, lacks the leading `v`, or is below
  `0.14.0`
- **THEN** the build fails with a message naming the URL and what was received, and no `typst` release archive is
  downloaded

### Requirement: Download and verify typst binary

For `<version>` and `<arch>` (`x86_64`/`aarch64`), the feature SHALL download
`https://github.com/typst/typst/releases/download/v<version>/typst-<arch>-unknown-linux-musl.tar.xz` over HTTPS on every
hop, with no installer script or embedded hash. Upstream publishes no checksum, signature, or attestation, so TLS alone
is accepted. Extract only `typst` and verify `typst --version` starts with `typst <version>` before staging.

#### Scenario: Extracted typst version mismatch or missing archive

- **WHEN** the requested release publishes no archive for the container's architecture, the download fails, or the
  extracted `typst` binary fails to run or reports a version that does not start with `typst <version>`
- **THEN** the build fails with an actionable message naming the expected and reported versions (when executed), and no
  target file is changed

### Requirement: Select a tinymist release

The feature SHALL accept for `tinymistVersion` either `latest` or a release `MAJOR.MINOR.PATCH` of decimal numbers
without leading zeros (with an optional single leading `v`) that is `0.14.0` or later. It SHALL reject any other value
before running a package manager or making any network request, even when `installTinymist` is `false`.

#### Scenario: Rejected tinymist version before any network call

- **WHEN** `tinymistVersion` is outside the accepted forms or below `0.14.0`
- **THEN** the build fails before any package manager runs or any network request is made

### Requirement: Resolve the latest tinymist release

When `installTinymist` is `true` and `tinymistVersion` is `latest`, the feature SHALL read the HTTPS `HEAD` redirect of
`https://github.com/Myriad-Dreamin/tinymist/releases/latest` without following it, accepting only
`https://github.com/Myriad-Dreamin/tinymist/releases/tag/v<MAJOR.MINOR.PATCH>` at or above `0.14.0`. Because upstream
does not sign this redirect, TLS alone is relied on; this risk is accepted because the resolved version is verified
against its `.sha256` file.

#### Scenario: Unusable latest tinymist redirect

- **WHEN** `installTinymist` is `true`, `tinymistVersion` is `latest`, and
  `https://github.com/Myriad-Dreamin/tinymist/releases/latest` fails, does not redirect under
  `https://github.com/Myriad-Dreamin/tinymist/releases/tag/`, or names a tag that is malformed, lacks the leading `v`,
  or is below `0.14.0`
- **THEN** the build fails with a message naming the URL and what was received, and no `tinymist` archive or checksum
  file is downloaded

### Requirement: Download and verify tinymist archive

When `installTinymist` is `true`, the feature SHALL download `tinymist-<arch>-unknown-linux-musl.tar.gz` and its
`.sha256` from `https://github.com/Myriad-Dreamin/tinymist/releases/download/v<version>/` over HTTPS on every hop. It
SHALL verify one `.sha256` entry (allowing `*`) matches the archive's SHA-256 before extraction. The unsigned `.sha256`
relies on TLS alone (accepted risk).

#### Scenario: Tinymist digest matches

- **WHEN** the `.sha256` file holds one entry for the target archive and the archive's SHA-256 digest equals that entry
- **THEN** the feature proceeds to extract and verify the `tinymist` binary

#### Scenario: Tinymist digest mismatch or missing checksum

- **WHEN** the `.sha256` file cannot be downloaded, holds zero or more than one entry for the target archive, or the
  archive's SHA-256 digest differs from that entry
- **THEN** the build fails with a message saying verification failed, and nothing is extracted or installed

### Requirement: Extract and verify tinymist binary

After checksum verification, the feature SHALL extract only `tinymist` from the archive into a temporary directory and
verify that the first line of `tinymist --version` equals `tinymist v<version>` before staging or replacing
`/usr/local/bin/tinymist`.

#### Scenario: Extracted tinymist version mismatch

- **WHEN** the extracted `tinymist` executable fails to run or its first version line is not `tinymist v<version>`
- **THEN** the build fails with a message naming the expected and reported versions, and no target file is changed

### Requirement: CJK system fonts

When `installCjkFonts` is `true`, the feature SHALL install the distribution's Noto CJK Sans and Serif font packages
from the image's configured signed repositories without adding any repository or signing key.

#### Scenario: CJK fonts discoverable by typst

- **WHEN** the feature is installed with `installCjkFonts` set to `true` on an image listed in
  `test/typst/compatibility.json`
- **THEN** `typst fonts` lists both `Noto Sans CJK SC` and `Noto Serif CJK SC` (and Japanese variants)
- **AND** a document explicitly selecting `Noto Serif CJK SC` and `Noto Sans CJK JP` compiles to a nonempty PDF

### Requirement: Shell completions

When `installCompletions` is `true`, the feature SHALL generate bash, zsh, and fish completions (root, `0644`) via
`typst completions` (and `tinymist completion` when enabled) in `/usr/local/share/bash-completion/completions/`,
`/usr/local/share/zsh/site-functions/`, and `/usr/share/fish/vendor_completions.d/`, without installing shells or
`bash-completion`. When `false`, remove managed completions; disabling `installTinymist` removes its completions.

#### Scenario: Completion files match installed binaries

- **WHEN** the feature is installed with `installCompletions` set to `true` on an image with or without
  `bash-completion`, `zsh`, or `fish`
- **THEN** the `typst` completion files (and the `tinymist` completion files when `installTinymist` is `true`) exist as
  regular files owned by root with mode `0644`, each equals what the installed binary prints for that shell, and none of
  `bash-completion`, `zsh`, or `fish` is installed by this feature

#### Scenario: Existing completions removed when disabled

- **WHEN** managed completion files exist and the feature is installed with `installCompletions` set to `false`
- **THEN** all six managed completion files are removed, while the installed binaries remain

### Requirement: VS Code editor extension

The feature SHALL request `myriad-dreamin.tinymist` through Feature `customizations.vscode.extensions` without writing
any editor settings.

#### Scenario: Tinymist extension requested

- **WHEN** a client applies the feature's VS Code customizations
- **THEN** it requests `myriad-dreamin.tinymist` and leaves existing user and project editor settings unchanged

### Requirement: No extra container environment or home modifications

The feature SHALL set no `containerEnv` variables, declare no `mounts`, `onCreateCommand`, `postCreateCommand`,
`dependsOn`, or `installsAfter`, install no standalone `typstyle` binary or Typst Universe packages at build time, write
no file under any user's home directory, and edit no shell startup files.

#### Scenario: Clean environment, home directories, and metadata after install

- **WHEN** the feature is installed with default options
- **THEN** neither the remote user's home nor `/root` holds any file or directory created by the install
- **AND** no environment variable starting with `TYPST_` or `TINYMIST_` is set in the remote user's environment
- **AND** the feature metadata declares no `containerEnv`, `mounts`, `onCreateCommand`, `postCreateCommand`,
  `dependsOn`, or `installsAfter`

### Requirement: Install prerequisites from configured repositories

The feature SHALL install only missing download, extraction, and verification prerequisites (`curl`, CA certificates,
`tar`, `xz`, `gzip`, and `sha256sum`) from the image's configured signed repositories using the family's package manager
(`apt-get`, `dnf`, or `pacman`), adding no repository or signing key and leaving no repository metadata or downloaded
package in the package manager's cache. When nothing is missing (including CJK fonts when enabled), it SHALL run no
package manager.

#### Scenario: Minimal image prerequisites

- **WHEN** the feature is installed on a supported minimal image lacking download, extraction, or verification tools
- **THEN** the install succeeds, all prerequisites are present, and the package manager cache holds no package index or
  downloaded package

#### Scenario: Prerequisites and fonts already present

- **WHEN** the feature is installed on an image that already provides all required prerequisites and requested font
  packages
- **THEN** the install runs no package manager

### Requirement: Upgrade Arch Linux packages with a missing prerequisite or font

On Arch Linux, whose package manager supports installing a package only together with a full system upgrade, installing
a missing prerequisite or CJK font package SHALL also upgrade the image's packages.

#### Scenario: Missing prerequisite or font on Arch Linux

- **WHEN** the feature is installed on an Arch Linux image that lacks a prerequisite or requested CJK font package
- **THEN** the package is installed together with an upgrade of the image's packages, and the image's package repository
  configuration and signing keys remain unchanged

### Requirement: Typst usage guidance

`src/typst/NOTES.md` SHALL cover installed paths, options, version pinning (`>= 0.14.0`, optional `v`), why non-root
`typst update` fails, CJK font selection and default Japanese fallback, `TYPST_FONT_PATHS` / `tinymist.fontPaths`,
`TYPST_PACKAGE_CACHE_PATH` / `TYPST_PACKAGE_PATH`, `TYPST_CERT`, Tinymist extension exclusion and CLI/LSP/formatting,
and Arch Linux upgrades.

#### Scenario: Notes cover required guidance

- **WHEN** a developer reads the generated `src/typst/README.md`
- **THEN** it covers all topics listed above with accurate examples that distinguish user configuration from what the
  feature installs automatically

### Requirement: Installing twice

A second install SHALL apply the later options. Each enabled binary SHALL skip downloading and stay untouched when its
version already matches; otherwise (including unreadable output), it SHALL be downloaded, verified, and atomically
replaced. Disabling `installTinymist` removes `/usr/local/bin/tinymist` and its completions without downloading.
Completions SHALL be reconciled offline. With `installCjkFonts` set to `false`, no font package is requested; earlier
installed fonts MAY remain.

#### Scenario: Same versions twice

- **WHEN** the feature is installed twice with the same `version` and `tinymistVersion`
- **THEN** both installs succeed, the second downloads no archives, and `/usr/local/bin/typst` and
  `/usr/local/bin/tinymist` keep their inodes and modification times

#### Scenario: Different options on second install

- **WHEN** the feature is installed with explicit older `version` and `tinymistVersion`, `installCompletions` set to
  `false`, and then installed again with defaults (`latest`, `installCompletions` set to `true`)
- **THEN** both binaries report the newer releases and all six completion files exist and match the newer releases

#### Scenario: Disabling tinymist on second install

- **WHEN** the feature is installed with `installTinymist` set to `true` and then installed again with `installTinymist`
  set to `false`
- **THEN** `/usr/local/bin/tinymist` and its three completion files are removed without downloading, while
  `/usr/local/bin/typst` remains unchanged

#### Scenario: Toggling installCompletions on same versions

- **WHEN** the feature is installed with `installCompletions` set to `true` and then installed again with the same
  versions and `installCompletions` set to `false` (or vice versa)
- **THEN** the second install downloads no archives, leaves installed binaries unchanged, and removes (or generates
  offline) the managed completion files to match the later option

#### Scenario: Unreadable installed binary

- **WHEN** `/usr/local/bin/typst` or `/usr/local/bin/tinymist` exists as a regular file but exits non-zero or prints no
  recognizable version, and the feature is installed with that tool enabled
- **THEN** the install succeeds and replaces it with the requested version

### Requirement: Failed installation keeps the previous state

When an installation fails, the feature SHALL leave any existing `/usr/local/bin/typst`, `/usr/local/bin/tinymist`, and
managed completion files untouched, and SHALL leave no temporary directory or staged file behind. Prerequisite or font
packages installed before the failure MAY remain, with their package manager caches cleaned.

#### Scenario: Failure over an existing installation

- **WHEN** a second install fails (for example due to an invalid option, checksum mismatch, missing release, or a
  non-regular file at a managed target path)
- **THEN** the earlier installed binaries and managed completion files remain intact, and no temporary directory or
  staged file remains

### Requirement: Supported platforms

The feature SHALL support the glibc Linux image and architecture pairs listed in `test/typst/compatibility.json` and
fail before making any change on unsupported platforms, as "Platform gate" states.

#### Scenario: Compatibility matrix

- **WHEN** default installation and repeat installation run on every image and native architecture declared in
  `test/typst/compatibility.json`
- **THEN** both succeed and the installed CLIs and CJK fonts work for the configured remote user and root

#### Scenario: Unsupported platform

- **WHEN** the feature is installed on a musl/Alpine image, Arch ARM, an unsupported distribution, or an unsupported
  architecture
- **THEN** the build fails before downloading anything or running a package manager, with a message naming the
  unsupported platform

### Requirement: Platform gate

Before running a package manager or downloading anything, the feature SHALL fail naming the problem if architecture is
not `x86_64`/`aarch64`, `/etc/os-release` is missing or not `debian`/`ubuntu`/`fedora`/`almalinux`/`arch`,
`/lib/ld-musl-*` exists, Arch runs on `aarch64`, the needed package manager is absent, or a managed target path is a
directory or non-regular file (excluding a symlink to a regular file).

#### Scenario: Unsupported platform or non-regular target rejected early

- **WHEN** any of those preconditions fails
- **THEN** the build fails before any package manager runs or any network request is made, naming the problem
