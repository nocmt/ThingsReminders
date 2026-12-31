import Foundation

public struct AIConfiguration: Equatable, Sendable {
    public var enabled: Bool
    public var apiKey: String
    public var baseURL: String
    public var model: String

    public init(
        enabled: Bool = true,
        apiKey: String = "",
        baseURL: String = "https://api.deepseek.com",
        model: String = "deepseek-chat"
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
