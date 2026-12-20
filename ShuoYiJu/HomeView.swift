import SwiftUI
import UIKit

struct AppBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.05, green: 0.08, blue: 0.20),
                Color(red: 0.03, green: 0.10, blue: 0.22),
                Color(red: 0.02, green: 0.03, blue: 0.08)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

struct ContentView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var engine: AlarmEngine
    @EnvironmentObject private var home: HomeViewModel
    @State private var showSettings = false

    private let examples = [
        "5 点叫我起床",
        "明早 7 点半闹钟，8 点提醒我开会",
        "10 分钟后提醒我泡面"
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        if !settings.hasAPIKey {
                            apiKeyBanner
                        }
                        inputCard
                        if home.isLoading {
                            loadingCard
                        }
                        if let error = home.errorMessage {
                            errorCard(error)
                        }
                        if let plan = home.plan {
                            resultCard(plan)
                        }
                        TaskOverviewView()
                        footer
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(settings)
                    .environmentObject(engine)
            }
        }
        .fullScreenCover(item: $engine.ringingAlarm) { alarm in
            RingingView(alarm: alarm)
                .environmentObject(engine)
        }
        .onChange(of: settings.alarmMode) { _ in
            engine.settingsDidChange()
        }
        .onChange(of: settings.backgroundKeepAlive) { _ in
            engine.settingsDidChange()
        }
    }

    // MARK: - 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("说一句")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("一句话，交给 DeepSeek 安排闹钟、计时和提醒")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.62))
            }

            HStack(spacing: 8) {
                Image(systemName: settings.alarmMode.icon)
                    .font(.caption.weight(.semibold))
                Text("当前方式：\(settings.alarmMode.shortTitle)")
                    .font(.caption.weight(.semibold))
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                Text(settings.alarmMode.requiresAppRunning ? "需保持后台" : "系统托管")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.07), in: Capsule())
        }
        .padding(.top, 8)
    }

    private var apiKeyBanner: some View {
        Button {
            showSettings = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "key.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text("还没配置 DeepSeek API Key")
                        .font(.subheadline.weight(.semibold))
                    Text("点这里去设置，Key 只保存在本机钥匙串")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(14)
            .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.orange.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 输入

    private var canSubmit: Bool {
        !home.isLoading &&
        !home.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        settings.hasAPIKey
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                if home.prompt.isEmpty {
                    Text("例如：明早 7 点叫我起床；10 分钟后提醒我关火")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.32))
                        .padding(.top, 11)
                        .padding(.leading, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $home.prompt)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                    .foregroundStyle(.white)
                    .font(.body)
                    .frame(minHeight: 96, maxHeight: 130)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(examples, id: \.self) { example in
                        Button {
                            home.prompt = example
                        } label: {
                            Text(example)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.8))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                home.submit()
            } label: {
                HStack(spacing: 8) {
                    if home.isLoading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "sparkles")
                    }
                    Text(home.isLoading ? "DeepSeek 正在安排…" : "让 DeepSeek 安排")
                        .font(.headline)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 0.30, green: 0.42, blue: 1.0),
                            Color(red: 0.38, green: 0.26, blue: 0.98)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .opacity(canSubmit ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
        }
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - 状态与结果

    private var loadingCard: some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(.white)
            Text("正在理解需求，并把它拆成具体动作…")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
        }
        .padding(14)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }

    private func resultCard(_ plan: AIPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let summary = plan.summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if home.outcomes.isEmpty {
                Text(home.isLoading ? "正在排定…" : "没有需要执行的动作。")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
            } else {
                ForEach(home.outcomes) { outcome in
                    OutcomeRow(outcome: outcome)
                }
            }

            if settings.alarmMode == .shortcut && home.outcomes.contains(where: { $0.shortcutPayload != nil }) {
                Text("点上面的「用快捷指令设置」，系统会打开快捷指令 App。没有这个快捷指令的话，先按使用说明创建一次。")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.caption)
                Text("AI 可能理解错时间，设置后可以在首页下方或「设置 → 管理我的任务」里核对。")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !engine.notificationAuthorized {
                Button {
                    openNotificationSettings()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.slash.fill")
                        Text("通知权限未开启，点这里去系统设置")
                            .font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
            }

            Text("提醒方式：\(settings.alarmMode.title)")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.35))
        }
        .foregroundStyle(.white.opacity(0.5))
        .padding(.horizontal, 4)
    }

    private func openNotificationSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            Task { @MainActor in
                UIApplication.shared.open(url)
            }
        }
    }
}

struct OutcomeRow: View {
    let outcome: TaskOutcome
    @EnvironmentObject private var engine: AlarmEngine

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: outcome.succeeded ? outcome.icon : "exclamationmark.triangle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(outcome.succeeded ? Color(red: 0.55, green: 0.78, blue: 1.0) : Color.orange)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 4) {
                Text(outcome.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(outcome.detail)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)

                if let payload = outcome.shortcutPayload, outcome.succeeded {
                    Button {
                        engine.openShortcut(payload: payload)
                    } label: {
                        Label("用快捷指令设置", systemImage: "arrow.up.right.square")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
    }
}
