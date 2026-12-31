import Foundation

/// 模糊匹配与中文拼音首字母索引（支持英文主机名与中文备注秒搜）。
public enum FuzzyMatcher {
    /// 计算匹配得分（0 表示不匹配，数值越高越靠前）。
    public static func score(query: String, target: String) -> Int {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 1 }
        let t = target.lowercased()
        if t == q { return 1000 }
        if t.hasPrefix(q) { return 800 - t.count }
        if t.contains(q) { return 600 - t.count }

        // 支持拼音首字母序列匹配（例如输入 "sc" 命中 "生产 Web 节点"）
        let initials = pinyinInitials(of: target)
        if !initials.isEmpty {
            if initials.hasPrefix(q) { return 550 - initials.count }
            if initials.contains(q) { return 450 - initials.count }
        }

        // 子序列模糊匹配
        var qIdx = q.startIndex
        var consecutive = 0
        var bestStreak = 0
        for ch in t {
            if ch == q[qIdx] {
                consecutive += 1
                bestStreak = max(bestStreak, consecutive)
                qIdx = q.index(after: qIdx)
                if qIdx == q.endIndex {
                    return 200 + bestStreak * 20 - t.count
                }
            } else {
                consecutive = 0
            }
        }
        return 0
    }

    public static func matches(query: String, fields: [String]) -> Int {
        fields.map { score(query: query, target: $0) }.max() ?? 0
    }

    public static func pinyinInitials(of text: String) -> String {
        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        let latin = mutable as String
        return latin
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .compactMap { $0.first }
            .map { String($0).lowercased() }
            .joined()
    }
}
