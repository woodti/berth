import AppKit
import BerthCore
import SwiftUI

// MARK: - 密钥库视图

struct KeyVaultView: View {
    @Bindable var store: WorkspaceStore
    @State private var showGenerateSheet = false
    @State private var keyName = ""
    @State private var keyComment = "\(NSUserName())@berth"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("SSH 密钥库")
                            .font(.title2.bold())
                        Text("生成的 Ed25519 私钥仅存 macOS 钥匙串，不落明文文件。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        showGenerateSheet = true
                    } label: {
                        Label("生成 Ed25519 密钥", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("钥匙串托管密钥 (\(store.managedKeys.count))")
                        .font(.headline)

                    if store.managedKeys.isEmpty {
                        Text("暂无钥匙串托管密钥，点击右上角可 1 秒生成 Ed25519 密钥对。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    } else {
                        ForEach(store.managedKeys) { key in
                            keyCard(
                                title: key.name,
                                algorithm: key.algorithm,
                                fingerprint: key.fingerprint,
                                subtitle: key.publicKey,
                                onCopy: { copyPublicKey(key.publicKey) },
                                onDelete: { store.deleteManagedKey(key) }
                            )
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("本机 ~/.ssh 已发现公钥 (\(store.discoveredLocalKeys.count))")
                        .font(.headline)

                    if store.discoveredLocalKeys.isEmpty {
                        Text("未在 ~/.ssh 目录检测到 .pub 公钥文件。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    } else {
                        ForEach(store.discoveredLocalKeys) { key in
                            keyCard(
                                title: key.name,
                                algorithm: key.algorithm,
                                fingerprint: key.fingerprint,
                                subtitle: key.path,
                                onCopy: { copyPublicKey(key.publicKey) },
                                onDelete: nil
                            )
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("已知主机指纹库 TOFU (\(store.knownHosts.count))")
                        .font(.headline)

                    if store.knownHosts.isEmpty {
                        Text("首次连接任意主机后会自动记录公钥指纹，后续连接若指纹变更将拦截警告。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    } else {
                        ForEach(store.knownHosts) { item in
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark.shield.fill")
                                    .foregroundStyle(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.endpoint).font(.callout.monospaced().weight(.medium))
                                    Text(item.fingerprint).font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    store.deleteKnownHost(item)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(12)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11))
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showGenerateSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("生成 Ed25519 密钥对").font(.headline)
                Form {
                    TextField("密钥名称（例如：生产部署专用）", text: $keyName)
                    TextField("公钥注释（Comment）", text: $keyComment)
                }
                .formStyle(.grouped)
                HStack {
                    Spacer()
                    Button("取消") { showGenerateSheet = false }
                    Button("生成并存入钥匙串") {
                        store.generateEd25519Key(name: keyName, comment: keyComment)
                        keyName = ""
                        showGenerateSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(keyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding()
            .frame(width: 420)
        }
    }

    private func keyCard(
        title: String,
        algorithm: String,
        fingerprint: String,
        subtitle: String,
        onCopy: @escaping () -> Void,
        onDelete: (() -> Void)?
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "key.viewfinder")
                .font(.title3)
                .foregroundStyle(.orange)
                .frame(width: 36, height: 36)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title).font(.callout.weight(.semibold))
                    Text(algorithm)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.15), in: Capsule())
                        .foregroundStyle(.blue)
                }
                Text(fingerprint)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text(subtitle)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            Button("复制公钥", action: onCopy)
                .buttonStyle(.bordered)
                .controlSize(.small)

            if let onDelete {
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.06), lineWidth: 1))
    }

    private func copyPublicKey(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        store.showBanner("已复制公钥到剪贴板")
    }
}

// MARK: - 隧道总览视图

struct TunnelsCenterView: View {
    @Bindable var store: WorkspaceStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("端口转发中心")
                        .font(.title2.bold())
                    Text("管理各主机的本地 (-L)、远端 (-R) 与 SOCKS5 (-D) 转发规则；连接主机后可在右侧抽屉一键启停。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if store.tunnels.isEmpty {
                    ContentUnavailableView(
                        "暂无端口转发规则",
                        systemImage: "point.3.connected.trianglepath.dotted",
                        description: Text("连接任意主机后打开右侧「转发」抽屉，可手动新建或从远端监听端口一键创建。")
                    )
                    .frame(maxWidth: .infinity, minHeight: 260)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    ForEach(store.tunnels) { rule in
                        let hostName = store.hosts.first(where: { $0.id == rule.hostID })?.name ?? "未知主机"
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(rule.name).font(.callout.weight(.semibold))
                                    Text(hostName)
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.quaternary, in: Capsule())
                                }
                                Text("\(rule.kind.displayName)  \(rule.bindHost):\(rule.localPort) → \(rule.targetHost):\(rule.targetPort)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let host = store.hosts.first(where: { $0.id == rule.hostID }) {
                                Button("连接主机") { store.connectHost(host) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                            Button(role: .destructive) {
                                store.deleteTunnel(rule)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(14)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 片段库视图

struct SnippetsLibraryView: View {
    @Bindable var store: WorkspaceStore

    private let columns = [
        GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("快捷命令片段库")
                            .font(.title2.bold())
                        Text("在终端输入触发词（如 /sys、/dps）即可自动补全，支持 {{变量}} 占位符。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        store.isNewSnippetPresented = true
                    } label: {
                        Label("新建片段", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(store.snippets) { snippet in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(snippet.trigger)
                                    .font(.caption.monospaced().weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.tint)
                                Text(snippet.category)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Menu {
                                    Button("编辑…") { store.editingSnippet = snippet }
                                    Button("删除", role: .destructive) { store.deleteSnippet(snippet) }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .menuStyle(.borderlessButton)
                                .frame(width: 22)
                            }

                            Text(snippet.title)
                                .font(.callout.weight(.semibold))

                            Text(snippet.command)
                                .font(.caption.monospaced())
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                                .lineLimit(2)
                        }
                        .padding(14)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.06), lineWidth: 1))
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 1060, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}
