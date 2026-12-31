<div align="center">
  <img src="docs/icon.png" width="112" height="112" alt="Berth 泊斯终端图标" />
  <h1>泊斯终端 · Berth</h1>
  <p><strong>专为 macOS 26+ 打造的纯 Swift 原生 SSH 连接与服务器工作台</strong></p>
  <p>
    <a href="README_EN.md">English</a> ·
    <a href="#核心亮点">核心亮点</a> ·
    <a href="#快捷键一览">快捷键</a> ·
    <a href="#安装与构建">安装与构建</a> ·
    <a href="docs/ARCHITECTURE.md">架构设计</a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/macOS-26%2B%20Apple%20Silicon-0A84FF?style=flat-square" alt="macOS 26+" />
    <img src="https://img.shields.io/badge/Swift-6.2%20Pure%20Native-F05138?style=flat-square" alt="Swift 6" />
    <img src="https://img.shields.io/badge/License-MIT-30D158?style=flat-square" alt="MIT License" />
  </p>
</div>

---

**Berth（泊斯终端）** 是一款遵循 macOS Liquid Glass 设计语言、零 Electron 臃肿、零强制云订阅的开源远程连接与终端工具。吸收 Termius 的组织力、Royal TSX 的凭据继承、Core Shell 的系统原生感与 `tty7` 的 Agent/CLI 理念，为苹果生态开发者提供极致顺手的 SSH / SFTP / 端口转发 / 命令行体验。

<div align="center">
  <img src="docs/dashboard.png" alt="Berth 泊斯终端控制台总览" width="900" />
  <br /><br />
  <img src="docs/screenshot-dark.png" alt="Berth 深色模式 Tokyo Night 终端与片段抽屉" width="445" />
  <img src="docs/screenshot.png" alt="Berth 浅色模式自适应 Catppuccin Latte 终端" width="445" />
</div>

## 为什么选择 Berth？

| 维度 | 传统跨平台客户端 | **泊斯终端 · Berth** |
| :--- | :--- | :--- |
| **技术栈与内存** | Electron / WebView 套壳，多标签占用数百 MB 内存 | **100% 纯 Swift 原生**（SwiftUI + AppKit + SwiftTerm + Citadel） |
| **系统融合** | 跨平台自绘皮肤 | 遵循 **Liquid Glass**、标准 Settings 窗口、macOS 钥匙串 |
| **命令补全** | 无，或需要在服务器装侵入式脚本 | **4 层零侵入本地智能补全**（历史 + 运维 Spec + 片段 + SFTP 远端路径） |
| **配置与安全** | 云端账号锁死或明文存盘 | **SQLite WAL + macOS Keychain**，密码/私钥绝不落明文库 |
| **生产安全** | 靠肉眼小心区分窗口 | **环境色标 + 生产高危命令二次确认拦截** |

## 核心亮点

- **原生 SSH 与多跳跳板机**：基于 `SwiftNIO SSH` + `Citadel` 原生实现，支持密码、OpenSSH Ed25519 / RSA 私钥、macOS Keychain 托管、`~/.ssh/config` 一键导入与多级 Jump Host 串联。
- **分组凭据继承**：在主机分组中设置默认用户名、端口、认证方式或跳板机，子主机自动继承，也可按需单独覆盖。
- **4 层零侵入自动补全**：
  1. **主机历史记忆**：按当前主机与执行频次加权排序，自动过滤敏感参数。
  2. **内置运维 Spec 库**：离线提供 `docker`、`kubectl`、`systemctl`、`journalctl`、`git`、`nginx`、`tmux`、`ss`、`rsync`、`tar` 等子命令与中文提示。
  3. **Snippets 快捷片段**：输入 `/` 触发，支持 `{{service}}` 等变量占位符弹窗填值。
  4. **SFTP 远端路径联想**：输入 `cd /etc/ng...` 时复用当前 SSH 连接后台拉取真实目录建议。
  - 进入 `vim`/`htop`/全屏 TUI 时**自动静默**，默认按 `→` 采纳而不劫持原生 `Tab`。
- **同会话 SFTP 与动态端口转发**：右侧抽屉一键展开，免二次登录即可浏览/上传/下载/在线预览远端文件；支持 `-L` 端口转发与远端监听端口探测一键映射。
- **标签多分屏 & 广播输入**：`⌘D` / `⌘⇧D` 自由分屏，一键开启广播同步敲命令，顶部醒目警示横幅防止误操作。
- **Coding Agent 状态感知 & `berth` CLI**：自动识别窗格内运行的 Claude Code / Codex / Gemini CLI 状态；附带 `berth` 命令行工具，方便脚本与 AI 协同。
- **持久会话与生产防呆**：支持按主机开启 `tmux` 自动接管（断网重连不丢现场）；生产环境执行 `rm -rf /`、`mkfs`、`reboot` 等高危指令前弹窗拦截确认。
- **Sparkle 2 原生自动更新**：支持菜单栏「检查更新…」及设置面板「自动检查更新 / 自动下载更新」开关，更新包走 `dl.woodui.com/berth/` + EdDSA + 公证双重校验。

## 快捷键一览

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘N` | 打开快速直连（Quick Connect）浮窗 |
| `⌘T` | 新建本地终端标签页 |
| `⌘K` | 打开全局命令面板（秒连主机 / 切标签 / 运行片段） |
| `⌘D` / `⌘⇧D` | 左右分屏 / 上下分屏 |
| `⌘⇧B` | 开关当前标签页的多屏广播输入 |
| `⌘I` | 展开或收起右侧抽屉（SFTP / 端口转发 / 片段 / 概览） |
| `⌘B` | 展开或收起左侧主机边栏 |
| `→` / `↑↓` / `Esc` | 采纳行内补全 / 切换候选 / 关闭补全浮层 |

## 安装与构建

### 1. 直接下载（推荐）

前往官网下载经 Apple 公证的 Apple Silicon（`arm64`）ULMO DMG 安装包：

- 官网与下载：`https://woodui.com/berth/`
- 直链目录：`https://dl.woodui.com/berth/`

或使用 Homebrew Cask（配置 tap 后）：

```bash
brew install --cask woodti/tap/berth
```

### 2. 从源码构建

环境要求：macOS 26+、Apple Silicon（arm64）、Swift 6.2+。

```bash
git clone https://github.com/woodti/berth.git
cd berth
swift test
./scripts/build-app.sh
open dist/Berth.app
```

打包带公证的 ULMO DMG（仅限维护者发布）：

```bash
VERSION=0.1.0 NOTARIZE=1 NOTARY_PROFILE=<profile> ./scripts/build-dmg.sh
VERSION=0.1.0 ./scripts/publish-update.sh
```

## 命令行工具 `berth`

```bash
berth ls              # 列出已保存主机
berth ls --json       # 输出 JSON 供脚本或 AI 调用
berth import-ssh      # 从 ~/.ssh/config 导入主机
berth snippets        # 列出快捷命令片段
berth complete "doc"  # 测试 4 层补全候选
berth export          # 导出脱敏后的工作区 JSON（不含密钥与密码）
berth doctor          # 检查本地数据库与配置状态
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。欢迎提交 Issue 与 Pull Request！
