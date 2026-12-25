# dnf-packages Specification

## Purpose

The `dnf-packages` feature installs a list of system packages with `dnf` on Fedora and RHEL-compatible images, taking
them only from the package repositories the image already configures, and configures nothing else.

Upstream sources:

- DNF documentation: https://dnf.readthedocs.io/
- DNF5 documentation: https://dnf5.readthedocs.io/
- DNF source repository: https://github.com/rpm-software-management/dnf
- DNF5 source repository: https://github.com/rpm-software-management/dnf5

## Requirements

### Requirement: Option installWeakDeps

The feature SHALL accept the option `installWeakDeps` as declared here.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `false`   |

#### Scenario: Omitted installWeakDeps

- **WHEN** `installWeakDeps` is omitted
- **THEN** the feature uses `false` as specified by the requirements below

### Requirement: Option refreshPolicy

The feature SHALL accept the option `refreshPolicy` as declared here.

| Field   | Value                          |
| ------- | ------------------------------ |
| Type    | `string`                       |
| Default | `"default"`                    |
| Enum    | `["default","always","never"]` |

#### Scenario: Omitted refreshPolicy

- **WHEN** `refreshPolicy` is omitted
- **THEN** the feature uses `"default"` as specified by the requirements below

### Requirement: Option cleanup

The feature SHALL accept the option `cleanup` as declared here.

| Field   | Value                       |
| ------- | --------------------------- |
| Type    | `string`                    |
| Default | `"all"`                     |
| Enum    | `["all","packages","none"]` |

#### Scenario: Omitted cleanup

- **WHEN** `cleanup` is omitted
- **THEN** the feature uses `"all"` as specified by the requirements below

### Requirement: Option networkTimeout

The feature SHALL accept the option `networkTimeout` as declared here.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted networkTimeout

- **WHEN** `networkTimeout` is omitted
- **THEN** the feature uses `""` as specified by the requirements below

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

### Requirement: Network timeout is scoped to installation

An empty `networkTimeout` SHALL leave native timeout settings unchanged. A non-empty value SHALL apply to DNF connection
timeout, also used with its inherited minrate low-speed threshold on every refresh and install call made by the feature.
It SHALL NOT set an overall build deadline, change retry policy, disable certificate checks, or persist a setting in the
image.

#### Scenario: Native timeout is inherited

- **WHEN** networkTimeout is omitted or empty
- **THEN** no timeout override is passed

#### Scenario: Explicit timeout reaches network operations

- **WHEN** networkTimeout is a valid non-empty value and installation needs network access
- **THEN** every feature refresh and install call receives the corresponding native timeout override, while retry and
  verification settings remain unchanged

### Requirement: Option packages

The feature SHALL accept the option `packages` as declared here, a comma-separated list of package entries in which
whitespace around an entry and empty entries are ignored, and SHALL succeed without changing the image when the list
names no package.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted packages

- **WHEN** the feature is installed without `packages`
- **THEN** the feature exits with status 0, installs and removes nothing, and loads no repository metadata, also on an
  image without `dnf`

#### Scenario: Empty list is a no-op

- **WHEN** `packages` is empty or holds only commas and whitespace
- **THEN** the feature exits with status 0, installs and removes nothing, and loads no repository metadata, also on an
  image without `dnf`

#### Scenario: Spaces and empty entries are ignored

- **WHEN** `packages` has spaces and tabs around its entries and an empty entry between two commas
- **THEN** the named packages are installed exactly as if the whitespace and the empty entry were absent

### Requirement: Install the listed packages

The feature SHALL install, with `dnf`, every package named in the comma-separated `packages` option, taking each package
and its dependencies only from the repositories enabled for this invocation: those the image enables, as
`enableRepositories` and `disableRepositories` adjust them. Weak Recommends and Supplements SHALL be excluded when
`installWeakDeps=false` and considered by DNF when `installWeakDeps=true`.

#### Scenario: Listed packages are installed

- **WHEN** `packages` names two packages that the image's repositories offer and that are not installed
- **THEN** the feature exits with status 0 and both packages, with their dependencies, are installed

#### Scenario: Weak dependencies are left out

- **WHEN** `installWeakDeps=false` and `packages` names a package that recommends another package which nothing
  installed requires
- **THEN** the listed package is installed and the recommended package is not

#### Scenario: Listed package already installed at its newest version

- **WHEN** `packages` names, without a version, a package that is already installed at the newest version the enabled
  repositories offer
- **THEN** the feature succeeds and the package stays at that version

#### Scenario: Optional dependency selection is enabled

- **WHEN** `installWeakDeps=true` and a listed package has an applicable recommendation that is available and
  unconstrained
- **THEN** the package manager includes that recommendation in its resolution; required dependencies and conflict
  protection remain in effect

### Requirement: Version and architecture qualifiers

The feature SHALL pass an entry that adds a version to a package name (`name-version` or `name-version-release`, the
version optionally preceded by `epoch:`) or an architecture (`name.architecture`, also after a version) to `dnf`
unchanged, so that `dnf` selects that version or that architecture of the package. An architecture qualifier selects
only an architecture that the enabled repositories offer for the image.

#### Scenario: Pinned version is installed

- **WHEN** `packages` holds `name-version-release` for a version the image's repositories offer
- **THEN** exactly that version of the package is installed

#### Scenario: Unavailable pinned version fails

- **WHEN** `packages` holds `name-version` for a version the image's repositories do not offer
- **THEN** the feature exits with a non-zero status and installs none of the listed packages

#### Scenario: Native architecture qualifier is installed

- **WHEN** `packages` holds `name.architecture` with the image's native architecture
- **THEN** the package is installed for that architecture

#### Scenario: Architecture the repositories do not offer fails

- **WHEN** `packages` holds `name.architecture` with an architecture for which the image's repositories offer no package
- **THEN** the feature exits with a non-zero status and installs none of the listed packages

### Requirement: Entries are validated before anything changes

The feature SHALL accept an entry only when it starts with an ASCII letter or a digit, consists only of ASCII letters,
digits, and `.`, `_`, `+`, `-`, `:`, `~`, and `^`, and does not end in `.rpm` in any letter case. When any entry is
refused, the feature SHALL exit with status 1 and a message naming that entry before it checks for `dnf`, loads
repository metadata, or installs anything. The feature SHALL hand every accepted entry to `dnf` as one argument and
SHALL NOT evaluate it as shell code.

#### Scenario: URL or path is refused

- **WHEN** `packages` holds an entry containing `/`, such as a URL, a path to an `.rpm` file, or a file path a package
  provides
- **THEN** the feature exits with status 1, names the entry, and installs nothing

#### Scenario: Package file name is refused

- **WHEN** `packages` holds an entry ending in `.rpm`, such as the file name of a package in the working directory
- **THEN** the feature exits with status 1, names the entry, and installs nothing

#### Scenario: Option-like entry is refused

- **WHEN** `packages` holds an entry starting with `-`
- **THEN** the feature exits with status 1, names the entry, and installs nothing

#### Scenario: Group, module, and dependency expressions are refused

- **WHEN** `packages` holds an entry starting with `@`, or an entry containing `(`, `)`, `<`, `>`, or `=`
- **THEN** the feature exits with status 1, names the entry, and installs no group, module, or package

#### Scenario: Shell metacharacters, globs, and inner whitespace are refused

- **WHEN** the `packages` value the feature receives holds an entry with whitespace inside it or with a character
  outside the accepted set, such as `;`, `$`, `` ` ``, `*`, `?`, `[`, `|`, or a non-ASCII letter
- **THEN** the feature exits with status 1, names the entry, installs nothing, and runs no command contained in the
  entry

### Requirement: Entries select packages as dnf matches them

The feature SHALL install for each entry the package that `dnf` selects for it from the enabled repositories: a package
whose name, or name with the entry's qualifiers, equals the entry in the same letter case; failing that, one that
provides the entry as a capability; and, on an image whose `dnf` also matches program names, one that ships the entry as
a program in `/usr/bin` or `/usr/sbin`. When one entry selects nothing, the feature SHALL fail and install none of the
listed packages.

#### Scenario: Unknown package fails

- **WHEN** `packages` names a package that the image's repositories do not offer, alongside packages they do offer
- **THEN** the feature exits with a non-zero status and installs none of the listed packages

#### Scenario: Names are matched in their letter case

- **WHEN** `packages` names a package the repositories offer, spelled with a different letter case, and no package or
  capability has that spelling
- **THEN** the feature exits with a non-zero status and installs none of the listed packages

#### Scenario: Capability selects a providing package

- **WHEN** `packages` holds a capability that no package is named after and that packages in the repositories provide
- **THEN** the feature succeeds, and exactly one package providing the capability is installed, or none when an
  installed package already provides it

#### Scenario: Program name selects a package where dnf matches program names

- **WHEN** `packages` holds the name of a program that no package is named after and no package provides as a
  capability, and a package in the repositories ships it in `/usr/bin` or `/usr/sbin`
- **THEN** on an image whose `dnf` matches program names, the feature succeeds and installs that package; on any other
  image it exits with a non-zero status and installs none of the listed packages

### Requirement: Installed packages are not erased

With `allowErasing=false` (the default), the feature SHALL NOT pass `--allowerasing` and SHALL NOT remove an installed
package to resolve a conflict with a listed package or its dependencies; such a conflict SHALL fail the feature. An
installed package that a newly installed package obsoletes MAY be replaced by it.

#### Scenario: Conflict with an installed package fails

- **WHEN** `allowErasing` is omitted or `false` and `packages` names a package that conflicts with an installed package
- **THEN** the feature exits with a non-zero status, installs none of the listed packages, and the installed package
  stays

#### Scenario: Allow erasing is omitted from the dnf call by default

- **WHEN** `allowErasing` is omitted or `false`
- **THEN** the feature's `dnf install` call does not carry `--allowerasing`

### Requirement: Explicit conflict replacement is scoped to installation

With `allowErasing=true`, the feature SHALL pass `--allowerasing` to its `dnf install` call so that `dnf` MAY remove
installed packages — whether shipped by the base image or installed by an earlier invocation of this feature — when
needed to resolve conflicts or broken dependencies for the listed packages. The option applies to that invocation only
and SHALL NOT persist in the image.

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

#### Scenario: Allow erasing reaches the install call when enabled

- **WHEN** `allowErasing=true` and `packages` names at least one valid package
- **THEN** the feature's `dnf install` call carries `--allowerasing` after `install` and before `--`

### Requirement: Conflict replacement keeps protected packages and verification

`--allowerasing` permits `dnf` to erase any non-protected conflicting or dependent package needed for the transaction,
not only a single minimal variant such as `curl-minimal`. The feature accepts this risk because `allowErasing=true` is
explicit in the configuration and matches `dnf`'s native conflict resolution. `dnf`'s `protected_packages` guard SHALL
stay in effect; the feature SHALL NOT weaken it, pass `--skip-broken`, or relax signature or TLS checks.

#### Scenario: Protected packages and checks stay active under allowErasing

- **WHEN** `allowErasing=true` is used to install packages
- **THEN** the feature passes no `--skip-broken`, no `protected_packages` override, and no signature or TLS override

### Requirement: Image without dnf

The feature SHALL exit with status 1, with a message naming `dnf` and the distributions the feature supports, when
`packages` names at least one package, every entry is accepted, and `dnf` is not available in the image.

#### Scenario: Image without dnf fails clearly

- **WHEN** the feature runs with a non-empty `packages` on an image that has no `dnf`
- **THEN** it exits with status 1, prints a message naming `dnf` and Fedora and RHEL-compatible distributions, and
  changes nothing in the image

#### Scenario: Image with only microdnf fails clearly

- **WHEN** the feature runs with a non-empty `packages` on an image that has `microdnf` but no `dnf`
- **THEN** it exits with status 1, prints a message saying that the feature needs `dnf` and does not support images that
  have only `microdnf`, does not run `microdnf`, and changes nothing in the image

### Requirement: Repository metadata refresh

With `refreshPolicy=default`, DNF SHALL decide missing or expired metadata using the image configuration and MAY skip a
repository the image marks skippable. With `always`, the feature SHALL force a metadata check of every enabled
repository and SHALL fail before installation when any enabled repository cannot be refreshed or verified, including one
the image marks skippable. No policy SHALL change signature or TLS checks.

#### Scenario: Missing metadata is downloaded

- **WHEN** `refreshPolicy=default` and the image holds no metadata for the enabled repositories
- **THEN** the feature downloads it from the image's enabled repositories before installing

#### Scenario: Unexpired metadata is used as is

- **WHEN** `refreshPolicy=default` and the image already holds metadata of every enabled repository that its `dnf`
  configuration does not consider expired
- **THEN** the feature installs from that metadata without downloading it again

#### Scenario: Failed metadata download fails the feature

- **WHEN** `refreshPolicy=default` and the metadata of an enabled repository that the image does not mark as skippable
  cannot be downloaded
- **THEN** the feature exits with a non-zero status and installs none of the listed packages

#### Scenario: Skippable repository is skipped

- **WHEN** `refreshPolicy=default` and the metadata of an enabled repository that the image marks as skippable cannot be
  downloaded, and the listed packages come from other repositories
- **THEN** the feature installs the listed packages from the other repositories and exits with status 0

#### Scenario: Refresh is explicitly requested

- **WHEN** refreshPolicy=always with a non-empty package list and existing metadata
- **THEN** every repository enabled for the invocation is checked before installing; failure of any of them fails before
  packages change

#### Scenario: Cached metadata is explicitly selected

- **WHEN** refreshPolicy=never and every required index or metadata cache is usable and all required package files are
  cached
- **THEN** no metadata is fetched and installation uses the existing metadata under the package manager's normal
  verification policy

#### Scenario: Missing cached metadata fails without refresh

- **WHEN** refreshPolicy=never and a required repository has no usable cached metadata
- **THEN** the feature fails before installing without attempting a metadata download

#### Scenario: Cache-only package miss fails

- **WHEN** refreshPolicy=never with cached metadata but a missing or invalid required package file
- **THEN** the feature fails without downloading or installing a package

### Requirement: Package signature checking stays in effect

The feature SHALL leave the signature checks that the image's `dnf` configuration sets in effect
(https://dnf.readthedocs.io/en/latest/conf_ref.html, `gpgcheck`; https://dnf5.readthedocs.io/en/latest/dnf5.conf.5.html,
`pkg_gpgcheck`): it SHALL NOT pass any option or configuration that disables or relaxes a signature or TLS check. A
repository whose image configuration turns the package signature check off stays unchecked: the feature neither turns
the check on nor refuses the repository.

#### Scenario: Unverifiable package fails

- **WHEN** a package to install carries a signature that the keys the image's configuration names for its repository
  cannot verify
- **THEN** the feature exits with a non-zero status and installs none of the listed packages

#### Scenario: Dnf configuration is unchanged

- **WHEN** the feature has installed packages none of which, with their dependencies, ships a file under
  `/etc/yum.repos.d`, `/etc/dnf`, or `/etc/pki/rpm-gpg`, and every key their signatures need was already in the RPM
  keyring
- **THEN** the repository files, the `dnf` configuration, the key files, and the keys in the RPM keyring are the same as
  before it ran

#### Scenario: Temporarily enabled repository keeps its own checks

- **WHEN** `enableRepositories` names a repository whose configuration turns the package signature check on, and a
  package to install from it carries a signature its configured keys cannot verify
- **THEN** the feature exits with a non-zero status and installs none of the listed packages

#### Scenario: Repository selection leaves the configuration unchanged

- **WHEN** the feature has installed, with non-empty `enableRepositories` and `disableRepositories`, packages none of
  which, with their dependencies, ships a file under `/etc/yum.repos.d`, `/etc/dnf`, or `/etc/pki/rpm-gpg`, and every
  key their signatures need was already in the RPM keyring
- **THEN** the repository files, the `dnf` configuration, the key files, and the keys in the RPM keyring are the same as
  before it ran

### Requirement: Non-interactive installation

The feature SHALL complete without reading any input.

#### Scenario: Installation completes without input

- **WHEN** the feature runs without a terminal and with its standard input closed
- **THEN** it installs the listed packages and exits with status 0 without waiting for input

### Requirement: Clean package caches

After successful installation, `cleanup=all` SHALL explicitly remove downloaded package files and repository metadata
from the effective DNF cache. With `packages`, it SHALL explicitly remove downloaded package files while leaving usable
metadata; with `none`, it SHALL perform no explicit cache deletion. No mode SHALL remove installed-package databases,
signing keys, or unrelated paths.

#### Scenario: Caches are removed

- **WHEN** `cleanup=all` and the feature has installed packages
- **THEN** the image holds no downloaded package files and no repository metadata in `dnf`'s cache

#### Scenario: Only package files are cleaned

- **WHEN** cleanup=packages with usable metadata and package files present in the managed cache after installation
- **THEN** package files are removed from the managed cache and usable metadata remains

#### Scenario: Feature cleanup is disabled

- **WHEN** cleanup=none and the native package manager and image hooks retain downloads
- **THEN** the feature leaves cached package files and metadata in place

#### Scenario: Native package retention is independent

- **WHEN** cleanup=none but a native setting or image hook deletes package files
- **THEN** the feature does not override the native deletion and does not promise retained packages

### Requirement: Installing the feature twice

A second installation SHALL treat its list like a first and leave installed every package either run listed, except a
package obsoleted by a new one or removed when the second run sets `allowErasing=true`. `allowErasing=true` SHALL NOT
carry over to the second run. The second run MAY upgrade an installed package named without a version or needed by its
list, and SHALL install any pinned version, also below the installed one.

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

### Requirement: Option best

The feature SHALL accept the option `best` as declared here.

| Field   | Value                        |
| ------- | ---------------------------- |
| Type    | `string`                     |
| Default | `"inherit"`                  |
| Enum    | `["inherit","true","false"]` |

#### Scenario: Omitted best

- **WHEN** `best` is omitted
- **THEN** the feature uses `"inherit"` as specified by the requirements below

### Requirement: Option enableRepositories

The feature SHALL accept the option `enableRepositories` as declared here.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted enableRepositories

- **WHEN** `enableRepositories` is omitted
- **THEN** the feature uses `""` as specified by the requirements below

### Requirement: Option disableRepositories

The feature SHALL accept the option `disableRepositories` as declared here.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted disableRepositories

- **WHEN** `disableRepositories` is omitted
- **THEN** the feature uses `""` as specified by the requirements below

### Requirement: Option parallelDownloads

The feature SHALL accept the option `parallelDownloads` as declared here.

| Field   | Value    |
| ------- | -------- |
| Type    | `string` |
| Default | `""`     |

#### Scenario: Omitted parallelDownloads

- **WHEN** `parallelDownloads` is omitted
- **THEN** the feature uses `""` as specified by the requirements below

### Requirement: Best-version policy is scoped to installation

With `best=inherit`, the feature SHALL pass no best-version setting, so the image's `dnf` configuration decides, as
before this option existed. With `true` or `false`, the feature SHALL set DNF's `best` setting to that value for its
install call only, whatever the image configures, in the same way on every supported `dnf` generation. The policy SHALL
NOT change how a pinned version is installed, permit erasing an installed package, skip an unresolvable entry, or
persist a setting in the image.

#### Scenario: Native best policy is inherited

- **WHEN** `best` is omitted or `inherit`
- **THEN** no best-version override is passed, and an installed package the list names without a version is upgraded or
  left as the image's `dnf` configuration decides

#### Scenario: Explicit best policy reaches the solver

- **WHEN** `best=true` and `packages` names, without a version, an installed package of which the enabled repositories
  offer a higher version that can be installed
- **THEN** the feature succeeds and the package is upgraded to that version, also on an image whose configuration turns
  the best-version policy off

#### Scenario: Best policy is turned off for the invocation

- **WHEN** `best=false` and `packages` names, without a version, an installed package of which the enabled repositories
  offer a higher version, and nothing else to install requires that higher version
- **THEN** the feature succeeds and the package stays at its installed version, also on an image whose configuration
  turns the best-version policy on

#### Scenario: Pinned version is installed under either policy

- **WHEN** `best` is `true` or `false` and `packages` holds `name-version-release` for a version the enabled
  repositories offer
- **THEN** exactly that version of the package is installed, as the requirement "Version and architecture qualifiers"
  states

### Requirement: Repository selection is scoped to installation

The repositories enabled for an invocation SHALL be the repositories the image enables, without those named in
`disableRepositories`, together with those named in `enableRepositories`. With both options empty the feature SHALL pass
no repository selection, so the image's set applies, as before these options existed.

#### Scenario: Image repository set is inherited

- **WHEN** `enableRepositories` and `disableRepositories` are omitted or empty
- **THEN** no repository selection is passed and packages come from the repositories the image enables

#### Scenario: Disabled repository is enabled for the invocation

- **WHEN** `enableRepositories` names a repository the image configures and leaves disabled, and `packages` names a
  package only that repository offers
- **THEN** the feature exits with status 0, the package is installed, and afterwards the repository is still disabled in
  the image and its repository file is unchanged

#### Scenario: Enabled repository is left out for the invocation

- **WHEN** `disableRepositories` names a repository the image enables, and `packages` names a package only that
  repository offers
- **THEN** the feature exits with a non-zero status, installs none of the listed packages, and afterwards the repository
  is still enabled in the image

#### Scenario: Both lists apply together

- **WHEN** `enableRepositories` and `disableRepositories` each name a different configured repository, and `packages`
  names a package the resulting set offers
- **THEN** the package is installed from the image's enabled repositories without the one left out and with the one
  added

#### Scenario: Repository already in the requested state

- **WHEN** `enableRepositories` names a repository the image already enables, or `disableRepositories` names one the
  image already leaves disabled
- **THEN** the feature installs the listed packages exactly as without that identifier

#### Scenario: Unknown repository fails before installation

- **WHEN** either list names an identifier of no repository the image configures, with a non-empty package list
- **THEN** on every supported `dnf` generation the feature exits with status 1, names the option and the identifier,
  loads no repository metadata, and installs none of the listed packages

#### Scenario: Identifier in another letter case is unknown

- **WHEN** either list names a configured repository's identifier spelled in a different letter case, with a non-empty
  package list
- **THEN** the feature exits with status 1, names the option and the identifier, and installs none of the listed
  packages

#### Scenario: Repository list cannot be read

- **WHEN** a repository list is not empty, the package list is not empty, and `dnf` fails to list the configured
  repositories
- **THEN** the feature exits with status 1 and installs none of the listed packages

#### Scenario: Refresh policy and timeout cover a temporarily enabled repository

- **WHEN** `refreshPolicy=always` or a non-empty `networkTimeout` is combined with `enableRepositories`
- **THEN** the temporarily enabled repository is checked and receives the timeout override like every other enabled
  repository

#### Scenario: Cache-only installation needs the metadata of a temporarily enabled repository

- **WHEN** `refreshPolicy=never` and `enableRepositories` names a repository without usable cached metadata
- **THEN** the feature fails before installing without attempting a metadata download

#### Scenario: Cache-only installation does not need a repository that is left out

- **WHEN** `refreshPolicy=never`, an enabled repository has no usable cached metadata, `disableRepositories` names it,
  and every other requirement of the cache-only policy is met
- **THEN** the feature installs the listed packages from the remaining repositories

#### Scenario: Cleanup covers a temporarily enabled repository

- **WHEN** `cleanup=all` and the feature has installed a package from a temporarily enabled repository
- **THEN** the image holds no downloaded package file and no repository metadata of that repository in `dnf`'s cache

#### Scenario: Package-file cleanup covers a temporarily enabled repository

- **WHEN** `cleanup=packages` and the feature has installed a package from a temporarily enabled repository
- **THEN** the image holds no downloaded package file of that repository in `dnf`'s cache

### Requirement: Parallel downloads are bounded

An empty `parallelDownloads` SHALL leave the native download concurrency unchanged. A non-empty value SHALL be the upper
bound of simultaneous downloads on the feature's install call, set for `dnf` as a whole and for every enabled
repository, so that a repository's own setting cannot replace it. It SHALL NOT change the timeout, retry, speed, or
mirror-selection settings, disable a check, or persist a setting in the image.

#### Scenario: Native parallel downloads are inherited

- **WHEN** `parallelDownloads` is omitted or empty
- **THEN** no download-concurrency override is passed

#### Scenario: Explicit parallel downloads reach package downloads

- **WHEN** `parallelDownloads` is a valid non-empty value and installation downloads several packages
- **THEN** the install call receives the bound for `dnf` as a whole and for every enabled repository, and never more
  packages than the value are downloaded at the same time

#### Scenario: Repository setting does not replace the bound

- **WHEN** `parallelDownloads` is a valid non-empty value and an enabled repository's own configuration sets a different
  download concurrency
- **THEN** the option's value applies to that repository for this invocation

#### Scenario: Per-mirror limit still applies

- **WHEN** `parallelDownloads` is higher than the image's limit of downloads per mirror and every package comes from one
  mirror
- **THEN** the feature succeeds, and the number of simultaneous downloads stays within the image's per-mirror limit

### Requirement: Undeclared settings are inherited

The feature SHALL pass `dnf` no proxy, repository-variable, retry, or lock setting. It SHALL NOT set a proxy, SHALL NOT
set, change, or unset a repository variable or any environment variable that selects `dnf` configuration, and SHALL NOT
pass a retry count, a lock setting, or a switch that skips a lock: `dnf` offers no bounded retry and no bounded lock
wait on the supported generations, so the feature declares no option for either and `dnf`'s own behavior applies.

#### Scenario: Proxy and repository variables are inherited

- **WHEN** the image's configuration or the build environment sets a proxy or a repository variable
- **THEN** `dnf` receives it as it would outside the feature, and the feature adds, changes, and removes none

#### Scenario: No retry or lock setting is passed

- **WHEN** the feature installs packages with any combination of its options
- **THEN** its `dnf` calls carry no retry setting, no lock setting, and no switch that skips a lock

### Requirement: Numeric installation controls are canonical

A non-empty `networkTimeout` SHALL be a canonical ASCII decimal integer string from `1` through `3600`, with no sign,
whitespace, leading zero, or other character. A non-empty `parallelDownloads` SHALL be such a string from `1` through
`20`; the feature refuses every other value itself, because `dnf` accepts some of them at option parsing and fails
later, when it sets up repository access.

#### Scenario: Out-of-range numeric control is refused

- **WHEN** `networkTimeout` is `3601` or `parallelDownloads` is `21`, also when packages is empty
- **THEN** the feature exits with status 1, names the option, and invokes no package-manager command

### Requirement: Repository list syntax is constrained

`enableRepositories` and `disableRepositories` SHALL each be a comma-separated list of repository identifiers in which
whitespace around an identifier and empty items are ignored and a repeated identifier counts once. An identifier SHALL
start with an ASCII letter or a digit and consist only of ASCII letters, digits, and the characters `_`, `.`, `:`, and
`-`, whatever the locale, so that a pattern, an option-like value, and an identifier holding `/`, `=`, or whitespace are
refused.

#### Scenario: Invalid repository identifier is rejected

- **WHEN** a repository list holds an identifier containing a pattern character, a `/`, a `=`, or inner whitespace, or
  starting with `-`
- **THEN** the feature exits with status 1, names the option and the identifier, and changes nothing

### Requirement: Refused controls are reported before changes

An identifier present in both `enableRepositories` and `disableRepositories` SHALL be refused. The feature SHALL hand
every accepted identifier to `dnf` as part of one argument and SHALL NOT evaluate it as shell code. Invalid options
SHALL fail with status 1 and a message naming the option, and for a refused identifier also that identifier.

#### Scenario: Identifier in both lists is reported

- **WHEN** the same identifier appears in `enableRepositories` and `disableRepositories`
- **THEN** the feature exits with status 1, names the identifier, and changes nothing

### Requirement: Empty package list skips installation controls

With valid options and an empty package list, the feature SHALL succeed without refreshing, upgrading, cleaning, or
changing any configuration, also without the package manager, and without checking whether a listed repository exists.
Whether a listed repository is configured is not part of the validation that "Installation controls are validated before
changes" states; the requirement "Repository selection is scoped to installation" governs it.

#### Scenario: Unconfigured repository identifier with an empty list

- **WHEN** packages is empty and a repository list names an identifier the image does not configure
- **THEN** the feature succeeds without invoking the package manager or touching any cache

### Requirement: Upgrades are limited to the listed packages

Apart from the weak-dependency selection that `installWeakDeps` makes, the feature SHALL NOT upgrade installed packages
other than the listed packages and what they need. A listed package that the image already has MAY be upgraded when the
list names it without a version, as the `best` option decides and, with `best=inherit`, the image's `dnf` configuration.

#### Scenario: Listed package at its newest version stays

- **WHEN** `packages` names, without a version, a package that is already installed at the newest version the enabled
  repositories offer
- **THEN** the feature succeeds and the package stays at that version

### Requirement: Pinned versions override the installed version

A pinned version SHALL be installed whatever version of the package is installed, so that `dnf` upgrades or downgrades
the package, and any installed package that must change with it, to match the pin.

#### Scenario: Pin below the installed version

- **WHEN** `packages` holds `name-version-release` with a version older than the one installed, which the repositories
  offer
- **THEN** the feature succeeds and exactly the pinned version of the package is installed

### Requirement: Cache-only refresh policy

With `refreshPolicy=never`, the feature SHALL use DNF cache-only mode, SHALL NOT fetch metadata or package files, and
SHALL fail before installation if any enabled repository lacks usable cached metadata or a required package file is
absent or invalid. Existing cached metadata MAY be expired.

#### Scenario: Cache-only installation without usable metadata fails

- **WHEN** `refreshPolicy=never` and an enabled repository has no usable cached metadata
- **THEN** the feature fails before installing without attempting a metadata download

### Requirement: Signature checking changes no image configuration

The feature SHALL NOT itself add or remove a repository, or change any repository file, signing key, or `dnf`
configuration file in the image. Enabling or disabling a repository through `enableRepositories` and
`disableRepositories` applies to the invocation only and changes none of those files. Files that the packages it
installs ship are not the feature's changes.

#### Scenario: Installation leaves the image configuration unchanged

- **WHEN** the feature has installed packages none of which, with their dependencies, ships a file under
  `/etc/yum.repos.d`, `/etc/dnf`, or `/etc/pki/rpm-gpg`, and every key their signatures need was already in the RPM
  keyring
- **THEN** the repository files, the `dnf` configuration, the key files, and the keys in the RPM keyring are the same as
  before it ran

### Requirement: Repository-configured signing keys retain native trust

When a package's signature needs a key that is not yet in the RPM keyring, `dnf` MAY import, without confirmation, the
key that the package's repository configuration names for it, from a local file or a remote location, and that key stays
in the keyring even when the signature check then fails. The feature names no key and passes no key location; every key
`dnf` imports is one the image's repository configuration names, and the feature SHALL NOT itself add a signing key.

#### Scenario: Repository key is imported under image configuration

- **WHEN** a package signature requires a key named by the enabled repository configuration and not yet in the RPM
  keyring
- **THEN** `dnf` may import that configured key without confirmation, and the feature names no key and passes no key
  location

### Requirement: Imported keys rely on their transport

The feature checks a key that `dnf` imports for a package's signature against no pinned fingerprint or checksum: a key
from a remote location relies on that location's transport alone, which is TLS for an HTTPS URL and no protection for a
plain HTTP URL. The feature SHALL NOT pass any option or configuration that disables or relaxes that TLS check.

#### Scenario: Remote key over HTTPS keeps TLS in effect

- **WHEN** a repository configuration names a key at an HTTPS URL that is not yet in the RPM keyring and `dnf` imports
  it
- **THEN** the image's TLS checks apply to that download, and the feature checks the key against no pinned fingerprint
  or checksum

### Requirement: Temporarily enabled repositories keep their image settings

A repository named in `enableRepositories` is used with the settings its own configuration in the image gives it, its
signature check and key location included, and all signature rules of this specification hold for it; the feature SHALL
NOT add a repository or relax a check.

#### Scenario: Enabled repository applies its own signature check

- **WHEN** `enableRepositories` names a repository whose configuration turns the package signature check on, and a
  package to install from it carries a signature its configured keys cannot verify
- **THEN** the feature exits with a non-zero status and installs none of the listed packages

### Requirement: Image-configured repositories may be enabled explicitly

The feature SHALL NOT add a repository or relax a check; `enableRepositories` lets a `devcontainer.json` install from a
repository the image's author configured and left disabled, such as a testing repository, one whose signature check is
turned off, or one that names a remote key. The feature accepts this: the repository and its settings come from the
image, the feature adds no repository and relaxes no check, and the identifier is explicit in the configuration, where a
reviewer can see it.

#### Scenario: Disabled repository with signature check off is used as configured

- **WHEN** `enableRepositories` names a repository the image configures and leaves disabled, whose configuration turns
  the package signature check off, and `packages` names a package only that repository offers
- **THEN** the feature installs the package without turning the signature check on, and afterwards the repository is
  still disabled in the image

### Requirement: Native cache deletion is independent of cleanup

Package-manager configuration or image hooks MAY independently delete downloads; `cleanup=none` does not guarantee that
package files are retained, and `cleanup=packages` does not guarantee that missing metadata is created. The feature
SHALL NOT override such a native deletion.

#### Scenario: Native deletion under cleanup none

- **WHEN** `cleanup=none` but a native setting or image hook deletes package files
- **THEN** the feature does not override the native deletion and does not promise retained packages

### Requirement: Controls of an earlier installation do not carry over

The second invocation SHALL use its own control values, with no permanent override of image configuration. Earlier cache
choices SHALL NOT override the later refresh or cleanup policy. Disabling optional dependencies on a later invocation
SHALL NOT uninstall previously installed packages.

#### Scenario: Later refresh and cleanup values apply

- **WHEN** the first invocation preserves metadata and the second uses different refresh or cleanup values with a
  non-empty compatible package list
- **THEN** the second invocation follows its own values and does not persist control settings

### Requirement: Repository and solver controls of an earlier installation do not carry over

A repository the first invocation enabled or left out, its best-version policy, and its parallel-download bound SHALL
NOT apply to the second, which starts from the image's configuration; a package the first invocation installed from a
temporarily enabled repository SHALL stay installed when the second does not enable that repository.

#### Scenario: Earlier repository selection does not apply

- **WHEN** the first invocation installs a package from a repository named in `enableRepositories`, and the second runs
  with default controls and a list naming a package the image's enabled repositories offer
- **THEN** the second installation succeeds using only the image's enabled repositories, and the package from the
  temporarily enabled repository stays installed

### Requirement: Best true selects the highest version

When the feature sets DNF's `best` setting to `true`, as it SHALL for `best=true`, `dnf` uses the highest version the
enabled repositories offer of each listed package or fails, so a listed package that is installed and named without a
version is upgraded when a higher version is offered.

#### Scenario: Best true upgrades an installed unversioned package

- **WHEN** `best=true` and `packages` names, without a version, an installed package of which the enabled repositories
  offer a higher version that can be installed
- **THEN** the feature succeeds and the package is upgraded to that version

### Requirement: Best false allows a lower version

When the feature sets DNF's `best` setting to `false`, as it SHALL for `best=false`, `dnf` MAY fall back to a lower
version of a listed package, and a listed package that is installed and named without a version stays as installed
unless another package of the transaction requires a higher version of it.

#### Scenario: Best false keeps an installed unversioned package

- **WHEN** `best=false` and `packages` names, without a version, an installed package of which the enabled repositories
  offer a higher version, and nothing else to install requires that higher version
- **THEN** the feature succeeds and the package stays at its installed version

### Requirement: Enabled repositories mean the selected set

Wherever this specification speaks of the enabled repositories, it means the set that "Repository selection is scoped to
installation" defines, which SHALL be the repositories enabled for an invocation: the refresh policy, the network
timeout, the parallel-download bound, and the signature requirement apply to a temporarily enabled repository as to any
other, and a repository left out is neither loaded nor required to hold cached metadata.

#### Scenario: Left-out repository needs no cached metadata

- **WHEN** `refreshPolicy=never`, an enabled repository has no usable cached metadata, `disableRepositories` names it,
  and every other requirement of the cache-only policy is met
- **THEN** the feature installs the listed packages from the remaining repositories

### Requirement: Unknown repository identifiers fail before installation

Both options name only repositories the image already configures. A listed identifier that equals, in the same letter
case, no identifier of a repository the image configures SHALL fail the feature with status 1 and a message naming the
option and the identifier, before `dnf` loads repository metadata or changes a package, alike on every supported `dnf`
generation.

#### Scenario: Unconfigured identifier fails

- **WHEN** either list names an identifier of no repository the image configures, with a non-empty package list
- **THEN** the feature exits with status 1, names the option and the identifier, loads no repository metadata, and
  installs none of the listed packages

### Requirement: Repository identifiers are checked locally

The feature SHALL make the check of "Unknown repository identifiers fail before installation" itself, from `dnf`'s list
of configured repositories and without network access, and only when the package list is not empty; when that list
cannot be read, the feature SHALL fail with status 1 before installing. An identifier whose repository is already in the
requested state SHALL be accepted and change nothing.

#### Scenario: Configured repository list is unreadable

- **WHEN** a repository list is not empty, the package list is not empty, and `dnf` fails to list the configured
  repositories
- **THEN** the feature exits with status 1 and installs none of the listed packages

### Requirement: Repository selection changes no repository file

The selection SHALL apply to the feature's install call only: the feature SHALL NOT create, edit, or remove a repository
file, SHALL NOT select an exclusive repository set, expand a pattern, or pass a repository location, and the image's
enabled set SHALL be the same after the feature as before it. The cleanup the `cleanup` option selects SHALL cover the
cache of a temporarily enabled repository like that of any other.

#### Scenario: Enabled repository stays disabled in the image

- **WHEN** `enableRepositories` names a repository the image configures and leaves disabled, and `packages` names a
  package only that repository offers
- **THEN** afterwards the repository is still disabled in the image and its repository file is unchanged

### Requirement: Omitted repositories have explicit resolution risks

A repository left out SHALL stay enabled in the image, as "Repository selection changes no repository file" requires.
Leaving a repository out is the developer's choice and is not checked: when it carries a listed package or a dependency
the installation fails as unresolvable, and when it carries the image's updates `dnf` selects the older versions the
remaining repositories offer. The feature accepts this because the value is explicit in the configuration.

#### Scenario: Left-out repository carries a listed package

- **WHEN** `disableRepositories` names a repository the image enables, and `packages` names a package only that
  repository offers
- **THEN** the feature exits with a non-zero status, installs none of the listed packages, and afterwards the repository
  is still enabled in the image

### Requirement: Per-mirror download limit is kept

`parallelDownloads` is an upper bound only: the feature SHALL NOT change the image's limit of downloads per mirror,
which MAY keep the number of simultaneous downloads from one mirror below the value.

#### Scenario: Per-mirror limit lowers concurrency

- **WHEN** `parallelDownloads` is higher than the image's limit of downloads per mirror and every package comes from one
  mirror
- **THEN** the feature succeeds, and the number of simultaneous downloads stays within the image's per-mirror limit

### Requirement: Proxy, variable, retry, and lock behavior comes from the image

Because the feature passes `dnf` none of these settings, proxy settings, repository variables, retry behavior, and lock
waiting come from the image's configuration and the build environment, unchanged by the feature, which SHALL NOT set a
proxy or a repository variable.

#### Scenario: Image proxy reaches dnf

- **WHEN** the image's configuration or the build environment sets a proxy or a repository variable
- **THEN** `dnf` receives it as it would outside the feature, and the feature adds, changes, and removes none

### Requirement: Option allowErasing

The feature SHALL accept the option `allowErasing` as declared here.

| Field   | Value     |
| ------- | --------- |
| Type    | `boolean` |
| Default | `false`   |

#### Scenario: Omitted allowErasing

- **WHEN** `allowErasing` is omitted
- **THEN** the feature uses `false` as specified by the requirements below
