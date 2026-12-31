import BerthCore
import SwiftUI

// MARK: - Quick Connect 快速直连浮窗（对标聚焦搜索）

struct QuickConnectSheet: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var password = ""
    @State private var saveAsHost = true

    private var sshSuggestions: [ParsedSSHHostConfig] {
        let all = SSHConfigParser.loadDefaultSSHConfig()
        let q = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Array(all.prefix(5)) }
        return all.filter { FuzzyMatcher.matches(query: q, fields: [$0.alias, $0.hostname, $0.user ?? ""]) > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                TextField("输入 user@host -p 2222 或主机会话别名…", text: $input)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .onSubmit { submit() }
            }
            .padding(12)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))

            SecureField("密码（留空则优先尝试私钥 / Agent）", text: $password)
                .textFieldStyle(.roundedBorder)

            Toggle("连接后保存为主机书签", isOn: $saveAsHost)

            if !sshSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("~/.ssh/config 快速联想")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(sshSuggestions.prefix(4), id: \.alias) { item in
                        Button {
                            let userPart = item.user.map { "\($0)@" } ?? ""
                            let portPart = item.port.map { ":\($0)" } ?? ""
                            input = "\(userPart)\(item.hostname)\(portPart)"
                        } label: {
                            HStack {
                                Text(item.alias).font(.callout.weight(.medium))
                                Spacer()
                                Text("\(item.user ?? NSUserName())@\(item.hostname):\(item.port ?? 22)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("立即连接") { submit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 480)
    }

    private func submit() {
        store.quickConnect(
            input: input,
            password: password.isEmpty ? nil : password,
            saveAsHost: saveAsHost
        )
        dismiss()
    }
}

// MARK: - ⌘K 全局命令面板

struct CommandPaletteView: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private struct PaletteItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let badge: String
        let action: () -> Void
    }

    private var items: [PaletteItem] {
        var list: [PaletteItem] = []

        for tab in store.tabs {
            list.append(PaletteItem(
                id: "tab-\(tab.id)",
                title: "切换到：\(tab.title)",
                subtitle: "已打开标签页",
                icon: "macwindow",
                badge: "标签",
                action: { store.activeTabID = tab.id }
            ))
        }

        for host in store.hosts {
            let spec = store.resolvedSpec(for: host)
            list.append(PaletteItem(
                id: "host-\(host.id)",
                title: spec.displayName,
                subtitle: "\(spec.username)@\(spec.hostname):\(spec.port)",
                icon: "server.rack",
                badge: spec.environment.displayName,
                action: { store.connectHost(host) }
            ))
        }

        for snippet in store.snippets where snippet.placeholders.isEmpty {
            list.append(PaletteItem(
                id: "snip-\(snippet.id)",
                title: "运行片段：\(snippet.title)",
                subtitle: snippet.command,
                icon: "text.badge.star",
                badge: snippet.trigger,
                action: { store.sendCommandText(snippet.command, execute: true) }
            ))
        }

        list.append(PaletteItem(
            id: "act-local",
            title: "新建本地终端标签页",
            subtitle: "⌘T",
            icon: "apple.terminal",
            badge: "动作",
            action: { store.openLocalShellTab() }
        ))
        list.append(PaletteItem(
            id: "act-import",
            title: "从 ~/.ssh/config 导入主机",
            subtitle: "自动去重并保留可撤销记录",
            icon: "square.and.arrow.down",
            badge: "动作",
            action: { store.importSystemSSHConfig() }
        ))
        if let tab = store.activeTab {
            list.append(PaletteItem(
                id: "act-broadcast",
                title: tab.isBroadcastEnabled ? "关闭多屏广播输入" : "开启多屏广播输入",
                subtitle: "同步输入到当前标签全部分屏",
                icon: "dot.radiowaves.left.and.right",
                badge: "动作",
                action: { tab.isBroadcastEnabled.toggle() }
            ))
        }

        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return list }
        return list
            .map { ($0, FuzzyMatcher.matches(query: q, fields: [$0.title, $0.subtitle, $0.badge])) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "command")
                    .foregroundStyle(.secondary)
                TextField("搜索主机、已开标签、命令片段或动作…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .onSubmit {
                        if let first = items.first {
                            first.action()
                            dismiss()
                        }
                    }
            }
            .padding(14)

            Divider()

            List(items) { item in
                Button {
                    item.action()
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.icon)
                            .frame(width: 20)
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.callout.weight(.medium))
                            Text(item.subtitle)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(item.badge)
                            .font(.caption2)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .frame(height: 320)
        }
        .frame(width: 560)
    }
}

// MARK: - 主机编辑器

struct HostEditorSheet: View {
    @Bindable var store: WorkspaceStore
    let initialHost: HostEntry?
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var hostname = ""
    @State private var portText = ""
    @State private var username = ""
    @State private var smartPaste = ""
    @State private var selectedGroupID: UUID?
    @State private var authMethod: AuthMethod = .agent
    @State private var selectedCredentialID: UUID?
    @State private var privateKeyPath = "~/.ssh/id_ed25519"
    @State private var privateKeyContent = ""
    @State private var password = ""
    @State private var passphrase = ""
    @State private var environment: HostEnvironment = .development
    @State private var jumpHostID: UUID?
    @State private var persistTmux = false
    @State private var startupCommand = ""
    @State private var tagsText = ""
    @State private var probeResultText: String?
    @State private var probeSuccess: Bool?
    @State private var isProbing = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(initialHost == nil ? "新建 SSH 主机" : "编辑主机").font(.headline)
                Spacer()
                if initialHost == nil {
                    Text("支持粘贴 ssh user@host -p 2222 自动填写")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()

            Divider()

            Form {
                if initialHost == nil {
                    Section("智能识别") {
                        HStack(spacing: 8) {
                            TextField("粘贴如：ssh -p 2222 deploy@10.0.1.5", text: $smartPaste)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { applySmartPaste() }
                            Button("识别填入") { applySmartPaste() }
                                .disabled(smartPaste.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }

                Section("基本连接") {
                    TextField("显示名称", text: $name)
                    TextField("主机地址 / IP", text: $hostname)
                    TextField("用户名（留空继承分组或系统默认）", text: $username)
                    TextField("端口（留空继承分组或默认 22）", text: $portText)
                    Picker("所属分组", selection: $selectedGroupID) {
                        Text("未分组").tag(UUID?.none)
                        ForEach(store.groups) { g in
                            Text(g.name).tag(UUID?.some(g.id))
                        }
                    }
                    Picker("环境标识", selection: $environment) {
                        ForEach(HostEnvironment.allCases) { env in
                            Text(env.displayName).tag(env)
                        }
                    }
                }

                Section("认证与跳板机（凭据存 macOS 钥匙串）") {
                    Picker("认证方式", selection: $authMethod) {
                        ForEach(AuthMethod.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    if authMethod == .privateKeyFile {
                        TextField("私钥文件路径", text: $privateKeyPath)
                    } else if authMethod == .keychainKey {
                        HStack {
                            if !store.managedKeys.isEmpty {
                                Picker("选择钥匙串密钥", selection: $selectedCredentialID) {
                                    Text("使用下方粘贴私钥").tag(UUID?.none)
                                    ForEach(store.managedKeys) { key in
                                        Text("\(key.name) (\(key.algorithm))").tag(UUID?.some(key.id))
                                    }
                                }
                            } else {
                                Text("暂无钥匙串托管密钥")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            Button("生成新 Ed25519") {
                                let label = name.isEmpty ? (hostname.isEmpty ? "新建密钥" : hostname) : name
                                if let created = store.generateEd25519Key(name: "\(label)-key", comment: "\(username.isEmpty ? NSUserName() : username)@berth") {
                                    selectedCredentialID = created.id
                                }
                            }
                            .controlSize(.small)
                        }
                        if selectedCredentialID == nil {
                            TextEditor(text: $privateKeyContent)
                                .font(.caption.monospaced())
                                .frame(height: 80)
                        }
                    }
                    if authMethod == .password {
                        SecureField("连接密码（留空保留原钥匙串密码）", text: $password)
                    } else {
                        SecureField("私钥口令 Passphrase（无口令可留空）", text: $passphrase)
                    }
                    Picker("跳板机 (Jump Host)", selection: $jumpHostID) {
                        Text("直连（无跳板机）").tag(UUID?.none)
                        ForEach(store.hosts.filter { $0.id != initialHost?.id }) { h in
                            Text(h.name.isEmpty ? h.hostname : h.name).tag(UUID?.some(h.id))
                        }
                    }
                }

                Section("会话行为") {
                    Toggle("断线保留 tmux 持久会话", isOn: $persistTmux)
                    TextField("登录后自动执行命令（可选）", text: $startupCommand)
                    TextField("标签（逗号分隔）", text: $tagsText)
                }
            }
            .formStyle(.grouped)
            .frame(height: 460)

            Divider()

            HStack {
                Button {
                    testReachability()
                } label: {
                    Label(isProbing ? "探测中…" : "测试连通性", systemImage: "waveform.path")
                }
                .disabled(hostname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isProbing)

                if let probeResultText {
                    Text(probeResultText)
                        .font(.caption)
                        .foregroundStyle(probeSuccess == true ? .green : .red)
                }

                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let existing = initialHost
                    let tags = tagsText
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let host = HostEntry(
                        id: existing?.id ?? UUID(),
                        groupID: selectedGroupID,
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        hostname: hostname.trimmingCharacters(in: .whitespacesAndNewlines),
                        port: Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)),
                        username: username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : username.trimmingCharacters(in: .whitespacesAndNewlines),
                        authMethod: authMethod,
                        privateKeyPath: authMethod == .privateKeyFile ? privateKeyPath : nil,
                        credentialID: authMethod == .keychainKey ? selectedCredentialID : nil,
                        jumpHostID: jumpHostID,
                        environment: environment,
                        tags: tags,
                        isPinned: existing?.isPinned ?? false,
                        startupCommand: startupCommand.isEmpty ? nil : startupCommand,
                        persistTmuxSession: persistTmux,
                        lastConnectedAt: existing?.lastConnectedAt,
                        createdAt: existing?.createdAt ?? Date()
                    )
                    store.saveHost(
                        host,
                        password: password.isEmpty ? nil : password,
                        privateKeyText: privateKeyContent.isEmpty ? nil : privateKeyContent,
                        passphrase: passphrase.isEmpty ? nil : passphrase
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(hostname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
        }
        .frame(width: 520)
        .onAppear {
            guard let h = initialHost else { return }
            name = h.name
            hostname = h.hostname
            portText = h.port.map(String.init) ?? ""
            username = h.username ?? ""
            selectedGroupID = h.groupID
            authMethod = h.authMethod ?? .agent
            selectedCredentialID = h.credentialID
            privateKeyPath = h.privateKeyPath ?? "~/.ssh/id_ed25519"
            environment = h.environment
            jumpHostID = h.jumpHostID
            persistTmux = h.persistTmuxSession
            startupCommand = h.startupCommand ?? ""
            tagsText = h.tags.joined(separator: ", ")
        }
    }

    private func applySmartPaste() {
        guard let parsed = SSHConfigParser.parseQuickConnect(smartPaste) else { return }
        username = parsed.username
        hostname = parsed.hostname
        portText = "\(parsed.port)"
        if name.isEmpty {
            name = parsed.hostname
        }
    }

    private func testReachability() {
        let hostStr = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 22
        isProbing = true
        probeResultText = nil
        Task {
            let res = await SSHReachabilityTester.probeTCP(host: hostStr, port: port)
            isProbing = false
            switch res {
            case .success(let ms):
                probeSuccess = true
                probeResultText = "✓ TCP 连通 (\(ms) ms)"
            case .failure(let err):
                probeSuccess = false
                probeResultText = "✗ \(err.localizedDescription)"
            }
        }
    }
}

// MARK: - 分组编辑器（支持凭据继承）

struct GroupEditorSheet: View {
    @Bindable var store: WorkspaceStore
    let initialGroup: HostGroup?
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var defaultUsername = ""
    @State private var defaultPort = "22"
    @State private var defaultAuth: AuthMethod = .agent
    @State private var defaultJumpHostID: UUID?

    var body: some View {
        VStack(spacing: 12) {
            Text(initialGroup == nil ? "新建主机分组" : "编辑分组（凭据继承）")
                .font(.headline)

            Form {
                TextField("分组名称", text: $name)
                TextField("默认用户名", text: $defaultUsername)
                TextField("默认端口", text: $defaultPort)
                Picker("默认认证方式", selection: $defaultAuth) {
                    ForEach(AuthMethod.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                Picker("默认跳板机", selection: $defaultJumpHostID) {
                    Text("无").tag(UUID?.none)
                    ForEach(store.hosts) { h in
                        Text(h.name.isEmpty ? h.hostname : h.name).tag(UUID?.some(h.id))
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let group = HostGroup(
                        id: initialGroup?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        defaultUsername: defaultUsername.isEmpty ? nil : defaultUsername,
                        defaultPort: Int(defaultPort),
                        defaultAuthMethod: defaultAuth,
                        defaultJumpHostID: defaultJumpHostID,
                        sortOrder: initialGroup?.sortOrder ?? store.groups.count
                    )
                    store.saveGroup(group)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding()
        .frame(width: 440)
        .onAppear {
            guard let g = initialGroup else { return }
            name = g.name
            defaultUsername = g.defaultUsername ?? ""
            defaultPort = g.defaultPort.map(String.init) ?? "22"
            defaultAuth = g.defaultAuthMethod ?? .agent
            defaultJumpHostID = g.defaultJumpHostID
        }
    }
}

// MARK: - 片段编辑器

struct SnippetEditorSheet: View {
    @Bindable var store: WorkspaceStore
    let initialSnippet: CommandSnippet?
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var trigger = "/"
    @State private var category = "通用运维"
    @State private var command = ""

    var body: some View {
        VStack(spacing: 12) {
            Text(initialSnippet == nil ? "新建命令片段" : "编辑命令片段").font(.headline)
            Form {
                TextField("标题", text: $title)
                TextField("补全触发词（例如 /ngx）", text: $trigger)
                TextField("分类", text: $category)
                TextEditor(text: $command)
                    .font(.caption.monospaced())
                    .frame(height: 90)
            }
            .formStyle(.grouped)

            HStack {
                Text("支持 {{变量}} 占位符，执行时自动弹窗填值")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let item = CommandSnippet(
                        id: initialSnippet?.id ?? UUID(),
                        title: title,
                        trigger: trigger,
                        command: command,
                        category: category
                    )
                    store.saveSnippet(item)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.isEmpty || command.isEmpty)
            }
        }
        .padding()
        .frame(width: 460)
        .onAppear {
            guard let s = initialSnippet else { return }
            title = s.title
            trigger = s.trigger
            category = s.category
            command = s.command
        }
    }
}

// MARK: - 交互式密码请求与高危命令确认

struct PasswordPromptSheet: View {
    let request: PasswordPromptRequest
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var saveToKeychain = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.title).font(.headline)
            Text(request.subtitle).font(.caption.monospaced()).foregroundStyle(.secondary)
            SecureField("输入密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submit() }
            Toggle("保存到 macOS 钥匙串", isOn: $saveToKeychain)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("连接") { submit() }.buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(width: 380)
    }

    private func submit() {
        request.onSubmit(password, saveToKeychain)
        dismiss()
    }
}

struct DangerConfirmSheet: View {
    let request: DangerConfirmRequest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("生产环境高危命令拦截").font(.headline)
                    Text(request.hostTitle).font(.caption).foregroundStyle(.secondary)
                }
            }

            Text(request.match.reason)
                .font(.callout)

            Text(request.match.command)
                .font(.callout.monospaced())
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Spacer()
                Button("拦截取消") { dismiss() }
                Button("确认继续执行", role: .destructive) {
                    request.onConfirm()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 460)
    }
}

struct HostKeyChangeConfirmSheet: View {
    let request: HostKeyMismatchRequest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled.trianglebadge.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("主机公钥指纹已变更").font(.headline)
                    Text(request.endpoint).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }

            Text("远端服务器的 SSH 公钥指纹与之前记录不一致，可能是服务器重装或存在中间人风险。确认安全后可信任新指纹继续连接。")
                .font(.callout)

            VStack(alignment: .leading, spacing: 6) {
                Text("原指纹：\(request.expectedFingerprint)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text("新指纹：\(request.actualFingerprint)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.orange)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Spacer()
                Button("断开取消") { dismiss() }
                Button("信任新指纹并连接") {
                    request.onTrustNewKey()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 480)
    }
}
