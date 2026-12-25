<h1 align="center">devcontainer-features</h1>

<p align="center">
  hoshiori-dev 维护的一组 <a href="https://containers.dev/implementors/features/">Dev Container Features</a>。<br>
  每个 feature 单独发布到 GitHub Container Registry，各自按 SemVer 管理版本。
</p>

<p align="center">
  <a href="README.md">English</a> · <b>简体中文</b>
</p>

<p align="center">
  <a href="https://github.com/hoshiori-dev/devcontainer-features/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/hoshiori-dev/devcontainer-features/actions/workflows/ci.yml/badge.svg?branch=main"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/github/license/hoshiori-dev/devcontainer-features"></a>
</p>

<p align="center">
  <a href="#使用">使用</a> · <a href="#features">Features</a> · <a href="#原则与审计">原则</a> ·
  <a href="#自己检查已发布的版本">审计</a> · <a href="#参与贡献">参与贡献</a>
</p>

> 本文是 [README.md](README.md) 的中文翻译。两者不一致时，以英文版为准。

## 使用

在 `devcontainer.json` 里用 feature 的 id 和主版本号引用它：

```jsonc
{
  "image": "mcr.microsoft.com/devcontainers/base:ubuntu24.04",
  "features": {
    "ghcr.io/hoshiori-dev/devcontainer-features/deno:1": {},
    "ghcr.io/hoshiori-dev/devcontainer-features/uv:1": {}
  }
}
```

引用地址的格式都是 `ghcr.io/hoshiori-dev/devcontainer-features/<feature-id>:<major>`。

> [!NOTE]
> 这个集合还没有收录进 [containers.dev 索引](https://containers.dev/features)，所以编辑器的 feature
> 选择器里找不到它们。引用地址需要手动输入。

`:1` 这样的主版本标签会跟随新的次版本和补丁版本，下次重建容器时就会用上。每个 feature 的选项和限制写在它自己的 README
里。

## Features

<!-- features:start -->

| Feature                                                              | 说明                                                                                                                                                                                                                               |
| -------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [act](src/act/README.md)                                             | 从经过校验和验证的 GitHub 发布包安装 act，用于在本地运行 GitHub Actions 工作流；它需要的 Docker Engine 不由本 feature 安装。                                                                                                       |
| [antigravity](src/antigravity/README.md)                             | 安装 Google Antigravity CLI（agy），并在项目卷中保留其私有登录、配置和对话状态。                                                                                                                                                   |
| [apk-packages](src/apk-packages/README.md)                           | 用 apk 从 Alpine Linux 镜像已配置的软件源安装一组系统软件包。                                                                                                                                                                      |
| [apptainer](src/apptainer/README.md)                                 | 以非特权、非 setuid 的形式安装 Apptainer：Fedora 用自带软件源，RHEL 衍生版用 EPEL，Ubuntu 用项目的 PPA，Debian 用 GitHub 发布包；并声明非特权用户运行它所需的容器安全选项。                                                        |
| [apt-packages](src/apt-packages/README.md)                           | 用 apt-get 从 Debian 或 Ubuntu 镜像已配置的软件源安装一组系统软件包。                                                                                                                                                              |
| [betterleaks](src/betterleaks/README.md)                             | 从经过校验和验证的 GitHub 发布包安装 Betterleaks 密钥扫描器，不写入任何扫描配置。                                                                                                                                                  |
| [blender](src/blender/README.md)                                     | 从 download.blender.org 安装 Blender 官方发布版本，并用其校验和文件验证，用于无界面脚本、渲染和扩展开发。                                                                                                                          |
| [claude-code](src/claude-code/README.md)                             | 安装 Claude Code CLI，并将应用状态保存在项目专属卷中。                                                                                                                                                                             |
| [cloud-hypervisor](src/cloud-hypervisor/README.md)                   | 从 GitHub Releases 安装 Cloud Hypervisor 和 ch-remote（可选安装 EDK2 UEFI 固件），并在容器启动时无需特权即可将远程用户的用户组与 /dev/kvm 对齐。                                                                                   |
| [codex](src/codex/README.md)                                         | 安装 Codex CLI，并通过私有项目卷保留其主目录中的凭证、配置、技能和会话。                                                                                                                                                           |
| [colab-cli](src/colab-cli/README.md)                                 | 用 uv 和隔离的 Python 3.12 为远程用户安装 Google Colab CLI。                                                                                                                                                                       |
| [deno](src/deno/README.md)                                           | 安装 Deno CLI 并按官方发布的校验和验证；用 deno install --global 安装的工具放在共用的 PATH 位置。                                                                                                                                  |
| [dnf-packages](src/dnf-packages/README.md)                           | 从镜像已配置的软件源安装列出的系统软件包。                                                                                                                                                                                         |
| [firecracker](src/firecracker/README.md)                             | 从经过校验和验证的 GitHub 发布包安装 Firecracker 和 jailer（可选安装随附的辅助工具），安装最少的网络前置工具，并在特权 dev container 中准备 KVM 访问和持久化的虚拟机存储。                                                         |
| [firewall](src/firewall/README.md)                                   | 把容器的出站和转发流量限制在由预设、域名和 CIDR 组成的允许列表内（或拦截拒绝列表中的目标），每次启动时通过 nftables 和 dnsmasq 应用这些规则。它是护栏，不是安全边界。                                                              |
| [freecad](src/freecad/README.md)                                     | 从 FreeCAD 的 GitHub 发布页安装官方发布版本，在解包前完成验证，以便在没有 FUSE 的容器中运行；提供用于脚本的 freecadcmd，并安装图形界面所需的库。                                                                                   |
| [gcloud-cli](src/gcloud-cli/README.md)                               | 从 Google 签名的 APT/DNF 软件源安装 Google Cloud CLI（gcloud、bq、gsutil 及可选组件），在其他 Linux 发行版上回退至官方归档，并在项目卷中保留私有的 ~/.config/gcloud 状态。                                                         |
| [gitleaks](src/gitleaks/README.md)                                   | 从经过校验和验证的 GitHub 发布包安装 Gitleaks 密钥扫描器，用于与仍在运行它的流水线保持一致；新项目应优先使用 betterleaks feature。                                                                                                 |
| [glab](src/glab/README.md)                                           | 从经过校验和验证的 GitLab 发布包安装 GitLab CLI（glab），不配置任何认证。                                                                                                                                                          |
| [godot](src/godot/README.md)                                         | 从经过验证的官方发布包安装 Godot 编辑器的标准版，用于 headless 场景。                                                                                                                                                              |
| [godot-dotnet](src/godot-dotnet/README.md)                           | 从经过验证的官方发布包安装 Godot 编辑器的 .NET 版，并附带 LTS 版 .NET SDK，用于 headless 的 C# 开发。                                                                                                                              |
| [hf-cli](src/hf-cli/README.md)                                       | 用官方独立安装器为远程用户安装 Hugging Face CLI，可选安装上游的 hf-cli agent skill。                                                                                                                                               |
| [hf-mount](src/hf-mount/README.md)                                   | 从上游发布的二进制文件安装 hf-mount 守护进程及其 NFS 和 FUSE 后端，用来把 Hugging Face Buckets 和仓库挂载为本地文件系统。                                                                                                          |
| [incus](src/incus/README.md)                                         | 从 Zabbly 软件源安装 Incus，每次容器启动时在特权 dev container 内启动其守护进程，让 remote user 在容器内启动并管理系统容器（可选虚拟机）；实例和镜像保存在命名卷中。                                                               |
| [just](src/just/README.md)                                           | 从经过校验和验证的 GitHub 发布包安装 just 命令运行器，附带手册页和可选的 shell 补全脚本。                                                                                                                                          |
| [k3d](src/k3d/README.md)                                             | 安装经过校验和验证的 k3d CLI、shell 补全脚本和 k3d-reset，并在可用 Docker 环境时管理带有独立 kubeconfig 的干净本地 k3s Kubernetes 集群。                                                                                           |
| [latex](src/latex/README.md)                                         | 安装用户可管理的 TinyTeX LaTeX 环境，支持学术宏包、中日文排版、格式化、语法检查和代码高亮。                                                                                                                                        |
| [lean](src/lean/README.md)                                           | 安装 Lean 版本管理器 elan 及 lean 和 lake 命令，把 Lean 工具链以及 Lake 和 Mathlib 的缓存保存在重建后仍保留的卷中，可选在镜像中预装工具链。                                                                                        |
| [lefthook](src/lefthook/README.md)                                   | 安装经过校验和验证的 Lefthook Git hooks 管理器 CLI 及 shell 补全，确保 git 可用，并可选在容器创建时准备仓库 Git hooks（不创建空白配置，不覆盖 core.hooksPath）。                                                                   |
| [libvirt-in-docker](src/libvirt-in-docker/README.md)                 | 安装发行版的 libvirt 守护进程、QEMU、UEFI 固件、virsh 和 virt-install，每次容器启动时在特权 dev container 内启动守护进程，让 remote user 在容器内运行虚拟机，宿主机提供 KVM 时使用 KVM；虚拟机定义和磁盘保存在两个命名卷中。       |
| [libvirt-outside-of-docker](src/libvirt-outside-of-docker/README.md) | 安装 libvirt 客户端工具（virsh、virt-install），让 dev container 通过你自己添加的宿主机 /run/libvirt 挂载来管理宿主机 libvirt 守护进程的虚拟机：默认连接为 qemu:///system，每次启动时为 remote user 授予访问所挂载 socket 的权限。 |
| [lxc-distrobuilder](src/lxc-distrobuilder/README.md)                 | 从上游经签名验证的发布源码构建 distrobuilder（Incus 和 LXC 的镜像构建工具），连同它运行所需的工具一并安装；容器持有该工具构建容器镜像所需的 SYS_ADMIN 能力。                                                                       |
| [mise](src/mise/README.md)                                           | 从经 OpenPGP 签名验证的上游发布安装 mise（mise-en-place）开发工具、环境与任务管理器，配置持久化的 per-dev-container 卷并将 shims 加入 PATH。                                                                                       |
| [nvidia-container-toolkit](src/nvidia-container-toolkit/README.md)   | 从 NVIDIA 签名的软件源安装 NVIDIA Container Toolkit，并把 nvidia 运行时注册到 dev container 内的 Docker 守护进程。                                                                                                                 |
| [opencode](src/opencode/README.md)                                   | 安装原生 OpenCode v2 CLI，并把它的配置、凭据和会话保存在私有的项目卷中。                                                                                                                                                           |
| [openspec](src/openspec/README.md)                                   | 从 npm registry 安装 OpenSpec CLI（openspec），验证每个包的完整性哈希和 registry 签名；所需的 Node.js 运行时作为依赖一并带入。                                                                                                     |
| [opentofu](src/opentofu/README.md)                                   | 从经过签名验证的 GitHub 发布包安装 OpenTofu 的 tofu 命令（用于规划和应用基础设施即代码配置），并配置 OpenTofu VS Code 扩展。                                                                                                       |
| [packer](src/packer/README.md)                                       | 从经过签名验证的发布包安装 HashiCorp Packer 的 packer 命令（用于根据模板构建机器镜像）。                                                                                                                                           |
| [pacman-packages](src/pacman-packages/README.md)                     | 用 pacman 从 Arch Linux 镜像已配置的软件源安装一组系统软件包，安装时会做一次完整的系统升级。                                                                                                                                       |
| [pi](src/pi/README.md)                                               | 安装原生 Pi coding agent CLI，并把它的配置、凭据和会话保存在私有的项目卷中。                                                                                                                                                       |
| [quarto](src/quarto/README.md)                                       | 从经过校验和验证的官方发布包安装 Quarto CLI，并配置 Quarto VS Code 扩展。                                                                                                                                                          |
| [rclone](src/rclone/README.md)                                       | 从经过签名验证的官方发布包安装 rclone（在各种云存储之间复制、同步、提供和挂载文件），附带 bash、zsh 和 fish 补全；可选安装 rclone mount 所需的 FUSE 辅助程序。                                                                     |
| [slurm](src/slurm/README.md)                                         | 安装发行版的 Slurm 和 MUNGE，每次容器启动时在 dev container 内运行一个真实的单节点 Slurm 集群，或只作为外部集群的客户端；配置目录保存在命名卷中。                                                                                  |
| [typst](src/typst/README.md)                                         | 安装 Typst CLI 及可选的 Tinymist CLI（LSP、预览服务器、语法检查及内置 typstyle 格式化器）、Noto CJK 系统字体、离线 shell 补全脚本，并配置 Tinymist VS Code 扩展。                                                                  |
| [uv](src/uv/README.md)                                               | 安装 Astral 的 uv 和 uvx，可选安装 Python 命令行工具；uv 的 Python 解释器和缓存保存在重建后仍然保留的卷上。                                                                                                                        |
| [zypper-packages](src/zypper-packages/README.md)                     | 从镜像已启用的软件源安装列出的系统软件包。                                                                                                                                                                                         |

<!-- features:end -->

## 原则与审计

feature 的安装脚本在构建镜像时以 root 身份运行，所以它做了什么，不该只能听我们的一面之词。我们按四条原则开发：

- **只用官方来源。** feature 只从上游自己控制的主机、上游用来发布的平台或官方 registry
  下载，不额外引入第三方镜像站或重新打包的版本。系统软件包来自你的镜像已经配置好的软件源。feature 自己请求的每个 URL
  都写在它的规格 `openspec/specs/<feature-id>/spec.md` 里。
- **上游提供校验手段时一定校验。** 上游发布了校验和或签名，feature 就会取回并用它核对下载内容，核对不了就失败。没有哪个
  feature 会关闭证书或签名检查。
- **脚本写出来是给人读的。** 每个 `install.sh` 在开头列出它要下载的 URL
  和它信任的签名密钥，写法面向会在使用前审查它的人。
- **选项不隐藏行为。** 我们设计选项时遵循一点：如果某个配置会让 feature 执行不寻常的操作或访问不寻常的地址，它在你审阅的
  `devcontainer.json` 里看起来也应该不寻常。

脚本之外：每个改动都要经过 pull request，对某个 feature 的改动会在它支持的每个镜像上测试，包括连续安装两次。GitHub
Actions 按 commit SHA 固定。版本只由 `main` 上的 [Release workflow](.github/workflows/release.yml)
发布，发布后它会给对应的 commit 打上 `<feature-id>/v<version>` 标签。

### 自己检查已发布的版本

你可以把 registry 上实际提供的内容和发布标签对应的源码做比较，一共四步：

1. 取回发布标签 `<feature-id>/v<version>` 处的源码。
2. 直接从 registry 取回已发布的制品。
3. 比较两者，它们应该完全一致。
4. 固定你检查过的 digest，这样重建时不会换成别的内容。

下面的命令做的就是这四步。请在 Linux 或任意 dev container 里运行，需要 `bash`、`git`、`curl` 和 `tar`，以及任何 Linux
镜像都自带的工具（coreutils、`sed`、`grep`、`diff`）。

<details>
<summary>显示命令</summary>

```bash
(
    set -euo pipefail
    REPO=hoshiori-dev/devcontainer-features
    ID=deno
    VERSION=1.0.1

    # 一个空目录，这样上次运行留下的文件不会被当成结果。
    WORK=$(mktemp -d)
    cd "$WORK"

    # 1. 构建这个版本所用的源码：发布标签处的代码。
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$ID/v$VERSION" \
        "https://github.com/$REPO.git" source

    # 2. 已发布的制品，直接从 registry 取。
    TOKEN=$(curl -fsSL "https://ghcr.io/token?scope=repository:$REPO/$ID:pull" |
        sed -nE 's/.*"token":"([^"]+)".*/\1/p')
    curl -fsSL -H "Authorization: Bearer $TOKEN" \
        -H "Accept: application/vnd.oci.image.manifest.v1+json" \
        "https://ghcr.io/v2/$REPO/$ID/manifests/$VERSION" -o manifest.json
    # feature 的 manifest 里有两个 blob：一个空的 config，以及唯一的一层，也就是 feature 本身。
    DIGESTS=$(grep -oE 'sha256:[0-9a-f]{64}' manifest.json)
    [ "$(echo "$DIGESTS" | wc -l)" -eq 2 ] || { echo "unexpected manifest: stop here" >&2; exit 1; }
    LAYER=$(echo "$DIGESTS" | tail -n 1)
    curl -fsSL -H "Authorization: Bearer $TOKEN" \
        "https://ghcr.io/v2/$REPO/$ID/blobs/$LAYER" -o feature.tar
    echo "${LAYER#sha256:}  feature.tar" | sha256sum --check

    # 3. 比较。有任何差异都会打印出来，并在这里停下。
    mkdir published && tar -xf feature.tar -C published
    diff -r "source/src/$ID" published
    echo "identical to $ID/v$VERSION; read the source in $WORK/source/src/$ID"

    # 4. 用来固定版本的引用地址，这样重建时不会换成别的内容。
    DIGEST=$(sha256sum manifest.json | cut -d' ' -f1)
    echo "ghcr.io/$REPO/$ID@sha256:$DIGEST"
)
```

</details>

这些命令会在第一个失败的步骤停下，只有比较通过后才打印引用地址。信任它之前，先到命令打印出的目录里读一遍
`install.sh`，旁边如果有 `scripts/`
也一起读：你的构建运行的就是这些，容器启动时运行的也是它留下的这些。想用你读过的那个确切版本，就在 `devcontainer.json`
里用第 4 步得到的引用地址替换 `:1` 标签。之后要升级版本，把这套检查再做一遍。

较新的版本还带有一份经过签名的来源证明（provenance attestation）：它证明这个制品是由本仓库的 Release workflow 从 `main`
上的某个 commit 发布的。验证它是单独的一步，因为它需要 [GitHub CLI](https://cli.github.com/)（`gh`），并且要先用
`gh auth login` 登录或在 `GH_TOKEN` 里提供 token，而上面的比较两样都不需要：

```bash
(
    set -euo pipefail
    REPO=hoshiori-dev/devcontainer-features
    ID=deno
    # 在 Release workflow 开始生成来源证明之前发布的版本，没有可供查找的来源证明；
    # deno 1.0.1 就是这样的版本，对它运行这条命令会以 "HTTP 404" 结束。
    VERSION=1.0.1

    # 发布标签指向的 commit。来源证明里记录的必须是同一个。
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
> **这些还不能保证什么**
>
> - 只有 Release workflow 开始生成来源证明之后发布的版本才带有来源证明。对更早的版本，这条命令找不到任何证明；在该
>   feature 发布下一个版本之前，上面的比较是唯一可用的检查。
> - 来源证明说明的是某个 digest 从哪里来，而不是它是哪个版本。能写入 package 的人可以把版本标签指向本仓库发布过的其他
>   内容。上面的 `--source-digest` 把范围缩小到从发布标签对应的 commit 发布的内容，但那仍可能是同一次运行里发布的另一个
>   feature；上面的比较能把它们区分开，固定你检查过的 digest 之后它就不会再变。
> - 这两项检查都不能说明内容是无害的。信任之前请先读源码。
> - 上游没有发布校验和或签名时，下载只依赖 TLS。feature 的规格会逐项写明这样的下载。
> - feature 安装的是你指定的上游版本。如果上游自己发布了有问题的版本，feature 会照样安装。

## 参与贡献

| 你是         | 从这里开始                         |
| ------------ | ---------------------------------- |
| 人类贡献者   | [CONTRIBUTING.md](CONTRIBUTING.md) |
| 要报告漏洞   | [SECURITY.md](SECURITY.md)         |
| Coding agent | [AGENTS.md](AGENTS.md)             |

Coding agent：如果你还没有读过
[AGENTS.md](AGENTS.md)，在这个仓库里做任何事之前先读它。它是你的入口，会把你带到当前任务对应的规则。

## 许可证

[Apache License 2.0](LICENSE)
