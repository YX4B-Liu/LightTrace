import Foundation
import Security

/// 只在本机 Keychain 中保存云端 API Key，源码、UserDefaults 与 SwiftData 均不保存密钥。
///
/// 每个服务商一条记录（service + account 区分），换服务商不会互相覆盖；
/// Qwen 沿用 5.3 起的 service/account 名称，老用户已保存的 Key 无需重新录入。
enum KeychainStore {
    /// 界面只关心"这个服务商配好了没有"，不读回密钥内容。
    static func hasAPIKey(for provider: AIProvider) -> Bool {
        hasAPIKey(service: provider.keychainService, account: provider.keychainAccount)
    }

    static func hasAPIKey(service: String, account: String) -> Bool {
        guard let value = (try? loadAPIKey(service: service, account: account)) ?? nil else { return false }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func saveAPIKey(_ key: String, for provider: AIProvider) throws {
        try saveAPIKey(key, service: provider.keychainService, account: provider.keychainAccount)
    }

    static func saveAPIKey(_ key: String, service: String, account: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8), !data.isEmpty else {
            throw KeychainError.invalidValue
        }

        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var newItem = query
            attributes.forEach { newItem[$0.key] = $0.value }
            let addStatus = SecItemAdd(newItem as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.status(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw KeychainError.status(updateStatus)
        }
    }

    static func loadAPIKey(for provider: AIProvider) throws -> String? {
        try loadAPIKey(service: provider.keychainService, account: provider.keychainAccount)
    }

    static func loadAPIKey(service: String, account: String) throws -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            throw KeychainError.status(status)
        }
        return value
    }

    static func deleteAPIKey(for provider: AIProvider) {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: provider.keychainService,
            kSecAttrAccount: provider.keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}

private enum KeychainError: LocalizedError {
    case invalidValue
    case status(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidValue: L10n.text("API Key 不能为空。")
        case .status(let status): L10n.format("Keychain 操作失败（%d）。", status)
        }
    }
}
