# 更新日志

## 0.2.0

- 全新视觉与交互重塑：新增控制台启动台（Quick Connect 直连栏、统计条、主机启动卡片、新手引导与最近连接）
- 自适应终端配色引擎：默认随系统切换浅色 Catppuccin Latte 与深色 Tokyo Night，并内置 Catppuccin Mocha、Nord、One Dark Pro 等 6 套 16 色 ANSI 主题，支持工作台强制深/浅外观与标签栏实时色卡切换
- 新增 SSH 密钥库（1 秒生成 Ed25519 密钥存入 macOS 钥匙串、本机 `~/.ssh` 发现）与已知主机 TOFU 指纹防劫持校验
- 新增终端底部状态栏、终端内搜索（`⌘F`）与日志导出（`⌘⇧S`）
- 新建主机支持粘贴 `ssh` 命令自动识别与 TCP 连通性测速；新增 `berth://` URL Scheme 与 `berth open` 命令

## 0.1.0

- 泊斯终端（Berth）首个开源版本
- 纯 Swift 6 原生 macOS 26 Liquid Glass SSH 连接与工作台
- 内置 Citadel（SwiftNIO SSH）连接与 SFTP 文件浏览器、本地/远端/SOCKS5 端口转发
- 支持 `~/.ssh/config` 导入、分组凭据继承、macOS Keychain 密钥托管与 SSH Agent
- 终端内 4 层命令自动补全（主机历史 + 运维命令 Spec + Snippets + SFTP 远端路径）
- 内置 Sparkle 2 应用内更新（菜单栏「检查更新…」与设置自动检查/下载开关）
