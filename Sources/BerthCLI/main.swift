import AppKit
import BerthCore
import Foundation

@main
struct BerthCLI {
    static let version = "0.2.0"

    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        let command = args.first ?? "help"

        if command == "--version" || command == "-v" || command == "version" {
            print("berth \(version)")
            return
        }

        let db = try BerthDatabase(path: BerthDatabase.defaultDatabasePath())
        let engine = BerthActionEngine(database: db)

        switch command {
        case "ls", "list":
            let hosts = try db.listHosts()
            let groups = Dictionary(uniqueKeysWithValues: (try db.listGroups()).map { ($0.id, $0) })
            if args.contains("--json") {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                encoder.dateEncodingStrategy = .iso8601
                let data = try encoder.encode(hosts)
                print(String(data: data, encoding: .utf8) ?? "[]")
            } else if hosts.isEmpty {
                print("暂无主机，请先用 `berth import-ssh` 导入 ~/.ssh/config 或在泊斯终端内添加。")
            } else {
                for host in hosts {
                    let group = host.groupID.flatMap { groups[$0] }
                    let resolved = ResolvedConnectionSpec.resolve(host: host, group: group)
                    print("[\(resolved.environment.displayName)] \(resolved.displayName)  \(resolved.username)@\(resolved.hostname):\(resolved.port)")
                }
            }

        case "open", "ssh":
            let target = args.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else {
                print("用法：berth open <主机名称 | user@host[:port]>")
                return
            }
            let hosts = try db.listHosts()
            if let matched = hosts.first(where: {
                $0.name.caseInsensitiveCompare(target) == .orderedSame
                    || $0.hostname.caseInsensitiveCompare(target) == .orderedSame
            }) {
                let url = URL(string: "berth://connect/\(matched.id.uuidString)")!
                NSWorkspace.shared.open(url)
                print("正在泊斯终端中打开「\(matched.name.isEmpty ? matched.hostname : matched.name)」…")
            } else if let encoded = target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                      let url = URL(string: "berth://quick?target=\(encoded)") {
                NSWorkspace.shared.open(url)
                print("正在泊斯终端中快速直连 \(target)…")
            }

        case "import-ssh":
            let parsed = SSHConfigParser.loadDefaultSSHConfig()
            let count = try engine.importSSHConfig(from: parsed)
            print("已从 ~/.ssh/config 导入 \(count) 台主机（共解析 \(parsed.count) 条）。")

        case "keys":
            let managed = try db.listManagedKeys()
            let local = SSHKeyManager.discoverLocalKeys()
            print("钥匙串托管密钥：\(managed.count) 把")
            for k in managed {
                print("  • \(k.name) [\(k.algorithm)] \(k.fingerprint)")
            }
            print("本机 ~/.ssh 公钥：\(local.count) 把")
            for k in local {
                print("  • \(k.name) [\(k.algorithm)] \(k.fingerprint)")
            }

        case "known-hosts":
            let known = try db.listKnownHosts()
            if known.isEmpty {
                print("暂无已记录的已知主机指纹。")
            } else {
                for item in known {
                    print("\(item.endpoint)  \(item.fingerprint)")
                }
            }

        case "snippets":
            let snippets = try db.listSnippets()
            for s in snippets {
                print("\(s.trigger.padding(toLength: 10, withPad: " ", startingAt: 0)) \(s.title) -> \(s.command)")
            }

        case "export":
            let archive = try db.exportArchive()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(archive)
            print(String(data: data, encoding: .utf8) ?? "{}")

        case "complete":
            let query = args.dropFirst().joined(separator: " ")
            let history = try db.listCommandHistory(hostID: nil)
            let snippets = try db.listSnippets()
            let results = CompletionEngine.suggest(line: query, history: history, snippets: snippets)
            for item in results {
                print("[\(item.source.badgeText)] \(item.displayText) — \(item.detail)")
            }

        case "doctor":
            let hosts = try db.listHosts()
            let groups = try db.listGroups()
            let snippets = try db.listSnippets()
            let keys = try db.listManagedKeys()
            let known = try db.listKnownHosts()
            let sshCount = SSHConfigParser.loadDefaultSSHConfig().count
            print("Berth 诊断：主机 \(hosts.count) 台 · 分组 \(groups.count) 个 · 托管密钥 \(keys.count) 把 · 已知指纹 \(known.count) 条 · 片段 \(snippets.count) 条 · ~/.ssh/config 可导入 \(sshCount) 条")

        default:
            print("""
            berth \(version) - 泊斯终端命令行工具

            用法：
              berth open <主机名或目标>   唤起泊斯终端连接指定主机
              berth ls [--json]          列出已保存的主机
              berth import-ssh           从 ~/.ssh/config 导入主机
              berth keys                 查看钥匙串托管与本地 ~/.ssh 密钥
              berth known-hosts          查看已知主机 TOFU 指纹库
              berth snippets             列出快捷命令片段
              berth complete <prefix>    预览命令自动补全候选
              berth export               导出脱敏工作区 JSON（不含密钥与密码）
              berth doctor               检查数据库与配置状态
            """)
        }
    }
}
