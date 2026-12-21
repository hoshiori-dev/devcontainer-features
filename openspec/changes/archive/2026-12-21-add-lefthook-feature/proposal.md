# Proposal

Implements [#224](https://github.com/hoshiori-dev/devcontainer-features/issues/224).

## Why

Developers and teams working in dev containers need the `lefthook` Git hooks manager installed on `PATH` with shell
completions and ready for use in their workspace without repeating manual setup across repositories. Today the
collection has no feature for `lefthook`, and running `lefthook install` blindly in a workspace creates an empty
`lefthook.yml` when no configuration exists or fails unexpectedly against a custom `core.hooksPath`.

## What Changes

- Add a new feature `lefthook` (initial version `1.0.0`) that installs the `lefthook` CLI to `/usr/local/bin/lefthook`,
  executable by every user, from its checksum-verified upstream GitHub release archive, at `latest` or an exact release
  at or above `2.1.15` (`version`).
- Generate and install shell completion scripts for bash, zsh, and fish offline from the installed binary without
  installing those shells or editing user startup files.
- Ensure `git` is available (installing it when missing) and declare soft ordering (`installsAfter`) after
  `common-utils` and `git` without declaring `dependsOn`, container privileges, mounts, `containerEnv`, or IDE
  `customizations`.
- Add option `installHooks` (`auto`, `on`, `off`, default `auto`) and a `postCreateCommand` hook that prepares workspace
  Git hooks with `lefthook` only when a Lefthook configuration file exists—never creating a blank `lefthook.yml`, never
  passing `--force` or `--reset-hooks-path`, and never modifying `safe.directory`.
- Make the feature installable twice on the same image, with the same or different options, preserving prior state on
  failure.
- Add `test/lefthook/` (`compatibility.json`, `test.sh`, `duplicate.sh`, `checks.sh`, and scenarios) and update the
  generated feature list in `README.md` with its matching Chinese row in `README.zh.md`.

## Capabilities

### New Capabilities

- `lefthook`: installing and checksum-verifying the `lefthook` CLI from upstream GitHub releases, selecting `version`,
  installing bash/zsh/fish shell completions, ensuring `git` is available, preparing workspace Git hooks via
  `installHooks` on container creation without creating blank configs or overriding `core.hooksPath`, installing twice,
  and failing cleanly on unsupported platforms or invalid options.

### Modified Capabilities

None.

## Impact

- Feature id touched: `lefthook`, new at version `1.0.0`. No existing feature changes or bumps its version.
- Files added or updated on implementation: `src/lefthook/` (`devcontainer-feature.json`, `install.sh`,
  `scripts/prepare.sh`, `NOTES.md`, and generated `README.md`), `test/lefthook/` (`compatibility.json`, `test.sh`,
  `duplicate.sh`, `checks.sh`, `scenarios.json`, scenario scripts), `openspec/specs/lefthook/spec.md` (at archive), and
  the feature lists in `README.md` and `README.zh.md`.
- Metadata declared: `installsAfter` (`common-utils`, `git`) and `postCreateCommand`
  (`/usr/local/share/lefthook-feature/prepare.sh`). No `dependsOn`, `containerEnv`, `mounts`, `privileged`, `capAdd`,
  `securityOpt`, `init`, `entrypoint`, or IDE `customizations`.
- Network reach: at build time, `github.com` (and its HTTPS release download redirects) plus the image's configured OS
  package repositories for missing prerequisites; at container creation, no download by the feature itself except what
  `lefthook install` performs when a workspace config declares `remotes:`.
- Security: upstream publishes `lefthook_checksums.txt` and the `releases/latest` redirect unsigned, so download
  verification relies on TLS alone; workspace `postCreateCommand` invokes `lefthook install` only when a config exists,
  never forces `core.hooksPath`, and can be disabled with `installHooks: "off"`. Both accepted risks are stated in
  `specs/lefthook/spec.md`.
- `test/canary.json` is not touched: canary membership is left to the maintainer.
- `tasks.md` is withheld until this approval package receives `spec:approved` on the pull request.

## Acceptance

**Becomes true:**

- Every scenario in `specs/lefthook/spec.md` that a container build, a test script, or a scenario script can exercise
  holds across `test/lefthook/compatibility.json`, `test.sh`, `duplicate.sh`, and the scenario suite; every remaining
  scenario holds under the checks listed in `design.md` (`Tests`).
- `test/lefthook/compatibility.json` lists the supported images and architectures recorded in `design.md`
  (`Supported images`).
- `src/lefthook/devcontainer-feature.json` declares version `1.0.0` and options matching `specs/lefthook/spec.md`.
- `src/lefthook/NOTES.md` documents version pinning, `installHooks` modes, `core.hooksPath` and `safe.directory`
  handling, `LEFTHOOK_CONFIG` / config discovery, `remotes:` / `ai:` behavior, and `lefthook self-update` permissions.
- `src/lefthook/README.md` and `README.md` match `just docs`, and `README.zh.md` includes the translated row for
  `lefthook`.
- `just check`, `just test lefthook`, `just test-scenarios lefthook`, and the PR's CI checks pass on `amd64` and
  `arm64`, with results recorded in the PR's Validation section.

**Stays true:**

- The feature never weakens TLS, checksum, or signature checking, embeds no per-version hash, and fetches only from
  official upstream URLs or configured image repositories.
- The feature never creates a blank `lefthook.yml`, never passes `--force` or `--reset-hooks-path`, and never modifies
  `safe.directory` or any file under a user's `$HOME` at build time.
- The feature declares no `dependsOn`, `containerEnv`, `mounts`, `privileged`, `capAdd`, `securityOpt`, `init`,
  `entrypoint`, or IDE `customizations`.
- Existing features keep their options, behavior, metadata, and versions unchanged.
- No files outside `src/lefthook/`, `test/lefthook/`, `README.md`, `README.zh.md`, and this OpenSpec change are modified
  when implementing this feature.
- `just check` passes throughout.
