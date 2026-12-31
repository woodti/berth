import Foundation

/// 补全来源分类，用于界面角标区分。
public enum CompletionSource: String, Sendable, Hashable {
    case history
    case spec
    case snippet
    case remotePath

    public var badgeText: String {
        switch self {
        case .history: "历史"
        case .spec: "命令"
        case .snippet: "片段"
        case .remotePath: "远端路径"
        }
    }
}

/// 单条补全建议。
public struct CompletionCandidate: Sendable, Hashable, Identifiable {
    public var id: String { "\(source.rawValue)::\(insertText)::\(displayText)" }
    public var source: CompletionSource
    public var displayText: String
    public var insertText: String
    public var ghostSuffix: String?
    public var detail: String
    public var score: Int

    public init(
        source: CompletionSource,
        displayText: String,
        insertText: String,
        ghostSuffix: String? = nil,
        detail: String,
        score: Int
    ) {
        self.source = source
        self.displayText = displayText
        self.insertText = insertText
        self.ghostSuffix = ghostSuffix
        self.detail = detail
        self.score = score
    }
}

/// 基于「主机历史 + 运维 Spec + Snippets + SFTP 远端路径」的 4 层融合补全引擎。
public enum CompletionEngine {
    public static func suggest(
        line: String,
        history: [CommandHistoryEntry],
        snippets: [CommandSnippet],
        remoteEntries: [String] = [],
        maxResults: Int = 8
    ) -> [CompletionCandidate] {
        let trimmedLeft = String(line.drop(while: { $0.isWhitespace }))
        guard !trimmedLeft.isEmpty else { return [] }

        var candidates: [CompletionCandidate] = []
        var seenInserts: Set<String> = []

        func add(_ candidate: CompletionCandidate) {
            if seenInserts.insert(candidate.insertText).inserted {
                candidates.append(candidate)
            }
        }

        // 1. Snippets 快捷片段（以 `/` 开头优先，也支持关键词匹配）
        for snippet in snippets {
            let triggerMatch = snippet.trigger.lowercased().hasPrefix(trimmedLeft.lowercased())
            let titleScore = FuzzyMatcher.score(query: trimmedLeft, target: snippet.title)
            if triggerMatch || (trimmedLeft.count >= 2 && titleScore >= 400) {
                let score = triggerMatch ? 950 - snippet.trigger.count : titleScore
                let ghost = snippet.command.hasPrefix(trimmedLeft)
                    ? String(snippet.command.dropFirst(trimmedLeft.count))
                    : nil
                add(CompletionCandidate(
                    source: .snippet,
                    displayText: "\(snippet.trigger)  \(snippet.title)",
                    insertText: snippet.command,
                    ghostSuffix: ghost,
                    detail: snippet.command,
                    score: score
                ))
            }
        }

        // 2. 远端 SFTP 路径补全（当最后一个 token 包含 `/` 或 `./`）
        if let pathContext = extractPathToken(from: trimmedLeft) {
            let prefixLower = pathContext.leafPrefix.lowercased()
            for entry in remoteEntries {
                let entryName = entry.hasSuffix("/") ? String(entry.dropLast()) : entry
                guard prefixLower.isEmpty || entryName.lowercased().hasPrefix(prefixLower) else { continue }
                let suffix = String(entry.dropFirst(pathContext.leafPrefix.count))
                let fullLine = pathContext.beforeLeaf + entry
                add(CompletionCandidate(
                    source: .remotePath,
                    displayText: entry,
                    insertText: fullLine,
                    ghostSuffix: suffix.isEmpty ? nil : suffix,
                    detail: pathContext.directory,
                    score: 880 - entry.count
                ))
            }
        }

        // 3. 主机历史记忆（优先匹配前缀，其次高分模糊）
        let lowerLine = trimmedLeft.lowercased()
        for item in history {
            let cmdLower = item.command.lowercased()
            if cmdLower.hasPrefix(lowerLine), cmdLower != lowerLine {
                let ghost = String(item.command.dropFirst(trimmedLeft.count))
                let score = 820 + min(item.frequency * 8, 120)
                add(CompletionCandidate(
                    source: .history,
                    displayText: item.command,
                    insertText: item.command,
                    ghostSuffix: ghost,
                    detail: "已执行 \(item.frequency) 次",
                    score: score
                ))
            }
        }

        // 4. 内置运维命令 Spec（根命令 & 子命令）
        let parts = trimmedLeft.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 1 {
            for root in CommandSpecCatalog.roots where root.command.hasPrefix(lowerLine) && root.command != lowerLine {
                let ghost = String(root.command.dropFirst(trimmedLeft.count))
                add(CompletionCandidate(
                    source: .spec,
                    displayText: root.command,
                    insertText: root.command + " ",
                    ghostSuffix: ghost + " ",
                    detail: root.summary,
                    score: 720 - root.command.count
                ))
            }
        } else if let root = CommandSpecCatalog.rootIndex[parts[0].lowercased()] {
            let subQuery = parts.dropFirst().joined(separator: " ")
            let subQueryLower = subQuery.lowercased()
            for sub in root.subcommands {
                if subQueryLower.isEmpty || sub.token.lowercased().hasPrefix(subQueryLower) {
                    let full = root.command + " " + sub.token + (sub.insertsSpace ? " " : "")
                    let ghost = sub.token.lowercased().hasPrefix(subQueryLower)
                        ? String(sub.token.dropFirst(subQuery.count)) + (sub.insertsSpace ? " " : "")
                        : nil
                    if full.lowercased() != lowerLine {
                        add(CompletionCandidate(
                            source: .spec,
                            displayText: "\(root.command) \(sub.token)",
                            insertText: full,
                            ghostSuffix: ghost,
                            detail: sub.summary,
                            score: 700 - sub.token.count
                        ))
                    }
                }
            }
        }

        return Array(
            candidates
                .sorted { lhs, rhs in
                    if lhs.score != rhs.score { return lhs.score > rhs.score }
                    return lhs.displayText < rhs.displayText
                }
                .prefix(maxResults)
        )
    }

    public struct PathTokenContext: Sendable, Hashable {
        public var directory: String
        public var leafPrefix: String
        public var beforeLeaf: String
    }

    /// 提取当前正在输入的路径 token，例如 `cd /etc/ng` -> directory `/etc`, leafPrefix `ng`。
    public static func extractPathToken(from line: String) -> PathTokenContext? {
        guard let lastSpace = line.lastIndex(of: " ") else { return nil }
        let tokenStart = line.index(after: lastSpace)
        let token = String(line[tokenStart...])
        guard token.contains("/") else { return nil }

        guard let lastSlash = token.lastIndex(of: "/") else { return nil }
        let dirPart = String(token[...lastSlash])
        let directory = dirPart.isEmpty ? "/" : dirPart
        let leafPrefix = String(token[token.index(after: lastSlash)...])
        let beforeLeaf = String(line[..<tokenStart]) + dirPart
        return PathTokenContext(directory: directory, leafPrefix: leafPrefix, beforeLeaf: beforeLeaf)
    }
}

/// 跟踪终端键盘输入行，在全屏 TUI（Alternate Buffer）或密码隐藏态自动静默。
public struct CompletionInputTracker: Sendable {
    public private(set) var currentLine: String = ""

    public init() {}

    public mutating func reset() {
        currentLine = ""
    }

    /// 处理发送给远端的原始按键字节，返回刚回车提交的命令（如果发生了回车）。
    @discardableResult
    public mutating func ingestOutgoing(bytes: ArraySlice<UInt8>, isAlternateBuffer: Bool) -> String? {
        guard !isAlternateBuffer else {
            currentLine = ""
            return nil
        }

        var committed: String?
        let array = Array(bytes)

        // Ctrl+C (0x03) / Ctrl+U (0x15) / Esc 序列直接清空行缓冲
        if array.contains(0x03) || array.contains(0x15) || array.first == 0x1B {
            currentLine = ""
            return nil
        }

        guard let text = String(bytes: array, encoding: .utf8) else { return nil }

        for ch in text {
            switch ch {
            case "\r", "\n":
                let result = currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
                currentLine = ""
                if !result.isEmpty {
                    committed = result
                }
            case "\u{7F}", "\u{08}": // Backspace / Delete
                if !currentLine.isEmpty {
                    currentLine.removeLast()
                }
            case "\t":
                // Tab 交给远端 Shell 补全时清空本地估计，避免行缓冲错位
                currentLine = ""
            default:
                if !ch.isASCII || ch.asciiValue.map({ $0 >= 0x20 }) == true {
                    currentLine.append(ch)
                }
            }
        }
        return committed
    }

    /// 应用某条补全建议到当前行缓冲并返回需要发送给远端 TTY 的删除+写入文本。
    public mutating func applyCompletion(insertText: String) -> String {
        let backspaces = String(repeating: "\u{7F}", count: currentLine.count)
        currentLine = insertText
        return backspaces + insertText
    }
}
