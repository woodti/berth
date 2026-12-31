@preconcurrency import Citadel
import Crypto
import Foundation

public struct GeneratedSSHKeyPair: Sendable, Hashable {
    public var privateKeyOpenSSH: String
    public var publicKeyOpenSSH: String
    public var fingerprint: String

    public init(privateKeyOpenSSH: String, publicKeyOpenSSH: String, fingerprint: String) {
        self.privateKeyOpenSSH = privateKeyOpenSSH
        self.publicKeyOpenSSH = publicKeyOpenSSH
        self.fingerprint = fingerprint
    }
}

public struct DiscoveredLocalKey: Sendable, Hashable, Identifiable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var publicKeyPath: String
    public var algorithm: String
    public var publicKey: String
    public var fingerprint: String

    public init(
        name: String,
        path: String,
        publicKeyPath: String,
        algorithm: String,
        publicKey: String,
        fingerprint: String
    ) {
        self.name = name
        self.path = path
        self.publicKeyPath = publicKeyPath
        self.algorithm = algorithm
        self.publicKey = publicKey
        self.fingerprint = fingerprint
    }
}

/// 纯 Swift OpenSSH Ed25519 密钥生成、指纹计算与本机 `~/.ssh` 只读发现。
public enum SSHKeyManager {
    public static func generateEd25519(comment: String = "berth@mac") -> GeneratedSSHKeyPair {
        let key = Curve25519.Signing.PrivateKey()
        let privatePEM = key.makeSSHRepresentation(comment: comment)
        let wire = ed25519PublicKeyWireFormat(rawPublicKey: key.publicKey.rawRepresentation)
        let base64Pub = wire.base64EncodedString()
        let cleanComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let pubLine = cleanComment.isEmpty ? "ssh-ed25519 \(base64Pub)" : "ssh-ed25519 \(base64Pub) \(cleanComment)"
        let fp = sha256Fingerprint(ofWireBytes: wire)
        return GeneratedSSHKeyPair(
            privateKeyOpenSSH: privatePEM,
            publicKeyOpenSSH: pubLine,
            fingerprint: fp
        )
    }

    public static func fingerprint(fromOpenSSHPublicKey line: String) -> String? {
        let parts = line.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
        guard parts.count >= 2, let wire = Data(base64Encoded: String(parts[1])) else {
            return nil
        }
        return sha256Fingerprint(ofWireBytes: wire)
    }

    public static func discoverLocalKeys(directory: String = ("~/.ssh" as NSString).expandingTildeInPath) -> [DiscoveredLocalKey] {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
            return []
        }
        var results: [DiscoveredLocalKey] = []
        for file in entries.sorted() where file.hasSuffix(".pub") {
            let pubPath = (directory as NSString).appendingPathComponent(file)
            guard let pubText = try? String(contentsOfFile: pubPath, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !pubText.isEmpty else { continue }
            let baseName = String(file.dropLast(4))
            let privPath = (directory as NSString).appendingPathComponent(baseName)
            let algo = algorithmDisplayName(fromPublicKeyLine: pubText)
            let fp = fingerprint(fromOpenSSHPublicKey: pubText) ?? "-"
            results.append(DiscoveredLocalKey(
                name: baseName,
                path: FileManager.default.fileExists(atPath: privPath) ? privPath : pubPath,
                publicKeyPath: pubPath,
                algorithm: algo,
                publicKey: pubText,
                fingerprint: fp
            ))
        }
        return results
    }

    private static func ed25519PublicKeyWireFormat(rawPublicKey: Data) -> Data {
        var wire = Data()
        appendSSHString("ssh-ed25519".data(using: .utf8)!, to: &wire)
        appendSSHString(rawPublicKey, to: &wire)
        return wire
    }

    private static func appendSSHString(_ bytes: Data, to output: inout Data) {
        var length = UInt32(bytes.count).bigEndian
        withUnsafeBytes(of: &length) { output.append(contentsOf: $0) }
        output.append(bytes)
    }

    private static func sha256Fingerprint(ofWireBytes wire: Data) -> String {
        let digest = SHA256.hash(data: wire)
        let b64 = Data(digest).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return "SHA256:\(b64)"
    }

    private static func algorithmDisplayName(fromPublicKeyLine line: String) -> String {
        let prefix = line.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        switch prefix {
        case "ssh-ed25519": return "Ed25519"
        case "ssh-rsa": return "RSA"
        case "ecdsa-sha2-nistp256": return "ECDSA P-256"
        case "ecdsa-sha2-nistp384": return "ECDSA P-384"
        case "ecdsa-sha2-nistp521": return "ECDSA P-521"
        default: return prefix.isEmpty ? "Unknown" : prefix
        }
    }
}
