import AppKit
import BerthCore
import SwiftUI
import UniformTypeIdentifiers

struct InspectorDrawerView: View {
    @Bindable var store: WorkspaceStore
    @State private var newFolderPrompt = false
    @State private var newFolderName = ""
    @State private var previewContent: TextPreviewPayload?
    @State private var pendingSnippetVars: SnippetVariablePayload?
    @State private var newTunnelSheet = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("工具面板", selection: $store.activeInspectorSection) {
                ForEach(InspectorSection.allCases) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)

            Divider().opacity(0.5)

            switch store.activeInspectorSection {
            case .sftp:
                sftpPanel
            case .tunnels:
                tunnelsPanel
            case .snippets:
                snippetsPanel
            case .monitor:
                monitorPanel
            }
        }
        .frame(minWidth: 300, idealWidth: 330, maxWidth: 420)
        .background(.ultraThinMaterial)
        .alert("新建远端目录", isPresented: $newFolderPrompt) {
            TextField("目录名称", text: $newFolderName)
            Button("取消", role: .cancel) { newFolderName = "" }
            Button("创建") {
                let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                newFolderName = ""
                if let pane = store.activePane {
                    Task { await pane.createSFTPDirectory(named: name) }
                }
            }
        }
        .sheet(item: $previewContent) { payload in
            VStack(spacing: 0) {
                HStack {
                    Text(payload.title).font(.headline)
                    Spacer()
                    Button("关闭") { previewContent = nil }
                }
                .padding()
                Divider()
                ScrollView {
                    Text(payload.text)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
            .frame(width: 640, height: 480)
        }
        .sheet(item: $pendingSnippetVars) { payload in
            SnippetVariableFillSheet(snippet: payload.snippet) { rendered in
                store.sendCommandText(rendered, execute: payload.execute)
                pendingSnippetVars = nil
            }
        }
        .sheet(isPresented: $newTunnelSheet) {
            if let host = store.activePane?.hostEntry {
                NewTunnelSheet(hostID: host.id) { rule in
                    store.saveTunnel(rule)
                }
            }
        }
    }

    // MARK: - SFTP

    @ViewBuilder
    private var sftpPanel: some View {
        if let pane = store.activePane, pane.isRemote {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Button {
                        let parent = (pane.sftpPath as NSString).deletingLastPathComponent
                        Task { await pane.refreshSFTPDirectory(path: parent.isEmpty ? "/" : parent) }
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .controlSize(.small)

                    Text(pane.sftpPath)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.head)

                    Spacer()

                    Button {
                        Task { await pane.refreshSFTPDirectory() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .controlSize(.small)

                    Button {
                        newFolderPrompt = true
                    } label: {
                        Image(systemName: "folder.badge.plus")
                    }
                    .controlSize(.small)

                    Button {
                        chooseAndUpload(pane: pane)
                    } label: {
                        Image(systemName: "arrow.up.doc")
                    }
                    .help("上传本地文件到当前远端目录")
                    .controlSize(.small)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)

                if let err = pane.sftpError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 6)
                }

                Divider().opacity(0.4)

                if pane.sftpLoading {
                    ProgressView("加载远端目录…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(pane.sftpItems) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.isDirectory ? "folder.fill" : "doc.text")
                                .foregroundStyle(item.isDirectory ? .blue : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.callout)
                                    .lineLimit(1)
                                Text("\(item.permissionString) · \(ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file))")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if item.isDirectory {
                                Task { await pane.refreshSFTPDirectory(path: item.fullPath) }
                            } else {
                                openPreview(item: item, pane: pane)
                            }
                        }
                        .contextMenu {
                            if !item.isDirectory {
                                Button("预览文本") { openPreview(item: item, pane: pane) }
                                Button("下载到本机…") { saveRemoteFile(item: item, pane: pane) }
                            } else {
                                Button("进入目录") { Task { await pane.refreshSFTPDirectory(path: item.fullPath) } }
                            }
                            Button("复制远端路径") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.fullPath, forType: .string)
                            }
                            Divider()
                            Button("删除", role: .destructive) {
                                Task { await pane.deleteSFTPItem(item) }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
        } else {
            ContentUnavailableView("无活动 SSH 会话", systemImage: "folder", description: Text("连接任意远端主机后可在此直接浏览与传输 SFTP 文件。"))
        }
    }

    // MARK: - 端口转发

    @ViewBuilder
    private var tunnelsPanel: some View {
        if let pane = store.activePane, let host = pane.hostEntry {
            let hostTunnels = store.tunnels.filter { $0.hostID == host.id }
            VStack(spacing: 0) {
                HStack {
                    Text("隧道规则")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        newTunnelSheet = true
                    } label: {
                        Label("新建转发", systemImage: "plus")
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider().opacity(0.4)

                List {
                    if hostTunnels.isEmpty {
                        Text("暂无自定义转发规则，可点击右上角新建，或从下方探测到的端口一键添加。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Section("已保存规则") {
                            ForEach(hostTunnels) { rule in
                                let running = pane.activeTunnelIDs.contains(rule.id)
                                HStack {
                                    Circle()
                                        .fill(running ? Color.green : Color.secondary.opacity(0.4))
                                        .frame(width: 7, height: 7)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rule.name).font(.callout.weight(.medium))
                                        Text("127.0.0.1:\(rule.localPort) → \(rule.targetHost):\(rule.targetPort)")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(running ? "停止" : "启动") {
                                        Task { await pane.togglePortForward(rule) }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                                .contextMenu {
                                    Button("删除规则", role: .destructive) { store.deleteTunnel(rule) }
                                }
                            }
                        }
                    }

                    if let metrics = pane.serverMetrics, !metrics.listeningPorts.isEmpty {
                        Section("远端监听端口（一键映射）") {
                            ForEach(metrics.listeningPorts) { portInfo in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(":\(portInfo.port) (\(portInfo.processName))")
                                            .font(.callout.monospaced())
                                        Text(portInfo.address)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("转发") {
                                        let rule = PortForwardRule(
                                            hostID: host.id,
                                            name: "\(portInfo.processName):\(portInfo.port)",
                                            kind: .local,
                                            localPort: portInfo.port,
                                            targetHost: "127.0.0.1",
                                            targetPort: portInfo.port
                                        )
                                        store.saveTunnel(rule)
                                        Task { await pane.togglePortForward(rule) }
                                    }
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        } else {
            ContentUnavailableView("无活动 SSH 会话", systemImage: "point.3.connected.trianglepath.dotted", description: Text("连接主机后可配置本地端口转发 (-L)。"))
        }
    }

    // MARK: - Snippets

    private var snippetsPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Text("快捷命令片段")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    store.isNewSnippetPresented = true
                } label: {
                    Label("新建", systemImage: "plus")
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider().opacity(0.4)

            List(store.snippets) { snippet in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(snippet.trigger)
                            .font(.caption.monospaced().weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                        Text(snippet.title)
                            .font(.callout.weight(.medium))
                        Spacer()
                    }
                    Text(snippet.command)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        Button("填入") { triggerSnippet(snippet, execute: false) }
                            .controlSize(.mini)
                        Button("立即执行") { triggerSnippet(snippet, execute: true) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                    }
                }
                .padding(.vertical, 4)
                .contextMenu {
                    Button("编辑…") { store.editingSnippet = snippet }
                    Button("删除", role: .destructive) { store.deleteSnippet(snippet) }
                }
            }
            .listStyle(.plain)
        }
    }

    // MARK: - 远端主机状态概览

    @ViewBuilder
    private var monitorPanel: some View {
        if let pane = store.activePane, pane.isRemote {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("轻量主机快照")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        Task { await pane.refreshServerMetrics() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .disabled(pane.isProbingMetrics)
                }

                if let metrics = pane.serverMetrics {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            metricRow("主机名", metrics.hostname)
                            metricRow("系统", metrics.osInfo)
                            metricRow("负载", metrics.loadAverage)
                            metricRow("磁盘 (/)", metrics.diskUsagePercent)
                            if metrics.memoryTotalMB > 0 {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("内存").font(.caption).foregroundStyle(.secondary)
                                        Spacer()
                                        Text("\(metrics.memoryUsedMB) / \(metrics.memoryTotalMB) MB")
                                            .font(.caption.monospacedDigit())
                                    }
                                    ProgressView(value: metrics.memoryRatio)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } else {
                    ProgressView("正在通过单条只读命令采集…")
                }

                Text("零入侵设计：仅通过单次 SSH Exec 读取只读指标，不在服务器安装任何守护进程。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .padding(12)
        } else {
            ContentUnavailableView("无活动 SSH 会话", systemImage: "waveform.path.ecg", description: Text("连接远端主机后可查看实时状态快照。"))
        }
    }

    private func metricRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.monospaced()).lineLimit(1)
        }
    }

    private func triggerSnippet(_ snippet: CommandSnippet, execute: Bool) {
        if snippet.placeholders.isEmpty {
            store.sendCommandText(snippet.command, execute: execute)
        } else {
            pendingSnippetVars = SnippetVariablePayload(snippet: snippet, execute: execute)
        }
    }

    private func chooseAndUpload(pane: TerminalPaneModel) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await pane.uploadFileToCurrentSFTP(localURL: url) }
        }
    }

    private func saveRemoteFile(item: RemoteFileItem, pane: TerminalPaneModel) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = item.name
        if panel.runModal() == .OK, let url = panel.url {
            Task { await pane.downloadSFTPItem(item, to: url) }
        }
    }

    private func openPreview(item: RemoteFileItem, pane: TerminalPaneModel) {
        Task {
            do {
                let text = try await pane.readSFTPTextPreview(item)
                previewContent = TextPreviewPayload(title: item.name, text: text)
            } catch {
                store.showBanner("预览失败：\(error.localizedDescription)")
            }
        }
    }
}

private struct TextPreviewPayload: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}

private struct SnippetVariablePayload: Identifiable {
    let id = UUID()
    let snippet: CommandSnippet
    let execute: Bool
}

private struct SnippetVariableFillSheet: View {
    let snippet: CommandSnippet
    let onSubmit: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var values: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(snippet.title).font(.headline)
            Form {
                ForEach(snippet.placeholders, id: \.self) { name in
                    TextField(name, text: Binding(
                        get: { values[name] ?? "" },
                        set: { values[name] = $0 }
                    ))
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("确定") {
                    onSubmit(snippet.render(values: values))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(width: 400)
    }
}

private struct NewTunnelSheet: View {
    let hostID: UUID
    let onSave: (PortForwardRule) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var localPort = "8080"
    @State private var targetHost = "127.0.0.1"
    @State private var targetPort = "80"
    @State private var autoStart = false

    var body: some View {
        VStack(spacing: 14) {
            Text("新建本地端口转发 (-L)").font(.headline)
            Form {
                TextField("规则名称", text: $name)
                TextField("本机端口", text: $localPort)
                TextField("远端目标主机", text: $targetHost)
                TextField("远端目标端口", text: $targetPort)
                Toggle("连接主机时自动启动", isOn: $autoStart)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let lp = Int(localPort) ?? 8080
                    let tp = Int(targetPort) ?? 80
                    let rule = PortForwardRule(
                        hostID: hostID,
                        name: name.isEmpty ? "本地 :\(lp)" : name,
                        kind: .local,
                        localPort: lp,
                        targetHost: targetHost.isEmpty ? "127.0.0.1" : targetHost,
                        targetPort: tp,
                        autoStart: autoStart
                    )
                    onSave(rule)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(width: 400)
    }
}
