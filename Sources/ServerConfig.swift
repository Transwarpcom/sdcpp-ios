import Foundation
import Combine

/// 后端地址与 API Key 的持久化：
/// - 地址存 UserDefaults（不是秘密）
/// - Key 存 Keychain（重启 App、重装前的系统级持久化，不上 iCloud）
@MainActor
final class ServerConfig: ObservableObject {
    @Published var baseURL: String {
        didSet { defaults.set(baseURL, forKey: Keys.baseURL) }
    }
    @Published var apiKey: String {
        didSet { KeychainStore.save(apiKey, account: Keys.apiKey) }
    }
    @Published private(set) var lastSavedAt: Date?

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let baseURL = "sdcpp.baseURL"
        static let apiKey = "sdcpp.apiKey"
        static let savedAt = "sdcpp.savedAt"
    }

    init() {
        let savedURL = defaults.string(forKey: Keys.baseURL) ?? ""
        baseURL = ServerConfig.normalize(savedURL)
        apiKey = KeychainStore.load(account: Keys.apiKey) ?? ""
        lastSavedAt = defaults.object(forKey: Keys.savedAt) as? Date
    }

    var isConfigured: Bool {
        URL(string: baseURL) != nil && !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func save() {
        let now = Date()
        defaults.set(now, forKey: Keys.savedAt)
        lastSavedAt = now
    }

    /// 去掉首尾空格、补 scheme、去掉结尾斜杠
    static func normalize(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        if !t.lowercased().hasPrefix("http://") && !t.lowercased().hasPrefix("https://") {
            t = "https://" + t
        }
        while t.hasSuffix("/") { t.removeLast() }
        return t
    }
}
