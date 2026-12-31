<div align="center">
  <img src="docs/icon.png" width="112" height="112" alt="Berth Icon" />
  <h1>Berth · 泊斯终端</h1>
  <p><strong>A pure Swift, Liquid Glass SSH client & server workbench for macOS 26+</strong></p>
  <p><a href="README.md">简体中文</a> · <a href="docs/ARCHITECTURE.md">Architecture</a></p>
</div>

---

**Berth** is an open-source, native macOS SSH manager built with Swift 6, SwiftUI, AppKit, [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), and [Citadel](https://github.com/orlandos-nl/Citadel) (`swift-nio-ssh`). No Electron, no mandatory cloud lock-in, local-first by design.

<div align="center">
  <img src="docs/dashboard.png" alt="Berth Hosts Dashboard" width="900" />
  <br /><br />
  <img src="docs/screenshot-dark.png" alt="Berth Dark Mode Tokyo Night" width="445" />
  <img src="docs/screenshot.png" alt="Berth Light Mode Adaptive Catppuccin Latte" width="445" />
</div>

## Features

- **Native SSH & Multi-Hop Jump Hosts**: Built on `SwiftNIO SSH` + `Citadel` with macOS Keychain credential storage, `~/.ssh/config` import, and group-level credential/jump inheritance.
- **4-Layer Non-Intrusive Autocomplete**: Combines per-host command history, built-in DevOps command specs (`docker`, `kubectl`, `systemctl`, `git`, etc.), variable Snippets (`{{var}}`), and live SFTP remote path completion — automatically muted in full-screen TUI apps (`vim`, `htop`).
- **Integrated SFTP & Port Forwarding**: Slide-in SFTP browser (upload, download, inline text preview) and local port forwarding (`-L`) with automatic listening-port discovery over the same SSH connection.
- **Splits, Broadcast & Production Safety**: Horizontal/vertical splits (`⌘D` / `⌘⇧D`), synchronized broadcast input with a warning banner, environment badges, and destructive-command interception on production hosts.
- **Agent-Aware & Scriptable CLI**: Detects active coding agents (Claude Code, Codex, Gemini CLI) in terminal panes and ships with the `berth` CLI.
- **Native Sparkle 2 Updates**: In-app updates via `dl.woodui.com/berth/` with ULMO DMG packaging and Apple notarization.

## Build from Source

Requires macOS 26+, Apple Silicon (`arm64`), and Swift 6.2+.

```bash
git clone https://github.com/woodti/berth.git
cd berth
swift test
./scripts/build-app.sh
open dist/Berth.app
```

## License

MIT License — see [LICENSE](LICENSE).
