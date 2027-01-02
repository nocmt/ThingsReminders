import Foundation
import Observation
import Security
import ThingsRemindersCore

@MainActor
@Observable
final class AIConfigurationStore {
    static let shared = AIConfigurationStore()

    private let defaults: UserDefaults
    private let service: String
    private let account = "deepseek-api-key"

    init(defaults: UserDefaults = .standard, service: String = "com.local.ThingsReminders.ai") {
        self.defaults = defaults
        self.service = service
    }

    func load() -> AIConfiguration {
        let baseURL = defaults.string(forKey: "ai.baseURL") ?? AIConfiguration.defaultBaseURL
        return AIConfiguration(
            enabled: defaults.object(forKey: "ai.enabled") as? Bool ?? true,
            apiKey: readKeychainKey() ?? ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"] ?? "",
            baseURL: baseURL,
            model: AIConfiguration.storedModel(defaults.string(forKey: "ai.model"), baseURL: baseURL)
        )
    }

    func save(_ configuration: AIConfiguration) throws {
        try saveKeychainKey(configuration.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
        defaults.set(configuration.enabled, forKey: "ai.enabled")
        defaults.set(configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "ai.baseURL")
        defaults.set(configuration.model.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "ai.model")
    }

    private func readKeychainKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func saveKeychainKey(_ key: String) throws {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if key.isEmpty {
            let status = SecItemDelete(baseQuery as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw keychainError(status)
            }
            return
        }
        let data = Data(key.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, update as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw keychainError(updateStatus) }
        var add = baseQuery
        add[kSecValueData as String] = data
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw keychainError(addStatus) }
    }

    private func keychainError(_ status: OSStatus) -> Error {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: SecCopyErrorMessageString(status, nil) as String? ?? "无法访问钥匙串（\(status)）。"])
    }
}
