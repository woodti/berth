# Berth（泊斯终端）架构说明

## 1. 分层设计

```text
Berth (SwiftUI + AppKit Liquid Glass UI)
  ├── SwiftTerm (终端仿真与渲染，隔离输出流不触发全局重绘)
  └── Sparkle 2 (应用内更新，非沙盒模式裁剪 XPCServices 与 x86_64)
        │
        ▼
BerthCore (纯 Swift 6，零 UI 依赖，完整单元测试)
  ├── Storage: libsqlite3 (WAL 模式 + 事务原子提交 + schemaVersion + metadata)
  ├── Security: macOS Keychain (密码/私钥/口令) + DangerCommandGuard
  ├── Config: ~/.ssh/config 解析 + Quick Connect 解析 + 分组继承
  ├── SSH: Citadel (SwiftNIO SSH) + Multi-Hop Jump + SFTP + DirectTCPIP 转发 + Probe
  ├── Completion: 4 层融合补全引擎 (History + Spec + Snippet + SFTP Path)
  └── AI: BerthActionEngine (结构化可撤销工作区操作，CLI/GUI 共用)
        ▲
        │
BerthCLI (`berth` 命令行工具)
```

## 2. 数据与隐私安全边界

1. **SQLite (`~/Library/Application Support/Berth/berth.sqlite`)**：开启 `WAL` 与 `foreign_keys = ON`，保存主机元数据、分组、Snippets、端口转发规则、去敏历史命令与审计日志。
2. **macOS Keychain (`com.woodui.berth.*`)**：独占存储密码、私钥原文与私钥 Passphrase；SQLite 中仅记录 `credentialID` / `hostID` 引用，导出工作区 JSON 时天然零秘密泄露。
3. **生产防呆**：标记为 `production` 的主机在普通 Shell 输入态触发 `rm -rf /`、`mkfs`、`dd of=/dev/`、`shutdown`、`reboot` 等模式时弹出二次确认框。

## 3. 打包与发布（ULMO + Sparkle 2 + Cloudflare R2）

- `scripts/build-app.sh`：编译 `arm64` Release，移除 `Sparkle.framework` 内非沙盒不需要的 `XPCServices` / `Headers` / `PrivateHeaders` / `Modules`，用 `lipo -thin arm64` 瘦身，Inside-out 顺序完成 Hardened Runtime 签名。
- `scripts/build-dmg.sh`：先公证并 staple `.app`，再用 `hdiutil create -format ULMO` 打包 DMG，对 DMG 签名后再次公证并 staple。
- `scripts/publish-update.sh`：用 Sparkle `sign_update` 对 DMG 生成 EdDSA 签名，通过 `cf r2 objects put` 上传至 `woodui-downloads` 桶的 `berth/` 前缀（对应 `https://dl.woodui.com/berth/`），回拉比对 SHA-256，最后输出 `appcast.xml`。
