
# Typst (typst)

Installs the Typst CLI and optional Tinymist CLI (LSP, preview server, lint, and built-in typstyle formatter), Noto CJK system fonts, offline shell completions, and the Tinymist VS Code extension.

## Example Usage

```json
"features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/typst:1": {}
}
```

## Options

| Options Id | Description | Type | Default Value |
|-----|-----|-----|-----|
| version | Typst release to install: latest, or MAJOR.MINOR.PATCH (0.14.0 or newer, optional leading v). | string | latest |
| installTinymist | Install the Tinymist CLI (LSP, preview server, lint, and built-in typstyle formatter) to /usr/local/bin/tinymist. | boolean | true |
| tinymistVersion | Tinymist release to install when installTinymist is true: latest, or MAJOR.MINOR.PATCH (0.14.0 or newer, optional leading v). Validated even when installTinymist is false. | string | latest |
| installCjkFonts | Install Noto CJK Sans and Serif system fonts from the image's configured signed repositories. | boolean | true |
| installCompletions | Install bash, zsh, and fish completion scripts for typst (and tinymist when enabled) to system completion directories. | boolean | true |

## Customizations

### VS Code Extensions

- `myriad-dreamin.tinymist`

## What it installs

Everything in this section is installed automatically at image build time:

- `typst` at `/usr/local/bin/typst` (mode `0755`, owned by root) from the upstream static musl Linux release archive
  (`typst-<arch>-unknown-linux-musl.tar.xz`). Because upstream publishes no checksum, signature, or attestation for
  `releases/latest` or the release archive, integrity relies on HTTPS/TLS against `github.com` and its download
  redirect.
- When `installTinymist` is `true` (the default), `tinymist` at `/usr/local/bin/tinymist` (mode `0755`, owned by root)
  from the upstream static musl Linux release archive (`tinymist-<arch>-unknown-linux-musl.tar.gz`), verified against
  the release's unsigned `.sha256` file over HTTPS/TLS.
- Missing download, extraction, and verification prerequisites (`curl`, CA certificates when no system CA bundle is
  present, `tar`, `xz`, `gzip`, and `sha256sum`) from the image's configured signed repositories, with package-manager
  caches cleaned afterward. No repositories or signing keys are added.
- When `installCjkFonts` is `true` (the default), Noto CJK Sans and Serif system fonts from the image's configured
  signed repositories:
  - Debian and Ubuntu: `fonts-noto-cjk`
  - Fedora: `google-noto-sans-cjk-fonts`, `google-noto-serif-cjk-fonts`
  - AlmaLinux: `google-noto-sans-cjk-fonts`, `google-noto-serif-cjk-vf-fonts`
  - Arch Linux: `noto-fonts-cjk`
- When `installCompletions` is `true` (the default), offline-generated completion scripts (mode `0644`, owned by root)
  without installing `bash-completion`, `zsh`, or `fish`:
  - `/usr/local/share/bash-completion/completions/typst`
  - `/usr/local/share/zsh/site-functions/_typst`
  - `/usr/share/fish/vendor_completions.d/typst.fish`
  - `/usr/local/share/bash-completion/completions/tinymist` (when `installTinymist` is `true`)
  - `/usr/local/share/zsh/site-functions/_tinymist` (when `installTinymist` is `true`)
  - `/usr/share/fish/vendor_completions.d/tinymist.fish` (when `installTinymist` is `true`)
- VS Code customization requesting `myriad-dreamin.tinymist`.

The feature does **not** install a standalone `typstyle` binary, `fontconfig`, or Typst Universe (`@preview`) packages;
does **not** set `containerEnv` variables, mounts, or lifecycle hooks; and does **not** write under any user's home
directory, edit shell startup files, or modify VS Code `settings.json`. All settings shown in the user-configuration
sections below are optional changes you add yourself.

## Options and version pinning

- `version` (default `"latest"`): Typst release to install.
- `installTinymist` (default `true`): Install or remove `/usr/local/bin/tinymist` and its completion files.
- `tinymistVersion` (default `"latest"`): Tinymist release to install when `installTinymist` is `true`. This value is
  validated even when `installTinymist` is `false`, so typos fail immediately.
- `installCjkFonts` (default `true`): Install Noto CJK Sans and Serif packages from configured OS repositories.
- `installCompletions` (default `true`): Generate or remove the managed bash, zsh, and fish completion files.

For reproducible builds, pin `version` and `tinymistVersion` to exact stable releases `MAJOR.MINOR.PATCH` at or above
`0.14.0` without leading zeros. An optional single leading `v` is accepted (for example `"0.15.0"` or `"v0.15.0"`).
Empty values, prereleases, and versions below `0.14.0` are rejected before running any package manager or making network
requests.

Typst `0.14.0` is the minimum supported release because it is the first upstream release with variable-font support
required by distribution Noto CJK font packages. In particular, AlmaLinux 10 ships only `google-noto-serif-cjk-vf-fonts`
(no static Serif CJK package), which older Typst releases cannot discover.

On a reinstall, the later options apply:

- An enabled binary whose installed version already matches is not downloaded again and keeps its file untouched.
- Changing `version` or `tinymistVersion` downloads, verifies, and atomically replaces that binary.
- Setting `installTinymist` to `false` removes `/usr/local/bin/tinymist` and its three completion files without
  downloading.
- Toggling `installCompletions` reconciles the managed completion files offline.
- Setting `installCjkFonts` to `false` requests no font package; previously installed font packages may remain.

## Upgrading (`typst update` does not work for non-root users)

`/usr/local/bin/typst` and `/usr/local/bin/tinymist` are regular files owned by root in `/usr/local/bin`. Non-root users
(such as `vscode`) cannot overwrite them, so running `typst update` fails with a permission error.

To upgrade, update `version` or `tinymistVersion` in your `devcontainer.json` (or keep `"latest"`) and rebuild the dev
container.

## OS support

Supported glibc Linux distributions are Debian, Ubuntu, Fedora, AlmaLinux, and Arch Linux on `amd64` and `arm64` (Arch
Linux on `amd64` only). See [test/typst/compatibility.json](../../test/typst/compatibility.json) for the tested images.

Alpine/musl images and Arch Linux on `aarch64`/`arm64` are unsupported and rejected before any package manager runs or
any download starts.

On Arch Linux, `pacman` supports installing a package only together with a full system upgrade (`pacman -Syu --needed`).
When a prerequisite or `noto-fonts-cjk` is missing on an Arch Linux image, installing it also upgrades the image's
installed packages. Repository configuration and signing keys remain unchanged.

When all prerequisites and requested font packages are already present, no package manager runs.

## CJK font selection (user configuration in `.typ` files)

Typst embeds only four fonts (`DejaVu Sans Mono`, `Libertinus Serif`, `New Computer Modern`, and
`New Computer Modern Math`). If `installCjkFonts` is `false` and the image has no CJK fonts, compilation still exits `0`
but renders missing CJK glyphs.

Even when this feature installs Noto CJK fonts, omitting an explicit font and language rule causes Typst's default
fallback to select Japanese glyph forms (`NotoSansCJKjp-Regular`) before Simplified Chinese. Always set both `font` and
`lang` in your `.typ` documents (user configuration):

```typst
// Simplified Chinese
#set text(font: "Noto Serif CJK SC", lang: "zh", region: "CN")

// Traditional Chinese
#set text(font: "Noto Serif CJK TC", lang: "zh", region: "TW")

// Japanese
#set text(font: "Noto Sans CJK JP", lang: "ja")
```

Run `typst fonts` to list the exact font family names discovered in the container (Typst discovers fonts in
`/usr/share/fonts` directly, without `fontconfig`).

## Project custom fonts (user configuration)

This feature does not set font paths. To use fonts stored inside your repository or another directory, configure
`TYPST_FONT_PATHS` in `devcontainer.json` (separate multiple paths with `:`) and optionally `tinymist.fontPaths` in
`.vscode/settings.json`:

```jsonc
// devcontainer.json
{
  "containerEnv": {
    "TYPST_FONT_PATHS": "${containerWorkspaceFolder}/fonts"
  }
}
```

```jsonc
// .vscode/settings.json
{
  "tinymist.fontPaths": ["${workspaceFolder}/fonts"]
}
```

For one-off CLI invocations, pass `--font-path ./fonts` to `typst` or `tinymist`.

## Package cache persistence (user configuration)

This feature does not install Typst Universe (`@preview`) packages or declare volumes/environment variables. To avoid
re-downloading `@preview` packages on every container rebuild, mount a volume and set `TYPST_PACKAGE_CACHE_PATH` (and
optionally `TYPST_PACKAGE_PATH` for local/vendored packages) in your `devcontainer.json`:

```jsonc
{
  "mounts": [
    "source=typst-package-cache-${devcontainerId},target=/var/cache/typst/packages,type=volume"
  ],
  "remoteEnv": {
    "TYPST_PACKAGE_CACHE_PATH": "/var/cache/typst/packages",
    "TYPST_PACKAGE_PATH": "${containerWorkspaceFolder}/typst-packages"
  },
  "postCreateCommand": "sudo chown \"$(id -u):$(id -g)\" /var/cache/typst/packages"
}
```

- A fresh Docker volume belongs to root, so the `chown` (which requires passwordless `sudo`) hands it to a non-root
  remote user such as `vscode`. Omit `postCreateCommand` when running as root.
- `typst-package-cache-${devcontainerId}` gives each dev container its own volume. A fixed name such as
  `typst-package-cache` shares downloaded `@preview` packages across containers; share one only between containers with
  the same remote user ID, since `chown` changes the top directory alone.

## Custom CA certificates (user configuration)

Typst bundles root certificates for ordinary HTTPS access to Typst Universe. Behind a corporate TLS-inspecting proxy,
point `TYPST_CERT` to your PEM CA certificate bundle in `devcontainer.json`:

```jsonc
{
  "remoteEnv": {
    "TYPST_CERT": "/path/to/corporate-ca.pem"
  }
}
```

## Tinymist CLI, formatting, and VS Code extension

When `installTinymist` is `true`, `/usr/local/bin/tinymist` provides:

- **LSP server:** `tinymist lsp` runs the language server over stdio for editors such as Neovim, Helix, or Zed.
- **Live preview:** `tinymist preview main.typ` starts the web preview server.
- **Built-in `typstyle` formatting:** Tinymist embeds the `typstyle` formatter and exposes it through LSP formatting
  requests (no standalone `typstyle` binary or `tinymist format` CLI subcommand is installed). In VS Code, configure it
  in `.vscode/settings.json` (user configuration):

  ```jsonc
  {
    "tinymist.formatterMode": "typstyle",
    "[typst]": {
      "editor.formatOnSave": true
    }
  }
  ```

  If you need a standalone CLI formatter for scripts or CI, install `typstyle` separately.

### Excluding the VS Code extension

This feature requests `myriad-dreamin.tinymist` via `customizations.vscode.extensions` without writing editor settings.
To prevent VS Code from installing it automatically, exclude it in your `devcontainer.json`:

```jsonc
{
  "customizations": {
    "vscode": {
      "extensions": ["-myriad-dreamin.tinymist"]
    }
  }
}
```

Excluding an extension does not uninstall one that is already installed, and `/usr/local/bin/typst` and
`/usr/local/bin/tinymist` remain available in the terminal.


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/hoshiori-dev/devcontainer-features/blob/main/src/typst/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
