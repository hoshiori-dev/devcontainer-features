<h1 align="center">devcontainer-features</h1>

<p align="center">
  <a href="https://containers.dev/implementors/features/">Dev Container Features</a> from hoshiori-dev.<br>
  Each one is published on its own to GitHub Container Registry and versioned with SemVer.
</p>

<p align="center">
  <b>English</b> · <a href="README.zh.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/hoshiori-dev/devcontainer-features/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/hoshiori-dev/devcontainer-features/actions/workflows/ci.yml/badge.svg?branch=main"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/github/license/hoshiori-dev/devcontainer-features"></a>
</p>

<p align="center">
  <a href="#usage">Usage</a> · <a href="#features">Features</a> · <a href="#principles-and-auditing">Principles</a> ·
  <a href="#check-a-published-version-yourself">Audit</a> · <a href="#contributing">Contributing</a>
</p>

## Usage

Add a feature to your `devcontainer.json` by its id and major version:

```jsonc
{
  "image": "mcr.microsoft.com/devcontainers/base:ubuntu24.04",
  "features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/deno:1": {},
    "ghcr.io/hoshiori-dev/devcontainer-features/uv:1": {}
  }
}
```

Every reference has the form `ghcr.io/hoshiori-dev/devcontainer-features/<feature-id>:<major>`.

> [!NOTE]
> This collection is not in the [containers.dev index](https://containers.dev/features) yet, so editors do not offer its
> features in their pickers. Type the reference by hand.

A major tag such as `:1` follows new minor and patch versions: your next rebuild picks them up. Each feature's README
lists its options and limits.

## Features

<!-- features:start -->

| Feature                                                              | Description                                                                                                                                                                                                                                                                                                                        |
| -------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [act](src/act/README.md)                                             | Installs act, which runs GitHub Actions workflows locally, from its checksum-verified GitHub release archive; needs a Docker Engine the feature does not install.                                                                                                                                                                  |
| [antigravity](src/antigravity/README.md)                             | Installs the Google Antigravity CLI (agy) and preserves its private login, configuration, and conversation state in a project volume.                                                                                                                                                                                              |
| [apk-packages](src/apk-packages/README.md)                           | Installs a list of system packages with apk from the repositories the Alpine Linux image already configures.                                                                                                                                                                                                                       |
| [apptainer](src/apptainer/README.md)                                 | Installs Apptainer in its unprivileged, non-setuid form from the distribution, EPEL, the project's PPA, or the GitHub release, with the container security options an unprivileged user needs to run it.                                                                                                                           |
| [apt-packages](src/apt-packages/README.md)                           | Installs a list of system packages with apt-get from the repositories the Debian or Ubuntu image already configures.                                                                                                                                                                                                               |
| [betterleaks](src/betterleaks/README.md)                             | Installs the Betterleaks secrets scanner from its checksum-verified GitHub release archive and writes no scan configuration.                                                                                                                                                                                                       |
| [blender](src/blender/README.md)                                     | Installs the official Blender release build from download.blender.org, verified against its checksum file, for headless scripting, rendering, and extension development.                                                                                                                                                           |
| [claude-code](src/claude-code/README.md)                             | Installs Claude Code and preserves application state in a private project volume.                                                                                                                                                                                                                                                  |
| [cloud-hypervisor](src/cloud-hypervisor/README.md)                   | Installs Cloud Hypervisor and ch-remote from GitHub Releases with optional EDK2 UEFI firmware, and aligns the remote user's group with /dev/kvm at container start without elevated privileges.                                                                                                                                    |
| [codex](src/codex/README.md)                                         | Installs the Codex CLI and preserves its home in a private project volume, including credentials, configuration, skills, and sessions.                                                                                                                                                                                             |
| [colab-cli](src/colab-cli/README.md)                                 | Installs the Google Colab CLI with uv and isolated Python 3.12 for the remote user.                                                                                                                                                                                                                                                |
| [deno](src/deno/README.md)                                           | Installs the Deno CLI, verified against its published checksums, with a shared PATH location for tools installed with deno install --global.                                                                                                                                                                                       |
| [dnf-packages](src/dnf-packages/README.md)                           | Installs listed system packages from the repositories the image already configures.                                                                                                                                                                                                                                                |
| [firecracker](src/firecracker/README.md)                             | Installs Firecracker and jailer (and optionally bundled helper tools) from checksum-verified GitHub releases, adds minimal networking prerequisites, and prepares KVM access and persistent VM storage in a privileged dev container.                                                                                              |
| [firewall](src/firewall/README.md)                                   | Restricts the container's outbound and forwarded traffic to an allowlist of presets, domains, and CIDRs (or keeps it from a denylist), applied with nftables and dnsmasq at every start. A guardrail, not a security boundary.                                                                                                     |
| [freecad](src/freecad/README.md)                                     | Installs the official FreeCAD release build from its GitHub release, verified before unpacking for containers without FUSE, with freecadcmd for scripting and the libraries the GUI needs.                                                                                                                                         |
| [gcloud-cli](src/gcloud-cli/README.md)                               | Installs the Google Cloud CLI (gcloud, bq, gsutil, and optional components) from Google's signed APT/DNF repositories with archive fallback, and preserves private ~/.config/gcloud state in a project volume.                                                                                                                     |
| [gitleaks](src/gitleaks/README.md)                                   | Installs the Gitleaks secrets scanner from its checksum-verified GitHub release archive, for parity with pipelines that still run it; new setups should prefer the betterleaks feature.                                                                                                                                            |
| [glab](src/glab/README.md)                                           | Installs the GitLab CLI (glab) from its checksum-verified GitLab release archive and configures no authentication.                                                                                                                                                                                                                 |
| [godot](src/godot/README.md)                                         | Installs the standard build of the Godot editor from verified official releases, for headless use.                                                                                                                                                                                                                                 |
| [godot-dotnet](src/godot-dotnet/README.md)                           | Installs the .NET build of the Godot editor from verified official releases, with the LTS .NET SDK, for headless C# use.                                                                                                                                                                                                           |
| [hf-cli](src/hf-cli/README.md)                                       | Installs the Hugging Face CLI with its standalone installer for the remote user, optionally with the upstream hf-cli agent skill.                                                                                                                                                                                                  |
| [hf-mount](src/hf-mount/README.md)                                   | Installs the hf-mount daemon and its NFS and FUSE backends from upstream release binaries, to mount Hugging Face Buckets and repositories as local filesystems.                                                                                                                                                                    |
| [incus](src/incus/README.md)                                         | Installs Incus from the Zabbly package repository and starts its daemon at every container start in a privileged dev container, so the remote user launches and manages system containers, and optionally virtual machines, inside the container; instances and images persist in a named volume.                                  |
| [just](src/just/README.md)                                           | Installs the just command runner from its checksum-verified GitHub release archive, with its manual page and optional shell completions.                                                                                                                                                                                           |
| [k3d](src/k3d/README.md)                                             | Installs the checksum-verified k3d CLI, shell completions, and k3d-reset, and manages a clean, isolated local k3s Kubernetes cluster with an isolated kubeconfig when Docker is available.                                                                                                                                         |
| [latex](src/latex/README.md)                                         | User-managed LaTeX environment with academic packages, Chinese and Japanese support, formatting, linting, and highlighting.                                                                                                                                                                                                        |
| [lean](src/lean/README.md)                                           | Installs elan, the Lean version manager, with the lean and lake commands, keeps Lean toolchains and the Lake and Mathlib caches on a volume that survives rebuilds, and optionally installs toolchains into the image.                                                                                                             |
| [lefthook](src/lefthook/README.md)                                   | Installs the checksum-verified Lefthook Git hooks manager CLI with shell completions, ensures git is available, and optionally prepares workspace Git hooks without creating blank configs or overriding core.hooksPath.                                                                                                           |
| [libvirt-in-docker](src/libvirt-in-docker/README.md)                 | Installs the distribution's libvirt daemon, QEMU, UEFI firmware, virsh, and virt-install, and starts the daemon at every container start in a privileged dev container, so the remote user runs virtual machines inside the container, with KVM when the host offers it; guest definitions and disks persist in two named volumes. |
| [libvirt-outside-of-docker](src/libvirt-outside-of-docker/README.md) | Installs the libvirt client tools (virsh, virt-install) and prepares the dev container to manage the virtual machines of the host's libvirt daemon through a mount of the host's /run/libvirt that you add: qemu:///system is the default connection, and at every start the remote user is given access to the mounted socket.    |
| [lxc-distrobuilder](src/lxc-distrobuilder/README.md)                 | Builds distrobuilder, the image building tool for Incus and LXC, from upstream's signature-verified release source and installs it with the tools it runs, in a container that holds the SYS_ADMIN capability the tool needs to build container images.                                                                            |
| [mise](src/mise/README.md)                                           | Installs the mise (mise-en-place) dev tool, environment, and task manager from OpenPGP-verified upstream releases with a persistent per-dev-container volume and shims on PATH.                                                                                                                                                    |
| [nvidia-container-toolkit](src/nvidia-container-toolkit/README.md)   | Installs the NVIDIA Container Toolkit from NVIDIA's signed package repository and registers the nvidia runtime with a Docker daemon in the dev container.                                                                                                                                                                          |
| [opencode](src/opencode/README.md)                                   | Installs the native OpenCode v2 CLI and keeps its configuration, credentials, and sessions in a private project volume.                                                                                                                                                                                                            |
| [openspec](src/openspec/README.md)                                   | Installs the OpenSpec CLI (openspec) from the npm registry, verifying every package's integrity hash and registry signature, on a Node.js runtime it brings in as a dependency.                                                                                                                                                    |
| [opentofu](src/opentofu/README.md)                                   | Installs OpenTofu's tofu command, which plans and applies infrastructure-as-code configurations, from its signature-verified GitHub release archive, and requests the OpenTofu VS Code extension.                                                                                                                                  |
| [packer](src/packer/README.md)                                       | Installs HashiCorp Packer's packer command, which builds machine images from templates, from its signature-verified release archive.                                                                                                                                                                                               |
| [pacman-packages](src/pacman-packages/README.md)                     | Installs a list of system packages with pacman from the repositories the Arch Linux image already configures, as part of a full system upgrade.                                                                                                                                                                                    |
| [pi](src/pi/README.md)                                               | Installs the native Pi coding agent CLI and keeps its configuration, credentials, and sessions in a private project volume.                                                                                                                                                                                                        |
| [quarto](src/quarto/README.md)                                       | Installs the Quarto CLI from verified official releases, with the Quarto VS Code extension.                                                                                                                                                                                                                                        |
| [rclone](src/rclone/README.md)                                       | Installs rclone, which copies, syncs, serves, and mounts files across cloud storage providers, from its signature-verified release archive, with bash, zsh, and fish completions; optionally installs the FUSE helper rclone mount needs.                                                                                          |
| [slurm](src/slurm/README.md)                                         | Installs the distribution's Slurm and MUNGE and runs, at every container start, a real single-node Slurm cluster inside the dev container or only the client side against an external cluster, with the configuration directory persisted in a named volume.                                                                       |
| [typst](src/typst/README.md)                                         | Installs the Typst CLI and optional Tinymist CLI (LSP, preview server, lint, and built-in typstyle formatter), Noto CJK system fonts, offline shell completions, and the Tinymist VS Code extension.                                                                                                                               |
| [uv](src/uv/README.md)                                               | Installs Astral's uv and uvx, optionally Python command-line tools, and keeps uv's Python interpreters and cache on a volume that survives rebuilds.                                                                                                                                                                               |
| [zypper-packages](src/zypper-packages/README.md)                     | Installs listed system packages from the repositories the image already enables.                                                                                                                                                                                                                                                   |

<!-- features:end -->

## Principles and auditing

A feature's install script runs as root while your image is built, so you should not have to take our word for what it
does. We work by four principles:

- **Official sources only.** A feature downloads from hosts its upstream controls, the release platform the upstream
  publishes through, or the official registry, and adds no third-party mirror or repackaged build. System packages come
  from the repositories your image already configures. Every URL a feature requests itself is named in its
  specification, `openspec/specs/<feature-id>/spec.md`.
- **Verification wherever the upstream allows it.** When the upstream publishes a checksum or a signature, the feature
  fetches it and checks the download against it, and fails if it cannot. No feature turns off certificate or signature
  checking.
- **Scripts written to be read.** Each `install.sh` names, at the top, the URLs it fetches and the signing keys it
  trusts, and is written for someone who audits it before using it.
- **Options that do not hide behavior.** We design options so that a configuration which makes a feature run or reach
  something unusual looks unusual in the `devcontainer.json` you review.

Beyond the scripts themselves: every change goes through a pull request, and a change to a feature is tested on each
image that feature supports, including installing it twice. GitHub Actions are pinned by commit SHA. A version is
published only by the [Release workflow](.github/workflows/release.yml) on `main`, which then tags the commit
`<feature-id>/v<version>`.

### Check a published version yourself

You can compare what the registry serves with the source at the release tag, in four steps:

1. Fetch the source at the release tag `<feature-id>/v<version>`.
2. Fetch the published artifact straight from the registry.
3. Compare the two. They should be identical.
4. Pin the digest you checked, so a rebuild cannot pick up anything else.

The commands below do exactly that. Run them on Linux or inside any dev container; they need `bash`, `git`, `curl`, and
`tar`, plus tools every Linux image already has (coreutils, `sed`, `grep`, `diff`).

<details>
<summary>Show the commands</summary>

```bash
(
    set -euo pipefail
    REPO=hoshiori-dev/devcontainer-features
    ID=deno
    VERSION=1.0.1

    # An empty directory, so nothing left from an earlier run can pass for a result.
    WORK=$(mktemp -d)
    cd "$WORK"

    # 1. The source this version was built from: the release tag.
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$ID/v$VERSION" \
        "https://github.com/$REPO.git" source

    # 2. The published artifact, straight from the registry.
    TOKEN=$(curl -fsSL "https://ghcr.io/token?scope=repository:$REPO/$ID:pull" |
        sed -nE 's/.*"token":"([^"]+)".*/\1/p')
    curl -fsSL -H "Authorization: Bearer $TOKEN" \
        -H "Accept: application/vnd.oci.image.manifest.v1+json" \
        "https://ghcr.io/v2/$REPO/$ID/manifests/$VERSION" -o manifest.json
    # A feature's manifest names two blobs: an empty config, then the one layer that is the feature.
    DIGESTS=$(grep -oE 'sha256:[0-9a-f]{64}' manifest.json)
    [ "$(echo "$DIGESTS" | wc -l)" -eq 2 ] || { echo "unexpected manifest: stop here" >&2; exit 1; }
    LAYER=$(echo "$DIGESTS" | tail -n 1)
    curl -fsSL -H "Authorization: Bearer $TOKEN" \
        "https://ghcr.io/v2/$REPO/$ID/blobs/$LAYER" -o feature.tar
    echo "${LAYER#sha256:}  feature.tar" | sha256sum --check

    # 3. Compare. Any difference is printed and stops here.
    mkdir published && tar -xf feature.tar -C published
    diff -r "source/src/$ID" published
    echo "identical to $ID/v$VERSION; read the source in $WORK/source/src/$ID"

    # 4. The reference to pin, so a rebuild cannot pick up anything else.
    DIGEST=$(sha256sum manifest.json | cut -d' ' -f1)
    echo "ghcr.io/$REPO/$ID@sha256:$DIGEST"
)
```

</details>

The commands stop at the first step that fails, and print the reference only after the comparison passed. Read
`install.sh`, and any `scripts/` beside it, in the directory they print before you trust it: that is what your build
runs and what it leaves to run when the container starts. Use the reference from step 4 in `devcontainer.json` in place
of the `:1` tag when you want the exact version you read. You then move to a new version by repeating the check.

Newer versions also carry a signed provenance attestation: proof that this repository's Release workflow published that
artifact from a commit on `main`. Verifying it is a separate step, because it needs the
[GitHub CLI](https://cli.github.com/) (`gh`), signed in with `gh auth login` or a token in `GH_TOKEN`, and the
comparison above needs neither:

```bash
(
    set -euo pipefail
    REPO=hoshiori-dev/devcontainer-features
    ID=deno
    # A version published before the Release workflow began attesting has no attestation to find;
    # deno 1.0.1 is one, and the command ends in "HTTP 404" for it.
    VERSION=1.0.1

    # The commit the release tag names. The attestation has to name the same one.
    COMMIT=$(git ls-remote "https://github.com/$REPO.git" "refs/tags/$ID/v$VERSION" | cut -f1)
    [ -n "$COMMIT" ] || { echo "no tag $ID/v$VERSION: stop here" >&2; exit 1; }

    gh attestation verify "oci://ghcr.io/$REPO/$ID:$VERSION" \
        --repo "$REPO" \
        --signer-workflow "$REPO/.github/workflows/release.yml" \
        --source-ref refs/heads/main \
        --source-digest "$COMMIT"
)
```

> [!IMPORTANT]
> **What this does not give you**
>
> - Only versions published since the Release workflow began attesting carry an attestation. For an earlier version the
>   command finds none, and the comparison is the only check until the feature's next version.
> - An attestation proves where a digest came from, not which version it is. Whoever can write to a package could point
>   a version tag at other content this repository released. `--source-digest` above narrows that to content released
>   from the commit of the release tag, which can still be another feature published in the same run; the comparison
>   tells those apart, and pinning the digest you checked keeps it there.
> - Neither check says the content is harmless. Read the source before you trust it.
> - Where an upstream publishes no checksum or signature, the download relies on TLS alone. The feature's specification
>   says so for each such download.
> - A feature installs the upstream version you ask for. If the upstream itself ships a bad release, the feature
>   installs it.

## Contributing

| You are                   | Start here                         |
| ------------------------- | ---------------------------------- |
| A person contributing     | [CONTRIBUTING.md](CONTRIBUTING.md) |
| Reporting a vulnerability | [SECURITY.md](SECURITY.md)         |
| A coding agent            | [AGENTS.md](AGENTS.md)             |

Coding agents: if you have not read [AGENTS.md](AGENTS.md) yet, read it before you do anything in this repository. It is
your entry point, and it routes you to the rules for the task at hand.

## License

[Apache License 2.0](LICENSE)
