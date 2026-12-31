import AppKit
import BerthCore
import SwiftUI

@main
struct BerthApp: App {
    @State private var store: WorkspaceStore

    init() {
        AppUpdater.shared.start()
        if CommandLine.arguments.contains("--demo") {
            let db = try! BerthDatabase(path: ":memory:")
            let demoStore = WorkspaceStore(database: db, secretStore: InMemorySecretStore())
            let prodGroup = HostGroup(name: "核心生产", iconName: "shield.lefthalf.filled", defaultUsername: "deploy", defaultPort: 2222)
            let devGroup = HostGroup(name: "研发集群", iconName: "cpu", defaultUsername: "ubuntu")
            demoStore.saveGroup(prodGroup)
            demoStore.saveGroup(devGroup)
            demoStore.saveHost(HostEntry(groupID: prodGroup.id, name: "生产网关-01", hostname: "10.20.1.10", environment: .production, isPinned: true, persistTmuxSession: true), password: nil, privateKeyText: nil, passphrase: nil)
            demoStore.saveHost(HostEntry(groupID: prodGroup.id, name: "订单数据库", hostname: "10.20.1.24", environment: .production), password: nil, privateKeyText: nil, passphrase: nil)
            demoStore.saveHost(HostEntry(groupID: devGroup.id, name: "预发 K8s", hostname: "10.30.2.15", environment: .staging), password: nil, privateKeyText: nil, passphrase: nil)
            demoStore.saveHost(HostEntry(groupID: devGroup.id, name: "开发沙盒", hostname: "10.40.0.8", environment: .development), password: nil, privateKeyText: nil, passphrase: nil)
            demoStore.openLocalShellTab()
            demoStore.activeInspectorSection = .snippets
            demoStore.isInspectorVisible = true
            _store = State(initialValue: demoStore)
        } else {
            _store = State(initialValue: WorkspaceStore())
        }
    }

    var body: some Scene {
        WindowGroup("泊斯终端") {
            MainWorkspaceView(store: store)
                .frame(minWidth: 880, minHeight: 560)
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
