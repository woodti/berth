import Foundation

/// 终端输出里的 AI Coding Agent 状态检测（参考 tty7：不代理不包装，只做轻量观察）。
public struct AgentObservation: Sendable, Hashable {
    public var agentName: String?
    public var state: AgentActivityState
    public var summary: String?

    public init(agentName: String? = nil, state: AgentActivityState = .idle, summary: String? = nil) {
        self.agentName = agentName
        self.state = state
        self.summary = summary
    }
}

public enum AgentActivityDetector {
    private static let ansiRegex = try? NSRegularExpression(
        pattern: #"\u{1B}(?:\[[0-9;?]*[ -/]*[@-~]|\][^\u{07}\u{1B}]*(?:\u{07}|\u{1B}\\)|[@-Z\\-_])"#
    )

    public static func stripANSI(_ raw: String) -> String {
        guard let ansiRegex else { return raw }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        return ansiRegex.stringByReplacingMatches(in: raw, range: range, withTemplate: "")
    }

    public static func observe(rawChunk: String, previousAgent: String?) -> AgentObservation {
        let plain = stripANSI(rawChunk).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plain.isEmpty else {
            return AgentObservation(agentName: previousAgent, state: .idle)
        }

        let lowered = plain.lowercased()
        var detectedAgent = previousAgent
        if lowered.contains("claude code") || lowered.contains("anthropic") || lowered.contains("claude >") {
            detectedAgent = "Claude Code"
        } else if lowered.contains("openai codex") || lowered.contains("codex>") || lowered.contains("codex cli") {
            detectedAgent = "Codex"
        } else if lowered.contains("gemini cli") || lowered.contains("gemini >") {
            detectedAgent = "Gemini CLI"
        } else if lowered.contains("aider") && lowered.contains(">") {
            detectedAgent = "Aider"
        }

        if let agent = detectedAgent {
            if lowered.contains("allow") || lowered.contains("(y/n)") || lowered.contains("[y/n]")
                || lowered.contains("approve") || lowered.contains("waiting for input")
                || lowered.hasSuffix(">") || lowered.hasSuffix("?")
            {
                return AgentObservation(agentName: agent, state: .waitingInput, summary: lastLine(of: plain))
            }
            if lowered.contains("completed") || lowered.contains("finished") || lowered.contains("done in ") {
                return AgentObservation(agentName: agent, state: .completed, summary: lastLine(of: plain))
            }
            return AgentObservation(agentName: agent, state: .running, summary: lastLine(of: plain))
        }

        return AgentObservation(agentName: nil, state: .running, summary: nil)
    }

    private static func lastLine(of text: String) -> String? {
        text.split(whereSeparator: \.isNewline).last.map(String.init)
    }
}
