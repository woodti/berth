import AppKit
import BerthCore
import SwiftUI

@main
struct BerthApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: BerthAppDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var store: WorkspaceStore
    @AppStorage(BerthPrefs.appearance) private var appearanceRaw = WindowAppearanceOption.system.rawValue

    private var windowAppearance: WindowAppearanceOption {
        WindowAppearanceOption(rawValue: appearanceRaw) ?? .system
    }

    init() {
        UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
        AppUpdater.shared.start()
        if CommandLine.arguments.contains("--demo") || CommandLine.arguments.contains("--demo-dashboard") {
            let db = try! BerthDatabase(path: ":memory:")
            let demoStore = WorkspaceStore(database: db, secretStore: InMemorySecretStore())
            let prodGroup = HostGroup(name: "核心生产", iconName: "shield.lefthalf.filled", defaultUsername: "deploy", defaultPort: 2222)
            let devGroup = HostGroup(name: "研发集群", iconName: "cpu", defaultUsername: "ubuntu")
            demoStore.saveGroup(prodGroup)
            demoStore.saveGroup(devGroup)
            demoStore.saveHost(HostEntry(groupID: prodGroup.id, name: "生产网关-01", hostname: "10.20.1.10", authMethod: .keychainKey, environment: .production, isPinned: true, persistTmuxSession: true), password: nil, privateKeyText: nil, passphrase: nil)
            demoStore.saveHost(HostEntry(groupID: prodGroup.id, name: "订单数据库", hostname: "10.20.1.24", authMethod: .privateKeyFile, environment: .production), password: nil, privateKeyText: nil, passphrase: nil)
            demoStore.saveHost(HostEntry(groupID: devGroup.id, name: "预发 K8s", hostname: "10.30.2.15", authMethod: .agent, environment: .staging), password: nil, privateKeyText: nil, passphrase: nil)
            demoStore.saveHost(HostEntry(groupID: devGroup.id, name: "开发沙盒", hostname: "10.40.0.8", authMethod: .agent, environment: .development), password: nil, privateKeyText: nil, passphrase: nil)
            demoStore.generateEd25519Key(name: "生产部署密钥", comment: "deploy@berth")
            demoStore.bannerMessage = nil
            if !CommandLine.arguments.contains("--demo-dashboard") {
                demoStore.openLocalShellTab()
                demoStore.activeInspectorSection = .snippets
                demoStore.isInspectorVisible = true
            }
            _store = State(initialValue: demoStore)
        } else {
            _store = State(initialValue: WorkspaceStore())
        }
    }

    var body: some Scene {
        Window("泊斯终端", id: "main") {
            MainWorkspaceView(store: store)
                .frame(minWidth: 900, minHeight: 580)
                .preferredColorScheme(windowAppearance.colorScheme)
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
                .onAppear {
                    appDelegate.ensureMainWindow = { [openWindow] in
                        openWindow(id: "main")
                    }
                }
        }
        .defaultSize(width: 1280, height: 800)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton()
            }

            CommandGroup(replacing: .newItem) {
                Button("快速直连…") {
                    store.isQuickConnectPresented = true
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("新建本地终端") {
                    store.openLocalShellTab()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("新建 SSH 主机…") {
                    store.isNewHostPresented = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("从 ~/.ssh/config 导入…") {
                    store.importSystemSSHConfig()
                }
            }

            CommandMenu("会话") {
                Button("全局命令面板…") {
                    store.isCommandPalettePresented = true
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("在终端中查找…") {
                    store.activePane?.isSearchVisible.toggle()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("导出当前终端日志…") {
                    if let pane = store.activePane, let data = pane.exportTerminalLogData() {
                        let panel = NSSavePanel()
                        panel.nameFieldStringValue = "\(pane.terminalTitle)-session.log"
                        if panel.runModal() == .OK, let url = panel.url {
                            try? data.write(to: url, options: .atomic)
                            store.showBanner("已导出终端输出日志")
                        }
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("左右分屏") {
                    store.splitActiveTab(orientation: .horizontal)
                }
                .keyboardShortcut("d", modifiers: .command)

                Button("上下分屏") {
                    store.splitActiveTab(orientation: .vertical)
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("切换广播输入") {
                    store.activeTab?.isBroadcastEnabled.toggle()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])

                Divider()

                Button("SFTP 文件面板") {
                    store.activeInspectorSection = .sftp
                    store.isInspectorVisible = true
                }
                .keyboardShortcut("1", modifiers: [.command, .option])

                Button("端口转发面板") {
                    store.activeInspectorSection = .tunnels
                    store.isInspectorVisible = true
                }
                .keyboardShortcut("2", modifiers: [.command, .option])

                Button("快捷片段面板") {
                    store.activeInspectorSection = .snippets
                    store.isInspectorVisible = true
                }
                .keyboardShortcut("3", modifiers: [.command, .option])

                Button("切换工具抽屉") {
                    store.isInspectorVisible.toggle()
                }
                .keyboardShortcut("i", modifiers: .command)

                Button("切换左侧边栏") {
                    store.isSidebarVisible.toggle()
                }
                .keyboardShortcut("b", modifiers: .command)
            }
        }

        Settings {
            SettingsView(store: store)
        }
    }
}

@MainActor
final class BerthAppDelegate: NSObject, NSApplicationDelegate {
    var ensureMainWindow: (() -> Void)?

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            ensureMainWindow?()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
