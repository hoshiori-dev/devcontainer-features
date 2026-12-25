# Spec Delta

## ADDED Requirements

### Requirement: Option allowErasing

The feature SHALL accept the option `allowErasing` as declared here.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `false`   |

#### Scenario: Omitted allowErasing

- **WHEN** `allowErasing` is omitted
- **THEN** the feature uses `false` as specified by the requirements below

## MODIFIED Requirements

### Requirement: Installation controls are validated before changes

The feature SHALL validate `installWeakDeps`, `refreshPolicy`, `cleanup`, `networkTimeout`, `best`,
`enableRepositories`, `disableRepositories`, `parallelDownloads`, `allowErasing` and all package entries before invoking
any package-manager command or creating any cache. Boolean options SHALL accept only `true` or `false`; enum options
SHALL accept only their declared values, in the letter case declared, and never an empty value.

#### Scenario: Invalid control fails before any change

- **WHEN** a control value is invalid, also when packages is empty
- **THEN** the feature exits with status 1, names the option, and changes nothing

#### Scenario: Empty list ignores installation controls

- **WHEN** packages is empty and valid non-default controls are provided, including a repository identifier the image
  does not configure
- **THEN** the feature succeeds without invoking the package manager or touching any cache

#### Scenario: Timeout boundaries are validated

- **WHEN** networkTimeout is empty, 1, or 3600, or an invalid value such as 0, 3601, 01, or shell text
- **THEN** empty and the two boundaries are accepted; every invalid value fails before a package-manager command

#### Scenario: Parallel download boundaries are validated

- **WHEN** parallelDownloads is empty, 1, or 20, or an invalid value such as 0, 21, 05, -1, or shell text
- **THEN** empty and the two boundaries are accepted; every invalid value fails before a package-manager command

#### Scenario: Best policy values are validated

- **WHEN** best is a value other than its declared ones, such as an empty value or a declared word in another letter
  case
- **THEN** the feature exits with status 1, names the option, and changes nothing

#### Scenario: Repository identifiers are validated

- **WHEN** a repository list holds an identifier with a pattern character, a leading `-`, a `/`, a `=`, inner
  whitespace, or a non-ASCII letter
- **THEN** the feature exits with status 1, names the option and the identifier, runs no command contained in it, and
  changes nothing, also when packages is empty

#### Scenario: Spaces and empty items in a repository list are ignored

- **WHEN** a repository list has spaces around its identifiers, an empty item between two commas, and one identifier
  twice
- **THEN** the feature behaves exactly as if the list held each identifier once and nothing else

#### Scenario: Identifier in both repository lists is refused

- **WHEN** the same identifier appears in `enableRepositories` and `disableRepositories`
- **THEN** the feature exits with status 1, names the identifier, and changes nothing, also when packages is empty

#### Scenario: Allow erasing values are validated

- **WHEN** `allowErasing` is a value other than `true` or `false`, such as an empty value, `TRUE`, `1`, or shell text,
  also when `packages` is empty
- **THEN** the feature exits with status 1, names `allowErasing`, runs no command contained in it, and changes nothing

### Requirement: Installed packages are not erased

With `allowErasing=false` (the default), the feature SHALL NOT pass `--allowerasing` and SHALL NOT remove an installed
package to resolve a conflict with a listed package or its dependencies; such a conflict SHALL fail the feature. An
installed package that a newly installed package obsoletes MAY be replaced by it.

With `allowErasing=true`, the feature SHALL pass `--allowerasing` to its `dnf install` call so that `dnf` MAY remove
installed packages — whether shipped by the base image or installed by an earlier invocation of this feature — when
needed to resolve conflicts or broken dependencies for the listed packages. The option applies to that invocation only
and SHALL NOT persist in the image.

`--allowerasing` permits `dnf` to erase any non-protected conflicting package and dependent packages needed to satisfy
the transaction, not only a single minimal variant such as `curl-minimal`. The feature accepts this risk because
`allowErasing=true` is explicit in the configuration, where a reviewer can see it, and matches `dnf`'s native
conflict-resolution mechanism. `dnf`'s native `protected_packages` guard SHALL remain in effect; the feature SHALL NOT
weaken or bypass it, SHALL NOT pass `--skip-broken`, and SHALL NOT relax any signature or TLS check.

#### Scenario: Conflict with an installed package fails

- **WHEN** `allowErasing` is omitted or `false` and `packages` names a package that conflicts with an installed package
- **THEN** the feature exits with a non-zero status, installs none of the listed packages, and the installed package
  stays

#### Scenario: Conflict with a base-image package is resolved when allowErasing is true

- **WHEN** `allowErasing=true` and `packages` names a package that conflicts with a non-protected package shipped by the
  base image (such as `curl` replacing `curl-minimal` or `coreutils-single` replacing `coreutils`)
- **THEN** the feature exits with status 0, the listed package is installed, and the conflicting base-image package is
  removed

#### Scenario: Conflict with an earlier feature installation is resolved when allowErasing is true

- **WHEN** a first invocation installs a package and a second invocation sets `allowErasing=true` with `packages` naming
  a package that conflicts with that earlier package
- **THEN** the second invocation exits with status 0, installs the newly listed package, and removes the conflicting
  earlier package

#### Scenario: Allow erasing is omitted from the dnf call by default

- **WHEN** `allowErasing` is omitted or `false`
- **THEN** the feature's `dnf install` call does not carry `--allowerasing`

#### Scenario: Allow erasing reaches the install call when enabled

- **WHEN** `allowErasing=true` and `packages` names at least one valid package
- **THEN** the feature's `dnf install` call carries `--allowerasing` after `install` and before `--`

### Requirement: Installing the feature twice

Installing the feature a second time SHALL leave installed every package that either installation listed — except where
the second invocation explicitly sets `allowErasing=true` and `dnf` removes a conflicting earlier package, or where a
newly installed package obsoletes it — and SHALL treat the second list as a first installation would.
`allowErasing=true` on the first invocation SHALL NOT carry over to the second. The second installation MAY upgrade an
installed package that its list names without a version, or that a package of its list needs, and SHALL install a
version its list pins, also below the installed one.

#### Scenario: Same list on the second install

- **WHEN** the feature is installed twice with the same `packages`
- **THEN** both installations succeed and every listed package is installed

#### Scenario: Different list on the second install

- **WHEN** the feature is installed a second time with `packages` naming different packages than the first time
- **THEN** the second installation succeeds and the packages of both lists are installed

#### Scenario: Pin below the installed version on the second install

- **WHEN** the second installation's `packages` holds `name-version-release` with a version older than the one
  installed, which the repositories offer
- **THEN** the second installation succeeds and exactly the pinned version of the package is installed

#### Scenario: Later controls apply to the second installation

- **WHEN** the first invocation preserves metadata and the second uses different refresh or cleanup values with a
  non-empty compatible package list
- **THEN** the second invocation follows its own values, retains the packages guaranteed by this requirement, and does
  not persist control settings

#### Scenario: Repository selection does not carry over

- **WHEN** the first invocation installs a package from a repository named in `enableRepositories`, and the second runs
  with default controls and a list naming a package the image's enabled repositories offer
- **THEN** the second installation succeeds using only the image's enabled repositories, and the package from the
  temporarily enabled repository stays installed

#### Scenario: Same repository and solver controls on the second install

- **WHEN** the feature is installed twice with the same `packages`, `best`, `enableRepositories`, `disableRepositories`,
  and `parallelDownloads`
- **THEN** both installations succeed, every listed package is installed, and the image's repository files and `dnf`
  configuration are unchanged

#### Scenario: Allow erasing does not carry over to the second install

- **WHEN** the first invocation runs with `allowErasing=true`, and the second invocation omits `allowErasing` (or sets
  `allowErasing=false`) with `packages` naming a package that conflicts with an installed package
- **THEN** the second invocation fails with a non-zero status, installs none of its listed packages, and leaves the
  conflicting installed package in place
