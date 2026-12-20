import Foundation
import Combine

/// 首页状态：输入、加载、DeepSeek 计划、执行结果。
final class HomeViewModel: ObservableObject {
    @Published var prompt = ""
    @Published var isLoading = false
    @Published var plan: AIPlan?
    @Published var outcomes: [TaskOutcome] = []
    @Published var errorMessage: String?

    private let settings: SettingsStore

    init(settings: SettingsStore) {
        self.settings = settings
    }

    func submit() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }

        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            errorMessage = "请先在设置里填写 DeepSeek API Key"
            return
        }

        let mode = settings.alarmMode
        let baseURL = settings.baseURL
        let model = settings.model

        isLoading = true
        errorMessage = nil
        plan = nil
        outcomes = []

        Task { @MainActor in
            do {
                let parsed = try await DeepSeekClient.plan(input: text, apiKey: key, baseURL: baseURL, model: model)
                self.plan = parsed
                if parsed.actions.isEmpty {
                    self.isLoading = false
                    self.prompt = ""
                } else {
                    AlarmEngine.shared.applyPlan(parsed, mode: mode) { outcomes in
                        self.outcomes = outcomes
                        self.isLoading = false
                        self.prompt = ""
                    }
                }
            } catch {
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }
}
