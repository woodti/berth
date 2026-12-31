import AppKit
import BerthCore
import SwiftUI
import UniformTypeIdentifiers

struct TerminalWorkspaceArea: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(BerthPrefs.theme) private var themeRaw = TerminalThemeOption.adaptive.rawValue
    @AppStorage(BerthPrefs.fontSize) private var fontSize = 13.5
    @AppStorage(BerthPrefs.fontName) private var fontName = "SFMono-Regular"
    @AppStorage(BerthPrefs.autocompleteEnabled) private var autocompleteEnabled = true
    @State private var showingDashboardWhileTabsOpen = false
    @State private var showThemePopover = false

    private var themeOption: TerminalThemeOption {
        TerminalThemeOption(rawValue: themeRaw) ?? .adaptive
    }

    private var activePalette: ResolvedTerminalPalette {
        themeOption.resolve(isDarkAppearance: colorScheme == .dark)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !store.tabs.isEmpty {
                tabStrip
                Divider().opacity(0.35)
            }

            if store.tabs.isEmpty || showingDashboardWhileTabsOpen {
                DashboardView(store: store)
            } else if let tab = store.activeTab {
                VStack(spacing: 0) {
                    if tab.isBroadcastEnabled {
                        broadcastBanner(tab: tab)
                    }
                    panesContainer(tab: tab)
                    terminalStatusBar(tab: tab)
                }
            }
        }
        .onChange(of: store.activeTabID) { _, _ in
            showingDashboardWhileTabsOpen = false
        }
    }

    // MARK: - 顶部标签栏

    private var tabStrip: some View {
        HStack(spacing: 8) {
            Button {
                showingDashboardWhileTabsOpen.toggle()
            } label: {
                Label("控制台", systemImage: "square.grid.2x2")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        showingDashboardWhileTabsOpen ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 7)
                    )
            }
            .buttonStyle(.plain)
            .help("返回控制台总览")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(store.tabs) { tab in
                        let isSelected = !showingDashboardWhileTabsOpen && tab.id == store.activeTab?.id
                        TabPillView(
                            tab: tab,
                            isSelected: isSelected,
                            onSelect: {
                                store.activeTabID = tab.id
                                showingDashboardWhileTabsOpen = false
                            },
                            onClose: {
                                store.closeTab(tab)
                            }
                        )
                    }

                    // `+` 新建标签下拉菜单
                    Menu {
                        Button {
                            store.openLocalShellTab()
                        } label: {
                            Label("新建本地终端 (⌘T)", systemImage: "apple.terminal")
                        }
                        Button {
                            store.isQuickConnectPresented = true
                        } label: {
                            Label("快速直连 (⌘N)", systemImage: "bolt.horizontal")
                        }
                        if !store.hosts.isEmpty {
                            Divider()
                            ForEach(store.hosts.prefix(8)) { host in
                                Button(host.name.isEmpty ? host.hostname : host.name) {
                                    store.connectHost(host)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption.weight(.semibold))
                            .frame(width: 24, height: 24)
                            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 26)
                }
            }

            Spacer(minLength: 4)

            // 带实时色卡的Popover主题选择器
            Button {
                showThemePopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    HStack(spacing: -3) {
                        ForEach(Array(themeOption.swatchColors.enumerated()), id: \.offset) { _, color in
                            Circle()
                                .fill(color)
                                .frame(width: 10, height: 10)
                                .overlay(Circle().strokeBorder(.background, lineWidth: 1))
                        }
                    }
                    Text(themeOption.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(.quaternary.opacity(0.42), in: Capsule())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showThemePopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("终端配色主题")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.top, 2)

                    ForEach(TerminalThemeOption.allCases) { opt in
                        let selected = opt.rawValue == themeRaw
                        Button {
                            themeRaw = opt.rawValue
                            showThemePopover = false
                        } label: {
                            HStack(spacing: 10) {
                                HStack(spacing: -3) {
                                    ForEach(Array(opt.swatchColors.enumerated()), id: \.offset) { _, c in
                                        Circle()
                                            .fill(c)
                                            .frame(width: 11, height: 11)
                                            .overlay(Circle().strokeBorder(.background, lineWidth: 1))
                                    }
                                }
                                Text(opt.displayName)
                                    .font(.callout)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.tint)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                selected ? Color.accentColor.opacity(0.16) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .frame(width: 240)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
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
        let palette = activePalette
        Group {
            if tab.splitOrientation == .horizontal {
                HSplitView {
                    ForEach(tab.panes) { pane in
                        singlePaneView(pane: pane, in: tab, palette: palette)
                    }
                }
            } else {
                VSplitView {
                    ForEach(tab.panes) { pane in
                        singlePaneView(pane: pane, in: tab, palette: palette)
                    }
                }
            }
        }
        .padding(8)
        .background(Color(nsColor: palette.background).opacity(palette.isDark ? 0.40 : 0.65))
    }

    private func singlePaneView(
        pane: TerminalPaneModel,
        in tab: TerminalTabModel,
        palette: ResolvedTerminalPalette
    ) -> some View {
        let isActivePane = tab.activePaneID == pane.id
        return ZStack(alignment: .bottomLeading) {
            BerthTerminalRepresentable(
                pane: pane,
                isActivePane: isActivePane,
                palette: palette,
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
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(
                        tab.isBroadcastEnabled
                            ? Color.orange.opacity(0.75)
                            : (tab.panes.count > 1 && isActivePane ? Color.accentColor.opacity(0.55) : palette.border),
                        lineWidth: tab.panes.count > 1 && isActivePane ? 1.5 : 1
                    )
            )

            // ⌘F 终端内容搜索浮条
            if pane.isSearchVisible && isActivePane {
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("在终端输出中搜索…", text: Binding(
                            get: { pane.searchQuery },
                            set: {
                                pane.searchQuery = $0
                                pane.findNext()
                            }
                        ))
                        .textFieldStyle(.plain)
                        .font(.callout)
                        .frame(width: 180)
                        .onSubmit { pane.findNext() }

                        if !pane.searchQuery.isEmpty {
                            Text("\(pane.searchMatchSummary.index)/\(pane.searchMatchSummary.total)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Button { pane.findPrevious() } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.plain)
                            .controlSize(.small)
                        Button { pane.findNext() } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.plain)
                            .controlSize(.small)
                        Button { pane.closeSearch() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.12), lineWidth: 1))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                    .padding(12)
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            // 连接断开或连接中状态胶囊
            if case .connecting = pane.status {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在建立 SSH 隧道…")
                        .font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(14)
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
                .padding(14)
            }

            // 4 层智能自动补全浮层
            if pane.isCompletionVisible && isActivePane {
                CompletionOverlayView(pane: pane)
                    .padding(14)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .overlay(alignment: .topTrailing) {
            if tab.panes.count > 1 && !(pane.isSearchVisible && isActivePane) {
                Button {
                    store.closePane(pane, in: tab)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .padding(10)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 底部状态栏

    private func terminalStatusBar(tab: TerminalTabModel) -> some View {
        let pane = tab.activePane
        return HStack(spacing: 10) {
            if let pane {
                HStack(spacing: 6) {
                    Circle()
                        .fill(pane.status.isConnected ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(pane.status.label)
                        .font(.caption2.weight(.medium))
                        .fixedSize()
                    if let spec = pane.connectionSpec {
                        Text("· \(spec.username)@\(spec.hostname):\(spec.port) · \(spec.authMethod.displayName)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }

            Spacer(minLength: 4)

            if let pane {
                Button {
                    pane.isSearchVisible.toggle()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(pane.isSearchVisible ? Color.accentColor : Color.secondary)
                .help("在终端内搜索 (⌘F)")

                Button {
                    exportActivePaneLog(pane)
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("导出终端输出日志 (⌘⇧S)")

                Text("\(pane.cols)×\(pane.rows)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Label(autocompleteEnabled ? "智能补全" : "补全已关", systemImage: "sparkles")
                        .font(.caption2)
                        .foregroundStyle(autocompleteEnabled ? Color.accentColor : Color.secondary)
                        .fixedSize()

                    inspectorQuickButtons(compact: false)
                }

                inspectorQuickButtons(compact: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider().opacity(0.35)
        }
    }

    private func inspectorQuickButtons(compact: Bool) -> some View {
        HStack(spacing: 3) {
            ForEach(InspectorSection.allCases) { section in
                Button {
                    if store.isInspectorVisible && store.activeInspectorSection == section {
                        store.isInspectorVisible = false
                    } else {
                        store.activeInspectorSection = section
                        store.isInspectorVisible = true
                    }
                } label: {
                    Group {
                        if compact {
                            Image(systemName: section.systemImage)
                        } else {
                            Label(section.title, systemImage: section.systemImage)
                        }
                    }
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(
                        (store.isInspectorVisible && store.activeInspectorSection == section)
                            ? Color.accentColor.opacity(0.18)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5)
                    )
                }
                .buttonStyle(.plain)
                .help(section.title)
                .fixedSize()
            }
        }
    }

    private func exportActivePaneLog(_ pane: TerminalPaneModel) {
        guard let data = pane.exportTerminalLogData() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(pane.terminalTitle)-session.log"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
            store.showBanner("已导出终端输出日志")
        }
    }
}

private struct TabPillView: View {
    let tab: TerminalTabModel
    let isSelected: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(tab.environment.badgeColor)
                .frame(width: 7, height: 7)

            Image(systemName: tab.activePane?.isRemote == true ? "server.rack" : "apple.terminal")
                .font(.caption2)
                .foregroundStyle(.secondary)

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
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(.secondary)
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .opacity(isSelected || isHovering ? 1 : 0.35)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .background(
            isSelected
                ? Color.primary.opacity(0.10)
                : (isHovering ? Color.primary.opacity(0.05) : Color.clear),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onSelect)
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
