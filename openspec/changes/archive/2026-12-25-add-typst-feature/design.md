# Design

## Context

See `proposal.md` - Why. The feature follows established collection patterns:

- release binaries installed atomically to `/usr/local/bin`, with `latest` read from GitHub's latest-release redirect
  without following it, as in `uv`, `betterleaks`, `mise`, and `just`;
- upstream `.sha256` verification over HTTPS/TLS for Tinymist, as in `glab` and `just`;
- offline generation of bash, zsh, and fish completions at system paths without installing shells or `bash-completion`,
  as in `mise` and `just`;
- bash (`#!/usr/bin/env bash`, `set -euo pipefail`) targeting glibc Linux distributions (`debian`, `ubuntu`, `fedora`,
  `almalinux`, `arch`), matching `latex`, because Alpine/musl is excluded.

Upstream facts verified on 2026-12-25 via GitHub API and Docker rehearsals (`debian:12`,
`mcr.microsoft.com/devcontainers/base:ubuntu24.04`, `fedora:44`, `almalinux:10`, `archlinux:latest`, `alpine:3.24`):

- **Typst releases (`typst/typst`):** Latest stable tag is `v0.15.1` (leading `v`).
  `https://github.com/typst/typst/releases/latest` answers `302` to `HEAD` with
  `location: https://github.com/typst/typst/releases/tag/v0.15.1`. Archives are statically linked musl `.tar.xz` files
  (`typst-x86_64-unknown-linux-musl.tar.xz` and `typst-aarch64-unknown-linux-musl.tar.xz`), containing
  `typst-<arch>-unknown-linux-musl/typst` (~54 MB extracted). Upstream publishes no checksum file, GPG signature, or
  GitHub Artifact Attestation (the attestations API returns `404` for `v0.15.1` `x86_64`). `typst --version` outputs
  `typst 0.15.1 (9dfd3a08)`. `typst completions` supports `bash`, `elvish`, `fish`, `powershell`, and `zsh`.
- **Tinymist releases (`Myriad-Dreamin/tinymist`):** Latest stable tag is `v0.15.14` (leading `v`).
  `https://github.com/Myriad-Dreamin/tinymist/releases/latest` answers `302` to `HEAD` with
  `location: https://github.com/Myriad-Dreamin/tinymist/releases/tag/v0.15.14`. Releases include static musl `.tar.gz`
  archives (`tinymist-x86_64-unknown-linux-musl.tar.gz` and `tinymist-aarch64-unknown-linux-musl.tar.gz`), per-asset
  `.sha256` files (formatted `<64-hex> *<filename>`), and `sha256.sum`. The archive contains
  `tinymist-<arch>-unknown-linux-musl/tinymist`. `tinymist -V` outputs `tinymist <version>` consistently across
  `0.14.0`–`0.15.14` (releases `v0.14.0`–`v0.15.12` omit the version on line 1 of `tinymist --version`, printing
  `tinymist`, whereas `v0.15.14` prints `tinymist v0.15.14`). `tinymist completion` supports `bash`, `elvish`, `fig`,
  `fish`, `powershell`, `zsh`, and `nushell`. Tinymist embeds Typst and the `typstyle` formatter.
- **Standalone `typstyle` omitted:** `typstyle-rs/typstyle` (`v0.15.4`) ships no `aarch64-unknown-linux-musl` binary,
  and Tinymist already bundles `typstyle` formatting.
- **Font discovery and Variable Font threshold:** Typst embeds only four fonts (`DejaVu Sans Mono`, `Libertinus Serif`,
  `New Computer Modern`, `New Computer Modern Math`). Without CJK fonts, compilation exits `0` with missing glyphs. With
  `fonts-noto-cjk` installed and no `#set text(font: ..., lang: ...)` directive, Typst's default fallback picks
  `NotoSansCJKjp-Regular` (Japanese glyph forms) before Simplified Chinese. Rehearsal on `fedora:44` proved that
  `typst 0.13.1` fails to discover `google-noto-*-cjk-vf-fonts`, while `typst 0.14.2` and `0.15.1` discover them as
  `(Variable)`. On `almalinux:10`, only `google-noto-serif-cjk-vf-fonts` exists (no static Serif CJK package). Hence the
  `0.14.0` minimum version.
- **No `fontconfig` dependency:** Typst's `fontdb` scans `/usr/share/fonts` directly; rehearsal confirmed Noto CJK fonts
  are discovered without `fontconfig`.
- **Runtime TLS:** Removing `/etc/ssl/certs/ca-certificates.crt` did not block `@preview` downloads from Typst Universe
  (Typst bundles root certificates); enterprise proxies still use `TYPST_CERT`.
- **VS Code extension:** `myriad-dreamin.tinymist` is the official extension from the Tinymist repository. On glibc
  Linux, its bundled binary links glibc and runs on all five supported distributions.

## Goals / Non-Goals

**Goals (constraints and invariants):**

- **`install.sh` is bash (`#!/usr/bin/env bash`, `set -euo pipefail`)** because only glibc Linux distributions that ship
  bash are supported (`shell-style.md`). Checked by shellcheck in `just check` and compatibility tests.
- **Validate before any change:** option syntax and minimums (`>= 0.14.0`), architecture (`x86_64`/`aarch64`), glibc
  distro check (`/etc/os-release`, rejecting `/lib/ld-musl-*` and Arch `aarch64`), and non-regular target path checks
  all run before any package manager call or network request. Checked by `fail_contract`.
- **HTTPS-only requests bounded to the URL inventory:** every `curl` invocation sets `--proto '=https'` (and
  `--proto-redir '=https'` where GitHub redirects); `releases/latest` is read with `--head` without following redirects.
  Checked by code inspection against the URL inventory and by `curl` stand-ins in `fail_contract`.
- **Verify before use:** Tinymist is not extracted until its `.sha256` file holds a single entry matching the archive
  filename and the SHA-256 digest matches. Both binaries must pass version checks (`typst --version` and `tinymist -V`)
  before staging any target file. Checked by `fail_contract`.
- **Stage everything, then rename:** binaries and enabled completion files are staged beside their destinations and
  moved atomically into place only after all verification and generation succeed; disabling `installTinymist` or
  `installCompletions` removes files only after checks and staging succeed. Checked by `fail_contract` and
  `duplicate.sh`.
- **Minimal metadata and clean environment:** only `customizations.vscode.extensions: ["myriad-dreamin.tinymist"]`; no
  `containerEnv`, `mounts`, `onCreateCommand`, `postCreateCommand`, `dependsOn`, `installsAfter`, writes under `$HOME`,
  or shell rc edits. Checked by `test.sh` and metadata inspection.

**Non-Goals:**

- Alpine/musl images and Arch ARM.
- Installing standalone `typstyle`, `fontconfig`, LaTeX, Quarto, or Typst Universe (`@preview`) packages.
- Adding host font mounts, setting `TYPST_*` or `TINYMIST_*` variables, or writing VS Code `settings.json`.
- Releases earlier than `0.14.0`, pre-releases, or architectures other than `amd64` and `arm64`.

## Decisions

### Option interface

| Name                 | Type      | Default    | Enum or proposals                | Meaning                                                                                                    |
| -------------------- | --------- | ---------- | -------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| `version`            | `string`  | `"latest"` | proposals `["latest","0.15.0"]`  | The `typst` release to install: `latest`, or `MAJOR.MINOR.PATCH` (`0.14.0` or newer, optional leading `v`) |
| `installTinymist`    | `boolean` | `true`     | —                                | Whether to install the `tinymist` CLI binary (LSP, preview, lint, built-in `typstyle`)                     |
| `tinymistVersion`    | `string`  | `"latest"` | proposals `["latest","0.15.12"]` | The `tinymist` release to install: `latest`, or `MAJOR.MINOR.PATCH` (`0.14.0` or newer, optional `v`)      |
| `installCjkFonts`    | `boolean` | `true`     | —                                | Whether to install Noto CJK Sans and Serif system fonts from configured OS repositories                    |
| `installCompletions` | `boolean` | `true`     | —                                | Whether to install bash, zsh, and fish completion scripts for `typst` (and `tinymist` when enabled)        |

- **`version` default `"latest"`, second proposal `"0.15.0"`.** Current stable Typst is `0.15.1`; `0.15.0` is an older
  published release supporting variable fonts, letting `duplicate.sh` exercise upgrading to `latest`.
- **`installTinymist` default `true`, `tinymistVersion` default `"latest"`, proposal `"0.15.12"`.** Tinymist provides
  LSP, preview, linting, and built-in `typstyle` formatting; `0.15.12` is an older published release so `duplicate.sh`
  exercises upgrading both CLIs. Validating `tinymistVersion` even when `installTinymist` is `false` surfaces typos
  immediately.
- **`installCjkFonts` default `true`.** Bare images silently render CJK characters as tofu; installing Noto CJK Sans and
  Serif makes Chinese and Japanese documents work out of the box.
- **`installCompletions` default `true`.** Completion files are tiny, lazy-loaded, and require no extra packages.
- **Rejected option shapes:**
  - `installTypstyle`: omitted because Tinymist bundles `typstyle` and upstream lacks `aarch64-musl`.
  - `languages` / `fontSets`: adds per-language packaging complexity when Noto CJK covers SC, TC, HK, JP, and KR in a
    single repo package on Debian/Ubuntu/Arch and two packages on Fedora/AlmaLinux.
  - `fontPaths` / `cacheDir`: user- or project-specific paths better placed in `devcontainer.json` `containerEnv`.
  - Partial `MAJOR.MINOR` selectors or disabling verification: incompatible with reproducibility and collection policy.

### Upstream sources and static musl binaries

- Both `typst` and `tinymist` install their static `unknown-linux-musl` tarballs into `/usr/local/bin` (`0755`, root)
  even on glibc images, avoiding glibc version mismatches across Debian 12, Ubuntu 24.04, AlmaLinux 10, Fedora 44, and
  Arch Linux.
- `latest` tags are resolved via HTTPS `HEAD` redirects rather than GitHub's rate-limited REST API.
- **Tinymist verification:** download the per-asset `.sha256` file alongside the `.tar.gz`, parse `<64-hex>  <name>` or
  `<64-hex> *<name>`, require exactly one match for the archive filename, and compare with `sha256sum`.
- **Typst verification:** upstream publishes no checksum file, signature, or attestation, so HTTPS/TLS alone is relied
  on (no GitHub REST API dependency, no embedded per-version hash, accepted risk recorded in `specs/typst/spec.md`).
- **Rejected alternatives:**
  - Distro packages for `typst` / `tinymist`: lag behind upstream and cannot pin arbitrary versions.
  - `cargo install`: slow and requires a Rust toolchain.
  - Extracting `tinymist` from the VS Code VSIX: dynamically links glibc and mixes editor packaging with CLI installs.

### Prerequisites and CJK fonts per distribution

Install only missing packages in one transaction per family and clean caches afterward:

| Family            | Prerequisites (only if missing)                                                 | CJK fonts (`installCjkFonts: true`)                            |
| ----------------- | ------------------------------------------------------------------------------- | -------------------------------------------------------------- |
| Debian and Ubuntu | `curl`, `ca-certificates`, `tar`, `xz-utils`, `gzip`, `coreutils` (`sha256sum`) | `fonts-noto-cjk`                                               |
| Fedora            | `curl`, `ca-certificates`, `tar`, `gzip`, `xz`, `coreutils` (`sha256sum`)       | `google-noto-sans-cjk-fonts`, `google-noto-serif-cjk-fonts`    |
| AlmaLinux         | `curl`, `ca-certificates`, `tar`, `gzip`, `xz`, `coreutils` (`sha256sum`)       | `google-noto-sans-cjk-fonts`, `google-noto-serif-cjk-vf-fonts` |
| Arch Linux        | `curl`, `ca-certificates`, `tar`, `gzip`, `xz`, `coreutils` (`sha256sum`)       | `noto-fonts-cjk` (via `pacman -Syu --needed`)                  |

`ca-certificates` is installed when no standard system CA bundle is present (`/etc/ssl/certs/ca-certificates.crt`,
`/etc/pki/tls/certs/ca-bundle.crt`, `/etc/ssl/ca-bundle.pem`, or `/etc/ssl/cert.pem`). No `fontconfig` or `gpg` package
is needed.

### Completions layout

Generated offline from the verified (or already-installed) binaries, mode `0644`, owned by root:

- `typst`: `/usr/local/share/bash-completion/completions/typst`, `/usr/local/share/zsh/site-functions/_typst`,
  `/usr/share/fish/vendor_completions.d/typst.fish`
- `tinymist` (when `installTinymist` is `true`): `/usr/local/share/bash-completion/completions/tinymist`,
  `/usr/local/share/zsh/site-functions/_tinymist`, `/usr/share/fish/vendor_completions.d/tinymist.fish`

### Planned tests

- **`test.sh`**, on every compatibility image as its remote user:
  - `typst` and `tinymist` resolve to `/usr/local/bin/<tool>` (`755 root`), match latest-release redirects;
  - `typst fonts` lists `Noto Sans CJK SC` and `Noto Serif CJK SC`, and a CJK document + BibTeX document compile to
    nonempty PDFs;
  - all six completion files (`644 root`) match binary output;
  - clean `$HOME` and `/root`, no `TYPST_*` or `TINYMIST_*` env vars, clean package caches.
- **`duplicate.sh`**, on every compatibility image: installs `version: "0.15.0"`, `tinymistVersion: "0.15.12"`,
  `installCompletions: false`, then defaults (`latest`, `installCompletions: true`). Asserts both binaries report the
  newer releases and all six completion files exist and match them.
- **Scenarios** (`scenarioArchitectures: ["amd64", "arm64"]`):
  - `test_minimal` (`debian:12`, `installTinymist: false`, `installCjkFonts: false`, `installCompletions: false`): only
    `typst` is installed, no `tinymist`, no completion files, no Noto CJK fonts.
  - `test_version_floor` (`almalinux:10`, `version: "v0.14.0"`, `tinymistVersion: "v0.14.0"`): leading `v`, minimum
    release, and variable Noto Serif CJK font discovery on AlmaLinux 10.
  - `fail_contract` (`debian:12`, defaults): runs `install.sh` with `curl`/`uname` stand-ins to verify invalid option
    rejections (including `tinymistVersion` when `installTinymist` is `false`), versions below `0.14.0`, unusable
    `latest` redirects, missing releases, Tinymist `.sha256` missing/duplicate/mismatched digests, binary version
    mismatches, unsupported platforms (musl marker, Arch arm64, unknown distro, bad arch), non-regular target paths,
    failed replacement rollback, same-version skip preserving inode/mtime, disabling `installTinymist` without download,
    toggling `installCompletions` offline, and unreadable binary replacement.

## Security review

- **Downloads:** All requests use HTTPS (`--proto '=https'`, `--proto-redir '=https'`) to `github.com` and
  `release-assets.githubusercontent.com`; no script is piped to a shell.
- **Verification:** Tinymist archives are SHA-256 verified against the release `.sha256` file (unsigned; TLS-only risk
  accepted in spec). Typst releases publish no checksum, signature, or attestation, so the download relies on TLS alone
  (accepted in spec). Both extracted binaries are checked (`typst --version` and `tinymist -V`) before staging.
- **Isolation:** No `containerEnv`, `mounts`, lifecycle hooks, home directory writes, or shell rc edits. VS Code
  customization requests only the official `myriad-dreamin.tinymist` extension without writing settings.

## Supported images

Planned `test/typst/compatibility.json` with `"scenarioArchitectures": ["amd64", "arm64"]`:

| Image                                              | Architectures | Why                                               |
| -------------------------------------------------- | ------------- | ------------------------------------------------- |
| `mcr.microsoft.com/devcontainers/base:ubuntu24.04` | amd64, arm64  | Common dev container base; `remoteUser: "vscode"` |
| `debian:12`                                        | amd64, arm64  | Minimal `apt-get` image missing curl/CA/xz        |
| `fedora:44`                                        | amd64, arm64  | `dnf` family; static Noto CJK Sans & Serif        |
| `almalinux:10`                                     | amd64, arm64  | RHEL derivative; variable Noto Serif CJK only     |
| `archlinux:latest`                                 | amd64         | `pacman -Syu` upgrade path; amd64 only upstream   |

## URL inventory

All network requests made by `install.sh` occur at build time.

| URL                                                                                                                        | Purpose                 | When                                           | Verification                                                                |
| -------------------------------------------------------------------------------------------------------------------------- | ----------------------- | ---------------------------------------------- | --------------------------------------------------------------------------- |
| `https://github.com/typst/typst/releases/latest`                                                                           | Resolve latest Typst    | Build, only for `version=latest`               | TLS; `HEAD` redirect tag must be `v<MAJOR.MINOR.PATCH> >= 0.14.0`           |
| `https://github.com/typst/typst/releases/download/v<version>/typst-<arch>-unknown-linux-musl.tar.xz`                       | Typst release archive   | Build, unless target version already installed | HTTPS redirect (`release-assets.githubusercontent.com`); TLS only (in spec) |
| `https://github.com/Myriad-Dreamin/tinymist/releases/latest`                                                               | Resolve latest Tinymist | Build, if enabled & `tinymistVersion=latest`   | TLS; `HEAD` redirect tag must be `v<MAJOR.MINOR.PATCH> >= 0.14.0`           |
| `https://github.com/Myriad-Dreamin/tinymist/releases/download/v<version>/tinymist-<arch>-unknown-linux-musl.tar.gz`        | Tinymist archive        | Build, if enabled & version differs/missing    | HTTPS redirect (`release-assets.githubusercontent.com`); SHA-256 verified   |
| `https://github.com/Myriad-Dreamin/tinymist/releases/download/v<version>/tinymist-<arch>-unknown-linux-musl.tar.gz.sha256` | Tinymist checksum       | Build, if enabled & version differs/missing    | TLS; unsigned (accepted in spec)                                            |

## Risks / Trade-offs

- **[TLS-only trust for Typst archive and redirects]** → Accepted in `specs/typst/spec.md`; upstream publishes no
  checksum, signature, or attestation. Users needing strict reproducibility pin an exact version.
- **[Silent Japanese CJK fallback]** → Even with Noto CJK installed, omitting `#set text(font: ..., lang: ...)` picks
  `NotoSansCJKjp-Regular`; documented prominently in `NOTES.md`.
- **[CJK font image size and install time]** → Adds ~61 MB download / ~91 MB installed (~25s on Debian/Ubuntu);
  controllable via `installCjkFonts: false`.
- **[Arch Linux full upgrade on missing package]** → Documented in `specs/typst/spec.md` and `NOTES.md`.
- **[Non-root `typst update` fails]** → System binary is root-owned; `NOTES.md` directs users to update via the
  Feature's `version` option.
