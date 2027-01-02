import Foundation

public struct AIConfiguration: Equatable, Sendable {
    public static let defaultBaseURL = "https://api.deepseek.com"
    public static let defaultModel = "deepseek-flash"

    public static func storedModel(_ value: String?, baseURL: String) -> String {
        let name = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return defaultModel }
        if name == "deepseek-chat", URL(string: baseURL)?.host?.lowercased() == "api.deepseek.com" {
            return defaultModel
        }
        return name
    }

    public var enabled: Bool
    public var apiKey: String
    public var baseURL: String
    public var model: String

    public init(
        enabled: Bool = true,
        apiKey: String = "",
        baseURL: String = AIConfiguration.defaultBaseURL,
        model: String = AIConfiguration.defaultModel
    ) {
        self.enabled = enabled
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.model = model
    }

    public var isConfigured: Bool {
        enabled
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
