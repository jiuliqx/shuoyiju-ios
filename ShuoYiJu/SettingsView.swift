import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var engine: AlarmEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                deepSeekSection
                modeSection
                manageSection
                guideSection
                aboutSection
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
            .onChange(of: settings.alarmMode) { _ in
                engine.settingsDidChange()
            }
            .onChange(of: settings.backgroundKeepAlive) { _ in
                engine.settingsDidChange()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var deepSeekSection: some View {
        Section {
            SecureField("API Key（sk-...）", text: $settings.apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("Base URL", text: $settings.baseURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("模型", text: $settings.model)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Link("获取 DeepSeek API Key", destination: URL(string: "https://platform.deepseek.com/api_keys")!)
        } header: {
            Text("DeepSeek")
        } footer: {
            Text("Key 只保存在本机钥匙串，不经过任何中转服务器。Base URL 一般填 https://api.deepseek.com；模型默认 deepseek-chat。调用会产生 DeepSeek 费用。")
        }
    }

    private var modeSection: some View {
        Section {
            ForEach(AlarmMode.allCases) { mode in
                Button {
                    settings.alarmMode = mode
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: settings.alarmMode == mode ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(settings.alarmMode == mode ? Color.accentColor : Color.secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mode.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(mode.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
            }

            if settings.alarmMode == .shortcut {
                TextField("快捷指令名称", text: $settings.shortcutName)
                    .autocorrectionDisabled()
            }

            if settings.alarmMode.requiresAppRunning {
                Toggle("后台保活", isOn: $settings.backgroundKeepAlive)
            }

            Button("请求通知权限") {
                engine.requestNotificationAuthorization { _ in }
            }

            HStack {
                Text("通知权限")
                Spacer()
                Text(engine.notificationAuthorized ? "已开启" : "未开启")
                    .foregroundStyle(engine.notificationAuthorized ? Color.green : Color.orange)
            }

            HStack {
                Text("Critical Alerts（静音也响）")
                Spacer()
                Text(engine.criticalAlertsEnabled ? "已启用" : "未启用")
                    .foregroundStyle(engine.criticalAlertsEnabled ? Color.green : Color.secondary)
            }
        } header: {
            Text("提醒方式")
        } footer: {
            Text("Critical Alerts 需要 Apple 单独批准并写进描述文件；普通证书/多数签名证书没有它，这时静音模式下通知只震动/显示横幅。来电式和后台响铃需要 App 保持运行并耗电；快捷指令模式最可靠，但要先创建一次快捷指令并每次点按钮。")
        }
    }

    private var manageSection: some View {
        Section("闹钟与提醒") {
            NavigationLink("管理我的任务") {
                TaskManagementView()
            }
        }
    }

    private var guideSection: some View {
        Section("使用说明") {
            NavigationLink("四种方式使用事项") {
                GuideView()
            }
            Button("打开系统通知设置") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    openURL(url)
                }
            }
        }
    }

    private var aboutSection: some View {
        Section("关于") {
            LabeledContent("版本", value: "1.0.0")
            Text("本 App 不会把你的需求发送给 DeepSeek 以外的服务器；API Key 存在钥匙串。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
