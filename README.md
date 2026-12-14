# Anchor

**把外置 SSD 变成第二块内置盘。** / **Turn your external SSD into a second internal disk.**

[English](#english) · [中文](#中文)

![Anchor 面板](docs/panel-zh.png)

---

## 中文

Anchor 是一个 macOS 菜单栏应用，让外置 SSD 像内置盘一样工作：

- **固定入口** — 卷挂载到你指定的目录（默认 `~/Storage`），不再落在 `/Volumes/ExtSSD`
- **隐藏图标** — 卷不出现在桌面、访达侧边栏与推出列表
- **防误推出** — 拦截访达 ⌘E、推出按钮与第三方卸载请求
- **自动恢复** — 重新连接、唤醒或掉线后自动回到常驻位置

它不改系统安全设置、不装驱动、不合并卷，全部基于 macOS 原生机制，因此**随时可以完全还原**。

### 工作原理

| 能力 | 机制 |
|---|---|
| 固定挂载位置 | `/etc/fstab` 中一条带 `# Anchor <UUID>` 标记的规则 |
| 隐藏桌面/访达 | 挂载时加 `nobrowse` |
| 防误推出 | Disk Arbitration 的 `DARegisterDiskEjectApprovalCallback` / `UnmountApprovalCallback` |
| 写 `/etc/fstab`、特权挂载 | 一个约 110 KB 的特权后台服务 `anchord`（LaunchDaemon + XPC） |
| 开机自动挂载 | `fstab` 规则由系统在挂载时直接生效，登录项只负责启动 Anchor 本身 |

隐藏功能需要给 `anchord` 一次「完全磁盘访问权限」（macOS 27 要求修改挂载配置的进程自身持有该权限）。不授权时其余功能照常工作。

### 安装

需要 macOS 14 及以上、Apple Silicon，以及 Xcode Command Line Tools。

```bash
git clone git@github.com:str34t/Anchor.git
cd Anchor
./build.sh --install
```

- `./build.sh` — 只构建 `dist/Anchor.app`
- `./build.sh --install` — 替换 `/Applications/Anchor.app` 并重启（**不触碰已安装的 `anchord`**）
- `./build.sh --install-helper` — 显式重装后台服务（会弹管理员密码框）

首次使用时打开菜单栏图标 →「设置与安装」，选择硬盘、选择常驻目录、启用内置化。

### 使用

| 操作 | 方式 |
|---|---|
| 左键点击图标 | 打开面板：容量、状态、四项策略、事件动态 |
| 右键点击图标 | 快捷菜单：打开数据盘、允许本次弹出、立即重新挂载、切换语言、退出 |
| 面板右上角 `EN` / `中文` | 中英文切换（历史事件也会跟着重新渲染） |

「允许本次弹出」给出 120 秒的放行窗口，之后保护自动恢复。

### 完全卸载

「设置与安装」→「完全卸载并还原」。它会先解除保护并把卷还原到 `/Volumes/<卷名>` 且去掉 `nobrowse`，确认无误后才移除 `/etc/fstab` 规则、后台服务与登录项。**硬盘上的数据不会被删除。**

如果还原中途失败，面板会保留配置并给出「重试还原」，不会把系统留在半成品状态。

### 已知限制

- 只支持 APFS 与 HFS+ 的外置数据卷
- 隐藏图标依赖 `anchord` 的完全磁盘访问授权；换机器或重装 helper 后需重新授权
- 应用为 ad-hoc 签名，首次启动需在「系统设置 › 隐私与安全性」中允许运行

### 目录结构

```
Sources/Shared/Protocol.swift   XPC 协议、fstab 规则与编解码
Sources/Helper/main.swift       特权后台服务 anchord
Sources/Anchor/                 菜单栏应用（AppKit + SwiftUI 快照式视图）
Resources/                      Info.plist、应用图标、已授权的 helper 二进制
build.sh                        构建 / 签名 / 安装
```

---

## English

Anchor is a macOS menu bar app that makes an external SSD behave like a built-in drive:

- **A permanent home** — the volume mounts at a folder you choose (default `~/Storage`) instead of `/Volumes/ExtSSD`
- **Out of sight** — it disappears from the Desktop, the Finder sidebar and eject lists
- **Eject protection** — Finder ⌘E, eject buttons and third-party unmounts are vetoed
- **Self-healing** — reconnects, wake-from-sleep and dropouts are rolled back to the permanent location

It changes no security settings, installs no driver and merges no volumes. Everything is built on native macOS mechanisms, so it is **fully reversible at any time**.

### How it works

| Capability | Mechanism |
|---|---|
| Permanent mount point | One `/etc/fstab` rule tagged `# Anchor <UUID>` |
| Hiding from Desktop/Finder | `nobrowse` at mount time |
| Eject protection | Disk Arbitration `DARegisterDiskEjectApprovalCallback` / `UnmountApprovalCallback` |
| Writing `/etc/fstab`, privileged mounts | A ~110 KB privileged helper `anchord` (LaunchDaemon + XPC) |
| Mount at login | The `fstab` rule is applied by the system itself; the login item only starts Anchor |

Hiding needs one Full Disk Access grant for `anchord` — macOS 27 requires the process that rewrites mount configuration to hold it. Without the grant, everything else still works.

### Install

Requires macOS 14+, Apple Silicon and the Xcode Command Line Tools.

```bash
git clone git@github.com:str34t/Anchor.git
cd Anchor
./build.sh --install
```

- `./build.sh` — build `dist/Anchor.app` only
- `./build.sh --install` — replace `/Applications/Anchor.app` and relaunch (**never touches the installed `anchord`**)
- `./build.sh --install-helper` — explicitly reinstall the helper (prompts for an admin password)

On first launch, open the menu bar icon → *Settings & Setup*, pick a disk, pick a permanent folder, then enable internalization.

### Usage

| Action | How |
|---|---|
| Left-click the icon | Open the panel: capacity, status, four policies, activity log |
| Right-click the icon | Quick menu: open the disk, allow eject once, remount now, switch language, quit |
| `EN` / `中文` in the panel header | Switch language (event history re-renders too) |

*Allow Eject Once* opens a 120-second window; protection resumes automatically afterwards.

### Uninstall

*Settings & Setup* → *Uninstall & Restore*. It first releases protection and puts the volume back at `/Volumes/<name>` without `nobrowse`, and only removes the `/etc/fstab` rule, the helper and the login item after that is verified. **Your data is never touched.**

If a restore fails midway, the panel keeps the configuration and offers *Retry Restore* rather than leaving the system half-configured.

### Known limitations

- APFS and HFS+ external data volumes only
- Hiding depends on the `anchord` Full Disk Access grant; a new machine or a reinstalled helper needs a fresh grant
- The app is ad-hoc signed, so the first launch must be allowed in *System Settings › Privacy & Security*

### Layout

```
Sources/Shared/Protocol.swift   XPC protocol, fstab rule and coders
Sources/Helper/main.swift       privileged helper anchord
Sources/Anchor/                 menu bar app (AppKit + snapshot-driven SwiftUI views)
Resources/                      Info.plist, app icon, granted helper binary
build.sh                        build / sign / install
```
