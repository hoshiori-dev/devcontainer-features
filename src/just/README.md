
# just (just)

Installs the just command runner from its checksum-verified GitHub release archive, with its manual page and optional shell completions.

## Example Usage

```json
"features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/just:1": {}
}
```

## Options

| Options Id | Description | Type | Default Value |
|-----|-----|-----|-----|
| version | just release to install: latest, or MAJOR.MINOR.PATCH (1.37.0 or newer, optional leading v). | string | latest |
| installCompletions | Install bash, zsh, and fish completion scripts to system completion directories. | boolean | true |

## What it installs

- `just` at `/usr/local/bin/just` (mode `0755`, owned by root) from the upstream static musl Linux release archive
  (`just-<version>-<arch>-unknown-linux-musl.tar.gz`), verified against the release's `SHA256SUMS` file over HTTPS.
  Because upstream publishes no cryptographic signature or attestation for `releases/latest` or `SHA256SUMS`, integrity
  verification relies on HTTPS/TLS against `github.com`.
- The manual page at `/usr/local/share/man/man1/just.1` (mode `0644`, owned by root), installed regardless of
  `installCompletions` and without installing `man`.
- When `installCompletions` is `true` (the default), offline-generated completion scripts (mode `0644`, owned by root)
  without installing `bash-completion`, `zsh`, or `fish`:
  - `/usr/local/share/bash-completion/completions/just`
  - `/usr/local/share/zsh/site-functions/_just`
  - `/usr/share/fish/vendor_completions.d/just.fish`

  Set `installCompletions` to `false` to omit completions (or remove them on a reinstall).
- The feature sets no `JUST_*` environment variables, adds no mounts or lifecycle hooks, writes nothing under any user's
  home directory, and edits no shell startup files.

## Versions

- `latest` (the default) resolves GitHub's latest-release redirect at image build time.
- For reproducible builds, pin `version` to an exact release `MAJOR.MINOR.PATCH` at or above `1.37.0` (an optional
  leading `v` is accepted, for example `"1.59.0"` or `"v1.59.0"`). Release `1.37.0` is the first upstream release that
  publishes `SHA256SUMS`.
- Re-installing the feature with the version already installed skips downloading the archive, leaves
  `/usr/local/bin/just` untouched, regenerates `/usr/local/share/man/man1/just.1` if missing, and reconciles
  `installCompletions`.

## OS support

Debian/Ubuntu (`apt-get`), Fedora/RHEL (`dnf`), Alpine (`apk`), openSUSE/SUSE (`zypper`), and Arch Linux (`pacman`)
images on `amd64` and `arm64` (Arch Linux on `amd64` only). See
[test/just/compatibility.json](../../test/just/compatibility.json) for the tested images.

Missing download and verification prerequisites (`curl`, CA certificates, `tar`, `gzip`, `sha256sum`) are installed from
the image's configured repositories without adding repositories or signing keys, and package-manager caches are cleaned
afterward. On Arch Linux, installing a missing prerequisite runs `pacman -Syu` and upgrades the image's packages.

## Interactive chooser (`just --choose`)

`just --choose` runs `fzf` by default, which this feature does not install. To use interactive recipe selection, either
install `fzf` in your image (or via a package feature) or set `JUST_CHOOSER` to another chooser command, for example in
`devcontainer.json`:

```jsonc
{
  "remoteEnv": {
    "JUST_CHOOSER": "fzf --height 40%"
  }
}
```

## Global justfiles

`just --global-justfile` (`just -g`) loads user-scoped recipes from standard locations in your home directory (such as
`~/.config/just/justfile` or `~/.justfile`; see the [just manual](https://just.systems/man/en/)). This feature creates
no global justfile so user dotfiles remain under your control.

## Optional editor integrations

This feature declares no default editor extension in `customizations` because `just` editor integrations are
community-maintained rather than first-party releases (see
[upstream editor support](https://just.systems/man/en/editor-support.html)):

- **VS Code:** Add the community syntax extension in your `devcontainer.json`:

  ```jsonc
  {
    "customizations": {
      "vscode": {
        "extensions": ["nefrob.vscode-just-syntax"]
      }
    }
  }
  ```

- **JetBrains IDEs:** Install the community `just` plugin from the JetBrains Marketplace (plugin ID `18658-just`).
- **Language server:** Install `just-lsp` separately if you want LSP diagnostics, hover, and navigation.


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/hoshiori-dev/devcontainer-features/blob/main/src/just/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
