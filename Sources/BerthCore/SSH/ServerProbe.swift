import Foundation

/// 远端监听端口（探测后可一键创建本地端口转发）。
public struct ListeningPortInfo: Sendable, Hashable, Identifiable {
    public var id: String { "\(port)-\(processName)" }
    public var port: Int
    public var address: String
    public var processName: String

    public init(port: Int, address: String, processName: String) {
        self.port = port
        self.address = address
        self.processName = processName
    }
}

/// 不装远端 Agent，仅靠单次轻量 shell 命令采集的主机健康快照。
public struct ServerMetricsSnapshot: Sendable, Hashable {
    public var hostname: String
    public var osInfo: String
    public var loadAverage: String
    public var memoryUsedMB: Int
    public var memoryTotalMB: Int
    public var diskUsagePercent: String
    public var listeningPorts: [ListeningPortInfo]
    public var capturedAt: Date

    public var memoryRatio: Double {
        guard memoryTotalMB > 0 else { return 0 }
        return min(1.0, max(0.0, Double(memoryUsedMB) / Double(memoryTotalMB)))
    }

    public init(
        hostname: String,
        osInfo: String,
        loadAverage: String,
        memoryUsedMB: Int,
        memoryTotalMB: Int,
        diskUsagePercent: String,
        listeningPorts: [ListeningPortInfo],
        capturedAt: Date = Date()
    ) {
        self.hostname = hostname
        self.osInfo = osInfo
        self.loadAverage = loadAverage
        self.memoryUsedMB = memoryUsedMB
        self.memoryTotalMB = memoryTotalMB
        self.diskUsagePercent = diskUsagePercent
        self.listeningPorts = listeningPorts
        self.capturedAt = capturedAt
    }
}

public enum ServerProbe {
    /// 单次只读探测脚本（兼容 Linux / macOS）。
    public static let probeScript = """
    echo "HOST=$(hostname 2>/dev/null || echo unknown)"; \
    echo "OS=$(uname -sr 2>/dev/null || echo unknown)"; \
    echo "LOAD=$(uptime 2>/dev/null | sed -E 's/.*load averages?: //')"; \
    echo "MEM=$(free -m 2>/dev/null | awk '/Mem:/ {print $3"/"$2}')"; \
    echo "DISK=$(df -h / 2>/dev/null | awk 'NR==2 {print $5}')"; \
    echo "PORTS_BEGIN"; \
    (ss -tulpnH 2>/dev/null | head -n 20) || true; \
    echo "PORTS_END"
    """

    public static func parse(output: String) -> ServerMetricsSnapshot {
        var hostname = "unknown"
        var osInfo = ""
        var loadAverage = "-"
        var memUsed = 0
        var memTotal = 0
        var diskPercent = "-"
        var ports: [ListeningPortInfo] = []
        var readingPorts = false

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "PORTS_BEGIN" {
                readingPorts = true
                continue
            }
            if line == "PORTS_END" {
                readingPorts = false
                continue
            }
            if readingPorts {
                if let parsed = parseSSLine(line) {
                    ports.append(parsed)
                }
                continue
            }

            if line.hasPrefix("HOST=") {
                hostname = String(line.dropFirst(5))
            } else if line.hasPrefix("OS=") {
                osInfo = String(line.dropFirst(3))
            } else if line.hasPrefix("LOAD=") {
                loadAverage = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("MEM=") {
                let parts = String(line.dropFirst(4)).split(separator: "/")
                if parts.count == 2 {
                    memUsed = Int(parts[0]) ?? 0
                    memTotal = Int(parts[1]) ?? 0
                }
            } else if line.hasPrefix("DISK=") {
                let val = String(line.dropFirst(5))
                if !val.isEmpty { diskPercent = val }
            }
        }

        // 对同端口去重
        var seenPorts: Set<Int> = []
        let uniquePorts = ports.filter { seenPorts.insert($0.port).inserted }.sorted { $0.port < $1.port }

        return ServerMetricsSnapshot(
            hostname: hostname,
            osInfo: osInfo,
            loadAverage: loadAverage,
            memoryUsedMB: memUsed,
            memoryTotalMB: memTotal,
            diskUsagePercent: diskPercent,
            listeningPorts: uniquePorts
        )
    }

    private static func parseSSLine(_ line: String) -> ListeningPortInfo? {
        let fields = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let listenIdx = fields.firstIndex(where: { $0.uppercased() == "LISTEN" }),
              fields.count > listenIdx + 3 else {
            return nil
        }
        // 兼容带 Netid 列 (`tcp LISTEN 0 4096 addr:port ...`) 与不带 Netid 列 (`LISTEN 0 4096 addr:port ...`)
        let localEndpoint = fields[listenIdx + 3]
        guard let colonIdx = localEndpoint.lastIndex(of: ":"),
              let port = Int(localEndpoint[localEndpoint.index(after: colonIdx)...]) else {
            return nil
        }
        let addr = String(localEndpoint[..<colonIdx])
        var processName = "service"
        if let procField = fields.dropFirst(listenIdx + 4).joined(separator: " ").split(separator: "\"").dropFirst().first {
            processName = String(procField)
        }
        return ListeningPortInfo(port: port, address: addr, processName: processName)
    }
}
