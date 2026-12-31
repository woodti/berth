import BerthCore
import SwiftUI

struct DashboardView: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var quickInput = ""

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 360), spacing: 12)
    ]

    private var cardSurface: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : Color(nsColor: .controlBackgroundColor)
    }

    private var cardBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                heroQuickConnectBar
                statsStrip
                hostsSection
                lowerSplitSection
            }
            .padding(20)
            .frame(maxWidth: 1140, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(
            colorScheme == .dark
                ? Color(nsColor: .windowBackgroundColor)
                : Color(nsColor: .windowBackgroundColor).opacity(0.55)
        )
    }

    // MARK: - 顶部快速直连栏

    private var heroQuickConnectBar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("泊斯终端 · Berth")
                        .font(.title2.bold())
                    Text("纯 Swift 原生 SSH 工作台 · 4 层智能补全 · 同会话 SFTP 与端口转发")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                HStack(spacing: 8) {
                    Button {
                        store.openLocalShellTab()
                    } label: {
                        Label("本地终端", systemImage: "apple.terminal")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        store.isNewHostPresented = true
                    } label: {
                        Label("新建主机", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .fixedSize()
                .layoutPriority(1)
            }

            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.fill")
                    .foregroundStyle(.tint)
                TextField("快速直连：输入 deploy@10.20.1.10 -p 2222 回车即连…", text: $quickInput)
                    .textFieldStyle(.plain)
                    .font(.body.monospaced())
                    .onSubmit {
                        connectFromOmniBar()
                    }

                if !quickInput.isEmpty {
                    Button("连接") {
                        connectFromOmniBar()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else {
                    Button {
                        store.importSystemSSHConfig()
                    } label: {
                        Label(
                            store.sshConfigImportableCount > 0
                                ? "导入 ~/.ssh/config (\(store.sshConfigImportableCount))"
                                : "导入 ~/.ssh/config",
                            systemImage: "square.and.arrow.down"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(cardSurface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(cardBorder, lineWidth: 1))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.04), radius: 4, y: 1)
        }
    }

    // MARK: - 统计胶囊条

    private var statsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                statCard(title: "主机书签", value: "\(store.hosts.count)", icon: "server.rack", tint: .blue) {
                    store.destination = .workbench
                }
                statCard(title: "分组继承", value: "\(store.groups.count)", icon: "folder.fill", tint: .indigo) {
                    store.isNewGroupPresented = true
                }
                statCard(title: "托管密钥", value: "\(store.managedKeys.count + store.discoveredLocalKeys.count)", icon: "key.fill", tint: .orange) {
                    store.destination = .keys
                }
                statCard(title: "转发规则", value: "\(store.tunnels.count)", icon: "point.3.connected.trianglepath.dotted", tint: .mint) {
                    store.destination = .tunnels
                }
                statCard(title: "命令片段", value: "\(store.snippets.count)", icon: "text.badge.star", tint: .purple) {
                    store.destination = .snippets
                }
            }
        }
    }

    private func statCard(title: String, value: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(value)
                        .font(.headline.monospacedDigit())
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(cardSurface, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(cardBorder, lineWidth: 1))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.03), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 主机卡片网格

    private var hostsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(store.hosts.isEmpty ? "快速开始" : "主机工作区")
                    .font(.headline)
                Spacer()
                if !store.hosts.isEmpty {
                    Text("点击「连接」或双击卡片立即连入")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(-1)
                }
            }

            if store.hosts.isEmpty {
                LazyVGrid(columns: columns, spacing: 14) {
                    onboardingCard(
                        title: "导入 ~/.ssh/config",
                        subtitle: store.sshConfigImportableCount > 0
                            ? "检测到本机有 \(store.sshConfigImportableCount) 台主机配置可一键同步"
                            : "从 OpenSSH 配置文件导入现有服务器",
                        icon: "square.and.arrow.down.fill",
                        tint: .blue
                    ) {
                        store.importSystemSSHConfig()
                    }
                    onboardingCard(
                        title: "新建 SSH 主机",
                        subtitle: "支持粘贴 ssh 命令自动识别、分组继承与连通性测试",
                        icon: "plus.rectangle.on.folder.fill",
                        tint: .green
                    ) {
                        store.isNewHostPresented = true
                    }
                    onboardingCard(
                        title: "生成 Ed25519 密钥",
                        subtitle: "纯 Swift 生成现代 OpenSSH 密钥对并存入系统钥匙串",
                        icon: "key.fill",
                        tint: .orange
                    ) {
                        store.destination = .keys
                    }
                    onboardingCard(
                        title: "打开本地终端",
                        subtitle: "直接体验 4 层智能补全与自适应终端配色",
                        icon: "apple.terminal.fill",
                        tint: .purple
                    ) {
                        store.openLocalShellTab()
                    }
                }
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(store.filteredHosts) { host in
                        HostLaunchCard(
                            host: host,
                            store: store,
                            cardSurface: cardSurface,
                            cardBorder: cardBorder,
                            isDark: colorScheme == .dark
                        )
                    }
                }
            }
        }
    }

    private func onboardingCard(
        title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .padding(14)
            .background(cardSurface, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(cardBorder, lineWidth: 1))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.04), radius: 4, y: 1)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 片段与新手引导 / 最近连接双栏

    private var lowerSplitSection: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("常用运维片段")
                        .font(.headline)
                    Spacer()
                    Button("管理全部") { store.destination = .snippets }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
                VStack(spacing: 8) {
                    ForEach(store.snippets.prefix(4)) { snippet in
                        HStack(spacing: 10) {
                            Text(snippet.trigger)
                                .font(.caption.monospaced().weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(snippet.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                                Text(snippet.command)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(11)
                        .background(cardSurface, in: RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(cardBorder, lineWidth: 1))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 10) {
                Text(store.auditLogs.isEmpty ? "上手指南与快捷键" : "最近连接记录")
                    .font(.headline)

                if store.auditLogs.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        guideRow("1", "一键连接与查找", "点击卡片「连接」或按 ⌘K 呼出全局命令面板秒连主机。")
                        guideRow("2", "同会话 SFTP 与转发", "连入主机后按 ⌘I 打开右侧抽屉，拖拽传文件或映射端口。")
                        guideRow("3", "4 层零侵入补全", "输入前缀自动联想历史、运维指令、/片段 和远端目录。")
                        guideRow("4", "终端检索与防误触", "⌘F 搜索终端输出；生产环境高危命令自动拦截确认。")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(cardSurface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(cardBorder, lineWidth: 1))
                } else {
                    VStack(spacing: 8) {
                        ForEach(store.auditLogs.prefix(4)) { log in
                            HStack {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 7, height: 7)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(log.displayName).font(.callout.weight(.medium))
                                    Text(log.target).font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(log.createdAt, style: .relative)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(11)
                            .background(cardSurface, in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(cardBorder, lineWidth: 1))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func guideRow(_ step: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(step)
                .font(.caption2.bold().monospacedDigit())
                .frame(width: 18, height: 18)
                .background(Color.accentColor.opacity(0.15), in: Circle())
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func connectFromOmniBar() {
        let trimmed = quickInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.quickConnect(input: trimmed, password: nil, saveAsHost: false)
        quickInput = ""
    }
}

private struct HostLaunchCard: View {
    let host: HostEntry
    @Bindable var store: WorkspaceStore
    let cardSurface: Color
    let cardBorder: Color
    let isDark: Bool

    @State private var isHovering = false
    @State private var probeText: String?
    @State private var probeOK: Bool?
    @State private var isProbing = false

    var body: some View {
        let spec = store.resolvedSpec(for: host)
        let groupName = store.group(for: host)?.name

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(spec.environment.badgeColor)
                    .frame(width: 9, height: 9)

                Text(spec.displayName)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isHovering {
                    Button {
                        runQuickProbe(spec: spec)
                    } label: {
                        Image(systemName: isProbing ? "hourglass" : "waveform.path")
                            .font(.caption)
                            .padding(5)
                            .background(.quaternary, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("测试 TCP 连通性")

                    Button {
                        store.editingHost = host
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.caption)
                            .padding(5)
                            .background(.quaternary, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("编辑主机")
                }

                Button {
                    store.connectHost(host)
                } label: {
                    Label("连接", systemImage: "play.fill")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            }

            HStack(spacing: 6) {
                Text("\(spec.username)@\(spec.hostname):\(spec.port)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let probeText {
                    Text(probeText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(probeOK == true ? .green : .red)
                }
            }

            HStack(spacing: 6) {
                pill(spec.environment.displayName, tint: spec.environment.badgeColor)
                pill(spec.authMethod.displayName, tint: .secondary)
                if let groupName {
                    pill(groupName, tint: .indigo)
                }
                Spacer(minLength: 0)
                if host.persistTmuxSession {
                    Image(systemName: "infinity")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .help("tmux 持久会话")
                }
                if host.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(14)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(
                    isHovering ? Color.accentColor.opacity(0.45) : cardBorder,
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(isDark ? 0 : 0.04), radius: 4, y: 1)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) {
            store.connectHost(host)
        }
        .contextMenu {
            Button("连接") { store.connectHost(host) }
            Button("测试连通性") { runQuickProbe(spec: spec) }
            Button(host.isPinned ? "取消置顶" : "置顶主机") { store.togglePin(host) }
            Button("编辑主机…") { store.editingHost = host }
            Divider()
            Button("删除", role: .destructive) { store.deleteHost(host) }
        }
    }

    private func runQuickProbe(spec: ResolvedConnectionSpec) {
        isProbing = true
        Task {
            let result = await SSHReachabilityTester.probeTCP(host: spec.hostname, port: spec.port)
            isProbing = false
            switch result {
            case .success(let ms):
                probeOK = true
                probeText = "\(ms) ms"
            case .failure:
                probeOK = false
                probeText = "不可达"
            }
        }
    }

    private func pill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
            .foregroundStyle(tint == .secondary ? .secondary : tint)
            .lineLimit(1)
    }
}
