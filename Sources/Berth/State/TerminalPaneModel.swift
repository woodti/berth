import AppKit
import BerthCore
import Foundation
import Observation
import SwiftTerm

/// 单个终端分屏会话控制器。
/// 终端字节流直接注入 `TerminalView`，不通过 `@Observable` 传递输出正文，保证高刷渲染不卡顿。
@MainActor @Observable
final class TerminalPaneModel: Identifiable {
    let id = UUID()
    let kind: PaneKind

    @ObservationIgnored private let database: BerthDatabase
    @ObservationIgnored private let secretStore: SecretStoring
    @ObservationIgnored private let onRequestPassword: (PasswordPromptRequest) -> Void
    @ObservationIgnored private let onHostKeyMismatch: (HostKeyMismatchRequest) -> Void
    @ObservationIgnored private let onDangerIntercept: (DangerConfirmRequest) -> Void
    @ObservationIgnored private let onStatusChanged: (SessionStatus) -> Void

    @ObservationIgnored private var connectionTask: Task<Void, Never>?
    @ObservationIgnored private var activeConnection: ActiveSSHConnection?
    @ObservationIgnored private var ttyWriter: PTYSessionHandle?
    @ObservationIgnored private var pendingBytes: [[UInt8]] = []
    @ObservationIgnored private var inputTracker = CompletionInputTracker()
    @ObservationIgnored private var remotePathCache: [String: (timestamp: Date, items: [String])] = [:]
    @ObservationIgnored private var activeTunnelHandles: [UUID: LocalPortForwardHandle] = [:]
    @ObservationIgnored private var lastThemeID: String = ""
    @ObservationIgnored private var lastFontSignature: String = ""

    private(set) var cols = 100
    private(set) var rows = 30

    @ObservationIgnored weak var terminalView: TerminalView?
    @ObservationIgnored weak var localProcessView: LocalProcessTerminalView?

    private(set) var status: SessionStatus = .connecting
    private(set) var terminalTitle: String
    private(set) var agentObservation: AgentObservation?
    private(set) var completionCandidates: [CompletionCandidate] = []
    var selectedCompletionIndex: Int = 0
    private(set) var isCompletionVisible: Bool = false

    // SFTP 与远端概览状态
    private(set) var sftpPath: String = "."
    private(set) var sftpItems: [RemoteFileItem] = []
    private(set) var sftpLoading: Bool = false
    private(set) var sftpError: String?
    private(set) var serverMetrics: ServerMetricsSnapshot?
    private(set) var isProbingMetrics: Bool = false
    private(set) var activeTunnelIDs: Set<UUID> = []

    // 终端内容搜索状态 (⌘F)
    var isSearchVisible: Bool = false
    var searchQuery: String = ""
    private(set) var searchMatchSummary: (index: Int, total: Int) = (0, 0)

    init(
        kind: PaneKind,
        database: BerthDatabase,
        secretStore: SecretStoring,
        onRequestPassword: @escaping (PasswordPromptRequest) -> Void,
        onHostKeyMismatch: @escaping (HostKeyMismatchRequest) -> Void,
        onDangerIntercept: @escaping (DangerConfirmRequest) -> Void,
        onStatusChanged: @escaping (SessionStatus) -> Void
    ) {
        self.kind = kind
        self.database = database
        self.secretStore = secretStore
        self.onRequestPassword = onRequestPassword
        self.onHostKeyMismatch = onHostKeyMismatch
        self.onDangerIntercept = onDangerIntercept
        self.onStatusChanged = onStatusChanged

        switch kind {
        case .remote(_, let spec, _):
            self.terminalTitle = spec.displayName
            self.status = .connecting
        case .localShell:
            self.terminalTitle = "本地终端"
            self.status = .localReady
        }
    }

    var hostEntry: HostEntry? {
        if case .remote(let host, _, _) = kind { return host }
        return nil
    }

    var connectionSpec: ResolvedConnectionSpec? {
        if case .remote(_, let spec, _) = kind { return spec }
        return nil
    }

    var isRemote: Bool {
        if case .remote = kind { return true }
        return false
    }

    func attachTerminalView(_ view: TerminalView) {
        self.terminalView = view
        if let local = view as? LocalProcessTerminalView {
            self.localProcessView = local
        }
        if !pendingBytes.isEmpty {
            for chunk in pendingBytes {
                view.feed(byteArray: chunk[...])
            }
            pendingBytes.removeAll()
        }
    }

    func start(passwordOverride: String? = nil, trustChangedHostKey: Bool = false) {
        guard case .remote(let host, let spec, let jumps) = kind else {
            status = .localReady
            return
        }
        connectionTask?.cancel()
        status = .connecting
        onStatusChanged(.connecting)

        connectionTask = Task { [weak self] in
            guard let self else { return }
            do {
                let conn = try await BerthSSHConnector.connect(
                    spec: spec,
                    jumpSpecs: jumps,
                    secretStore: secretStore,
                    database: database,
                    passwordOverride: passwordOverride,
                    trustChangedHostKey: trustChangedHostKey
                )
                guard !Task.isCancelled else {
                    await conn.close()
                    return
                }
                self.activeConnection = conn
                self.status = .connected
                self.onStatusChanged(.connected)

                // 自动启动标记了 autoStart 的端口转发
                if let rules = try? database.listPortForwards(hostID: host.id) {
                    for rule in rules where rule.autoStart && rule.kind == .local {
                        await self.togglePortForward(rule)
                    }
                }

                // 后台轻扫一次主机状态快照与路径
                Task { [weak self] in
                    await self?.refreshSFTPDirectory(path: ".")
                    await self?.refreshServerMetrics()
                }

                try await conn.runPTYSession(
                    cols: self.cols,
                    rows: self.rows,
                    onOutput: { [weak self] bytes in
                        Task { @MainActor in
                            self?.receiveRemoteOutput(bytes)
                        }
                    },
                    onReadyWriter: { [weak self] writer in
                        await MainActor.run {
                            self?.ttyWriter = writer
                        }
                    }
                )
                if !Task.isCancelled {
                    self.status = .disconnected(nil)
                    self.onStatusChanged(self.status)
                }
            } catch {
                if !Task.isCancelled {
                    let message = error.localizedDescription
                    self.status = .disconnected(message)
                    self.onStatusChanged(self.status)
                    self.feedSystemNotice("\r\n\u{1B}[31m[泊斯终端] 连接失败：\(message)\u{1B}[0m\r\n")

                    if case BerthSSHError.missingCredential = error {
                        self.promptPasswordAndReconnect()
                    } else if case BerthSSHError.hostKeyChanged(let endpoint, let expected, let actual, _) = error {
                        self.onHostKeyMismatch(HostKeyMismatchRequest(
                            endpoint: endpoint,
                            expectedFingerprint: expected,
                            actualFingerprint: actual,
                            onTrustNewKey: { [weak self] in
                                self?.start(passwordOverride: passwordOverride, trustChangedHostKey: true)
                            }
                        ))
                    }
                }
            }
        }
    }

    func reconnect() {
        disconnect()
        start()
    }

    func disconnect() {
        connectionTask?.cancel()
        connectionTask = nil
        ttyWriter = nil
        let conn = activeConnection
        activeConnection = nil
        let handles = Array(activeTunnelHandles.values)
        activeTunnelHandles.removeAll()
        activeTunnelIDs.removeAll()
        Task {
            for handle in handles {
                await handle.stop()
            }
            await conn?.close()
        }
    }

    private func promptPasswordAndReconnect() {
        guard let spec = connectionSpec else { return }
        onRequestPassword(PasswordPromptRequest(
            title: "需要连接密码",
            subtitle: "\(spec.username)@\(spec.hostname):\(spec.port)",
            onSubmit: { [weak self] password, saveToKeychain in
                guard let self else { return }
                if saveToKeychain, let host = self.hostEntry {
                    try? self.secretStore.saveSecret(password, account: host.id.uuidString, kind: .password)
                }
                self.start(passwordOverride: password)
            }
        ))
    }

    private func receiveRemoteOutput(_ bytes: [UInt8]) {
        if let tv = terminalView {
            tv.feed(byteArray: bytes[...])
        } else {
            pendingBytes.append(bytes)
        }

        if let text = String(bytes: bytes, encoding: .utf8) {
            let prev = agentObservation?.agentName
            let obs = AgentActivityDetector.observe(rawChunk: text, previousAgent: prev)
            if obs.agentName != nil {
                agentObservation = obs
            }
        }
    }

    func feedSystemNotice(_ text: String) {
        let bytes = Array(text.utf8)
        if let tv = terminalView {
            tv.feed(byteArray: bytes[...])
        } else {
            pendingBytes.append(bytes)
        }
    }

    // MARK: - 键盘输入、安全防呆与 4 层自动补全

    func handleUserBytes(_ bytes: ArraySlice<UInt8>, bypassDangerGuard: Bool = false) {
        let isAltBuffer = terminalView?.terminalInputStateSnapshot()?.isAlternateBuffer ?? false
        let rawBytes = Array(bytes)

        // 生产环境高危命令回车拦截
        let guardEnabled = UserDefaults.standard.object(forKey: BerthPrefs.dangerGuardEnabled) as? Bool ?? true
        if !bypassDangerGuard,
           guardEnabled,
           !isAltBuffer,
           let env = connectionSpec?.environment,
           rawBytes.contains(0x0D) || rawBytes.contains(0x0A) {
            let pendingCommand = inputTracker.currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = DangerCommandGuard.inspect(pendingCommand, environment: env) {
                dismissCompletion()
                onDangerIntercept(DangerConfirmRequest(
                    hostTitle: connectionSpec?.displayName ?? "生产主机",
                    match: match,
                    onConfirm: { [weak self] in
                        self?.writeBytesToTransport(rawBytes)
                        self?.recordHistoryAndClear()
                    }
                ))
                return
            }
        }

        writeBytesToTransport(rawBytes)

        if let committed = inputTracker.ingestOutgoing(bytes: bytes, isAlternateBuffer: isAltBuffer) {
            try? database.recordCommand(committed, hostID: hostEntry?.id)
            dismissCompletion()
        } else {
            refreshCompletions(isAlternateBuffer: isAltBuffer)
        }
    }

    func sendRawString(_ text: String) {
        let bytes = Array(text.utf8)
        if case .localShell = kind {
            localProcessView?.send(data: bytes[...])
        } else {
            writeBytesToTransport(bytes)
        }
    }

    private func recordHistoryAndClear() {
        let cmd = inputTracker.currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cmd.isEmpty {
            try? database.recordCommand(cmd, hostID: hostEntry?.id)
        }
        inputTracker.reset()
    }

    private func writeBytesToTransport(_ bytes: [UInt8]) {
        if case .localShell = kind {
            return
        }
        guard let writer = ttyWriter else { return }
        Task {
            try? await writer.write(bytes)
        }
    }

    func updateTerminalSize(cols: Int, rows: Int) {
        self.cols = cols
        self.rows = rows
        guard let writer = ttyWriter else { return }
        Task {
            try? await writer.resize(cols: cols, rows: rows)
        }
    }

    func updateTitleFromTerminal(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            terminalTitle = trimmed
        }
    }

    func updateAppearanceIfNeeded(palette: ResolvedTerminalPalette, font: NSFont) {
        guard let tv = terminalView else { return }
        let fontSig = "\(font.fontName):\(font.pointSize)"
        if lastThemeID != palette.id {
            lastThemeID = palette.id
            tv.ansi256PaletteStrategy = .base16Lab
            tv.installColors(palette.ansi16)
            tv.nativeBackgroundColor = palette.background
            tv.nativeForegroundColor = palette.foreground
            tv.caretColor = palette.caret
            tv.selectedTextBackgroundColor = palette.selection
        }
        if lastFontSignature != fontSig {
            lastFontSignature = fontSig
            tv.font = font
        }
    }

    // MARK: - 自动补全控制

    func refreshCompletions(isAlternateBuffer: Bool) {
        let enabled = UserDefaults.standard.object(forKey: BerthPrefs.autocompleteEnabled) as? Bool ?? true
        guard enabled, !isAlternateBuffer else {
            dismissCompletion()
            return
        }
        let line = inputTracker.currentLine
        guard line.trimmingCharacters(in: .whitespaces).count >= 2 || line.hasPrefix("/") else {
            dismissCompletion()
            return
        }

        let pathCtx = CompletionEngine.extractPathToken(from: line)
        var remoteEntries: [String] = []
        if let pathCtx {
            if let cached = remotePathCache[pathCtx.directory],
               Date().timeIntervalSince(cached.timestamp) < 10 {
                remoteEntries = cached.items
            } else if isRemote {
                Task { [weak self] in
                    await self?.fetchRemoteCompletionDirectory(pathCtx.directory)
                }
            }
        }

        let history = (try? database.listCommandHistory(hostID: hostEntry?.id, limit: 200)) ?? []
        let snippets = (try? database.listSnippets()) ?? []
        let candidates = CompletionEngine.suggest(
            line: line,
            history: history,
            snippets: snippets,
            remoteEntries: remoteEntries
        )
        completionCandidates = candidates
        selectedCompletionIndex = 0
        isCompletionVisible = !candidates.isEmpty
    }

    private func fetchRemoteCompletionDirectory(_ dir: String) async {
        guard let conn = activeConnection else { return }
        do {
            let list = try await conn.listDirectory(at: dir)
            let names = list.map { $0.isDirectory ? "\($0.name)/" : $0.name }
            remotePathCache[dir] = (Date(), names)
            let isAlt = terminalView?.terminalInputStateSnapshot()?.isAlternateBuffer ?? false
            refreshCompletions(isAlternateBuffer: isAlt)
        } catch {
            // 远端路径不存在或无权限时静默忽略
        }
    }

    func moveCompletionSelection(delta: Int) {
        guard !completionCandidates.isEmpty else { return }
        let count = completionCandidates.count
        selectedCompletionIndex = (selectedCompletionIndex + delta + count) % count
    }

    func acceptCompletion(at index: Int? = nil) {
        let idx = index ?? selectedCompletionIndex
        guard completionCandidates.indices.contains(idx) else { return }
        let chosen = completionCandidates[idx]
        let payload = inputTracker.applyCompletion(insertText: chosen.insertText)
        let bytes = Array(payload.utf8)
        if case .localShell = kind {
            localProcessView?.send(data: bytes[...])
        } else {
            writeBytesToTransport(bytes)
        }
        dismissCompletion()
    }

    func dismissCompletion() {
        isCompletionVisible = false
        completionCandidates = []
        selectedCompletionIndex = 0
    }

    // MARK: - 终端搜索 (⌘F) 与日志导出 (⌘⇧S)

    func findNext() {
        guard let tv = terminalView, !searchQuery.isEmpty else {
            searchMatchSummary = (0, 0)
            return
        }
        _ = tv.findNext(searchQuery)
        searchMatchSummary = tv.searchMatchSummary(searchQuery)
    }

    func findPrevious() {
        guard let tv = terminalView, !searchQuery.isEmpty else {
            searchMatchSummary = (0, 0)
            return
        }
        _ = tv.findPrevious(searchQuery)
        searchMatchSummary = tv.searchMatchSummary(searchQuery)
    }

    func closeSearch() {
        isSearchVisible = false
        searchQuery = ""
        searchMatchSummary = (0, 0)
        terminalView?.clearSearch()
    }

    func exportTerminalLogData() -> Data? {
        terminalView?.getBufferAsData(kind: .normal, encoding: .utf8)
    }

    // MARK: - SFTP 与端口转发

    func refreshSFTPDirectory(path: String? = nil) async {
        guard let conn = activeConnection else { return }
        sftpLoading = true
        sftpError = nil
        let target = path ?? sftpPath
        do {
            let real = try await conn.resolveRealPath(target)
            let items = try await conn.listDirectory(at: real)
            sftpPath = real
            sftpItems = items
        } catch {
            sftpError = error.localizedDescription
        }
        sftpLoading = false
    }

    func uploadFileToCurrentSFTP(localURL: URL) async {
        guard let conn = activeConnection else { return }
        do {
            try await conn.uploadFile(localURL: localURL, to: sftpPath)
            await refreshSFTPDirectory(path: sftpPath)
        } catch {
            sftpError = "上传失败：\(error.localizedDescription)"
        }
    }

    func downloadSFTPItem(_ item: RemoteFileItem, to localURL: URL) async {
        guard let conn = activeConnection else { return }
        do {
            try await conn.downloadFile(remotePath: item.fullPath, to: localURL)
        } catch {
            sftpError = "下载失败：\(error.localizedDescription)"
        }
    }

    func readSFTPTextPreview(_ item: RemoteFileItem) async throws -> String {
        guard let conn = activeConnection else { throw BerthSSHError.connectionClosed }
        return try await conn.readTextPreview(remotePath: item.fullPath)
    }

    func createSFTPDirectory(named name: String) async {
        guard let conn = activeConnection, !name.isEmpty else { return }
        let path = sftpPath == "/" ? "/\(name)" : "\(sftpPath)/\(name)"
        do {
            try await conn.createDirectory(at: path)
            await refreshSFTPDirectory(path: sftpPath)
        } catch {
            sftpError = "新建目录失败：\(error.localizedDescription)"
        }
    }

    func deleteSFTPItem(_ item: RemoteFileItem) async {
        guard let conn = activeConnection else { return }
        do {
            try await conn.deleteItem(item)
            await refreshSFTPDirectory(path: sftpPath)
        } catch {
            sftpError = "删除失败：\(error.localizedDescription)"
        }
    }

    func refreshServerMetrics() async {
        guard let conn = activeConnection else { return }
        isProbingMetrics = true
        defer { isProbingMetrics = false }
        if let snapshot = try? await conn.probeServerSnapshot() {
            serverMetrics = snapshot
        }
    }

    func togglePortForward(_ rule: PortForwardRule) async {
        if let handle = activeTunnelHandles.removeValue(forKey: rule.id) {
            await handle.stop()
            activeTunnelIDs.remove(rule.id)
            return
        }
        guard let conn = activeConnection, rule.kind == .local else { return }
        do {
            let handle = try await conn.startLocalForward(rule: rule)
            activeTunnelHandles[rule.id] = handle
            activeTunnelIDs.insert(rule.id)
        } catch {
            sftpError = "启动端口转发失败：\(error.localizedDescription)"
        }
    }
}
