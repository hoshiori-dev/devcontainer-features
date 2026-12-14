# Tasks

## 1. Feature implementation and tests

- [x] 1.1 Update `src/freecad/install.sh` and `src/freecad/devcontainer-feature.json` for two-part CalVer tags
      (`MAJOR.MINOR` and `MAJOR.MINOR.PATCH`), series resolution treating bare `MAJOR.MINOR` as patch `0`, two-part
      `freecadcmd --version` matching (`MAJOR.MINOR` or `MAJOR.MINOR.0`), and conditional checksum verification
      (mandatory `<NAME>-SHA256.txt` when listed, optional GitHub `sha256:` `asset.digest` when unlisted, HTTPS fallback
      when neither exists); verify `just validate` and `just spec-check` accept the metadata and `shellcheck` passes.
- [x] 1.2 Update `test/freecad/helpers.sh` and `test/freecad/fail_contract.sh` for two-part tags, `26.3`/`26.3.1` series
      selection, `26.3.0` version output, `26.3rc3` rejection, and checksum-optional releases (matching, mismatched, and
      absent GitHub `sha256:` digest); verify with `just test-scenarios freecad --scenario fail_contract` and
      `just test freecad --image debian:12`.

## 2. Documentation

- [x] 2.1 Update `src/freecad/NOTES.md`, regenerate `src/freecad/README.md` and `README.md` with `just docs`, translate
      the `README.md` feature-list change in `README.zh.md`, and verify `just docs-check`.

## 3. Integration

- [x] 3.1 Run local validation (`just scripts-check`, `just validate`, `just spec-check`, `just docs-check`,
      `shellcheck`, tracked-file `deno fmt --check`), push to PR #215, verify all CI checks pass across all
      compatibility images and scenarios, address open review threads, record Validation evidence in PR #215, and mark
      PR #215 ready.
