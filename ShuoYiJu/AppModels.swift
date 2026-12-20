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

/// 任务分类：闹钟、定时、提醒。
enum TaskKind: String, Codable, CaseIterable, Identifiable, Equatable {
    case alarm
    case timer
    case reminder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .alarm: return "闹钟"
        case .timer: return "定时"
        case .reminder: return "提醒"
        }
    }

    var icon: String {
        switch self {
        case .alarm: return "alarm"
        case .timer: return "timer"
        case .reminder: return "bell"
        }
    }
}

/// 可管理的任务记录。既保存调度参数，也记录当前是否开启和最近一次排定的时间。
struct TaskRecord: Codable, Identifiable, Equatable {
    var id: String
    var kind: TaskKind
    var label: String
    var note: String?
    var mode: AlarmMode
    var enabled: Bool
    var createdAt: Date
    var updatedAt: Date

    // 闹钟参数
    var hour: Int?
    var minute: Int?
    /// 1 = 周一 ... 7 = 周日；空数组表示一次性。
    var repeatWeekdays: [Int]
    /// 一次性闹钟的具体日期；重复闹钟为 nil。
    var fixedDate: Date?

    // 定时参数
    var durationSeconds: Int?

    // 提醒参数
    var reminderDate: Date?

    /// 一次性任务/计时/提醒下一次触发时间；重复闹钟的显示时间由时间规则计算。
    var nextFireDate: Date?

    /// 本任务在通知中心里的请求标识；应用内/来电式任务由 engine 通过 taskID 查找。
    var notificationIDs: [String]

    init(
        id: String = UUID().uuidString,
        kind: TaskKind,
        label: String,
        note: String? = nil,
        mode: AlarmMode,
        enabled: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        hour: Int? = nil,
        minute: Int? = nil,
        repeatWeekdays: [Int] = [],
        fixedDate: Date? = nil,
        durationSeconds: Int? = nil,
        reminderDate: Date? = nil,
        nextFireDate: Date? = nil,
        notificationIDs: [String] = []
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.note = note
        self.mode = mode
        self.enabled = enabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.hour = hour
        self.minute = minute
        self.repeatWeekdays = repeatWeekdays
        self.fixedDate = fixedDate
        self.durationSeconds = durationSeconds
        self.reminderDate = reminderDate
        self.nextFireDate = nextFireDate
        self.notificationIDs = notificationIDs
    }

    var isRepeating: Bool {
        !repeatWeekdays.isEmpty
    }

    /// 重复闹钟在 `now` 之后的下一次触发时间。
    func nextRepeatingOccurrence(after now: Date = Date()) -> Date? {
        guard kind == .alarm, let hour = hour, let minute = minute, !repeatWeekdays.isEmpty else { return nil }
        let calendar = Calendar.current
        var best: Date?
        for day in repeatWeekdays {
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            components.weekday = day == 7 ? 1 : day + 1
            if let date = calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime) {
                if best == nil || date < best! { best = date }
            }
        }
        return best
    }

    /// 当前用于展示的“下一次”时间。
    func displayNextDate(now: Date = Date()) -> Date? {
        if kind == .alarm && isRepeating {
            return nextRepeatingOccurrence(after: now)
        }
        return nextFireDate
    }

    var repeatDescription: String {
        if repeatWeekdays.isEmpty { return "" }
        if repeatWeekdays.count == 7 { return "每天" }
        if repeatWeekdays == [1, 2, 3, 4, 5] { return "工作日" }
        if repeatWeekdays == [6, 7] { return "周末" }
        let names = ["一", "二", "三", "四", "五", "六", "日"]
        return "每周" + repeatWeekdays.map { names[$0 - 1] }.joined(separator: "、")
    }

    var durationDescription: String {
        let total = max(0, durationSeconds ?? 0)
        if total < 60 { return "\(total) 秒" }
        if total % 60 == 0 { return "\(total / 60) 分钟" }
        return "\(total / 60) 分 \(total % 60) 秒"
    }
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
    /// 关联到 TaskRecord 的 id。
    var taskID: String?
    /// 关联任务的分类。
    var kind: TaskKind?

    init(
        id: String,
        date: Date,
        label: String,
        mode: AlarmMode,
        repeatWeekdays: [Int],
        silentNotificationID: String?,
        backupNotificationID: String?,
        taskID: String? = nil,
        kind: TaskKind? = nil
    ) {
        self.id = id
        self.date = date
        self.label = label
        self.mode = mode
        self.repeatWeekdays = repeatWeekdays
        self.silentNotificationID = silentNotificationID
        self.backupNotificationID = backupNotificationID
        self.taskID = taskID
        self.kind = kind
    }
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
