import Foundation
import Combine

/// 用户设置。API Key 存 Keychain，其余存 UserDefaults。
/// 约定：只在主线程读写（界面、闹钟引擎都按这个约定调用）。
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private static let apiKeyAccount = "deepseek.api.key"
    private static let baseURLKey = "deepseek.baseURL"
    private static let modelKey = "deepseek.model"
    private static let alarmModeKey = "prefs.alarmMode"
    private static let keepAliveKey = "backgroundKeepAlive"
    private static let shortcutNameKey = "shortcutName"

    @Published var apiKey: String {
        didSet { Keychain.set(apiKey, for: Self.apiKeyAccount) }
    }

    @Published var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: Self.baseURLKey) }
    }

    @Published var model: String {
        didSet { UserDefaults.standard.set(model, forKey: Self.modelKey) }
    }

    @Published var alarmMode: AlarmMode {
        didSet { UserDefaults.standard.set(alarmMode.rawValue, forKey: Self.alarmModeKey) }
    }

    @Published var backgroundKeepAlive: Bool {
        didSet { UserDefaults.standard.set(backgroundKeepAlive, forKey: Self.keepAliveKey) }
    }

    @Published var shortcutName: String {
        didSet { UserDefaults.standard.set(shortcutName, forKey: Self.shortcutNameKey) }
    }

    private init() {
        let defaults = UserDefaults.standard
        apiKey = Keychain.get(Self.apiKeyAccount) ?? ""
        baseURL = defaults.string(forKey: Self.baseURLKey) ?? "https://api.deepseek.com"
        model = defaults.string(forKey: Self.modelKey) ?? "deepseek-chat"
        alarmMode = AlarmMode(rawValue: defaults.string(forKey: Self.alarmModeKey) ?? "") ?? .notification
        backgroundKeepAlive = defaults.object(forKey: Self.keepAliveKey) as? Bool ?? true
        shortcutName = defaults.string(forKey: Self.shortcutNameKey) ?? "说一句设闹钟"
    }

    var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var effectiveShortcutName: String {
        let name = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "说一句设闹钟" : name
    }
}
