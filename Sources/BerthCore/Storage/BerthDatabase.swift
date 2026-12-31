import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum DatabaseError: LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): "无法打开数据库：\(msg)"
        case .prepareFailed(let msg): "SQL 预处理失败：\(msg)"
        case .stepFailed(let msg): "SQL 执行失败：\(msg)"
        case .encodingFailed: "JSON 序列化失败"
        }
    }
}

/// 历史命令记录条目。
public struct CommandHistoryEntry: Sendable, Hashable, Identifiable {
    public var id: Int64
    public var hostID: UUID?
    public var command: String
    public var frequency: Int
    public var lastUsedAt: Date

    public init(id: Int64 = 0, hostID: UUID?, command: String, frequency: Int, lastUsedAt: Date) {
        self.id = id
        self.hostID = hostID
        self.command = command
        self.frequency = frequency
        self.lastUsedAt = lastUsedAt
    }
}

/// 连接审计日志（已脱敏，绝不记录密码或私钥）。
public struct ConnectionAuditEntry: Sendable, Hashable, Identifiable {
    public var id: Int64
    public var hostID: UUID?
    public var displayName: String
    public var target: String
    public var status: String
    public var createdAt: Date

    public init(id: Int64 = 0, hostID: UUID?, displayName: String, target: String, status: String, createdAt: Date) {
        self.id = id
        self.hostID = hostID
        self.displayName = displayName
        self.target = target
        self.status = status
        self.createdAt = createdAt
    }
}

/// 基于系统内置 `libsqlite3`（WAL 模式 + 事务原子提交）的本地数据库。
public final class BerthDatabase: @unchecked Sendable {
    public static let currentSchemaVersion = 1

    private let lock = NSLock()
    private var db: OpaquePointer?
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(path: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder

        if path != ":memory:" {
            let parent = URL(fileURLWithPath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let message = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
            sqlite3_close(handle)
            throw DatabaseError.openFailed(message)
        }
        self.db = handle

        try execute("PRAGMA journal_mode = WAL;")
        try execute("PRAGMA synchronous = NORMAL;")
        try execute("PRAGMA foreign_keys = ON;")
        try migrate()
        try seedDefaultSnippetsIfNeeded()
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public static func defaultDatabasePath() -> String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport
            .appendingPathComponent("Berth", isDirectory: true)
            .appendingPathComponent("berth.sqlite")
            .path
    }

    private func migrate() throws {
        try inTransaction {
            try execute("""
            CREATE TABLE IF NOT EXISTS schema_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS host_groups (
                id TEXT PRIMARY KEY,
                sort_order INTEGER NOT NULL DEFAULT 0,
                payload TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS hosts (
                id TEXT PRIMARY KEY,
                group_id TEXT,
                name TEXT NOT NULL,
                hostname TEXT NOT NULL,
                is_pinned INTEGER NOT NULL DEFAULT 0,
                last_connected_at REAL,
                payload TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS snippets (
                id TEXT PRIMARY KEY,
                category TEXT NOT NULL,
                title TEXT NOT NULL,
                payload TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS port_forwards (
                id TEXT PRIMARY KEY,
                host_id TEXT NOT NULL,
                payload TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS ssh_keys (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                payload TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS known_hosts (
                endpoint TEXT PRIMARY KEY,
                payload TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS command_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                host_id TEXT NOT NULL DEFAULT '',
                command TEXT NOT NULL,
                frequency INTEGER NOT NULL DEFAULT 1,
                last_used_at REAL NOT NULL,
                UNIQUE(host_id, command)
            );
            CREATE TABLE IF NOT EXISTS audit_log (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                host_id TEXT,
                display_name TEXT NOT NULL,
                target TEXT NOT NULL,
                status TEXT NOT NULL,
                created_at REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_hosts_group ON hosts(group_id);
            CREATE INDEX IF NOT EXISTS idx_history_host ON command_history(host_id, frequency DESC, last_used_at DESC);
            CREATE INDEX IF NOT EXISTS idx_tunnels_host ON port_forwards(host_id);
            """)
            try execute(
                "INSERT OR REPLACE INTO schema_meta (key, value) VALUES ('schemaVersion', ?);",
                bindings: [.text("\(Self.currentSchemaVersion)")]
            )
        }
    }

    private func seedDefaultSnippetsIfNeeded() throws {
        let count = try countRows(in: "snippets")
        guard count == 0 else { return }
        let defaults: [CommandSnippet] = [
            CommandSnippet(
                title: "查看系统资源与负载",
                trigger: "/sys",
                command: "uptime && free -h && df -h /",
                category: "系统巡检"
            ),
            CommandSnippet(
                title: "监听端口与进程",
                trigger: "/ports",
                command: "ss -tulpn || netstat -tulpn",
                category: "网络诊断"
            ),
            CommandSnippet(
                title: "Docker 容器实时状态",
                trigger: "/dps",
                command: "docker ps --format 'table {{.Names}}\\t{{.Status}}\\t{{.Ports}}'",
                category: "容器运维"
            ),
            CommandSnippet(
                title: "实时追踪服务日志",
                trigger: "/jlog",
                command: "journalctl -u {{service}} -f -n 100",
                category: "日志排查"
            ),
            CommandSnippet(
                title: "查找大文件（Top 20）",
                trigger: "/big",
                command: "du -ah {{path}} 2>/dev/null | sort -rh | head -n 20",
                category: "磁盘排查"
            ),
            CommandSnippet(
                title: "Nginx 配置检查并热加载",
                trigger: "/ngx",
                command: "sudo nginx -t && sudo systemctl reload nginx",
                category: "Web 服务"
            ),
        ]
        for snippet in defaults {
            try upsertSnippet(snippet)
        }
    }

    // MARK: - Groups

    public func listGroups() throws -> [HostGroup] {
        try queryPayloads("SELECT payload FROM host_groups ORDER BY sort_order ASC, rowid ASC;")
    }

    public func upsertGroup(_ group: HostGroup) throws {
        let json = try encodeJSON(group)
        try lock.withLock {
            try execute(
                "INSERT OR REPLACE INTO host_groups (id, sort_order, payload) VALUES (?, ?, ?);",
                bindings: [.text(group.id.uuidString), .int(Int64(group.sortOrder)), .text(json)]
            )
        }
    }

    public func deleteGroup(id: UUID) throws {
        try lock.withLock {
            try inTransaction {
                try execute("UPDATE hosts SET group_id = NULL WHERE group_id = ?;", bindings: [.text(id.uuidString)])
                try execute("DELETE FROM host_groups WHERE id = ?;", bindings: [.text(id.uuidString)])
            }
        }
    }

    // MARK: - Hosts

    public func listHosts() throws -> [HostEntry] {
        try queryPayloads("SELECT payload FROM hosts ORDER BY is_pinned DESC, COALESCE(last_connected_at, 0) DESC, name COLLATE NOCASE ASC;")
    }

    public func upsertHost(_ host: HostEntry) throws {
        var updated = host
        updated.updatedAt = Date()
        let json = try encodeJSON(updated)
        try lock.withLock {
            try execute(
                """
                INSERT OR REPLACE INTO hosts (id, group_id, name, hostname, is_pinned, last_connected_at, payload)
                VALUES (?, ?, ?, ?, ?, ?, ?);
                """,
                bindings: [
                    .text(updated.id.uuidString),
                    updated.groupID.map { .text($0.uuidString) } ?? .null,
                    .text(updated.name),
                    .text(updated.hostname),
                    .int(updated.isPinned ? 1 : 0),
                    updated.lastConnectedAt.map { .double($0.timeIntervalSince1970) } ?? .null,
                    .text(json),
                ]
            )
        }
    }

    public func markHostConnected(id: UUID, at date: Date = Date()) throws {
        let hosts = try listHosts()
        guard var target = hosts.first(where: { $0.id == id }) else { return }
        target.lastConnectedAt = date
        try upsertHost(target)
    }

    public func deleteHost(id: UUID) throws {
        try lock.withLock {
            try inTransaction {
                try execute("DELETE FROM port_forwards WHERE host_id = ?;", bindings: [.text(id.uuidString)])
                try execute("DELETE FROM command_history WHERE host_id = ?;", bindings: [.text(id.uuidString)])
                try execute("DELETE FROM hosts WHERE id = ?;", bindings: [.text(id.uuidString)])
            }
        }
    }

    // MARK: - Snippets

    public func listSnippets() throws -> [CommandSnippet] {
        try queryPayloads("SELECT payload FROM snippets ORDER BY category COLLATE NOCASE ASC, title COLLATE NOCASE ASC;")
    }

    public func upsertSnippet(_ snippet: CommandSnippet) throws {
        let json = try encodeJSON(snippet)
        try lock.withLock {
            try execute(
                "INSERT OR REPLACE INTO snippets (id, category, title, payload) VALUES (?, ?, ?, ?);",
                bindings: [.text(snippet.id.uuidString), .text(snippet.category), .text(snippet.title), .text(json)]
            )
        }
    }

    public func deleteSnippet(id: UUID) throws {
        try lock.withLock {
            try execute("DELETE FROM snippets WHERE id = ?;", bindings: [.text(id.uuidString)])
        }
    }

    // MARK: - Port Forwards

    public func listPortForwards(hostID: UUID? = nil) throws -> [PortForwardRule] {
        if let hostID {
            return try queryPayloads(
                "SELECT payload FROM port_forwards WHERE host_id = ? ORDER BY rowid ASC;",
                bindings: [.text(hostID.uuidString)]
            )
        }
        return try queryPayloads("SELECT payload FROM port_forwards ORDER BY rowid ASC;")
    }

    public func upsertPortForward(_ rule: PortForwardRule) throws {
        let json = try encodeJSON(rule)
        try lock.withLock {
            try execute(
                "INSERT OR REPLACE INTO port_forwards (id, host_id, payload) VALUES (?, ?, ?);",
                bindings: [.text(rule.id.uuidString), .text(rule.hostID.uuidString), .text(json)]
            )
        }
    }

    public func deletePortForward(id: UUID) throws {
        try lock.withLock {
            try execute("DELETE FROM port_forwards WHERE id = ?;", bindings: [.text(id.uuidString)])
        }
    }

    // MARK: - Managed SSH Keys

    public func listManagedKeys() throws -> [ManagedSSHKey] {
        try queryPayloads("SELECT payload FROM ssh_keys ORDER BY rowid DESC;")
    }

    public func upsertManagedKey(_ key: ManagedSSHKey) throws {
        let json = try encodeJSON(key)
        try lock.withLock {
            try execute(
                "INSERT OR REPLACE INTO ssh_keys (id, name, payload) VALUES (?, ?, ?);",
                bindings: [.text(key.id.uuidString), .text(key.name), .text(json)]
            )
        }
    }

    public func deleteManagedKey(id: UUID) throws {
        try lock.withLock {
            try execute("DELETE FROM ssh_keys WHERE id = ?;", bindings: [.text(id.uuidString)])
        }
    }

    // MARK: - Known Hosts (TOFU)

    public func listKnownHosts() throws -> [KnownHostEntry] {
        try queryPayloads("SELECT payload FROM known_hosts ORDER BY endpoint COLLATE NOCASE ASC;")
    }

    public func findKnownHost(endpoint: String) throws -> KnownHostEntry? {
        try queryPayloads("SELECT payload FROM known_hosts WHERE endpoint = ? LIMIT 1;", bindings: [.text(endpoint)]).first
    }

    public func upsertKnownHost(_ entry: KnownHostEntry) throws {
        let json = try encodeJSON(entry)
        try lock.withLock {
            try execute(
                "INSERT OR REPLACE INTO known_hosts (endpoint, payload) VALUES (?, ?);",
                bindings: [.text(entry.endpoint), .text(json)]
            )
        }
    }

    public func deleteKnownHost(endpoint: String) throws {
        try lock.withLock {
            try execute("DELETE FROM known_hosts WHERE endpoint = ?;", bindings: [.text(endpoint)])
        }
    }

    // MARK: - Command History

    public func recordCommand(_ rawCommand: String, hostID: UUID?, at date: Date = Date()) throws {
        let command = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard command.count >= 2, command.count <= 1024 else { return }
        // 过滤明显含秘密的指令，防止把密码或 token 写进本地历史库
        let lowered = command.lowercased()
        if lowered.contains("password=") || lowered.contains("token=") || lowered.contains("secret=") || lowered.contains("export aws_") {
            return
        }
        let hostKey = hostID?.uuidString ?? ""
        let ts = date.timeIntervalSince1970
        try lock.withLock {
            try execute(
                """
                INSERT INTO command_history (host_id, command, frequency, last_used_at)
                VALUES (?, ?, 1, ?)
                ON CONFLICT(host_id, command) DO UPDATE SET
                    frequency = frequency + 1,
                    last_used_at = excluded.last_used_at;
                """,
                bindings: [.text(hostKey), .text(command), .double(ts)]
            )
        }
    }

    public func listCommandHistory(hostID: UUID?, limit: Int = 300) throws -> [CommandHistoryEntry] {
        try lock.withLock {
            let sql: String
            let bindings: [SQLiteValue]
            if let hostID {
                sql = """
                SELECT id, host_id, command, frequency, last_used_at
                FROM command_history
                WHERE host_id = ? OR host_id = ''
                ORDER BY (CASE WHEN host_id = ? THEN 1 ELSE 0 END) DESC, frequency DESC, last_used_at DESC
                LIMIT ?;
                """
                bindings = [.text(hostID.uuidString), .text(hostID.uuidString), .int(Int64(limit))]
            } else {
                sql = """
                SELECT id, host_id, command, frequency, last_used_at
                FROM command_history
                ORDER BY frequency DESC, last_used_at DESC
                LIMIT ?;
                """
                bindings = [.int(Int64(limit))]
            }

            let stmt = try prepare(sql, bindings: bindings)
            defer { sqlite3_finalize(stmt) }
            var results: [CommandHistoryEntry] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = sqlite3_column_int64(stmt, 0)
                let hostStr = columnString(stmt, 1)
                let cmd = columnString(stmt, 2)
                let freq = Int(sqlite3_column_int64(stmt, 3))
                let ts = sqlite3_column_double(stmt, 4)
                results.append(CommandHistoryEntry(
                    id: id,
                    hostID: UUID(uuidString: hostStr),
                    command: cmd,
                    frequency: freq,
                    lastUsedAt: Date(timeIntervalSince1970: ts)
                ))
            }
            return results
        }
    }

    // MARK: - Audit Log

    public func appendAudit(hostID: UUID?, displayName: String, target: String, status: String) throws {
        try lock.withLock {
            try execute(
                "INSERT INTO audit_log (host_id, display_name, target, status, created_at) VALUES (?, ?, ?, ?, ?);",
                bindings: [
                    hostID.map { .text($0.uuidString) } ?? .null,
                    .text(displayName),
                    .text(target),
                    .text(status),
                    .double(Date().timeIntervalSince1970),
                ]
            )
        }
    }

    public func listAuditLog(limit: Int = 50) throws -> [ConnectionAuditEntry] {
        try lock.withLock {
            let stmt = try prepare(
                "SELECT id, host_id, display_name, target, status, created_at FROM audit_log ORDER BY id DESC LIMIT ?;",
                bindings: [.int(Int64(limit))]
            )
            defer { sqlite3_finalize(stmt) }
            var entries: [ConnectionAuditEntry] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                entries.append(ConnectionAuditEntry(
                    id: sqlite3_column_int64(stmt, 0),
                    hostID: columnOptionalString(stmt, 1).flatMap(UUID.init(uuidString:)),
                    displayName: columnString(stmt, 2),
                    target: columnString(stmt, 3),
                    status: columnString(stmt, 4),
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
                ))
            }
            return entries
        }
    }

    // MARK: - Archive Export / Import

    public func exportArchive() throws -> WorkspaceArchive {
        WorkspaceArchive(
            groups: try listGroups(),
            hosts: try listHosts(),
            snippets: try listSnippets(),
            tunnels: try listPortForwards(),
            keys: try listManagedKeys()
        )
    }

    public func importArchive(_ archive: WorkspaceArchive) throws {
        for group in archive.groups { try upsertGroup(group) }
        for host in archive.hosts { try upsertHost(host) }
        for snippet in archive.snippets { try upsertSnippet(snippet) }
        for tunnel in archive.tunnels { try upsertPortForward(tunnel) }
        for key in archive.keys { try upsertManagedKey(key) }
    }

    // MARK: - SQLite Helpers

    private enum SQLiteValue {
        case text(String)
        case int(Int64)
        case double(Double)
        case null
    }

    private func inTransaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try body()
            try execute("COMMIT TRANSACTION;")
        } catch {
            try? execute("ROLLBACK TRANSACTION;")
            throw error
        }
    }

    private func execute(_ sql: String, bindings: [SQLiteValue] = []) throws {
        guard let db else { throw DatabaseError.openFailed("数据库句柄已关闭") }
        if bindings.isEmpty {
            var errMsg: UnsafeMutablePointer<CChar>?
            if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
                let message = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
                sqlite3_free(errMsg)
                throw DatabaseError.stepFailed(message)
            }
            return
        }
        let stmt = try prepare(sql, bindings: bindings)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw DatabaseError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func prepare(_ sql: String, bindings: [SQLiteValue]) throws -> OpaquePointer {
        guard let db else { throw DatabaseError.openFailed("数据库句柄已关闭") }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        for (idx, val) in bindings.enumerated() {
            let pos = Int32(idx + 1)
            switch val {
            case .text(let s):
                sqlite3_bind_text(stmt, pos, s, -1, sqliteTransient)
            case .int(let n):
                sqlite3_bind_int64(stmt, pos, n)
            case .double(let d):
                sqlite3_bind_double(stmt, pos, d)
            case .null:
                sqlite3_bind_null(stmt, pos)
            }
        }
        return stmt
    }

    private func queryPayloads<T: Decodable>(_ sql: String, bindings: [SQLiteValue] = []) throws -> [T] {
        try lock.withLock {
            let stmt = try prepare(sql, bindings: bindings)
            defer { sqlite3_finalize(stmt) }
            var items: [T] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let json = columnString(stmt, 0)
                if let data = json.data(using: .utf8), let decoded = try? decoder.decode(T.self, from: data) {
                    items.append(decoded)
                }
            }
            return items
        }
    }

    private func countRows(in table: String) throws -> Int {
        try lock.withLock {
            let stmt = try prepare("SELECT COUNT(*) FROM \(table);", bindings: [])
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
            return Int(sqlite3_column_int64(stmt, 0))
        }
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        guard let str = String(data: data, encoding: .utf8) else {
            throw DatabaseError.encodingFailed
        }
        return str
    }

    private func columnString(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: ptr)
    }

    private func columnOptionalString(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return columnString(stmt, index)
    }
}
