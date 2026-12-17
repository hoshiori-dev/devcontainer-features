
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

## OS support

See [test/mise/compatibility.json](../../test/mise/compatibility.json).


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/hoshiori-dev/devcontainer-features/blob/main/src/mise/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
