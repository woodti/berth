import AppKit
import BerthCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    var store: WorkspaceStore
    private let updater = AppUpdater.shared

    @AppStorage(BerthPrefs.appearance) private var appearanceRaw = WindowAppearanceOption.system.rawValue
    @AppStorage(BerthPrefs.theme) private var themeRaw = TerminalThemeOption.adaptive.rawValue
    @AppStorage(BerthPrefs.fontSize) private var fontSize = 13.5
    @AppStorage(BerthPrefs.autocompleteEnabled) private var autocompleteEnabled = true
    @AppStorage(BerthPrefs.tabAcceptsCompletion) private var tabAcceptsCompletion = false
    @AppStorage(BerthPrefs.dangerGuardEnabled) private var dangerGuardEnabled = true

    var body: some View {
        TabView {
            generalAndUpdatesTab
                .tabItem { Label("通用与更新", systemImage: "gearshape") }

            terminalAndCompletionTab
                .tabItem { Label("终端与补全", systemImage: "terminal") }

            dataAndComplianceTab
                .tabItem { Label("导入导出", systemImage: "externaldrive") }
        }
        .frame(width: 520)
        .padding(.vertical, 8)
    }

    private var generalAndUpdatesTab: some View {
        Form {
            Section("应用版本与更新") {
                LabeledContent("当前版本") {
                    HStack {
                        Text(updater.currentVersion).monospacedDigit()
                        CheckForUpdatesButton()
                    }
                }
                Toggle(
                    "自动检查更新",
                    isOn: Binding(
                        get: { updater.automaticallyChecksForUpdates },
                        set: { updater.setAutomaticallyChecksForUpdates($0) }
                    )
                )
                .disabled(!updater.isAvailable)

                Toggle(
                    "自动下载更新",
                    isOn: Binding(
                        get: { updater.automaticallyDownloadsUpdates },
                        set: { updater.setAutomaticallyDownloadsUpdates($0) }
                    )
                )
                .disabled(!updater.isAvailable || !updater.automaticallyChecksForUpdates)
            }

            Section("安全与防呆") {
                Toggle("生产环境高危命令二次确认", isOn: $dangerGuardEnabled)
            }
        }
        .formStyle(.grouped)
    }

    private var terminalAndCompletionTab: some View {
        Form {
            Section("外观与配色") {
                Picker("工作台外观", selection: $appearanceRaw) {
                    ForEach(WindowAppearanceOption.allCases) { mode in
                        Text(mode.displayName).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Picker("终端配色主题", selection: $themeRaw) {
                    ForEach(TerminalThemeOption.allCases) { item in
                        HStack {
                            Text(item.displayName)
                        }
                        .tag(item.rawValue)
                    }
                }
                Stepper(
                    "字体大小：\(String(format: "%.1f", fontSize)) pt",
                    value: $fontSize,
                    in: 10...24,
                    step: 0.5
                )
            }

            Section("4 层智能自动补全") {
                Toggle("开启命令自动补全（历史 + Spec + 片段 + SFTP 路径）", isOn: $autocompleteEnabled)
                Toggle("允许按 Tab 键直接采纳建议（默认使用 → 采纳，保留 Tab 给远端 Shell）", isOn: $tabAcceptsCompletion)
                    .disabled(!autocompleteEnabled)
            }
        }
        .formStyle(.grouped)
    }

    private var dataAndComplianceTab: some View {
        Form {
            Section("配置导入与脱敏导出") {
                LabeledContent("OpenSSH 配置") {
                    Button("从 ~/.ssh/config 导入…") {
                        store.importSystemSSHConfig()
                    }
                }
                LabeledContent("工作区备份（不含密码与私钥）") {
                    HStack {
                        Button("导出 JSON…") { exportWorkspace() }
                        Button("导入 JSON…") { importWorkspace() }
                    }
                }
            }
            Section("数据位置") {
                Text(BerthDatabase.defaultDatabasePath())
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }

    private func exportWorkspace() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "berth-workspace.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let archive = try store.database.exportArchive()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(archive)
            try data.write(to: url, options: .atomic)
            store.showBanner("已导出工作区（已脱敏，不含钥匙串秘密）")
        } catch {
            store.showBanner("导出失败：\(error.localizedDescription)")
        }
    }

    private func importWorkspace() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let archive = try decoder.decode(WorkspaceArchive.self, from: data)
            try store.database.importArchive(archive)
            store.reloadAll()
            store.showBanner("已导入 \(archive.hosts.count) 台主机")
        } catch {
            store.showBanner("导入失败：\(error.localizedDescription)")
        }
    }
}
