import BerthCore
import SwiftUI

struct TerminalWorkspaceArea: View {
    @Bindable var store: WorkspaceStore
    @AppStorage(BerthPrefs.theme) private var themeRaw = TerminalThemeOption.berthAbyss.rawValue
    @AppStorage(BerthPrefs.fontSize) private var fontSize = 13.5
    @AppStorage(BerthPrefs.fontName) private var fontName = "SFMono-Regular"

    private var theme: TerminalThemeOption {
        TerminalThemeOption(rawValue: themeRaw) ?? .berthAbyss
    }

    var body: some View {
        VStack(spacing: 0) {
            if !store.tabs.isEmpty {
                tabStrip
                Divider().opacity(0.45)
            }

            if let tab = store.activeTab {
                if tab.isBroadcastEnabled {
                    broadcastBanner(tab: tab)
                }
                panesContainer(tab: tab)
            } else {
                emptyWelcomeView
            }
        }
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(store.tabs) { tab in
                    let isSelected = tab.id == store.activeTab?.id
                    HStack(spacing: 7) {
                        Circle()
                            .fill(tab.environment.badgeColor)
                            .frame(width: 7, height: 7)

                        Text(tab.title)
                            .font(.callout.weight(isSelected ? .semibold : .regular))
                            .lineLimit(1)

                        if let obs = tab.aggregatedAgentState, let agent = obs.agentName {
                            Text(agent)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(agentColor(obs.state).opacity(0.20), in: Capsule())
                                .foregroundStyle(agentColor(obs.state))
                        }

                        if tab.panes.count > 1 {
                            Text("\(tab.panes.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Button {
                            store.closeTab(tab)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        isSelected ? Color.primary.opacity(0.10) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.activeTabID = tab.id
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }

    private func broadcastBanner(tab: TerminalTabModel) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .foregroundStyle(.orange)
            Text("广播输入已开启：当前按键将同步发送到本标签页的全部 \(tab.panes.count) 个分屏")
                .font(.caption.weight(.medium))
            Spacer()
            Button("关闭广播") {
                tab.isBroadcastEnabled = false
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.14))
    }

    @ViewBuilder
    private func panesContainer(tab: TerminalTabModel) -> some View {
        if tab.splitOrientation == .horizontal {
            HSplitView {
                ForEach(tab.panes) { pane in
                    singlePaneView(pane: pane, in: tab)
                }
            }
        } else {
            VSplitView {
                ForEach(tab.panes) { pane in
                    singlePaneView(pane: pane, in: tab)
                }
            }
        }
    }

    private func singlePaneView(pane: TerminalPaneModel, in tab: TerminalTabModel) -> some View {
        let isActivePane = tab.activePaneID == pane.id
        return ZStack(alignment: .bottomLeading) {
            BerthTerminalRepresentable(
                pane: pane,
                isActivePane: isActivePane,
                theme: theme,
                fontSize: fontSize,
                fontName: fontName,
                onFocusPane: {
                    tab.activePaneID = pane.id
                },
                onBroadcastBytes: { bytes in
                    guard tab.isBroadcastEnabled else { return }
                    for sibling in tab.panes where sibling.id != pane.id {
                        if let text = String(bytes: bytes, encoding: .utf8) {
                            sibling.sendRawString(text)
                        }
                    }
                }
            )
            .frame(minWidth: 260, minHeight: 160)

            // 连接断开或连接中状态提示胶囊
            if case .connecting = pane.status {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在建立 SSH 隧道…")
                        .font(.caption)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(12)
            } else if case .disconnected(let reason) = pane.status {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.slash.fill")
                        .foregroundStyle(.orange)
                    Text(reason ?? "连接已断开")
                        .font(.caption)
                        .lineLimit(1)
                    Button("重连") {
                        pane.reconnect()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(12)
            }

            // 4 层智能自动补全浮层
            if pane.isCompletionVisible && isActivePane {
                CompletionOverlayView(pane: pane)
                    .padding(14)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(
                    tab.isBroadcastEnabled
                        ? Color.orange.opacity(0.65)
                        : (tab.panes.count > 1 && isActivePane ? Color.accentColor.opacity(0.45) : Color.clear),
                    lineWidth: tab.panes.count > 1 ? 1.5 : 0
                )
        )
        .overlay(alignment: .topTrailing) {
            if tab.panes.count > 1 {
                Button {
                    store.closePane(pane, in: tab)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .padding(8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyWelcomeView: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.tint)
                Text("泊斯终端 · Berth")
                    .font(.title.bold())
                Text("纯 Swift 原生 SSH 工作台 · 4 层智能补全 · 同会话 SFTP 与端口转发")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    store.isQuickConnectPresented = true
                } label: {
                    Label("快速直连 (⌘N)", systemImage: "bolt.horizontal.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    store.openLocalShellTab()
                } label: {
                    Label("本地终端 (⌘T)", systemImage: "apple.terminal")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    store.importSystemSSHConfig()
                } label: {
                    Label("导入 ~/.ssh/config", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            VStack(alignment: .leading, spacing: 6) {
                shortcutHint("⌘K", "全局命令面板（秒连主机 / 切换标签 / 片段）")
                shortcutHint("⌘D / ⌘⇧D", "左右分屏 / 上下分屏")
                shortcutHint("⌘I", "展开或收起右侧 SFTP / 转发 / 片段抽屉")
                shortcutHint("→ / ↑↓", "终端行内采纳或切换智能补全建议")
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    private func shortcutHint(_ key: String, _ desc: String) -> some View {
        HStack(spacing: 10) {
            Text(key)
                .font(.caption.monospaced().weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
            Text(desc)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func agentColor(_ state: AgentActivityState) -> Color {
        switch state {
        case .idle: .secondary
        case .running: .blue
        case .waitingInput: .orange
        case .completed: .green
        }
    }
}
