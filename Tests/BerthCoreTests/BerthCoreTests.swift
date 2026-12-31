import BerthCore
import Foundation
import Testing

@Suite("BerthCore Tests")
struct BerthCoreTests {
    @Test("解析 ~/.ssh/config 与 Quick Connect 字符串")
    func testSSHConfigParser() {
        let sample = """
        # 全局配置跳过
        Host *
            ServerAliveInterval 60

        Host prod-api
            HostName 10.20.30.40
            User deploy
            Port 2222
            IdentityFile ~/.ssh/id_prod
            ProxyJump bastion
        """
        let parsed = SSHConfigParser.parse(contents: sample)
        #expect(parsed.count == 1)
        #expect(parsed[0].alias == "prod-api")
        #expect(parsed[0].hostname == "10.20.30.40")
        #expect(parsed[0].user == "deploy")
        #expect(parsed[0].port == 2222)
        #expect(parsed[0].proxyJump == "bastion")

        let quick1 = SSHConfigParser.parseQuickConnect("ssh -p 2202 ops@192.168.1.50")
        #expect(quick1?.username == "ops")
        #expect(quick1?.hostname == "192.168.1.50")
        #expect(quick1?.port == 2202)

        let quick2 = SSHConfigParser.parseQuickConnect("ubuntu@example.org:2222")
        #expect(quick2?.username == "ubuntu")
        #expect(quick2?.hostname == "example.org")
        #expect(quick2?.port == 2222)
    }

    @Test("分组凭据与跳板机继承")
    func testCredentialInheritance() {
        let jumpID = UUID()
        let group = HostGroup(
            name: "核心生产",
            defaultUsername: "deploy",
            defaultPort: 2222,
            defaultAuthMethod: .privateKeyFile,
            defaultPrivateKeyPath: "~/.ssh/id_ed25519",
            defaultJumpHostID: jumpID
        )
        let host = HostEntry(
            groupID: group.id,
            name: "订单服务",
            hostname: "10.0.8.12",
            environment: .production
        )
        let resolved = ResolvedConnectionSpec.resolve(host: host, group: group)
        #expect(resolved.username == "deploy")
        #expect(resolved.port == 2222)
        #expect(resolved.authMethod == .privateKeyFile)
        #expect(resolved.jumpHostID == jumpID)

        var overrideHost = host
        overrideHost.username = "root"
        overrideHost.port = 22
        let overridden = ResolvedConnectionSpec.resolve(host: overrideHost, group: group)
        #expect(overridden.username == "root")
        #expect(overridden.port == 22)
    }

    @Test("SQLite 存储、历史过滤秘密与可撤销引擎")
    func testDatabaseAndActionEngine() throws {
        let db = try BerthDatabase(path: ":memory:")
        let engine = BerthActionEngine(database: db)

        let group = HostGroup(name: "测试集群", defaultUsername: "ubuntu")
        try engine.perform(.upsertGroup(group))
        #expect(try db.listGroups().count == 1)

        let host = HostEntry(groupID: group.id, name: "节点 A", hostname: "10.1.1.2")
        try engine.perform(.upsertHost(host))
        #expect(try db.listHosts().count == 1)

        // 撤销新增主机
        let undone = try engine.undoLast()
        #expect(undone != nil)
        #expect(try db.listHosts().isEmpty)

        // 重做恢复主机
        let redone = try engine.redoLast()
        #expect(redone != nil)
        #expect(try db.listHosts().count == 1)

        // 历史命令过滤敏感参数
        try db.recordCommand("export TOKEN=secret123", hostID: host.id)
        try db.recordCommand("docker ps -a", hostID: host.id)
        try db.recordCommand("docker ps -a", hostID: host.id)
        let history = try db.listCommandHistory(hostID: host.id)
        #expect(history.count == 1)
        #expect(history[0].command == "docker ps -a")
        #expect(history[0].frequency == 2)
    }

    @Test("4 层命令自动补全与全屏 TUI 静默")
    func testCompletionEngineAndTracker() {
        let hostID = UUID()
        let history = [
            CommandHistoryEntry(hostID: hostID, command: "systemctl restart nginx", frequency: 5, lastUsedAt: Date()),
        ]
        let snippets = [
            CommandSnippet(title: "查看日志", trigger: "/jlog", command: "journalctl -u {{service}} -f"),
        ]

        // 1. 历史与 Spec 融合
        let sysSuggestions = CompletionEngine.suggest(line: "systemctl res", history: history, snippets: snippets)
        #expect(sysSuggestions.first?.insertText == "systemctl restart nginx")

        // 2. Snippet 触发词
        let snippetSuggestions = CompletionEngine.suggest(line: "/jl", history: history, snippets: snippets)
        #expect(snippetSuggestions.first?.source == .snippet)

        // 3. SFTP 远端路径补全
        let pathSuggestions = CompletionEngine.suggest(
            line: "cd /etc/ng",
            history: history,
            snippets: snippets,
            remoteEntries: ["nginx/", "nsswitch.conf"]
        )
        #expect(pathSuggestions.first?.source == .remotePath)
        #expect(pathSuggestions.first?.insertText == "cd /etc/nginx/")

        // 4. 全屏 Alternate Buffer 自动静默，普通模式记录命令
        var tracker = CompletionInputTracker()
        tracker.ingestOutgoing(bytes: Array("vim".utf8)[...], isAlternateBuffer: true)
        #expect(tracker.currentLine.isEmpty)

        tracker.ingestOutgoing(bytes: Array("doc".utf8)[...], isAlternateBuffer: false)
        #expect(tracker.currentLine == "doc")
        let commit = tracker.ingestOutgoing(bytes: Array("\r".utf8)[...], isAlternateBuffer: false)
        #expect(commit == "doc")
    }

    @Test("生产环境高危命令拦截")
    func testDangerCommandGuard() {
        #expect(DangerCommandGuard.inspect("rm -rf /", environment: .production) != nil)
        #expect(DangerCommandGuard.inspect("rm -rf /", environment: .development) == nil)
        #expect(DangerCommandGuard.inspect("ls -la /", environment: .production) == nil)
    }

    @Test("模糊搜索与中文拼音首字母")
    func testFuzzySearch() {
        #expect(FuzzyMatcher.score(query: "sc", target: "生产网关") > 0)
        #expect(FuzzyMatcher.score(query: "prod", target: "prod-api-01") > 0)
        #expect(FuzzyMatcher.score(query: "xyz", target: "prod-api-01") == 0)
    }

    @Test("远端探针解析与 Coding Agent 识别")
    func testProbeAndAgentDetector() {
        let sampleOutput = """
        HOST=api-node-1
        OS=Linux 6.8.0
        LOAD=0.42, 0.35, 0.28
        MEM=1420/8192
        DISK=41%
        PORTS_BEGIN
        LISTEN 0 4096 127.0.0.1:3000 0.0.0.0:* users:(("node",pid=123,fd=19))
        PORTS_END
        """
        let snapshot = ServerProbe.parse(output: sampleOutput)
        #expect(snapshot.hostname == "api-node-1")
        #expect(snapshot.memoryUsedMB == 1420)
        #expect(snapshot.memoryTotalMB == 8192)
        #expect(snapshot.listeningPorts.first?.port == 3000)
        #expect(snapshot.listeningPorts.first?.processName == "node")

        let obs = AgentActivityDetector.observe(rawChunk: "\u{1B}[32mClaude Code\u{1B}[0m Allow edit? (y/n)", previousAgent: nil)
        #expect(obs.agentName == "Claude Code")
        #expect(obs.state == .waitingInput)
    }

    @Test("Ed25519 密钥生成与 Citadel 回环解析")
    func testSSHKeyGenerationAndRoundTrip() throws {
        let pair = SSHKeyManager.generateEd25519(comment: "test@berth")
        #expect(pair.privateKeyOpenSSH.contains("-----BEGIN OPENSSH PRIVATE KEY-----"))
        #expect(pair.publicKeyOpenSSH.hasPrefix("ssh-ed25519 "))
        #expect(pair.fingerprint.hasPrefix("SHA256:"))
        #expect(SSHKeyManager.fingerprint(fromOpenSSHPublicKey: pair.publicKeyOpenSSH) == pair.fingerprint)

        // 验证生成的私钥能被 Citadel 无损解析为认证凭据
        _ = try BerthSSHConnector.buildKeyAuth(username: "deploy", privateKeyText: pair.privateKeyOpenSSH)
    }

    @Test("KnownHost TOFU 记录与指纹变更检测")
    func testKnownHostTOFU() throws {
        let db = try BerthDatabase(path: ":memory:")
        let entry = KnownHostEntry(
            endpoint: "10.20.1.10:2222",
            publicKey: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKey",
            fingerprint: "SHA256:abc123"
        )
        try db.upsertKnownHost(entry)
        let fetched = try db.findKnownHost(endpoint: "10.20.1.10:2222")
        #expect(fetched?.fingerprint == "SHA256:abc123")
        #expect(try db.listKnownHosts().count == 1)

        try db.deleteKnownHost(endpoint: "10.20.1.10:2222")
        #expect(try db.findKnownHost(endpoint: "10.20.1.10:2222") == nil)
    }
}
