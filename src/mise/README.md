
# mise (mise)

Installs the mise (mise-en-place) dev tool, environment, and task manager from OpenPGP-verified upstream releases with a persistent per-dev-container volume and shims on PATH.

## Example Usage

```json
"features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/mise:1": {}
}
```

## Options

| Options Id | Description | Type | Default Value |
|-----|-----|-----|-----|
| version | mise release to install: latest, or a CalVer release YYYY.M.PATCH (2026.9.0 or newer, optional leading v). | string | latest |
| activateShell | Configure interactive shell activation (mise activate) for bash, zsh, and fish. | boolean | true |

## What it installs

- `mise` from the release selected by `version` (`latest` or a CalVer release `YYYY.M.PATCH` at or above `2026.9.0`,
  optional leading `v`) at `/usr/local/bin/mise`, using the glibc build (`>= 2.18`) on glibc images and the static musl
  build on musl images for `x86_64` and `aarch64`.
- Release checksums (`SHASUMS256.asc`) are verified with GnuPG against the pinned upstream primary key
  (`24853EC9F655CE80B48E6C3A8B81C9D17413A06D`) before checking the archive SHA-256 and extracting `mise` and the
  `mise.1` manual page.
- Self-contained offline completions for bash, zsh, and fish, plus `/usr/local/share/man/man1/mise.1`, without
  installing `bash-completion`, `zsh`, `fish`, or `man`.
- `mise self-update` is disabled via `/usr/local/lib/mise/mise-self-update-instructions.toml`. To update `mise`, change
  the `version` option in `devcontainer.json` and rebuild the dev container.

## OS support

Debian- and Ubuntu-based (`apt-get`), Fedora- and RHEL-based (`dnf`), Alpine (`apk`, musl), openSUSE/SUSE (`zypper`),
and Arch Linux (`pacman`) images on `amd64` and `arm64` (Arch Linux on `amd64` only). See
[test/mise/compatibility.json](../../test/mise/compatibility.json) for the tested images. Missing download or
verification prerequisites (`curl`, CA certificates, GnuPG, `tar`, `gzip`, `sha256sum`) are installed from the image's
configured repositories without adding repositories or keys; on Arch Linux, installing a missing prerequisite also
upgrades system packages (`pacman -Syu`).

## Installing project tools and build dependencies

This feature installs `mise` itself and installs no dev tools at build time. Install workspace tools in
`postCreateCommand`:

```jsonc
{
  "postCreateCommand": "mise install"
}
```

A workspace `mise.toml` or `.tool-versions` must be trusted with `mise trust` before `mise install` runs
non-interactively (see [User configuration and trust](#user-configuration-and-trust)).

Tools that compile from source at runtime (for example via `mise install` for Python, Ruby, Erlang, or Rust/Cargo
backends) require compilers, headers, or libraries (`build-essential`, `pkg-config`, `libssl-dev`, etc.) in the image.
Add the OS package or Dev Container Feature those tools require in `devcontainer.json`.

## Persistent volume and maintenance

Each dev container gets its own named volume `mise-${devcontainerId}` mounted at `/var/lib/mise`:

| Path                  | Variable         | Purpose                                          |
| --------------------- | ---------------- | ------------------------------------------------ |
| `/var/lib/mise/data`  | `MISE_DATA_DIR`  | Installed tools and `/var/lib/mise/data/shims`   |
| `/var/lib/mise/cache` | `MISE_CACHE_DIR` | Downloaded archives and remote registry metadata |
| `/var/lib/mise/state` | `MISE_STATE_DIR` | Persisted `mise trust` records and runtime state |

Installed tools, caches, and trust decisions survive container rebuilds and stay isolated per dev container. Clean up
space inside a running container with:

```sh
mise cache clear
mise prune
```

To remove a container's volume from the host after deleting the dev container, run
`docker volume rm mise-<devcontainerId>`.

### Volume ownership repair

For a non-root remote user, `/var/lib/mise` belongs to `${_REMOTE_USER}:mise` with mode `2775` so group access survives
`updateRemoteUserUID`. At container creation, `onCreateCommand` (`/usr/local/share/mise-feature/initialize`) repairs
foreign UID or root-owned files inside `/var/lib/mise` using passwordless `sudo`.

If passwordless `sudo` is unavailable or `remoteUser` changed without `sudo` access, `initialize` prints a warning to
stderr without blocking startup. Repair ownership manually as root:

```sh
chown -hR <uid>:mise /var/lib/mise
```

## User configuration and trust

`MISE_CONFIG_DIR` is intentionally left unset so user global configuration and dotfiles under `~/.config/mise` (such as
`~/.config/mise/config.toml`) remain active.

`MISE_TRUSTED_CONFIG_PATHS` is also left unset so untrusted workspace `mise.toml` or `.tool-versions` files are never
auto-trusted. Run `mise trust` once for a workspace config; because `MISE_STATE_DIR` points at `/var/lib/mise/state`,
your trust decision persists across container rebuilds.

## Shims and interactive shell activation

`/var/lib/mise/data/shims` is prepended to `containerEnv.PATH` and ensured in login shells by `/etc/profile.d/mise.sh`,
so mise-managed tools take precedence in non-interactive shells, scripts, and editors without duplicating `PATH`
entries.

When `activateShell` is `true` (the default), interactive shells run `mise activate` via existing system startup files
(`/etc/bash.bashrc` or `/etc/bashrc`, `/etc/zsh/zshrc` or `/etc/zshrc`, and
`/usr/share/fish/vendor_conf.d/mise-activate.fish`). Set `activateShell` to `false` to rely solely on shims and
`mise exec`. In fish, a user can also opt out of auto-activation by setting `MISE_FISH_AUTO_ACTIVATE=0` before fish
loads vendor configuration.

## Editor integration

This feature declares no default editor extension in `customizations`. To add VS Code mise integration, add the
community extension in your `devcontainer.json`:

```jsonc
{
  "customizations": {
    "vscode": {
      "extensions": ["hverlin.mise-vscode"]
    }
  }
}
```

Editors running inside the container pick up mise-managed tool shims automatically from `/var/lib/mise/data/shims` on
`PATH`.


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/hoshiori-dev/devcontainer-features/blob/main/src/mise/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
