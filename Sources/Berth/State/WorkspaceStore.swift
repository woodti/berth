import BerthCore
import Foundation
import Observation
import SwiftUI

/// 全局偏好设置键值。
enum BerthPrefs {
    static let appearance = "berth.window.appearance"
    static let theme = "berth.terminal.theme"
    static let fontSize = "berth.terminal.fontSize"
    static let fontName = "berth.terminal.fontName"
    static let autocompleteEnabled = "berth.completion.enabled"
    static let tabAcceptsCompletion = "berth.completion.tabAccepts"
    static let dangerGuardEnabled = "berth.security.dangerGuard"
    static let defaultTmuxPersistence = "berth.ssh.defaultTmux"
}

/// 主应用状态协调器，负责主机库、分组继承、标签页、分屏、SFTP/转发上下文与命令面板。
@MainActor @Observable
final class WorkspaceStore {
    let database: BerthDatabase
    let actionEngine: BerthActionEngine
    let secretStore: SecretStoring

    private(set) var groups: [HostGroup] = []
    private(set) var hosts: [HostEntry] = []
    private(set) var snippets: [CommandSnippet] = []
    private(set) var tunnels: [PortForwardRule] = []
    private(set) var managedKeys: [ManagedSSHKey] = []
    private(set) var discoveredLocalKeys: [DiscoveredLocalKey] = []
    private(set) var knownHosts: [KnownHostEntry] = []
    private(set) var auditLogs: [ConnectionAuditEntry] = []
    private(set) var sshConfigImportableCount: Int = 0

    var destination: SidebarDestination = .workbench
    var tabs: [TerminalTabModel] = []
    var activeTabID: UUID?

    var searchQuery: String = ""
    var selectedEnvironmentFilter: HostEnvironment?
    var isSidebarVisible: Bool = true
    var isInspectorVisible: Bool = false
    var activeInspectorSection: InspectorSection = .sftp

    var isQuickConnectPresented: Bool = false
    var isCommandPalettePresented: Bool = false
    var editingHost: HostEntry?
    var isNewHostPresented: Bool = false
    var editingGroup: HostGroup?
    var isNewGroupPresented: Bool = false
    var editingSnippet: CommandSnippet?
    var isNewSnippetPresented: Bool = false

    var pendingPasswordPrompt: PasswordPromptRequest?
    var pendingDangerConfirm: DangerConfirmRequest?
    var pendingHostKeyAlert: HostKeyMismatchRequest?
    var bannerMessage: String?

    init(
        database: BerthDatabase? = nil,
        secretStore: SecretStoring = KeychainStore()
    ) {
        let resolvedDB: BerthDatabase
        if let database {
            resolvedDB = database
        } else {
            resolvedDB = try! BerthDatabase(path: BerthDatabase.defaultDatabasePath())
        }
        self.database = resolvedDB
        self.actionEngine = BerthActionEngine(database: resolvedDB)
        self.secretStore = secretStore
        reloadAll()
    }

    var activeTab: TerminalTabModel? {
        tabs.first(where: { $0.id == activeTabID }) ?? tabs.first
    }

    var activePane: TerminalPaneModel? {
        activeTab?.activePane
    }

    var filteredHosts: [HostEntry] {
        let base = hosts.filter { host in
            if let env = selectedEnvironmentFilter, host.environment != env { return false }
            return true
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return base }
        return base
            .map { host -> (HostEntry, Int) in
                let score = FuzzyMatcher.matches(query: q, fields: [host.name, host.hostname, host.username ?? "", host.tags.joined(separator: " ")])
                return (host, score)
            }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    func reloadAll() {
        groups = (try? database.listGroups()) ?? []
        hosts = (try? database.listHosts()) ?? []
        snippets = (try? database.listSnippets()) ?? []
        tunnels = (try? database.listPortForwards()) ?? []
        managedKeys = (try? database.listManagedKeys()) ?? []
        discoveredLocalKeys = SSHKeyManager.discoverLocalKeys()
        knownHosts = (try? database.listKnownHosts()) ?? []
        auditLogs = (try? database.listAuditLog(limit: 40)) ?? []
        sshConfigImportableCount = SSHConfigParser.loadDefaultSSHConfig().count
    }

    func group(for host: HostEntry) -> HostGroup? {
        guard let gid = host.groupID else { return nil }
        return groups.first(where: { $0.id == gid })
    }

    func resolvedSpec(for host: HostEntry) -> ResolvedConnectionSpec {
        ResolvedConnectionSpec.resolve(host: host, group: group(for: host))
    }

    func resolveJumpChain(for host: HostEntry) -> [ResolvedConnectionSpec] {
        var chain: [ResolvedConnectionSpec] = []
        var visited: Set<UUID> = [host.id]
        var currentJumpID = resolvedSpec(for: host).jumpHostID
        while let jid = currentJumpID, !visited.contains(jid) {
            visited.insert(jid)
            guard let jumpHost = hosts.first(where: { $0.id == jid }) else { break }
            let spec = resolvedSpec(for: jumpHost)
            chain.append(spec)
            currentJumpID = spec.jumpHostID
        }
        return chain.reversed()
    }

    // MARK: - 连接与会话管理

    func connectHost(_ host: HostEntry, passwordOverride: String? = nil, trustChangedHostKey: Bool = false) {
        let spec = resolvedSpec(for: host)
        let jumps = resolveJumpChain(for: host)
        let pane = TerminalPaneModel(
            kind: .remote(host: host, spec: spec, jumpSpecs: jumps),
            database: database,
            secretStore: secretStore,
            onRequestPassword: { [weak self] request in
                self?.pendingPasswordPrompt = request
            },
            onHostKeyMismatch: { [weak self] request in
                self?.pendingHostKeyAlert = request
            },
            onDangerIntercept: { [weak self] request in
                self?.pendingDangerConfirm = request
            },
            onStatusChanged: { [weak self] status in
                if case .connected = status {
                    try? self?.database.markHostConnected(id: host.id)
                    try? self?.database.appendAudit(
                        hostID: host.id,
                        displayName: spec.displayName,
                        target: "\(spec.username)@\(spec.hostname):\(spec.port)",
                        status: "已连接"
                    )
                    self?.reloadAll()
                }
            }
        )
        let tab = TerminalTabModel(title: spec.displayName, environment: spec.environment, initialPane: pane)
        tabs.append(tab)
        activeTabID = tab.id
        destination = .workbench
        pane.start(passwordOverride: passwordOverride, trustChangedHostKey: trustChangedHostKey)
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "berth" else { return }
        switch url.host?.lowercased() {
        case "connect":
            let idText = url.pathComponents.dropFirst().first ?? ""
            if let uuid = UUID(uuidString: idText),
               let host = hosts.first(where: { $0.id == uuid }) {
                connectHost(host)
            } else {
                showBanner("未找到对应主机配置")
            }
        case "quick":
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let target = components.queryItems?.first(where: { $0.name == "target" })?.value {
                quickConnect(input: target, password: nil, saveAsHost: false)
            }
        default:
            break
        }
    }

    func quickConnect(input: String, password: String?, saveAsHost: Bool) {
        guard let parsed = SSHConfigParser.parseQuickConnect(input) else {
            showBanner("无法识别连接目标，请输入 user@host 或 host:port")
            return
        }
        let host = HostEntry(
            name: "\(parsed.username)@\(parsed.hostname)",
            hostname: parsed.hostname,
            port: parsed.port,
            username: parsed.username,
            authMethod: (password?.isEmpty == false) ? .password : .agent,
            environment: .development
        )
        if saveAsHost {
            _ = try? actionEngine.perform(.upsertHost(host))
            if let pw = password, !pw.isEmpty {
                try? secretStore.saveSecret(pw, account: host.id.uuidString, kind: .password)
            }
            reloadAll()
        }
        connectHost(host, passwordOverride: password)
    }

    func openLocalShellTab() {
        let pane = TerminalPaneModel(
            kind: .localShell,
            database: database,
            secretStore: secretStore,
            onRequestPassword: { _ in },
            onHostKeyMismatch: { _ in },
            onDangerIntercept: { [weak self] req in self?.pendingDangerConfirm = req },
            onStatusChanged: { _ in }
        )
        let tab = TerminalTabModel(title: "本地终端", environment: .development, initialPane: pane)
        tabs.append(tab)
        activeTabID = tab.id
        destination = .workbench
    }

    func splitActiveTab(orientation: SplitOrientation) {
        guard let tab = activeTab, let current = tab.activePane else {
            openLocalShellTab()
            return
        }
        tab.splitOrientation = orientation
        let clonedPane: TerminalPaneModel
        switch current.kind {
        case .remote(let host, let spec, let jumps):
            clonedPane = TerminalPaneModel(
                kind: .remote(host: host, spec: spec, jumpSpecs: jumps),
                database: database,
                secretStore: secretStore,
                onRequestPassword: { [weak self] req in self?.pendingPasswordPrompt = req },
                onHostKeyMismatch: { [weak self] req in self?.pendingHostKeyAlert = req },
                onDangerIntercept: { [weak self] req in self?.pendingDangerConfirm = req },
                onStatusChanged: { _ in }
            )
            tab.panes.append(clonedPane)
            tab.activePaneID = clonedPane.id
            clonedPane.start()
        case .localShell:
            clonedPane = TerminalPaneModel(
                kind: .localShell,
                database: database,
                secretStore: secretStore,
                onRequestPassword: { _ in },
                onHostKeyMismatch: { _ in },
                onDangerIntercept: { [weak self] req in self?.pendingDangerConfirm = req },
                onStatusChanged: { _ in }
            )
            tab.panes.append(clonedPane)
            tab.activePaneID = clonedPane.id
        }
    }

    func closeTab(_ tab: TerminalTabModel) {
        for pane in tab.panes {
            pane.disconnect()
        }
        tabs.removeAll { $0.id == tab.id }
        if activeTabID == tab.id {
            activeTabID = tabs.last?.id
        }
    }

    func closePane(_ pane: TerminalPaneModel, in tab: TerminalTabModel) {
        pane.disconnect()
        tab.panes.removeAll { $0.id == pane.id }
        if tab.panes.isEmpty {
            closeTab(tab)
        } else if tab.activePaneID == pane.id {
            tab.activePaneID = tab.panes[0].id
        }
    }

    /// 广播输入或单屏执行命令片段。
    func sendCommandText(_ text: String, execute: Bool) {
        guard let tab = activeTab else { return }
        let payload = execute ? (text + "\n") : text
        if tab.isBroadcastEnabled {
            for pane in tab.panes {
                pane.sendRawString(payload)
            }
        } else {
            tab.activePane?.sendRawString(payload)
        }
    }

    // MARK: - 主机 / 分组 / 片段 CRUD（可撤销）

    func saveHost(_ host: HostEntry, password: String?, privateKeyText: String?, passphrase: String?) {
        do {
            try actionEngine.perform(.upsertHost(host))
            if let pw = password, !pw.isEmpty {
                try secretStore.saveSecret(pw, account: host.id.uuidString, kind: .password)
            }
            if let key = privateKeyText, !key.isEmpty {
                try secretStore.saveSecret(key, account: host.id.uuidString, kind: .privateKey)
            }
            if let pass = passphrase, !pass.isEmpty {
                try secretStore.saveSecret(pass, account: host.id.uuidString, kind: .passphrase)
            }
            reloadAll()
        } catch {
            showBanner("保存主机失败：\(error.localizedDescription)")
        }
    }

    func deleteHost(_ host: HostEntry) {
        do {
            try actionEngine.perform(.deleteHost(host.id))
            reloadAll()
        } catch {
            showBanner("删除主机失败：\(error.localizedDescription)")
        }
    }

    func togglePin(_ host: HostEntry) {
        var copy = host
        copy.isPinned.toggle()
        _ = try? actionEngine.perform(.upsertHost(copy))
        reloadAll()
    }

    func saveGroup(_ group: HostGroup) {
        do {
            try actionEngine.perform(.upsertGroup(group))
            reloadAll()
        } catch {
            showBanner("保存分组失败：\(error.localizedDescription)")
        }
    }

    func deleteGroup(_ group: HostGroup) {
        _ = try? actionEngine.perform(.deleteGroup(group.id))
        reloadAll()
    }

    func saveSnippet(_ snippet: CommandSnippet) {
        _ = try? actionEngine.perform(.upsertSnippet(snippet))
        reloadAll()
    }

    func deleteSnippet(_ snippet: CommandSnippet) {
        _ = try? actionEngine.perform(.deleteSnippet(snippet.id))
        reloadAll()
    }

    func saveTunnel(_ rule: PortForwardRule) {
        _ = try? actionEngine.perform(.upsertPortForward(rule))
        reloadAll()
    }

    func deleteTunnel(_ rule: PortForwardRule) {
        _ = try? actionEngine.perform(.deletePortForward(rule.id))
        reloadAll()
    }

    @discardableResult
    func generateEd25519Key(name: String, comment: String) -> ManagedSSHKey? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return nil }
        let pair = SSHKeyManager.generateEd25519(comment: comment.isEmpty ? "berth@mac" : comment)
        let record = ManagedSSHKey(
            name: cleanName,
            algorithm: "Ed25519",
            publicKey: pair.publicKeyOpenSSH,
            fingerprint: pair.fingerprint
        )
        do {
            try secretStore.saveSecret(pair.privateKeyOpenSSH, account: record.id.uuidString, kind: .privateKey)
            _ = try actionEngine.perform(.upsertManagedKey(record))
            reloadAll()
            showBanner("已生成 Ed25519 密钥「\(cleanName)」并存入钥匙串")
            return record
        } catch {
            showBanner("生成密钥失败：\(error.localizedDescription)")
            return nil
        }
    }

    func deleteManagedKey(_ key: ManagedSSHKey) {
        try? secretStore.deleteSecret(account: key.id.uuidString, kind: .privateKey)
        _ = try? actionEngine.perform(.deleteManagedKey(key.id))
        reloadAll()
    }

    func deleteKnownHost(_ entry: KnownHostEntry) {
        try? database.deleteKnownHost(endpoint: entry.endpoint)
        reloadAll()
    }

    func importSystemSSHConfig() {
        let parsed = SSHConfigParser.loadDefaultSSHConfig()
        guard !parsed.isEmpty else {
            showBanner("未在 ~/.ssh/config 中发现可导入的主机条目")
            return
        }
        do {
            let count = try actionEngine.importSSHConfig(from: parsed)
            reloadAll()
            showBanner(count > 0 ? "已从 ~/.ssh/config 导入 \(count) 台主机" : "所有 ~/.ssh/config 主机均已存在")
        } catch {
            showBanner("导入失败：\(error.localizedDescription)")
        }
    }

    func undoLastWorkspaceEdit() {
        if let summary = try? actionEngine.undoLast() {
            reloadAll()
            showBanner("已撤销：\(summary)")
        }
    }

    func showBanner(_ text: String) {
        bannerMessage = text
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if bannerMessage == text {
                bannerMessage = nil
            }
        }
    }
}

struct PasswordPromptRequest: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let onSubmit: (String, Bool) -> Void
}

struct DangerConfirmRequest: Identifiable {
    let id = UUID()
    let hostTitle: String
    let match: DangerMatch
    let onConfirm: () -> Void
}

struct HostKeyMismatchRequest: Identifiable {
    let id = UUID()
    let endpoint: String
    let expectedFingerprint: String
    let actualFingerprint: String
    let onTrustNewKey: () -> Void
}
