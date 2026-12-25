# Design

## Context

See proposal.md - Why. At version `1.1.0`, `src/dnf-packages/install.sh` validates all options under `LC_ALL=C` before
the empty-list exit and before `require_dnf`, then builds one `dnf install` command whose every setting is passed as a
command-line argument and whose package entries follow `--`. No configuration file is written and no environment
variable is set for `dnf`.

Empirical facts verified on 2026-12-25 in throwaway amd64 containers against the compatibility images:

- **`fedora:44`** (`dnf5` 5.4.6.0, `libdnf5` 5.4.6.0):
  - Ships `curl` (not `curl-minimal`) and `coreutils` (not `coreutils-single`). `/etc/dnf/protected.d/` protects `setup`
    and `sudo`; `dnf --dump-main-config` includes `dnf5`, `glob:/etc/dnf/protected.d/*.conf`, `setup`, and `sudo`.
  - `dnf install --assumeno --setopt=install_weak_deps=False -- coreutils-single` fails with status 1 because of the
    conflict with installed `coreutils`.
  - Adding `--allowerasing` after `install` plans installing `coreutils-single` and removing `coreutils`.
  - DNF5 rejects `--setopt=allow_erasing=True` (`Option "allow_erasing" not found`). `--allowerasing` is documented as a
    command-specific option for `install`, placed after `install`.
  - Under `--no-allow-downgrade`, a pinned package whose dependency must also downgrade (`file-5.46-9.fc44` requiring
    `file-libs-5.46-9.fc44` over installed `file-libs-5.48-2.fc44`) fails to resolve, while a leaf target
    (`tzdata-2026a-1.fc44` over installed `tzdata-2026e-1.fc44`) is still planned as a downgrade.
- **`almalinux:9`** (`dnf` 4.14.0, `rpm` 4.16.1.3):
  - Ships `curl-minimal` (not `curl`). `/etc/dnf/protected.d/` protects `dnf`, `setup`, `systemd`, `systemd-udev`, and
    `yum`.
  - `dnf install --assumeno --setopt=install_weak_deps=False -- curl` fails with status 1 because of the conflict with
    installed `curl-minimal`.
  - Adding `--allowerasing` after `install` plans installing `curl`, upgrading `libcurl-minimal`, and removing
    `curl-minimal`.
  - `--setopt=allow_erasing=True` prints `Main config did not have a allow_erasing attr. before setopt` and has no
    effect.
  - `dnf install --help` exposes no `--allow-downgrade` or `--no-allow-downgrade` option.
- **`rockylinux/rockylinux:9`**: shares the same EL9 DNF 4.14.0 generation and `curl-minimal` base package (not
  separately run on 2026-12-25).

## Goals / Non-Goals

**Goals:**

- With `allowErasing` omitted or `false`, every `dnf` call carries the exact same arguments as `1.1.0`. Checked by
  review of `install.sh` and by "Allow erasing is omitted from the dnf call by default" using `record_dnf_calls`.
- With `allowErasing=true`, `--allowerasing` is passed after `dnf install` and before `--`, with no configuration file
  edited and no environment variable set. Checked by "Allow erasing reaches the install call when enabled" and
  `dnf_configuration_is`.
- `allowErasing` is validated in `validate_options` as strict `true` or `false` before the empty-list exit and before
  `require_dnf`. Checked by "Allow erasing values are validated" with an empty `packages` list.
- The feature never passes `--skip-broken`, never modifies or overrides `protected_packages`, and never relaxes
  signature or TLS checks. Checked by review and by extending the forbidden-argument check in `test_solver_controls_*`.
- `allowErasing=true` applies only to the invocation that sets it and never persists across invocations. Checked by
  "Allow erasing does not carry over to the second install".

**Non-Goals:**

- Automatic erasure by default.
- Exposing `--skip-broken`, `dnf swap`, or any `protected_packages` override.
- Adding a downgrade-blocking or `allowDowngrade` option (see Decisions).
- Changing `test/dnf-packages/compatibility.json` or `dnf clean`.

## Decisions

- **Pass `--allowerasing` after `dnf install` and before `--`.** This is the only spelling accepted by both DNF 4.14 and
  DNF5 5.4.6. Rejected: `--setopt=allow_erasing=True`, which does not exist on either generation; placing
  `--allowerasing` before `install`, because DNF5 scopes it strictly to transaction commands; and `dnf swap`, which
  requires naming both the removed and installed packages explicitly instead of letting the solver resolve conflicts.
- **Declare `allowErasing` as a boolean defaulting to `false`.** Unlike `best`, neither DNF 4 nor DNF5 defines a
  persistent `allow_erasing` configuration key to inherit, so the safe default is `false` (matching `1.1.0`). Rejected:
  a three-value `inherit`/`true`/`false` enum with no native setting behind `inherit`, and alternative names such as
  `replaceConflicts` or `eraseConflicts` that diverge from the DNF flag and issue #62.
- **Accept DNF's native `--allowerasing` erasure scope, guarded by `protected_packages`.** On both generations,
  `--allowerasing` may remove non-protected conflicting packages and dependent packages whether they came from the base
  image or an earlier invocation of this feature. Rejected: implementing a custom shell-level package allowlist or
  filtering transaction output to permit only `*-minimal` replacements, which would require re-implementing solver logic
  and would fail on legitimate pairs such as `coreutils` → `coreutils-single` or arbitrary user-installed conflicts.
- **Leave native pinned-version downgrade behavior unchanged (no downgrade toggle).** DNF 4 has no `allow_downgrade`
  switch on `install`, and DNF5's `--no-allow-downgrade` still allows downgrading a directly requested leaf target
  (`tzdata`), failing only when a dependency must downgrade (`file` → `file-libs`). Adding a switch would create an
  unportable and misleading control.

### Options

The Option requirement in `specs/dnf-packages/spec.md` is the source of truth; existing options are unchanged and not
repeated here.

| Name           | Type      | Default | Enum or proposals | Meaning                                                                                                                               |
| -------------- | --------- | ------- | ----------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `allowErasing` | `boolean` | `false` | none              | Pass `--allowerasing` to `dnf install` for this invocation only so conflicting installed packages may be removed to resolve problems. |

Default rationale: `false` passes no extra flag and preserves `1.1.0` behavior exactly.

Rejected option shapes: an `inherit`/`true`/`false` string enum (no native persistent setting exists to inherit);
`replaceConflicts` / `eraseConflicts` (inconsistent with DNF's flag and the issue wording); a package allowlist string
(fragile custom policy over solver output).

### Verification bounds

- Extend existing scenario scripts rather than creating a new set of per-image scenario files where preparation is
  already shared, keeping suite growth minimal:
  - Validation of invalid `allowErasing` values on an empty `packages` list joins the existing control-validation checks
    (`test_control_runs_*`).
  - Argument-recording checks (omitted when unset/`false`, present after `install` and before `--` when `true`, plus
    `--skip-broken` and `protected_packages` added to the forbidden-argument pattern) join `test_solver_controls_*`.
  - Base-image conflict resolution with `allowErasing=true` joins `fail_unresolvable_entries_*`, right after asserting
    the default failure on the same conflict pair (`curl-minimal` → `curl` on EL9, `coreutils` → `coreutils-single` on
    Fedora), keeping the test free of hard-coded versions.
  - Earlier-installation conflict replacement and non-carryover across two invocations join `test_second_install_*`,
    using a real mutually conflicting pair from the image's repositories (e.g., installing the replacement back or
    switching between `coreutils-single` / `coreutils` or `curl` / `curl-minimal`) without hard-coded version strings.
- All checks must pass on `fedora:44` (DNF5), `almalinux:9` (DNF 4), and `rockylinux/rockylinux:9` (DNF 4).

### NOTES.md

- Add `allowErasing` under `Installation controls`, explaining that it permits removing conflicting or dependent
  packages from the base image or earlier feature invocations, applies to a single invocation only, and leaves DNF's
  `protected_packages` guard active.
- Briefly note under `Native behavior` that pinned-version downgrades stay native because DNF 4 has no
  downgrade-blocking switch on `install` and DNF5's `allow_downgrade` only governs dependencies rather than directly
  pinned leaf targets.

### Security review surface

- **Downloads:** unchanged; no new download sources or URLs.
- **Verification and keys:** unchanged; no signature, GPG, or TLS check is relaxed.
- **Option injection:** `allowErasing` accepts only literal `true` or `false` under `LC_ALL=C`; it never interpolates
  user text into `dnf` arguments.
- **Erasure blast radius:** `--allowerasing` may remove non-protected packages and dependents beyond a single minimal
  variant. The risk is explicit in `devcontainer-feature.json` and documented in the spec and `NOTES.md`, and DNF's
  `protected_packages` guard remains untouched.
- **Failure behavior:** invalid values exit 1 before any `dnf` call; conflicts with `allowErasing=false` fail without
  modifying installed packages.
- **Idempotency:** the flag is never persisted, so each invocation starts from `allowErasing=false` unless it sets
  `true`. No `idempotencyExemption`.

## Risks / Trade-offs

- [`allowErasing=true` removes more than the developer expected when transitive dependents conflict] → Accepted and
  explicitly documented in the spec and `NOTES.md`; `protected_packages` stays in effect, and the option defaults to
  `false` and never carries over.
- [A conflict test using `coreutils` → `coreutils-single` inside a running container must keep POSIX tools working for
  subsequent checks in the same script] → `coreutils-single` provides the same standard commands in a multicall binary,
  and tests should verify the command outcome and database state cleanly on every compatibility image.
- [`rockylinux/rockylinux:9` was not separately probed during planning on 2026-12-25] → It ships the same EL9 DNF 4.14
  generation as `almalinux:9`, and implementation tests will run against all three compatibility images.

## Open Questions

For the maintainer at the package gate; each states the recommendation carried in this package:

1. **Option name.** Carried: `allowErasing`. Alternative: `replaceConflicts` or `eraseConflicts`.
2. **Erasure scope for earlier feature installations.** Carried: permit `--allowerasing` to replace packages installed
   by an earlier feature invocation when the later invocation explicitly sets `allowErasing=true`, updating "Installing
   the feature twice" accordingly.
3. **No downgrade toggle.** Carried: leave native pinned-version downgrade behavior untouched with no option, noting the
   DNF 4 / DNF5 difference in `NOTES.md`.
4. **Scenario placement.** Carried: extend existing scenario scripts (`test_control_runs_*`, `test_solver_controls_*`,
   `fail_unresolvable_entries_*`, `test_second_install_*`) rather than adding new per-image scenario files.
