@preconcurrency import Citadel
import Crypto
import Foundation
import NIOCore
import NIOPosix
@preconcurrency import NIOSSH

/// 远端 SFTP 目录条目。
public struct RemoteFileItem: Sendable, Hashable, Identifiable {
    public var id: String { fullPath }
    public var name: String
    public var fullPath: String
    public var isDirectory: Bool
    public var size: UInt64
    public var permissions: UInt32
    public var longname: String

    public init(
        name: String,
        fullPath: String,
        isDirectory: Bool,
        size: UInt64,
        permissions: UInt32,
        longname: String
    ) {
        self.name = name
        self.fullPath = fullPath
        self.isDirectory = isDirectory
        self.size = size
        self.permissions = permissions
        self.longname = longname
    }

    public var permissionString: String {
        let mode = permissions & 0o777
        let chars: [(UInt32, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x"),
        ]
        let prefix = isDirectory ? "d" : "-"
        return prefix + String(chars.map { (mode & $0.0) != 0 ? $0.1 : "-" })
    }
}

public enum BerthSSHError: LocalizedError, Sendable {
    case missingCredential(String)
    case unsupportedKeyFormat(String)
    case connectionClosed
    case jumpChainCycle
    case hostKeyChanged(endpoint: String, expectedFingerprint: String, actualFingerprint: String, actualPublicKey: String)

    public var errorDescription: String? {
        switch self {
        case .missingCredential(let msg): msg
        case .unsupportedKeyFormat(let msg): msg
        case .connectionClosed: "SSH 连接已断开"
        case .jumpChainCycle: "检测到跳板机循环引用，请检查主机配置"
        case .hostKeyChanged(let endpoint, let expected, let actual, _):
            "主机 \(endpoint) 公钥指纹发生变化！原指纹 \(expected)，新指纹 \(actual)"
        }
    }
}

/// 线程安全的 PTY 输入与窗口尺寸句柄。
public final class PTYSessionHandle: @unchecked Sendable {
    private let writer: TTYStdinWriter

    init(writer: TTYStdinWriter) {
        self.writer = writer
    }

    public func write(_ bytes: [UInt8]) async throws {
        var buf = ByteBufferAllocator().buffer(capacity: bytes.count)
        buf.writeBytes(bytes)
        try await writer.write(buf)
    }

    public func resize(cols: Int, rows: Int) async throws {
        try await writer.changeSize(cols: cols, rows: rows, pixelWidth: 0, pixelHeight: 0)
    }
}

/// 活动 SSH 连接封装，统一管理 PTY、SFTP、本地端口转发和远端指标探针。
public final class ActiveSSHConnection: @unchecked Sendable {
    public let spec: ResolvedConnectionSpec
    private let client: SSHClient
    private let jumpClients: [SSHClient]
    private var sftpClient: SFTPClient?
    private let sftpLock = NSLock()

    init(spec: ResolvedConnectionSpec, client: SSHClient, jumpClients: [SSHClient] = []) {
        self.spec = spec
        self.client = client
        self.jumpClients = jumpClients
    }

    public var isConnected: Bool {
        client.isConnected
    }

    public func close() async {
        if let sftp = takeSFTP() {
            try? await sftp.close()
        }
        try? await client.close()
        for hop in jumpClients.reversed() {
            try? await hop.close()
        }
    }

    private func takeSFTP() -> SFTPClient? {
        sftpLock.withLock {
            let current = sftpClient
            sftpClient = nil
            return current
        }
    }

    /// 打开或复用同会话 SFTP 通道（免二次握手登录）。
    public func ensureSFTP() async throws -> SFTPClient {
        if let existing = sftpLock.withLock({ sftpClient }) {
            return existing
        }
        let created = try await client.openSFTP()
        sftpLock.withLock { sftpClient = created }
        return created
    }

    // MARK: - PTY 交互会话

    public func runPTYSession(
        cols: Int,
        rows: Int,
        onOutput: @escaping @Sendable ([UInt8]) -> Void,
        onReadyWriter: @escaping @Sendable (PTYSessionHandle) async -> Void
    ) async throws {
        let pty = SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true,
            term: "xterm-256color",
            terminalCharacterWidth: max(20, cols),
            terminalRowHeight: max(8, rows),
            terminalPixelWidth: 0,
            terminalPixelHeight: 0,
            terminalModes: SSHTerminalModes([:])
        )
        try await client.withPTY(pty) { inbound, outbound in
            // 按需自动附着持久 tmux 会话，或执行启动命令
            if spec.persistTmuxSession {
                let sessionName = "berth-\(spec.hostID.uuidString.prefix(8).lowercased())"
                let cmd = "tmux new-session -A -s \(sessionName)\n"
                try await outbound.write(ByteBuffer(string: cmd))
            } else if let startup = spec.startupCommand?.trimmingCharacters(in: .whitespacesAndNewlines), !startup.isEmpty {
                try await outbound.write(ByteBuffer(string: startup + "\n"))
            }

            await onReadyWriter(PTYSessionHandle(writer: outbound))

            for try await chunk in inbound {
                switch chunk {
                case .stdout(var buffer), .stderr(var buffer):
                    if let bytes = buffer.readBytes(length: buffer.readableBytes), !bytes.isEmpty {
                        onOutput(bytes)
                    }
                }
            }
        }
    }

    // MARK: - SFTP 操作

    public func resolveRealPath(_ path: String) async throws -> String {
        let sftp = try await ensureSFTP()
        return try await sftp.getRealPath(atPath: path)
    }

    public func listDirectory(at path: String) async throws -> [RemoteFileItem] {
        let sftp = try await ensureSFTP()
        let realDir = try await sftp.getRealPath(atPath: path)
        let listing = try await sftp.listDirectory(atPath: realDir)

        var items: [RemoteFileItem] = []
        for msg in listing {
            for comp in msg.components {
                if comp.filename == "." || comp.filename == ".." { continue }
                let perm = comp.attributes.permissions ?? 0
                let isDir = (perm & 0o170000) == 0o040000 || comp.longname.hasPrefix("d")
                let joined = realDir == "/" ? "/\(comp.filename)" : "\(realDir)/\(comp.filename)"
                items.append(RemoteFileItem(
                    name: comp.filename,
                    fullPath: joined,
                    isDirectory: isDir,
                    size: comp.attributes.size ?? 0,
                    permissions: perm,
                    longname: comp.longname
                ))
            }
        }
        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    public func downloadFile(remotePath: String, to localURL: URL) async throws {
        let sftp = try await ensureSFTP()
        let buffer = try await sftp.withFile(filePath: remotePath, flags: .read) { file in
            try await file.readAll()
        }
        let data = Data(buffer.readableBytesView)
        try data.write(to: localURL, options: .atomic)
    }

    public func readTextPreview(remotePath: String, maxBytes: Int = 256 * 1024) async throws -> String {
        let sftp = try await ensureSFTP()
        let buffer = try await sftp.withFile(filePath: remotePath, flags: .read) { file in
            try await file.read(from: 0, length: UInt32(maxBytes))
        }
        return String(buffer: buffer)
    }

    public func uploadFile(localURL: URL, to remoteDirectory: String) async throws {
        let sftp = try await ensureSFTP()
        let data = try Data(contentsOf: localURL)
        let target = remoteDirectory == "/"
            ? "/\(localURL.lastPathComponent)"
            : "\(remoteDirectory)/\(localURL.lastPathComponent)"
        try await sftp.withFile(filePath: target, flags: [.write, .create, .truncate]) { file in
            var buf = ByteBufferAllocator().buffer(capacity: data.count)
            buf.writeBytes(data)
            try await file.write(buf)
        }
    }

    public func createDirectory(at remotePath: String) async throws {
        let sftp = try await ensureSFTP()
        try await sftp.createDirectory(atPath: remotePath)
    }

    public func deleteItem(_ item: RemoteFileItem) async throws {
        let sftp = try await ensureSFTP()
        if item.isDirectory {
            try await sftp.rmdir(at: item.fullPath)
        } else {
            try await sftp.remove(at: item.fullPath)
        }
    }

    // MARK: - 单次只读远端健康探针

    public func probeServerSnapshot() async throws -> ServerMetricsSnapshot {
        let buffer = try await client.executeCommand(ServerProbe.probeScript, maxResponseSize: 256 * 1024)
        return ServerProbe.parse(output: String(buffer: buffer))
    }

    // MARK: - 本地端口转发 (-L)

    public func startLocalForward(rule: PortForwardRule) async throws -> LocalPortForwardHandle {
        let group = client.eventLoop.next()
        let sshClient = self.client
        let targetHost = rule.targetHost
        let targetPort = rule.targetPort

        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { localChannel in
                localChannel.eventLoop.makeCompletedFuture {
                    let origin = try SocketAddress(ipAddress: "127.0.0.1", port: rule.localPort)
                    let promise = localChannel.eventLoop.makePromise(of: Void.self)
                    Task {
                        do {
                            let remoteChannel = try await sshClient.createDirectTCPIPChannel(
                                using: SSHChannelType.DirectTCPIP(
                                    targetHost: targetHost,
                                    targetPort: targetPort,
                                    originatorAddress: origin
                                )
                            ) { channel in
                                channel.eventLoop.makeCompletedFuture {
                                    let (ours, theirs) = GlueHandler.matchedPair()
                                    try localChannel.pipeline.syncOperations.addHandler(ours)
                                    try channel.pipeline.syncOperations.addHandler(theirs)
                                }
                            }
                            remoteChannel.closeFuture.whenComplete { _ in
                                localChannel.close(promise: nil)
                            }
                            localChannel.closeFuture.whenComplete { _ in
                                remoteChannel.close(promise: nil)
                            }
                            promise.succeed(())
                        } catch {
                            localChannel.close(promise: nil)
                            promise.fail(error)
                        }
                    }
                    _ = promise
                }
            }

        let boundChannel = try await bootstrap.bind(host: rule.bindHost, port: rule.localPort).get()
        return LocalPortForwardHandle(rule: rule, serverChannel: boundChannel)
    }
}

public final class LocalPortForwardHandle: @unchecked Sendable {
    public let rule: PortForwardRule
    private let serverChannel: Channel

    init(rule: PortForwardRule, serverChannel: Channel) {
        self.rule = rule
        self.serverChannel = serverChannel
    }

    public var isActive: Bool { serverChannel.isActive }

    public func stop() async {
        try? await serverChannel.close().get()
    }
}

/// 双向字节流粘合器，用于本地 TCP 端口与 SSH DirectTCPIP 通道转发。
private final class GlueHandler: ChannelDuplexHandler {
    typealias InboundIn = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private var partner: GlueHandler?
    private var context: ChannelHandlerContext?
    private var pendingReads = false

    private init() {}

    static func matchedPair() -> (GlueHandler, GlueHandler) {
        let first = GlueHandler()
        let second = GlueHandler()
        first.partner = second
        second.partner = first
        return (first, second)
    }

    func handlerAdded(context: ChannelHandlerContext) {
        self.context = context
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        self.context = nil
        self.partner = nil
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        partner?.context?.writeAndFlush(data, promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        partner?.context?.close(promise: nil)
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        context.close(promise: nil)
    }
}

/// SSH 连接构建器（支持密码、OpenSSH 私钥、Keychain 托管、Multi-Hop JumpHost、TOFU 指纹校验）。
public enum BerthSSHConnector {
    public static func connect(
        spec: ResolvedConnectionSpec,
        jumpSpecs: [ResolvedConnectionSpec] = [],
        secretStore: SecretStoring,
        database: BerthDatabase? = nil,
        passwordOverride: String? = nil,
        passphraseOverride: String? = nil,
        trustChangedHostKey: Bool = false
    ) async throws -> ActiveSSHConnection {
        if jumpSpecs.isEmpty {
            let settings = try makeSettings(
                for: spec,
                secretStore: secretStore,
                database: database,
                passwordOverride: passwordOverride,
                passphraseOverride: passphraseOverride,
                trustChangedHostKey: trustChangedHostKey
            )
            let client = try await SSHClient.connect(to: settings)
            return ActiveSSHConnection(spec: spec, client: client)
        }

        // 逐跳建立隧道（jumpSpecs 按从外到内排列）
        var connectedHops: [SSHClient] = []
        do {
            let firstSettings = try makeSettings(
                for: jumpSpecs[0],
                secretStore: secretStore,
                database: database,
                passwordOverride: nil,
                passphraseOverride: nil,
                trustChangedHostKey: trustChangedHostKey
            )
            var currentClient = try await SSHClient.connect(to: firstSettings)
            connectedHops.append(currentClient)

            for hopSpec in jumpSpecs.dropFirst() {
                let hopSettings = try makeSettings(
                    for: hopSpec,
                    secretStore: secretStore,
                    database: database,
                    passwordOverride: nil,
                    passphraseOverride: nil,
                    trustChangedHostKey: trustChangedHostKey
                )
                currentClient = try await currentClient.jump(to: hopSettings)
                connectedHops.append(currentClient)
            }

            let targetSettings = try makeSettings(
                for: spec,
                secretStore: secretStore,
                database: database,
                passwordOverride: passwordOverride,
                passphraseOverride: passphraseOverride,
                trustChangedHostKey: trustChangedHostKey
            )
            let finalClient = try await currentClient.jump(to: targetSettings)
            return ActiveSSHConnection(spec: spec, client: finalClient, jumpClients: connectedHops)
        } catch {
            for hop in connectedHops.reversed() {
                try? await hop.close()
            }
            throw error
        }
    }

    private static func makeSettings(
        for spec: ResolvedConnectionSpec,
        secretStore: SecretStoring,
        database: BerthDatabase?,
        passwordOverride: String?,
        passphraseOverride: String?,
        trustChangedHostKey: Bool
    ) throws -> SSHClientSettings {
        let resolvedMaterial = try resolveCredentialMaterial(
            spec: spec,
            secretStore: secretStore,
            passwordOverride: passwordOverride,
            passphraseOverride: passphraseOverride
        )
        let endpoint = "\(spec.hostname):\(spec.port)"
        let validator: SSHHostKeyValidator = if let database {
            .custom(TOFUHostKeyValidator(
                endpoint: endpoint,
                database: database,
                allowReplacement: trustChangedHostKey
            ))
        } else {
            .acceptAnything()
        }
        var settings = SSHClientSettings(
            host: spec.hostname,
            port: spec.port,
            authenticationMethod: {
                (try? resolvedMaterial.makeAuthMethod()) ?? .passwordBased(username: spec.username, password: "")
            },
            hostKeyValidator: validator
        )
        settings.connectTimeout = TimeAmount.seconds(15)
        return settings
    }

    private enum ResolvedCredentialMaterial: Sendable {
        case password(username: String, password: String)
        case privateKey(username: String, keyText: String, decryptionData: Data?)

        func makeAuthMethod() throws -> SSHAuthenticationMethod {
            switch self {
            case .password(let username, let password):
                return .passwordBased(username: username, password: password)
            case .privateKey(let username, let keyText, let decryptionData):
                return try BerthSSHConnector.buildKeyAuth(
                    username: username,
                    privateKeyText: keyText,
                    decryptionKey: decryptionData
                )
            }
        }
    }

    private static func resolveCredentialMaterial(
        spec: ResolvedConnectionSpec,
        secretStore: SecretStoring,
        passwordOverride: String?,
        passphraseOverride: String?
    ) throws -> ResolvedCredentialMaterial {
        let account = spec.credentialID?.uuidString ?? spec.hostID.uuidString
        let passphrase = passphraseOverride ?? (try? secretStore.loadSecret(account: account, kind: .passphrase))
        let decryptionData = passphrase?.data(using: .utf8)

        switch spec.authMethod {
        case .password:
            guard let pw = passwordOverride ?? (try? secretStore.loadSecret(account: account, kind: .password)), !pw.isEmpty else {
                throw BerthSSHError.missingCredential("未在钥匙串中找到密码，请输入连接密码")
            }
            return .password(username: spec.username, password: pw)

        case .keychainKey:
            guard let keyText = try? secretStore.loadSecret(account: account, kind: .privateKey), !keyText.isEmpty else {
                throw BerthSSHError.missingCredential("钥匙串中未保存私钥内容")
            }
            _ = try buildKeyAuth(username: spec.username, privateKeyText: keyText, decryptionKey: decryptionData)
            return .privateKey(username: spec.username, keyText: keyText, decryptionData: decryptionData)

        case .privateKeyFile:
            let path = (spec.privateKeyPath ?? "~/.ssh/id_ed25519")
            let expanded = (path as NSString).expandingTildeInPath
            guard let keyText = try? String(contentsOfFile: expanded, encoding: .utf8) else {
                throw BerthSSHError.missingCredential("无法读取私钥文件：\(expanded)")
            }
            _ = try buildKeyAuth(username: spec.username, privateKeyText: keyText, decryptionKey: decryptionData)
            return .privateKey(username: spec.username, keyText: keyText, decryptionData: decryptionData)

        case .agent:
            let candidates = [
                spec.privateKeyPath,
                "~/.ssh/id_ed25519",
                "~/.ssh/id_rsa",
            ].compactMap { $0 }
            for candidate in candidates {
                let expanded = (candidate as NSString).expandingTildeInPath
                if let keyText = try? String(contentsOfFile: expanded, encoding: .utf8),
                   (try? buildKeyAuth(username: spec.username, privateKeyText: keyText, decryptionKey: decryptionData)) != nil {
                    return .privateKey(username: spec.username, keyText: keyText, decryptionData: decryptionData)
                }
            }
            if let pw = passwordOverride ?? (try? secretStore.loadSecret(account: account, kind: .password)), !pw.isEmpty {
                return .password(username: spec.username, password: pw)
            }
            throw BerthSSHError.missingCredential("未找到可用的默认私钥（~/.ssh/id_ed25519）或钥匙串密码")
        }
    }

    public static func buildKeyAuth(
        username: String,
        privateKeyText: String,
        decryptionKey: Data? = nil
    ) throws -> SSHAuthenticationMethod {
        let keyType = try SSHKeyDetection.detectPrivateKeyType(from: privateKeyText)
        switch keyType {
        case .ed25519:
            let key = try Curve25519.Signing.PrivateKey(sshEd25519: privateKeyText, decryptionKey: decryptionKey)
            return .ed25519(username: username, privateKey: key)
        case .rsa:
            let key = try Insecure.RSA.PrivateKey(sshRsa: privateKeyText, decryptionKey: decryptionKey)
            return .rsa(username: username, privateKey: key)
        default:
            throw BerthSSHError.unsupportedKeyFormat("当前版本暂不支持 \(keyType.description) 私钥格式，建议使用 Ed25519 或 RSA")
        }
    }
}

/// 基于 TOFU（首次连接信任、指纹变更拦截）的 SSH 主机密钥校验器。
public final class TOFUHostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let endpoint: String
    private let database: BerthDatabase
    private let allowReplacement: Bool

    public init(endpoint: String, database: BerthDatabase, allowReplacement: Bool = false) {
        self.endpoint = endpoint
        self.database = database
        self.allowReplacement = allowReplacement
    }

    public func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let openSSHText = String(openSSHPublicKey: hostKey)
        let fingerprint = SSHKeyManager.fingerprint(fromOpenSSHPublicKey: openSSHText) ?? openSSHText

        do {
            if let existing = try database.findKnownHost(endpoint: endpoint) {
                if existing.publicKey == openSSHText || allowReplacement {
                    var updated = existing
                    updated.publicKey = openSSHText
                    updated.fingerprint = fingerprint
                    updated.lastSeenAt = Date()
                    try database.upsertKnownHost(updated)
                    validationCompletePromise.succeed(())
                } else {
                    validationCompletePromise.fail(BerthSSHError.hostKeyChanged(
                        endpoint: endpoint,
                        expectedFingerprint: existing.fingerprint,
                        actualFingerprint: fingerprint,
                        actualPublicKey: openSSHText
                    ))
                }
            } else {
                let record = KnownHostEntry(
                    endpoint: endpoint,
                    publicKey: openSSHText,
                    fingerprint: fingerprint
                )
                try database.upsertKnownHost(record)
                validationCompletePromise.succeed(())
            }
        } catch {
            validationCompletePromise.fail(error)
        }
    }
}

/// TCP 连通性与往返延迟探测（用于编辑器「测试连接」和卡片连通性检测）。
public enum SSHReachabilityTester {
    public static func probeTCP(host: String, port: Int, timeoutSeconds: Int64 = 5) async -> Result<Int, Error> {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty, port > 0, port <= 65535 else {
            return .failure(BerthSSHError.missingCredential("请输入有效的主机地址与端口"))
        }
        let start = ContinuousClock.now
        let group = MultiThreadedEventLoopGroup.singleton
        let bootstrap = ClientBootstrap(group: group)
            .connectTimeout(.seconds(timeoutSeconds))
            .channelOption(.socketOption(.so_reuseaddr), value: 1)

        do {
            let channel = try await bootstrap.connect(host: cleanHost, port: port).get()
            let elapsed = start.duration(to: .now)
            try? await channel.close().get()
            let ms = Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            return .success(max(1, ms))
        } catch {
            return .failure(error)
        }
    }
}
