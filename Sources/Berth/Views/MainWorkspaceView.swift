import BerthCore
import SwiftUI

struct MainWorkspaceView: View {
    @Bindable var store: WorkspaceStore

    var body: some View {
        NavigationSplitView(columnVisibility: visibilityBinding) {
            HostSidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 230, ideal: 265, max: 340)
        } detail: {
            switch store.destination {
            case .workbench:
                HSplitView {
                    TerminalWorkspaceArea(store: store)
                        .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)

                    if store.isInspectorVisible {
                        InspectorDrawerView(store: store)
                    }
                }
            case .keys:
                KeyVaultView(store: store)
            case .tunnels:
                TunnelsCenterView(store: store)
            case .snippets:
                SnippetsLibraryView(store: store)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    store.isQuickConnectPresented = true
                } label: {
                    Label("快速直连", systemImage: "bolt.horizontal")
                }
                .help("快速直连 (⌘N)")

                Button {
                    store.openLocalShellTab()
                } label: {
                    Label("本地终端", systemImage: "apple.terminal")
                }
                .help("新建本地终端 (⌘T)")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if let tab = store.activeTab {
                    Button {
                        tab.isBroadcastEnabled.toggle()
                    } label: {
                        Label(
                            "广播输入",
                            systemImage: tab.isBroadcastEnabled
                                ? "dot.radiowaves.left.and.right"
                                : "antenna.radiowaves.left.and.right"
                        )
                    }
                    .tint(tab.isBroadcastEnabled ? .orange : .primary)
                    .help("同步输入到当前标签全部多分屏 (⌘⇧B)")

                    Button {
                        store.splitActiveTab(orientation: .horizontal)
                    } label: {
                        Label("左右分屏", systemImage: "rectangle.split.2x1")
                    }
                    .help("左右分屏 (⌘D)")
                }

                Button {
                    store.isCommandPalettePresented = true
                } label: {
                    Label("命令面板", systemImage: "command")
                }
                .help("全局命令面板 (⌘K)")

                Button {
                    store.isInspectorVisible.toggle()
                } label: {
                    Label("工具抽屉", systemImage: "sidebar.right")
                }
                .help("SFTP / 端口转发 / 片段 / 概览 (⌘I)")
            }
        }
        .overlay(alignment: .top) {
            if let message = store.bannerMessage {
                Text(message)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
                    .shadow(radius: 8, y: 4)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $store.isQuickConnectPresented) {
            QuickConnectSheet(store: store)
        }
        .sheet(isPresented: $store.isCommandPalettePresented) {
            CommandPaletteView(store: store)
        }
        .sheet(isPresented: $store.isNewHostPresented) {
            HostEditorSheet(store: store, initialHost: nil)
        }
        .sheet(item: $store.editingHost) { host in
            HostEditorSheet(store: store, initialHost: host)
        }
        .sheet(isPresented: $store.isNewGroupPresented) {
            GroupEditorSheet(store: store, initialGroup: nil)
        }
        .sheet(item: $store.editingGroup) { group in
            GroupEditorSheet(store: store, initialGroup: group)
        }
        .sheet(isPresented: $store.isNewSnippetPresented) {
            SnippetEditorSheet(store: store, initialSnippet: nil)
        }
        .sheet(item: $store.editingSnippet) { snippet in
            SnippetEditorSheet(store: store, initialSnippet: snippet)
        }
        .sheet(item: $store.pendingPasswordPrompt) { req in
            PasswordPromptSheet(request: req)
        }
        .sheet(item: $store.pendingDangerConfirm) { req in
            DangerConfirmSheet(request: req)
        }
        .sheet(item: $store.pendingHostKeyAlert) { req in
            HostKeyChangeConfirmSheet(request: req)
        }
    }

    private var visibilityBinding: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { store.isSidebarVisible ? .all : .detailOnly },
            set: { store.isSidebarVisible = ($0 != .detailOnly) }
        )
    }
}
