
# Lefthook (lefthook)

Installs the checksum-verified Lefthook Git hooks manager CLI with shell completions, ensures git is available, and optionally prepares workspace Git hooks without creating blank configs or overriding core.hooksPath.

## Example Usage

```json
"features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/lefthook:1": {}
}
```

## Options

| Options Id | Description | Type | Default Value |
|-----|-----|-----|-----|
| version | Lefthook release to install: 'latest', or an exact MAJOR.MINOR.PATCH release such as 2.2.4 (a leading 'v' is accepted; 2.1.15 or later). | string | latest |
| installHooks | Whether container creation prepares workspace Git hooks with lefthook: 'auto' (skip when unconfigured, warn on failure), 'on' (require valid repo, config, and hook install), or 'off' (CLI only). | string | auto |

## What the feature installs

- `lefthook` at `/usr/local/bin/lefthook` (root-owned, mode `0755`), on `PATH` for every user.
- Offline-generated shell completion files for bash (`/usr/local/share/bash-completion/completions/lefthook`), zsh
  (`/usr/local/share/zsh/site-functions/_lefthook`), and fish (`/usr/share/fish/vendor_completions.d/lefthook.fish`),
  without installing those shells or modifying user startup files.
- `/usr/local/share/lefthook-feature/prepare.sh` (registered as `postCreateCommand`) and
  `/usr/local/share/lefthook-feature/config` (storing the build-time `installHooks` value).
- Missing prerequisites (`curl`, `ca-certificates`, `gzip`, `coreutils` when `sha256sum` is absent, and `git`) from the
  image's configured repositories; package-manager caches are cleaned afterward.
- Soft ordering via `installsAfter` after `common-utils` and `git`, with no `dependsOn`, `containerEnv`, `mounts`,
  container privileges, or IDE `customizations`.

## Pinning `version`

- `latest` follows the release that
  [`github.com/evilmartians/lefthook/releases/latest`](https://github.com/evilmartians/lefthook/releases/latest)
  redirects to when the image is built. Rebuilding can pick up a newer release.
- Pin `version` to an exact `MAJOR.MINOR.PATCH` release (optional leading `v`) such as `2.2.4` for reproducible builds.
- Minimum supported release is `2.1.15` (the baseline with fixed fish shell completion syntax). Pre-releases, partial
  versions such as `2.2`, and leading zeros such as `2.02.4` are rejected.
- Installing the feature again with the same `version` skips downloading and keeps `/usr/local/bin/lefthook` unchanged
  while reconciling completions, `prepare.sh`, and `config`. A different `version` replaces the binary and completions.

## Choosing `installHooks`

The `postCreateCommand` hook (`/usr/local/share/lefthook-feature/prepare.sh`) runs once when the container is created:

- `auto` (default): installs hooks when the workspace is a Git repository with a Lefthook configuration; skips cleanly
  and exits `0` when `git`, the repository, or a config file is missing; warns to stderr and exits `0` if
  `safe.directory` or `lefthook install` fails.
- `on`: installs hooks when configured, and exits non-zero if `git`, the repository, a config file, `safe.directory`, or
  `lefthook install` fails. Never creates a blank `lefthook.yml`.
- `off`: skips workspace inspection and exits `0` immediately (CLI-only install).

Because `postCreateCommand` runs once on creation, run `lefthook install` manually after cloning additional repositories
or after running `lefthook uninstall`.

## `core.hooksPath` and `safe.directory`

- **`core.hooksPath`:** `prepare.sh` runs `lefthook check-install` first and then plain `lefthook install`. It never
  passes `--force` or `--reset-hooks-path`, so an existing custom `core.hooksPath` is left untouched. Resolve conflicts
  yourself by inspecting `git config --show-origin --get core.hooksPath` and running `lefthook install` (or removing the
  conflicting `core.hooksPath`) if you intend for Lefthook to manage hooks.
- **`safe.directory`:** If Git reports `dubious ownership`, `prepare.sh` never edits `~/.gitconfig`. Trust the
  repository explicitly when appropriate:

  ```sh
  git config --global --add safe.directory /path/to/repo
  ```

## `LEFTHOOK_CONFIG` and configuration discovery

To avoid Lefthook creating a blank `lefthook.yml`, `prepare.sh` checks for a configuration file before invoking
`lefthook`:

- When `LEFTHOOK_CONFIG` is non-empty, `prepare.sh` checks only that path (resolved relative to the repository root if
  not absolute) and does not fall back to default names if it is missing.
- Otherwise, it checks the repository root for primary configuration names (`lefthook`, `.lefthook`, and
  `.config/lefthook`) with extensions `.yml`, `.yaml`, `.json`, `.jsonc`, or `.toml`. Local-only files such as
  `lefthook-local.yml` are skipped by default because `lefthook install` in releases `v2.1.15`–`v2.3.3` searches only
  primary names and would otherwise create a blank `lefthook.yml`; set `LEFTHOOK_CONFIG` explicitly if a repository uses
  only a local configuration file.

## `remotes:` and `ai:` during `lefthook install`

When a repository's Lefthook configuration declares `remotes:` or `ai:`, running `lefthook install` can fetch the
declared remote configuration repositories and generate AI provider hook files. Hook `run:` commands are not executed
during installation. Set `"installHooks": "off"` in `devcontainer.json` if you want to skip automatic hook preparation
in untrusted or offline workspaces.

## Updating Lefthook instead of `lefthook self-update`

`/usr/local/bin/lefthook` is owned by `root` with mode `0755`, so unprivileged `lefthook self-update` cannot overwrite
it. Update Lefthook by changing `version` (or rebuilding with `version: "latest"`) in your `devcontainer.json`.

## Verification and trust notes

- `install.sh` resolves `latest` via an HTTPS `HEAD` redirect without following redirects, downloads
  `lefthook_<version>_Linux_<arch>.gz` and `lefthook_checksums.txt` over HTTPS on every hop from
  `github.com/evilmartians/lefthook/releases`, verifies a unique 64-hex SHA-256 entry before decompressing, and confirms
  `lefthook version` matches before atomically moving files into place.
- Upstream publishes `lefthook_checksums.txt` and the `releases/latest` redirect without GPG signatures, Sigstore
  bundles, or GitHub attestations, so verification relies on TLS to GitHub origins to confirm integrity against the
  published release rather than independent publisher authenticity.
- The standalone Linux binary omits upstream's `no_telemetry` build tag, though telemetry remains strictly opt-in and
  disabled by default (`telemetry.metrics: false`).

## OS support

Supports `amd64` and `arm64` images in the Debian, Ubuntu, Fedora, and Alpine families tested in
[test/lefthook/compatibility.json](../../test/lefthook/compatibility.json).


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/hoshiori-dev/devcontainer-features/blob/main/src/lefthook/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
