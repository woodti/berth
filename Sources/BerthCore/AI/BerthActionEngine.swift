import Foundation

/// 结构化、可撤销的工作区操作（AI、CLI、GUI 命令面板共用同一套核心接口）。
public enum BerthAction: Sendable, Codable {
    case upsertGroup(HostGroup)
    case deleteGroup(UUID)
    case upsertHost(HostEntry)
    case deleteHost(UUID)
    case upsertSnippet(CommandSnippet)
    case deleteSnippet(UUID)
    case upsertPortForward(PortForwardRule)
    case deletePortForward(UUID)
    case upsertManagedKey(ManagedSSHKey)
    case deleteManagedKey(UUID)
}

public struct BerthActionReceipt: Sendable {
    public var summary: String
    public var undoActions: [BerthAction]

    public init(summary: String, undoActions: [BerthAction]) {
        self.summary = summary
        self.undoActions = undoActions
    }
}

public final class BerthActionEngine: @unchecked Sendable {
    private let database: BerthDatabase
    private let lock = NSLock()
    private var undoStack: [BerthActionReceipt] = []
    private var redoStack: [BerthActionReceipt] = []

    public init(database: BerthDatabase) {
        self.database = database
    }

    public var canUndo: Bool { lock.withLock { !undoStack.isEmpty } }
    public var canRedo: Bool { lock.withLock { !redoStack.isEmpty } }

    @discardableResult
    public func perform(_ action: BerthAction) throws -> BerthActionReceipt {
        let receipt = try apply(action)
        lock.withLock {
            undoStack.append(receipt)
            redoStack.removeAll()
        }
        return receipt
    }

    @discardableResult
    public func undoLast() throws -> String? {
        guard let receipt = lock.withLock({ undoStack.popLast() }) else { return nil }
        var redoActions: [BerthAction] = []
        for inverse in receipt.undoActions.reversed() {
            let applied = try apply(inverse)
            redoActions.append(contentsOf: applied.undoActions)
        }
        lock.withLock {
            redoStack.append(BerthActionReceipt(summary: receipt.summary, undoActions: redoActions))
        }
        return receipt.summary
    }

    @discardableResult
    public func redoLast() throws -> String? {
        guard let receipt = lock.withLock({ redoStack.popLast() }) else { return nil }
        var undoActions: [BerthAction] = []
        for action in receipt.undoActions.reversed() {
            let applied = try apply(action)
            undoActions.append(contentsOf: applied.undoActions)
        }
        lock.withLock {
            undoStack.append(BerthActionReceipt(summary: receipt.summary, undoActions: undoActions))
        }
        return receipt.summary
    }

    /// 一键导入 `~/.ssh/config`，自动去重并保留撤销能力。
    @discardableResult
    public func importSSHConfig(from configs: [ParsedSSHHostConfig], groupID: UUID? = nil) throws -> Int {
        let existingHosts = try database.listHosts()
        let existingPairs = Set(existingHosts.map { "\($0.hostname)::\($0.port ?? 22)::\($0.username ?? "")" })
        var importedCount = 0
        var undoActions: [BerthAction] = []

        for item in configs {
            let key = "\(item.hostname)::\(item.port ?? 22)::\(item.user ?? "")"
            if existingPairs.contains(key) { continue }
            let entry = HostEntry(
                groupID: groupID,
                name: item.alias,
                hostname: item.hostname,
                port: item.port,
                username: item.user,
                authMethod: item.identityFile == nil ? .agent : .privateKeyFile,
                privateKeyPath: item.identityFile,
                environment: .development,
                tags: ["ssh-config"]
            )
            try database.upsertHost(entry)
            undoActions.append(.deleteHost(entry.id))
            importedCount += 1
        }

        if !undoActions.isEmpty {
            lock.withLock {
                undoStack.append(BerthActionReceipt(summary: "导入 \(importedCount) 台 ~/.ssh/config 主机", undoActions: undoActions))
                redoStack.removeAll()
            }
        }
        return importedCount
    }

    private func apply(_ action: BerthAction) throws -> BerthActionReceipt {
        switch action {
        case .upsertGroup(let group):
            let previous = try database.listGroups().first(where: { $0.id == group.id })
            try database.upsertGroup(group)
            let inverse: [BerthAction] = previous.map { [.upsertGroup($0)] } ?? [.deleteGroup(group.id)]
            return BerthActionReceipt(summary: "保存分组「\(group.name)」", undoActions: inverse)

        case .deleteGroup(let id):
            let previous = try database.listGroups().first(where: { $0.id == id })
            try database.deleteGroup(id: id)
            let inverse: [BerthAction] = previous.map { [.upsertGroup($0)] } ?? []
            return BerthActionReceipt(summary: "删除分组", undoActions: inverse)

        case .upsertHost(let host):
            let previous = try database.listHosts().first(where: { $0.id == host.id })
            try database.upsertHost(host)
            let inverse: [BerthAction] = previous.map { [.upsertHost($0)] } ?? [.deleteHost(host.id)]
            return BerthActionReceipt(summary: "保存主机「\(host.name)」", undoActions: inverse)

        case .deleteHost(let id):
            let previousHost = try database.listHosts().first(where: { $0.id == id })
            let previousTunnels = try database.listPortForwards(hostID: id)
            try database.deleteHost(id: id)
            var inverse: [BerthAction] = []
            if let previousHost { inverse.append(.upsertHost(previousHost)) }
            inverse.append(contentsOf: previousTunnels.map { .upsertPortForward($0) })
            return BerthActionReceipt(summary: "删除主机", undoActions: inverse)

        case .upsertSnippet(let snippet):
            let previous = try database.listSnippets().first(where: { $0.id == snippet.id })
            try database.upsertSnippet(snippet)
            let inverse: [BerthAction] = previous.map { [.upsertSnippet($0)] } ?? [.deleteSnippet(snippet.id)]
            return BerthActionReceipt(summary: "保存片段「\(snippet.title)」", undoActions: inverse)

        case .deleteSnippet(let id):
            let previous = try database.listSnippets().first(where: { $0.id == id })
            try database.deleteSnippet(id: id)
            let inverse: [BerthAction] = previous.map { [.upsertSnippet($0)] } ?? []
            return BerthActionReceipt(summary: "删除片段", undoActions: inverse)

        case .upsertPortForward(let rule):
            let previous = try database.listPortForwards().first(where: { $0.id == rule.id })
            try database.upsertPortForward(rule)
            let inverse: [BerthAction] = previous.map { [.upsertPortForward($0)] } ?? [.deletePortForward(rule.id)]
            return BerthActionReceipt(summary: "保存端口转发「\(rule.name)」", undoActions: inverse)

        case .deletePortForward(let id):
            let previous = try database.listPortForwards().first(where: { $0.id == id })
            try database.deletePortForward(id: id)
            let inverse: [BerthAction] = previous.map { [.upsertPortForward($0)] } ?? []
            return BerthActionReceipt(summary: "删除端口转发", undoActions: inverse)

        case .upsertManagedKey(let key):
            let previous = try database.listManagedKeys().first(where: { $0.id == key.id })
            try database.upsertManagedKey(key)
            let inverse: [BerthAction] = previous.map { [.upsertManagedKey($0)] } ?? [.deleteManagedKey(key.id)]
            return BerthActionReceipt(summary: "保存密钥「\(key.name)」", undoActions: inverse)

        case .deleteManagedKey(let id):
            let previous = try database.listManagedKeys().first(where: { $0.id == id })
            try database.deleteManagedKey(id: id)
            let inverse: [BerthAction] = previous.map { [.upsertManagedKey($0)] } ?? []
            return BerthActionReceipt(summary: "删除密钥", undoActions: inverse)
        }
    }
}
