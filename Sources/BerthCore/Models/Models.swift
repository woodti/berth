import Foundation

/// 主机所属环境，决定标签页环境圆点颜色与高危命令二次确认策略。
public enum HostEnvironment: String, Sendable, Codable, CaseIterable, Identifiable {
    case development
    case staging
    case production
    case sandbox

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .development: "开发"
        case .staging: "预发"
        case .production: "生产"
        case .sandbox: "测试"
        }
    }

    public var requiresDangerGuard: Bool {
        self == .production
    }
}

/// 认证方式（只保存引用与标识，密码与私钥全文只进 macOS Keychain）。
public enum AuthMethod: String, Sendable, Codable, CaseIterable, Identifiable {
    case agent
    case privateKeyFile
    case keychainKey
    case password

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .agent: "SSH Agent"
        case .privateKeyFile: "本地私钥文件"
        case .keychainKey: "钥匙串托管私钥"
        case .password: "密码（钥匙串）"
        }
    }
}

/// 主机分组，支持分组级凭据与跳板机继承（参考 Royal TSX）。
public struct HostGroup: Sendable, Codable, Identifiable, Hashable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var iconName: String
    public var defaultUsername: String?
    public var defaultPort: Int?
    public var defaultAuthMethod: AuthMethod?
    public var defaultPrivateKeyPath: String?
    public var defaultCredentialID: UUID?
    public var defaultJumpHostID: UUID?
    public var sortOrder: Int
    public var metadata: [String: JSONValue]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        id: UUID = UUID(),
        name: String,
        iconName: String = "folder",
        defaultUsername: String? = nil,
        defaultPort: Int? = nil,
        defaultAuthMethod: AuthMethod? = nil,
        defaultPrivateKeyPath: String? = nil,
        defaultCredentialID: UUID? = nil,
        defaultJumpHostID: UUID? = nil,
        sortOrder: Int = 0,
        metadata: [String: JSONValue] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.iconName = iconName
        self.defaultUsername = defaultUsername
        self.defaultPort = defaultPort
        self.defaultAuthMethod = defaultAuthMethod
        self.defaultPrivateKeyPath = defaultPrivateKeyPath
        self.defaultCredentialID = defaultCredentialID
        self.defaultJumpHostID = defaultJumpHostID
        self.sortOrder = sortOrder
        self.metadata = metadata
    }
}

/// 远端主机配置。
public struct HostEntry: Sendable, Codable, Identifiable, Hashable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var groupID: UUID?
    public var name: String
    public var hostname: String
    public var port: Int?
    public var username: String?
    public var authMethod: AuthMethod?
    public var privateKeyPath: String?
    public var credentialID: UUID?
    public var jumpHostID: UUID?
    public var environment: HostEnvironment
    public var tags: [String]
    public var isPinned: Bool
    public var startupCommand: String?
    public var persistTmuxSession: Bool
    public var keepAliveIntervalSeconds: Int
    public var lastConnectedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date
    public var metadata: [String: JSONValue]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        id: UUID = UUID(),
        groupID: UUID? = nil,
        name: String,
        hostname: String,
        port: Int? = nil,
        username: String? = nil,
        authMethod: AuthMethod? = nil,
        privateKeyPath: String? = nil,
        credentialID: UUID? = nil,
        jumpHostID: UUID? = nil,
        environment: HostEnvironment = .development,
        tags: [String] = [],
        isPinned: Bool = false,
        startupCommand: String? = nil,
        persistTmuxSession: Bool = false,
        keepAliveIntervalSeconds: Int = 30,
        lastConnectedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        metadata: [String: JSONValue] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.groupID = groupID
        self.name = name
        self.hostname = hostname
        self.port = port
        self.username = username
        self.authMethod = authMethod
        self.privateKeyPath = privateKeyPath
        self.credentialID = credentialID
        self.jumpHostID = jumpHostID
        self.environment = environment
        self.tags = tags
        self.isPinned = isPinned
        self.startupCommand = startupCommand
        self.persistTmuxSession = persistTmuxSession
        self.keepAliveIntervalSeconds = keepAliveIntervalSeconds
        self.lastConnectedAt = lastConnectedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.metadata = metadata
    }
}

/// 继承解析后的最终有效连接参数（主机覆写分组默认值，再回落系统默认）。
public struct ResolvedConnectionSpec: Sendable, Hashable {
    public var hostID: UUID
    public var displayName: String
    public var hostname: String
    public var port: Int
    public var username: String
    public var authMethod: AuthMethod
    public var privateKeyPath: String?
    public var credentialID: UUID?
    public var jumpHostID: UUID?
    public var environment: HostEnvironment
    public var startupCommand: String?
    public var persistTmuxSession: Bool
    public var keepAliveIntervalSeconds: Int

    public static func resolve(host: HostEntry, group: HostGroup?, fallbackUsername: String = NSUserName()) -> ResolvedConnectionSpec {
        ResolvedConnectionSpec(
            hostID: host.id,
            displayName: host.name.isEmpty ? host.hostname : host.name,
            hostname: host.hostname,
            port: host.port ?? group?.defaultPort ?? 22,
            username: (host.username?.isEmpty == false ? host.username : nil)
                ?? (group?.defaultUsername?.isEmpty == false ? group?.defaultUsername : nil)
                ?? fallbackUsername,
            authMethod: host.authMethod ?? group?.defaultAuthMethod ?? .agent,
            privateKeyPath: host.privateKeyPath ?? group?.defaultPrivateKeyPath,
            credentialID: host.credentialID ?? group?.defaultCredentialID,
            jumpHostID: host.jumpHostID ?? group?.defaultJumpHostID,
            environment: host.environment,
            startupCommand: host.startupCommand,
            persistTmuxSession: host.persistTmuxSession,
            keepAliveIntervalSeconds: max(0, host.keepAliveIntervalSeconds)
        )
    }
}

/// 端口转发类型。
public enum TunnelKind: String, Sendable, Codable, CaseIterable, Identifiable {
    case local
    case remote
    case dynamicSOCKS

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .local: "本地转发 (-L)"
        case .remote: "远端转发 (-R)"
        case .dynamicSOCKS: "SOCKS5 代理 (-D)"
        }
    }
}

/// 端口转发规则。
public struct PortForwardRule: Sendable, Codable, Identifiable, Hashable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var hostID: UUID
    public var name: String
    public var kind: TunnelKind
    public var bindHost: String
    public var localPort: Int
    public var targetHost: String
    public var targetPort: Int
    public var autoStart: Bool
    public var metadata: [String: JSONValue]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        id: UUID = UUID(),
        hostID: UUID,
        name: String,
        kind: TunnelKind = .local,
        bindHost: String = "127.0.0.1",
        localPort: Int,
        targetHost: String = "127.0.0.1",
        targetPort: Int = 80,
        autoStart: Bool = false,
        metadata: [String: JSONValue] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.hostID = hostID
        self.name = name
        self.kind = kind
        self.bindHost = bindHost
        self.localPort = localPort
        self.targetHost = targetHost
        self.targetPort = targetPort
        self.autoStart = autoStart
        self.metadata = metadata
    }
}

/// 快捷命令片段，支持 `{{变量}}` 占位符。
public struct CommandSnippet: Sendable, Codable, Identifiable, Hashable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var title: String
    public var trigger: String
    public var command: String
    public var category: String
    public var autoExecute: Bool
    public var metadata: [String: JSONValue]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        id: UUID = UUID(),
        title: String,
        trigger: String,
        command: String,
        category: String = "通用运维",
        autoExecute: Bool = false,
        metadata: [String: JSONValue] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.trigger = trigger
        self.command = command
        self.category = category
        self.autoExecute = autoExecute
        self.metadata = metadata
    }

    /// 提取命令中的 `{{var}}` 占位符列表（保持顺序并去重）。
    public var placeholders: [String] {
        var result: [String] = []
        var seen: Set<String> = []
        let pattern = #"\{\{\s*([A-Za-z0-9_.-]+)\s*\}\}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(command.startIndex..<command.endIndex, in: command)
        for match in regex.matches(in: command, range: nsRange) {
            if let r = Range(match.range(at: 1), in: command) {
                let name = String(command[r])
                if seen.insert(name).inserted {
                    result.append(name)
                }
            }
        }
        return result
    }

    public func render(values: [String: String]) -> String {
        var output = command
        for (key, value) in values {
            output = output.replacingOccurrences(of: "{{\(key)}}", with: value)
            output = output.replacingOccurrences(of: "{{ \(key) }}", with: value)
        }
        return output
    }
}

/// 终端状态与 Agent 感知状态（参考 tty7）。
public enum AgentActivityState: String, Sendable, Codable, Hashable {
    case idle
    case running
    case waitingInput
    case completed

    public var label: String {
        switch self {
        case .idle: "空闲"
        case .running: "执行中"
        case .waitingInput: "等待输入"
        case .completed: "已完成"
        }
    }
}

/// 钥匙串托管的 SSH 密钥元数据（私钥正文独占存 macOS Keychain）。
public struct ManagedSSHKey: Sendable, Codable, Identifiable, Hashable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var algorithm: String
    public var publicKey: String
    public var fingerprint: String
    public var createdAt: Date
    public var metadata: [String: JSONValue]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        id: UUID = UUID(),
        name: String,
        algorithm: String = "Ed25519",
        publicKey: String,
        fingerprint: String,
        createdAt: Date = Date(),
        metadata: [String: JSONValue] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.algorithm = algorithm
        self.publicKey = publicKey
        self.fingerprint = fingerprint
        self.createdAt = createdAt
        self.metadata = metadata
    }
}

/// 已知主机公钥指纹记录（TOFU 防中间人劫持）。
public struct KnownHostEntry: Sendable, Codable, Identifiable, Hashable {
    public var id: String { endpoint }
    public var endpoint: String
    public var publicKey: String
    public var fingerprint: String
    public var firstSeenAt: Date
    public var lastSeenAt: Date

    public init(
        endpoint: String,
        publicKey: String,
        fingerprint: String,
        firstSeenAt: Date = Date(),
        lastSeenAt: Date = Date()
    ) {
        self.endpoint = endpoint
        self.publicKey = publicKey
        self.fingerprint = fingerprint
        self.firstSeenAt = firstSeenAt
        self.lastSeenAt = lastSeenAt
    }
}

/// 导出/导入工作区归档（不含任何 Keychain 密码与私钥）。
public struct WorkspaceArchive: Sendable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var exportedAt: Date
    public var groups: [HostGroup]
    public var hosts: [HostEntry]
    public var snippets: [CommandSnippet]
    public var tunnels: [PortForwardRule]
    public var keys: [ManagedSSHKey]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        exportedAt: Date = Date(),
        groups: [HostGroup],
        hosts: [HostEntry],
        snippets: [CommandSnippet],
        tunnels: [PortForwardRule],
        keys: [ManagedSSHKey] = []
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.groups = groups
        self.hosts = hosts
        self.snippets = snippets
        self.tunnels = tunnels
        self.keys = keys
    }
}
