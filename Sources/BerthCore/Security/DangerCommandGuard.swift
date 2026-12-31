import Foundation

/// 生产环境高危命令防呆检测。
public struct DangerMatch: Sendable, Hashable {
    public var reason: String
    public var command: String

    public init(reason: String, command: String) {
        self.reason = reason
        self.command = command
    }
}

public enum DangerCommandGuard {
    private static let rules: [(pattern: String, reason: String)] = [
        (#"(^|\s|;|&&|\|\|)rm\s+-[^\n]*r[^\n]*f[^\n]*\s+(/($|\s)|/\*|\$HOME|~)"#, "检测到高危递归强制删除根目录或用户主目录命令"),
        (#"(^|\s|;|&&|\|\|)mkfs(\.[a-z0-9]+)?\b"#, "检测到磁盘格式化命令 mkfs"),
        (#"(^|\s|;|&&|\|\|)dd\s+[^\n]*\bof=/dev/"#, "检测到直接写入块设备的 dd 命令"),
        (#"(^|\s|;|&&|\|\|)(shutdown|poweroff|halt|reboot)\b"#, "检测到关机或重启服务器命令"),
        (#"(^|\s|;|&&|\|\|)chmod\s+-R\s+777\s+/"#, "检测到对根目录执行递归 777 权限修改"),
        (#":\(\)\s*\{\s*:\|\:&\s*\};\s*:"#, "检测到 Fork 炸弹模式"),
    ]

    private static let compiledRules: [(regex: NSRegularExpression, reason: String)] = rules.compactMap { rule in
        guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive]) else { return nil }
        return (regex, rule.reason)
    }

    public static func inspect(_ command: String, environment: HostEnvironment) -> DangerMatch? {
        guard environment.requiresDangerGuard else { return nil }
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        for (regex, reason) in compiledRules {
            if regex.firstMatch(in: trimmed, range: range) != nil {
                return DangerMatch(reason: reason, command: trimmed)
            }
        }
        return nil
    }
}
