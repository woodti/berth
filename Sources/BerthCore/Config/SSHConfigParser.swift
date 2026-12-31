import Foundation

/// 解析 `~/.ssh/config` 与直连字符串（例如 `root@10.0.1.8 -p 2222`），无缝兼容 OpenSSH 现有配置。
public struct ParsedSSHHostConfig: Sendable, Hashable {
    public var alias: String
    public var hostname: String
    public var user: String?
    public var port: Int?
    public var identityFile: String?
    public var proxyJump: String?

    public init(
        alias: String,
        hostname: String,
        user: String? = nil,
        port: Int? = nil,
        identityFile: String? = nil,
        proxyJump: String? = nil
    ) {
        self.alias = alias
        self.hostname = hostname
        self.user = user
        self.port = port
        self.identityFile = identityFile
        self.proxyJump = proxyJump
    }
}

public enum SSHConfigParser {
    public static func parse(contents: String) -> [ParsedSSHHostConfig] {
        var hosts: [ParsedSSHHostConfig] = []
        var activeAliases: [String] = []
        var hostname: String?
        var user: String?
        var port: Int?
        var identityFile: String?
        var proxyJump: String?

        func flush() {
            guard !activeAliases.isEmpty else { return }
            for alias in activeAliases {
                // 跳过纯通配符全局段落（例如 Host *）
                if alias.contains("*") || alias.contains("?") || alias.hasPrefix("!") {
                    continue
                }
                let resolvedHost = hostname ?? alias
                hosts.append(ParsedSSHHostConfig(
                    alias: alias,
                    hostname: resolvedHost,
                    user: user,
                    port: port,
                    identityFile: identityFile.map { expandTilde($0) },
                    proxyJump: proxyJump
                ))
            }
            activeAliases = []
            hostname = nil
            user = nil
            port = nil
            identityFile = nil
            proxyJump = nil
        }

        for rawLine in contents.components(separatedBy: .newlines) {
            let trimmed = stripComment(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            guard let (key, value) = splitDirective(trimmed) else { continue }
            switch key.lowercased() {
            case "host":
                flush()
                activeAliases = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            case "hostname":
                if hostname == nil { hostname = value }
            case "user":
                if user == nil { user = value }
            case "port":
                if port == nil { port = Int(value) }
            case "identityfile":
                if identityFile == nil { identityFile = value }
            case "proxyjump":
                if proxyJump == nil { proxyJump = value }
            default:
                break
            }
        }
        flush()
        return hosts
    }

    public static func loadDefaultSSHConfig(path: String = ("~/.ssh/config" as NSString).expandingTildeInPath) -> [ParsedSSHHostConfig] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return []
        }
        return parse(contents: text)
    }

    /// 解析 Quick Connect 输入，例如 `deploy@prod.example.com:2222` 或 `ssh -p 2222 root@10.0.0.8`。
    public static func parseQuickConnect(_ input: String, defaultUser: String = NSUserName()) -> (username: String, hostname: String, port: Int)? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if tokens.first == "ssh" { tokens.removeFirst() }

        var port: Int?
        var target: String?
        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            if token == "-p", i + 1 < tokens.count, let parsed = Int(tokens[i + 1]) {
                port = parsed
                i += 2
                continue
            }
            if token.hasPrefix("-p"), token.count > 2, let parsed = Int(String(token.dropFirst(2))) {
                port = parsed
                i += 1
                continue
            }
            if !token.hasPrefix("-") && target == nil {
                target = token
            }
            i += 1
        }

        guard let rawTarget = target, !rawTarget.isEmpty else { return nil }

        var username = defaultUser
        var hostPart = rawTarget
        if let atIndex = rawTarget.lastIndex(of: "@") {
            let u = String(rawTarget[..<atIndex])
            let h = String(rawTarget[rawTarget.index(after: atIndex)...])
            if !u.isEmpty { username = u }
            hostPart = h
        }

        // 支持 host:port 写法（排除 IPv6 多冒号）
        if let colonIndex = hostPart.lastIndex(of: ":"),
           hostPart.firstIndex(of: ":") == colonIndex,
           let parsed = Int(String(hostPart[hostPart.index(after: colonIndex)...])) {
            port = port ?? parsed
            hostPart = String(hostPart[..<colonIndex])
        }

        guard !hostPart.isEmpty else { return nil }
        return (username, hostPart, port ?? 22)
    }

    private static func stripComment(_ line: String) -> String {
        var inQuotes = false
        for (idx, ch) in line.enumerated() {
            if ch == "\"" { inQuotes.toggle() }
            if ch == "#" && !inQuotes {
                return String(line.prefix(idx))
            }
        }
        return line
    }

    private static func splitDirective(_ line: String) -> (String, String)? {
        if let eq = line.firstIndex(of: "="),
           !line[..<eq].contains(where: { $0.isWhitespace }) {
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let val = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            return (key, stripSurroundingQuotes(val))
        }
        let parts = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard parts.count == 2 else { return nil }
        return (String(parts[0]), stripSurroundingQuotes(String(parts[1]).trimmingCharacters(in: .whitespaces)))
    }

    private static func stripSurroundingQuotes(_ s: String) -> String {
        guard s.count >= 2, s.first == "\"", s.last == "\"" else { return s }
        return String(s.dropFirst().dropLast())
    }

    private static func expandTilde(_ path: String) -> String {
        (path as NSString).expandingTildeInPath
    }
}
