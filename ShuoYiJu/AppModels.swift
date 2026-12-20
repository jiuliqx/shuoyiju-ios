import Foundation

/// 闹钟/提醒的四种落地方式。前两种不依赖 App 持续运行，后两种依赖后台保活。
enum AlarmMode: String, CaseIterable, Codable, Identifiable, Equatable {
    case shortcut
    case notification
    case audio
    case callkit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shortcut: return "系统闹钟（快捷指令）"
        case .notification: return "本地通知铃声"
        case .audio: return "应用内响铃（后台）"
        case .callkit: return "来电式全屏（CallKit）"
        }
    }

    var shortTitle: String {
        switch self {
        case .shortcut: return "系统闹钟"
        case .notification: return "通知铃声"
        case .audio: return "应用内响铃"
        case .callkit: return "来电式"
        }
    }

    var detail: String {
        switch self {
        case .shortcut:
            return "点按钮打开「快捷指令」，把闹钟真正写进系统时钟 App。最可靠，但需要你先创建一次快捷指令，并且每次要点一下按钮。"
        case .notification:
            return "到点弹通知并播放自定义铃声，App 被关闭也会触发。静音模式下只震动/显示横幅（除非拿到 Critical Alerts 权限）。"
        case .audio:
            return "App 在后台循环播放一段几乎无声的音频保持运行，到点用应用内播放器循环响铃，静音开关也挡不住。需要 App 留在后台，会耗电。"
        case .callkit:
            return "到点弹出系统「来电」全屏界面并响铃，最接近微信语音来电。实验性功能：需要 App 在后台运行，App Store 会拒，自签自用可以试。"
        }
    }

    var icon: String {
        switch self {
        case .shortcut: return "clock"
        case .notification: return "bell.badge"
        case .audio: return "alarm.fill"
        case .callkit: return "phone.fill"
        }
    }

    /// 是否需要 App 在后台保持运行。
    var requiresAppRunning: Bool {
        self == .audio || self == .callkit
    }
}

/// DeepSeek 返回的单个动作。全部字段都是可选的，由 App 根据 type 校验。
struct AIAction: Decodable {
    let type: String
    let time: String?
    let date: String?
    let label: String?
    let repeatWeekdays: [Int]?
    let seconds: Int?
    let datetime: String?
    let title: String?
    let note: String?

    enum CodingKeys: String, CodingKey {
        case type, time, date, label, seconds, datetime, title, note
        case repeatWeekdays = "repeat"
    }
}

struct AIPlan: Decodable {
    let summary: String?
    let actions: [AIAction]
}

/// 由本 App 的「应用内响铃 / 来电式」引擎管理的待触发闹钟。
struct ScheduledAlarm: Codable, Identifiable, Equatable {
    let id: String
    var date: Date
    let label: String
    let mode: AlarmMode
    /// 1 = 周一 ... 7 = 周日；空数组表示一次性。
    let repeatWeekdays: [Int]
    let silentNotificationID: String?
    let backupNotificationID: String?
}

/// 展示给用户的一条执行结果。
struct TaskOutcome: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let detail: String
    let succeeded: Bool
    /// 仅快捷指令模式使用：传给快捷指令的日期时间文本。
    var shortcutPayload: String?

    init(icon: String, title: String, detail: String, succeeded: Bool = true, shortcutPayload: String? = nil) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.succeeded = succeeded
        self.shortcutPayload = shortcutPayload
    }
}
