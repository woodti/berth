import Foundation
import Security

/// 基于 macOS Keychain 的安全凭据托管，密码、私钥口令与私钥文本绝不写入 SQLite 或明文配置。
public enum KeychainSecretKind: String, Sendable {
    case password = "password"
    case privateKey = "private-key"
    case passphrase = "passphrase"
}

public protocol SecretStoring: Sendable {
    func saveSecret(_ value: String, account: String, kind: KeychainSecretKind) throws
    func loadSecret(account: String, kind: KeychainSecretKind) throws -> String?
    func deleteSecret(account: String, kind: KeychainSecretKind) throws
}

public enum KeychainError: LocalizedError, Sendable {
    case unexpectedStatus(OSStatus)
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            if let msg = SecCopyErrorMessageString(status, nil) as String? {
                return "钥匙串操作失败（\(status)）：\(msg)"
            }
            return "钥匙串操作失败（状态码：\(status)）"
        case .encodingFailed:
            return "凭据文本编码失败"
        }
    }
}

public struct KeychainStore: SecretStoring {
    public let servicePrefix: String

    public init(servicePrefix: String = "com.woodui.berth") {
        self.servicePrefix = servicePrefix
    }

    private func serviceName(for kind: KeychainSecretKind) -> String {
        "\(servicePrefix).\(kind.rawValue)"
    }

    public func saveSecret(_ value: String, account: String, kind: KeychainSecretKind) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        let service = serviceName(for: kind)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw KeychainError.unexpectedStatus(updateStatus)
        }

        var insertQuery = baseQuery
        insertQuery[kSecValueData as String] = data
        insertQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(insertQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError.unexpectedStatus(addStatus)
        }
    }

    public func loadSecret(account: String, kind: KeychainSecretKind) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName(for: kind),
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        guard let data = item as? Data, let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return text
    }

    public func deleteSecret(account: String, kind: KeychainSecretKind) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName(for: kind),
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

/// 测试用内存凭据库。
public final class InMemorySecretStore: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]

    public init() {}

    private func key(_ account: String, _ kind: KeychainSecretKind) -> String {
        "\(kind.rawValue)::\(account)"
    }

    public func saveSecret(_ value: String, account: String, kind: KeychainSecretKind) throws {
        lock.withLock { storage[key(account, kind)] = value }
    }

    public func loadSecret(account: String, kind: KeychainSecretKind) throws -> String? {
        lock.withLock { storage[key(account, kind)] }
    }

    public func deleteSecret(account: String, kind: KeychainSecretKind) throws {
        _ = lock.withLock { storage.removeValue(forKey: key(account, kind)) }
    }
}
