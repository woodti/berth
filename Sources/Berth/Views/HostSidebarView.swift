import BerthCore
import SwiftUI

struct HostSidebarView: View {
    @Bindable var store: WorkspaceStore

    var body: some View {
        VStack(spacing: 0) {
            // 搜索框与环境筛选
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜索主机、IP 或拼音首字母…", text: $store.searchQuery)
                        .textFieldStyle(.plain)
                    if !store.searchQuery.isEmpty {
                        Button {
                            store.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterPill(title: "全部", env: nil)
                        ForEach(HostEnvironment.allCases) { env in
                            filterPill(title: env.displayName, env: env)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Divider().opacity(0.5)

            List {
                if store.hosts.isEmpty && store.groups.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "server.rack")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("暂无主机")
                            .font(.callout.weight(.medium))
                        Text("点击下方「新建主机」或导入 ~/.ssh/config")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .listRowSeparator(.hidden)
                }

                if pinnedHosts.isEmpty == false {
                    Section("置顶停泊") {
                        ForEach(pinnedHosts) { host in
                            HostRowView(host: host, store: store)
                        }
                    }
                }

                ForEach(store.groups) { group in
                    let groupHosts = hosts(in: group.id)
                    if !groupHosts.isEmpty || store.searchQuery.isEmpty {
                        Section {
                            ForEach(groupHosts) { host in
                                HostRowView(host: host, store: store)
                            }
                        } header: {
                            HStack {
                                Label(group.name, systemImage: group.iconName)
                                Spacer()
                                if let user = group.defaultUsername, !user.isEmpty {
                                    Text("默认 \(user)")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .contextMenu {
                                Button("编辑分组…") { store.editingGroup = group }
                                Button("在此分组新建主机…") {
                                    store.editingHost = HostEntry(groupID: group.id, name: "", hostname: "")
                                }
                                Divider()
                                Button("删除分组", role: .destructive) { store.deleteGroup(group) }
                            }
                        }
                    }
                }

                let ungrouped = hosts(in: nil)
                if !ungrouped.isEmpty {
                    Section("未分组主机") {
                        ForEach(ungrouped) { host in
                            HostRowView(host: host, store: store)
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider().opacity(0.5)

            // 底部快捷操作栏
            HStack(spacing: 8) {
                Button {
                    store.isNewHostPresented = true
                } label: {
                    Label("新建主机", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    store.isNewGroupPresented = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .help("新建分组（可配置默认凭据与跳板机继承）")
                .controlSize(.small)

                Spacer()

                Button {
                    store.importSystemSSHConfig()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .help("从 ~/.ssh/config 导入主机")
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    private var pinnedHosts: [HostEntry] {
        store.filteredHosts.filter(\.isPinned)
    }

    private func hosts(in groupID: UUID?) -> [HostEntry] {
        store.filteredHosts.filter { !$0.isPinned && $0.groupID == groupID }
    }

    private func filterPill(title: String, env: HostEnvironment?) -> some View {
        let selected = store.selectedEnvironmentFilter == env
        return Button {
            store.selectedEnvironmentFilter = selected ? nil : env
        } label: {
            HStack(spacing: 4) {
                if let env {
                    Circle()
                        .fill(env.badgeColor)
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.caption)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                selected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.10),
                in: Capsule()
            )
            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
    }
}

private struct HostRowView: View {
    let host: HostEntry
    @Bindable var store: WorkspaceStore

    var body: some View {
        let spec = store.resolvedSpec(for: host)
        HStack(spacing: 8) {
            Circle()
                .fill(spec.environment.badgeColor)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(spec.displayName)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    if host.persistTmuxSession {
                        Image(systemName: "infinity")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .help("已开启 tmux 持久会话")
                    }
                }
                Text("\(spec.username)@\(spec.hostname):\(spec.port)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            store.connectHost(host)
        }
        .contextMenu {
            Button("连接") { store.connectHost(host) }
            Button(host.isPinned ? "取消置顶" : "置顶主机") { store.togglePin(host) }
            Button("编辑主机…") { store.editingHost = host }
            Divider()
            Button("删除", role: .destructive) { store.deleteHost(host) }
        }
    }
}
