import Foundation
import Combine
import UserNotifications
import AVFoundation
import UIKit

/// 闹钟/提醒调度与响铃引擎。
///
/// 所有公开方法都约定在主线程调用（界面、Timer、通知回调与 CallKit 回调都已切到主线程）。
final class AlarmEngine: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = AlarmEngine()

    // MARK: - 对外状态

    /// 等待「应用内响铃 / 来电式」触发的闹钟。
    @Published private(set) var pendingAlarms: [ScheduledAlarm] = []
    /// 非 nil 时显示全屏响铃界面。
    @Published var ringingAlarm: ScheduledAlarm?
    @Published private(set) var notificationAuthorized = false
    @Published private(set) var criticalAlertsEnabled = false
    /// 首页/管理页展示的全部任务（闹钟、定时、提醒）。
    @Published private(set) var tasks: [TaskRecord] = []
    /// 任务操作失败时的提示。
    @Published var taskActionMessage: String?

    // MARK: - 私有状态

    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private let alarmsKey = "shuoyiju.pendingAlarms"
    private let tasksKey = "shuoyiju.tasks"

    private let alarmSound = UNNotificationSound(named: UNNotificationSoundName("alarm.wav"))
    private let alarmCategory = "SHUOYIJU_ALARM"
    private let reminderCategory = "SHUOYIJU_REMINDER"
    private let snoozeAction = "SHUOYIJU_SNOOZE"

    private var fireTimer: Timer?
    private var keepAlivePlayer: AVAudioPlayer?
    private var alarmPlayer: AVAudioPlayer?
    private var queuedAlarms: [ScheduledAlarm] = []
    private var started = false

    private let displayDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = .current
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private enum UserInfoKey {
        static let kind = "alarmKind"
        static let mode = "alarmMode"
        static let label = "alarmLabel"
        static let displayTime = "alarmTime"
        static let group = "alarmGroupID"
    }

    private final class ErrorBox {
        var error: Error?
    }

    private final class OutcomeCollector {
        private let lock = NSLock()
        private var items: [(Int, TaskOutcome)] = []

        func add(index: Int, outcome: TaskOutcome) {
            lock.lock()
            items.append((index, outcome))
            lock.unlock()
        }

        func sortedOutcomes() -> [TaskOutcome] {
            lock.lock()
            defer { lock.unlock() }
            return items.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
    }

    // MARK: - 生命周期

    /// 在 App 启动时调用一次。
    func start() {
        guard !started else { return }
        started = true

        center.delegate = self
        registerCategories()

        CallKitManager.shared.onAnswer = { [weak self] alarm in
            self?.handleCallAnswered(alarm)
        }
        CallKitManager.shared.onEnd = { [weak self] alarm in
            self?.handleCallEnded(alarm)
        }

        loadAlarms()
        loadTasks()
        migrateLegacyEngineAlarms()
        migrateLegacyNotificationTasks()
        requestNotificationAuthorization(completion: nil)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )

        syncAudioSession()
        armTimer()
    }

    @objc private func appDidBecomeActive() {
        refreshAuthorization()
        syncAudioSession()
        fireDueAlarms()
        markExpiredTasks()
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let number = info[AVAudioSessionInterruptionTypeKey] as? NSNumber,
              let type = AVAudioSession.InterruptionType(rawValue: number.uintValue) else { return }
        if type == .ended {
            onMain { [weak self] in
                guard let self = self else { return }
                if self.ringingAlarm != nil {
                    self.startAlarmSound()
                } else {
                    self.syncAudioSession()
                }
            }
        }
    }

    // MARK: - 权限

    func requestNotificationAuthorization(completion: ((Bool) -> Void)? = nil) {
        var options: UNAuthorizationOptions = [.alert, .sound, .badge]
        // 没有 Critical Alerts entitlement 时系统会忽略这一项，不影响普通通知。
        options.insert(.criticalAlert)
        center.requestAuthorization(options: options) { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.refreshAuthorization()
                completion?(granted)
            }
        }
    }

    func refreshAuthorization() {
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.notificationAuthorized =
                    settings.authorizationStatus == .authorized ||
                    settings.authorizationStatus == .provisional ||
                    settings.authorizationStatus == .ephemeral
                self.criticalAlertsEnabled = settings.criticalAlertSetting == .enabled
            }
        }
    }

    private func registerCategories() {
        let snooze = UNNotificationAction(identifier: snoozeAction, title: "5 分钟后再提醒", options: [])
        let alarm = UNNotificationCategory(
            identifier: alarmCategory,
            actions: [snooze],
            intentIdentifiers: [],
            options: []
        )
        let reminder = UNNotificationCategory(
            identifier: reminderCategory,
            actions: [snooze],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([alarm, reminder])
    }

    // MARK: - 执行 AI 计划

    /// 把 DeepSeek 解析出的动作逐条落地。完成回调一定在主线程。
    func applyPlan(_ plan: AIPlan, mode: AlarmMode, completion: @escaping ([TaskOutcome]) -> Void) {
        let actions = plan.actions
        guard !actions.isEmpty else {
            completion([])
            return
        }

        let group = DispatchGroup()
        let collector = OutcomeCollector()

        for (index, action) in actions.enumerated() {
            group.enter()
            execute(action: action, mode: mode) { outcome in
                collector.add(index: index, outcome: outcome)
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            self?.syncAudioSession()
            self?.armTimer()
            completion(collector.sortedOutcomes())
        }
    }

    private func execute(action: AIAction, mode: AlarmMode, completion: @escaping (TaskOutcome) -> Void) {
        switch action.type.lowercased() {
        case "set_alarm":
            executeAlarm(action: action, mode: mode, completion: completion)
        case "set_timer":
            executeTimer(action: action, mode: mode, completion: completion)
        case "add_reminder":
            executeReminder(action: action, completion: completion)
        default:
            completion(failure("未识别的动作类型：\(action.type)"))
        }
    }

    private func executeAlarm(action: AIAction, mode: AlarmMode, completion: @escaping (TaskOutcome) -> Void) {
        guard let time = parseTime(action.time) else {
            completion(failure("无法识别闹钟时间，需要 HH:mm 格式"))
            return
        }
        let label = labelText(action.label, fallback: "闹钟")
        let repeatDays = normalizeWeekdays(action.repeatWeekdays)
        var fixedDate: Date?
        if repeatDays.isEmpty, let dateString = cleaned(action.date) {
            guard let date = resolveDate(hour: time.hour, minute: time.minute, dateString: dateString) else {
                completion(failure("这个时间已经过去，或者日期无法识别"))
                return
            }
            fixedDate = date
        }
        let record = TaskRecord(
            kind: .alarm,
            label: label,
            mode: mode,
            hour: time.hour,
            minute: time.minute,
            repeatWeekdays: repeatDays,
            fixedDate: fixedDate
        )
        scheduleRecord(record) { [weak self] scheduled, outcome in
            if outcome.succeeded {
                self?.upsertTask(scheduled)
            }
            completion(outcome)
        }
    }

    private func executeTimer(action: AIAction, mode: AlarmMode, completion: @escaping (TaskOutcome) -> Void) {
        guard let requested = action.seconds, requested > 0 else {
            completion(failure("计时秒数无效"))
            return
        }
        let total = max(1, min(requested, 86400))
        let label = labelText(action.label, fallback: "计时")
        let effectiveMode: AlarmMode = mode == .shortcut ? .notification : mode
        let record = TaskRecord(
            kind: .timer,
            label: label,
            mode: effectiveMode,
            durationSeconds: total,
            nextFireDate: Date().addingTimeInterval(TimeInterval(total))
        )
        scheduleRecord(record) { [weak self] scheduled, outcome in
            if outcome.succeeded {
                self?.upsertTask(scheduled)
            }
            completion(outcome)
        }
    }

    private func executeReminder(action: AIAction, completion: @escaping (TaskOutcome) -> Void) {
        guard let date = parseDateTime(action.datetime) else {
            completion(failure("提醒时间无法识别，需要 yyyy-MM-dd HH:mm"))
            return
        }
        guard date > Date() else {
            completion(failure("提醒时间已经过去"))
            return
        }
        let title = labelText(action.title, fallback: "提醒")
        let note = cleaned(action.note).map { String($0.prefix(200)) }
        let record = TaskRecord(
            kind: .reminder,
            label: title,
            note: note,
            mode: .notification,
            reminderDate: date,
            nextFireDate: date
        )
        scheduleRecord(record) { [weak self] scheduled, outcome in
            if outcome.succeeded {
                self?.upsertTask(scheduled)
            }
            completion(outcome)
        }
    }

    private func failure(_ message: String) -> TaskOutcome {
        TaskOutcome(icon: "exclamationmark.triangle.fill", title: "未执行", detail: message, succeeded: false)
    }

    // MARK: - 任务管理与持久化

    private func saveTasks() {
        if let data = try? JSONEncoder().encode(tasks) {
            defaults.set(data, forKey: tasksKey)
        }
    }

    private func loadTasks() {
        guard let data = defaults.data(forKey: tasksKey),
              let saved = try? JSONDecoder().decode([TaskRecord].self, from: data) else {
            return
        }
        tasks = saved
    }

    private func upsertTask(_ task: TaskRecord) {
        onMain { [weak self] in
            guard let self = self else { return }
            if let index = self.tasks.firstIndex(where: { $0.id == task.id }) {
                self.tasks[index] = task
            } else {
                self.tasks.append(task)
            }
            self.saveTasks()
        }
    }

    private func taskIndex(_ id: String) -> Int? {
        tasks.firstIndex { $0.id == id }
    }

    func refreshTaskStates() {
        onMain { [weak self] in
            self?.markExpiredTasks()
        }
    }

    func clearTaskActionMessage() {
        taskActionMessage = nil
    }

    private func markExpiredTasks() {
        let now = Date()
        var changed = false
        for index in tasks.indices {
            guard tasks[index].enabled else { continue }
            let task = tasks[index]
            if task.kind == .alarm && task.isRepeating { continue }
            if task.mode == .shortcut && task.kind == .alarm { continue }
            if let next = task.nextFireDate, next <= now {
                tasks[index].enabled = false
                tasks[index].updatedAt = now
                changed = true
            }
        }
        if changed {
            saveTasks()
        }
    }

    /// 把一条 TaskRecord 落地到通知中心或应用内引擎。调用前应先撤销旧排定。
    private func scheduleRecord(_ record: TaskRecord, completion: @escaping (TaskRecord, TaskOutcome) -> Void) {
        switch record.kind {
        case .alarm:
            guard let hour = record.hour, let minute = record.minute else {
                completion(record, failure("闹钟时间无效"))
                return
            }
            let repeatDays = normalizeWeekdays(record.repeatWeekdays)
            var updated = record
            updated.repeatWeekdays = repeatDays
            let fireDate: Date
            if repeatDays.isEmpty {
                if let fixed = updated.fixedDate, fixed > Date() {
                    fireDate = fixed
                } else {
                    guard let next = resolveDate(hour: hour, minute: minute, dateString: nil) else {
                        completion(record, failure("无法计算下一次闹钟时间"))
                        return
                    }
                    fireDate = next
                }
                updated.fixedDate = fireDate
            } else {
                guard let next = nextRepeatingDate(hour: hour, minute: minute, weekdays: repeatDays, after: Date()) else {
                    completion(record, failure("无法计算重复日期"))
                    return
                }
                fireDate = next
                updated.fixedDate = nil
            }
            updated.nextFireDate = fireDate
            updated.enabled = true
            let title = "闹钟 \(String(format: "%02d:%02d", hour, minute))"
            let repeatDescription = self.repeatDescription(repeatDays)
            let repeatSuffix = repeatDescription.isEmpty ? "" : " · \(repeatDescription)"
            let context = displayDateFormatter.string(from: fireDate) + repeatSuffix
            let label = updated.label

            switch updated.mode {
            case .shortcut:
                updated.notificationIDs = []
                let payload = shortcutPayload(for: fireDate)
                let repeatNote = repeatDays.isEmpty ? "" : "（快捷指令只设下一次；重复闹钟请改用通知或应用内模式）"
                let shortcutName = SettingsStore.shared.effectiveShortcutName
                let outcome = TaskOutcome(
                    icon: "clock",
                    title: title,
                    detail: "快捷指令模式：点下方按钮，用「\(shortcutName)」设到 \(context)\(repeatNote)",
                    succeeded: true,
                    shortcutPayload: payload
                )
                completion(updated, outcome)

            case .notification:
                scheduleNotificationAlarm(
                    id: updated.id,
                    groupID: updated.id,
                    title: title,
                    label: label,
                    hour: hour,
                    minute: minute,
                    fireDate: fireDate,
                    repeatDays: repeatDays
                ) { [weak self] error in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        if let error = error {
                            var failed = updated
                            failed.enabled = false
                            failed.notificationIDs = []
                            completion(failed, self.failure("通知排定失败：\(error.localizedDescription)"))
                        } else {
                            updated.notificationIDs = repeatDays.isEmpty ? [updated.id] : repeatDays.map { "\(updated.id).w\($0)" }
                            let outcome = TaskOutcome(
                                icon: "bell.badge",
                                title: title,
                                detail: "本地通知已排定 · \(context) · \(label)",
                                succeeded: true
                            )
                            completion(updated, outcome)
                        }
                    }
                }

            case .audio, .callkit:
                _ = enqueueInAppOccurrence(
                    label: label,
                    mode: updated.mode,
                    date: fireDate,
                    repeatDays: repeatDays,
                    title: title,
                    taskID: updated.id,
                    kind: .alarm
                )
                updated.notificationIDs = []
                let detail: String
                if updated.mode == .callkit {
                    detail = "来电式闹钟已排定 · \(context) · \(label)。请保持 App 在后台；若 App 被杀，约 15 秒后用通知兜底"
                } else {
                    detail = "应用内响铃已排定 · \(context) · \(label)。请保持 App 在后台，否则只能靠约 8 秒后的备用通知"
                }
                let icon = updated.mode == .callkit ? "phone.fill" : "alarm.fill"
                completion(updated, TaskOutcome(icon: icon, title: title, detail: detail, succeeded: true))
            }

        case .timer:
            let duration = max(1, min(record.durationSeconds ?? 60, 86400))
            var updated = record
            updated.durationSeconds = duration
            let fireDate: Date
            if let next = updated.nextFireDate, next > Date() {
                fireDate = next
            } else {
                fireDate = Date().addingTimeInterval(TimeInterval(duration))
            }
            updated.nextFireDate = fireDate
            updated.enabled = true
            let label = updated.label
            let durationText = formatDuration(duration)

            if updated.mode == .notification || updated.mode == .shortcut {
                let content = makeContent(
                    title: "计时结束",
                    body: label,
                    sound: alarmSound,
                    category: alarmCategory,
                    kind: "timer",
                    mode: nil,
                    label: label,
                    displayTime: nil,
                    groupID: updated.id
                )
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fireDate.timeIntervalSinceNow), repeats: false)
                let request = UNNotificationRequest(identifier: updated.id, content: content, trigger: trigger)
                center.add(request) { [weak self] error in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        if let error = error {
                            var failed = updated
                            failed.enabled = false
                            failed.notificationIDs = []
                            completion(failed, self.failure("计时通知排定失败：\(error.localizedDescription)"))
                        } else {
                            updated.notificationIDs = [updated.id]
                            let outcome = TaskOutcome(
                                icon: "timer",
                                title: "计时 \(durationText)",
                                detail: "计时通知已排定 · \(durationText)后 · \(label)",
                                succeeded: true
                            )
                            completion(updated, outcome)
                        }
                    }
                }
            } else {
                _ = enqueueInAppOccurrence(
                    label: label,
                    mode: updated.mode,
                    date: fireDate,
                    repeatDays: [],
                    title: "计时结束",
                    taskID: updated.id,
                    kind: .timer
                )
                updated.notificationIDs = []
                let modeText = updated.mode == .callkit ? "来电式计时已排定（需要 App 在后台）" : "应用内计时已排定（需要 App 在后台）"
                let outcome = TaskOutcome(
                    icon: "timer",
                    title: "计时 \(durationText)",
                    detail: "\(modeText) · \(displayDateFormatter.string(from: fireDate)) · \(label)",
                    succeeded: true
                )
                completion(updated, outcome)
            }

        case .reminder:
            guard let date = record.reminderDate, date > Date() else {
                completion(record, failure("提醒时间已经过去"))
                return
            }
            var updated = record
            updated.nextFireDate = date
            updated.enabled = true
            let title = updated.label
            let content = makeContent(
                title: title,
                body: updated.note ?? "提醒",
                sound: UNNotificationSound.default,
                category: reminderCategory,
                kind: "reminder",
                mode: nil,
                label: title,
                displayTime: nil,
                groupID: updated.id
            )
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: updated.id, content: content, trigger: trigger)
            center.add(request) { [weak self] error in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if let error = error {
                        var failed = updated
                        failed.enabled = false
                        failed.notificationIDs = []
                        completion(failed, self.failure("提醒排定失败：\(error.localizedDescription)"))
                    } else {
                        updated.notificationIDs = [updated.id]
                        let outcome = TaskOutcome(
                            icon: "bell",
                            title: title,
                            detail: "提醒已排定 · \(self.displayDateFormatter.string(from: date))",
                            succeeded: true
                        )
                        completion(updated, outcome)
                    }
                }
            }
        }
    }

    private func cancelScheduledArtifacts(for task: TaskRecord) {
        var ids = Set(task.notificationIDs)
        if task.kind == .alarm && task.isRepeating {
            for day in task.repeatWeekdays {
                ids.insert("\(task.id).w\(day)")
            }
        } else {
            ids.insert(task.id)
        }
        if !ids.isEmpty {
            let list = Array(ids)
            center.removePendingNotificationRequests(withIdentifiers: list)
            center.removeDeliveredNotifications(withIdentifiers: list)
        }

        let matched = pendingAlarms.filter { $0.taskID == task.id }
        for alarm in matched {
            removePendingNotifications(for: alarm)
        }
        pendingAlarms.removeAll { $0.taskID == task.id }

        let queued = queuedAlarms.filter { $0.taskID == task.id }
        for alarm in queued {
            removePendingNotifications(for: alarm)
        }
        queuedAlarms.removeAll { $0.taskID == task.id }

        if let ringing = ringingAlarm, ringing.taskID == task.id {
            stopRinging(snooze: false)
        }

        saveAlarms()
        armTimer()
        syncAudioSession()
    }

    private func prepareForReschedule(_ original: TaskRecord) -> TaskRecord? {
        var task = original
        switch task.kind {
        case .alarm:
            if task.repeatWeekdays.isEmpty, let fixed = task.fixedDate, fixed <= Date() {
                task.fixedDate = nil
            }
        case .timer:
            let duration = max(1, min(task.durationSeconds ?? 60, 86400))
            task.durationSeconds = duration
            task.nextFireDate = Date().addingTimeInterval(TimeInterval(duration))
        case .reminder:
            if let date = task.reminderDate {
                if date <= Date() {
                    let components = Calendar.current.dateComponents([.hour, .minute], from: date)
                    task.reminderDate = Calendar.current.nextDate(
                        after: Date(),
                        matching: DateComponents(hour: components.hour, minute: components.minute),
                        matchingPolicy: .nextTime
                    )
                }
            } else {
                return nil
            }
            task.nextFireDate = task.reminderDate
        }
        task.enabled = true
        task.updatedAt = Date()
        return task
    }

    private func fireDateForTask(_ task: TaskRecord) -> Date? {
        switch task.kind {
        case .alarm:
            guard let hour = task.hour, let minute = task.minute else { return nil }
            if task.repeatWeekdays.isEmpty {
                if let fixed = task.fixedDate, fixed > Date() {
                    return fixed
                }
                return resolveDate(hour: hour, minute: minute, dateString: nil)
            }
            return nextRepeatingDate(hour: hour, minute: minute, weekdays: task.repeatWeekdays, after: Date())
        case .timer:
            let duration = max(1, min(task.durationSeconds ?? 60, 86400))
            return Date().addingTimeInterval(TimeInterval(duration))
        case .reminder:
            return task.reminderDate
        }
    }

    private func rescheduleTask(_ task: TaskRecord, completion: ((Bool) -> Void)? = nil) {
        var prepared = task
        prepared.enabled = true
        prepared.updatedAt = Date()
        scheduleRecord(prepared) { [weak self] scheduled, outcome in
            guard let self = self else {
                completion?(false)
                return
            }
            if outcome.succeeded {
                self.upsertTask(scheduled)
                completion?(true)
            } else {
                var failed = prepared
                failed.enabled = false
                failed.notificationIDs = []
                failed.updatedAt = Date()
                self.upsertTask(failed)
                self.taskActionMessage = outcome.detail
                completion?(false)
            }
        }
    }

    func setTaskEnabled(id: String, enabled: Bool) {
        onMain { [weak self] in
            guard let self = self, let index = self.taskIndex(id) else { return }
            self.taskActionMessage = nil
            let task = self.tasks[index]
            if task.mode == .shortcut && task.kind == .alarm {
                self.taskActionMessage = "快捷指令闹钟需要在系统时钟 App 中管理"
                return
            }
            if !enabled {
                self.cancelScheduledArtifacts(for: task)
                var updated = task
                updated.enabled = false
                updated.notificationIDs = []
                updated.updatedAt = Date()
                self.upsertTask(updated)
                return
            }
            guard let prepared = self.prepareForReschedule(task) else {
                self.taskActionMessage = "无法重新排定这个任务"
                return
            }
            self.cancelScheduledArtifacts(for: task)
            self.rescheduleTask(prepared, completion: nil)
        }
    }

    func rerunTask(id: String) {
        onMain { [weak self] in
            guard let self = self, let index = self.taskIndex(id) else { return }
            self.taskActionMessage = nil
            let task = self.tasks[index]
            if task.mode == .shortcut && task.kind == .alarm {
                guard let prepared = self.prepareForReschedule(task), let date = self.fireDateForTask(prepared) else {
                    self.taskActionMessage = "无法计算下一次快捷指令时间"
                    return
                }
                var updated = prepared
                updated.nextFireDate = date
                if updated.repeatWeekdays.isEmpty {
                    updated.fixedDate = date
                } else {
                    updated.fixedDate = nil
                }
                updated.enabled = true
                updated.notificationIDs = []
                self.cancelScheduledArtifacts(for: task)
                self.upsertTask(updated)
                self.openShortcut(payload: self.shortcutPayload(for: date))
                return
            }
            guard let prepared = self.prepareForReschedule(task) else {
                self.taskActionMessage = "无法重新排定这个任务"
                return
            }
            self.cancelScheduledArtifacts(for: task)
            self.rescheduleTask(prepared, completion: nil)
        }
    }

    func updateTask(_ task: TaskRecord, completion: ((Bool) -> Void)? = nil) {
        onMain { [weak self] in
            guard let self = self, let index = self.taskIndex(task.id) else {
                completion?(false)
                return
            }
            self.taskActionMessage = nil
            let old = self.tasks[index]
            var updated = task
            updated.updatedAt = Date()
            self.cancelScheduledArtifacts(for: old)
            if !updated.enabled {
                updated.notificationIDs = []
                self.upsertTask(updated)
                completion?(true)
                return
            }
            if updated.mode == .shortcut && updated.kind == .alarm {
                guard let prepared = self.prepareForReschedule(updated), let date = self.fireDateForTask(prepared) else {
                    self.taskActionMessage = "无法计算下一次快捷指令时间"
                    completion?(false)
                    return
                }
                var scheduled = prepared
                scheduled.nextFireDate = date
                if scheduled.repeatWeekdays.isEmpty {
                    scheduled.fixedDate = date
                } else {
                    scheduled.fixedDate = nil
                }
                scheduled.enabled = true
                scheduled.notificationIDs = []
                self.upsertTask(scheduled)
                self.openShortcut(payload: self.shortcutPayload(for: date))
                completion?(true)
                return
            }
            guard let prepared = self.prepareForReschedule(updated) else {
                self.taskActionMessage = "无法重新排定这个任务"
                self.upsertTask(updated)
                completion?(false)
                return
            }
            self.rescheduleTask(prepared, completion: completion)
        }
    }

    func deleteTask(id: String) {
        onMain { [weak self] in
            guard let self = self, let index = self.taskIndex(id) else { return }
            self.taskActionMessage = nil
            let task = self.tasks[index]
            self.cancelScheduledArtifacts(for: task)
            self.tasks.remove(at: index)
            self.saveTasks()
        }
    }

    // MARK: - 旧版本任务迁移

    private func migrateLegacyEngineAlarms() {
        var alarmsChanged = false
        for index in pendingAlarms.indices {
            if let taskID = pendingAlarms[index].taskID, tasks.contains(where: { $0.id == taskID }) {
                continue
            }
            let alarm = pendingAlarms[index]
            let taskID = alarm.taskID ?? UUID().uuidString
            pendingAlarms[index].taskID = taskID
            alarmsChanged = true
            if tasks.contains(where: { $0.id == taskID }) {
                continue
            }
            let components = Calendar.current.dateComponents([.hour, .minute], from: alarm.date)
            let kind = alarm.kind ?? .alarm
            var record = TaskRecord(
                id: taskID,
                kind: kind,
                label: alarm.label,
                mode: alarm.mode,
                enabled: true,
                hour: components.hour,
                minute: components.minute,
                repeatWeekdays: alarm.repeatWeekdays,
                fixedDate: alarm.repeatWeekdays.isEmpty ? alarm.date : nil,
                nextFireDate: alarm.date
            )
            if kind == .timer {
                record.durationSeconds = 60
            }
            tasks.append(record)
        }
        if alarmsChanged {
            saveAlarms()
            saveTasks()
        }
    }

    private func migrateLegacyNotificationTasks() {
        center.getPendingNotificationRequests { [weak self] requests in
            DispatchQueue.main.async {
                self?.mergeLegacyNotificationRequests(requests)
            }
        }
    }

    private func mergeLegacyNotificationRequests(_ requests: [UNNotificationRequest]) {
        let relevant = requests.filter { request in
            let kind = request.content.userInfo[UserInfoKey.kind] as? String ?? ""
            if request.identifier.hasPrefix("snooze-") { return false }
            return kind == "alarm" || kind == "timer" || kind == "reminder"
        }
        let grouped = Dictionary(grouping: relevant) { request -> String in
            if let groupID = request.content.userInfo[UserInfoKey.group] as? String {
                return groupID
            }
            return request.identifier
        }
        var changed = false
        for (groupID, groupRequests) in grouped {
            if tasks.contains(where: { $0.id == groupID }) {
                continue
            }
            guard let first = groupRequests.first else { continue }
            let content = first.content
            let kindString = content.userInfo[UserInfoKey.kind] as? String ?? ""
            guard let kind = TaskKind(rawValue: kindString) else { continue }
            let triggers = groupRequests.compactMap { $0.trigger as? UNCalendarNotificationTrigger }
            let intervalTriggers = groupRequests.compactMap { $0.trigger as? UNTimeIntervalNotificationTrigger }
            var record = TaskRecord(
                id: groupID,
                kind: kind,
                label: content.body.isEmpty ? kind.title : content.body,
                mode: .notification,
                enabled: true,
                notificationIDs: groupRequests.map { $0.identifier }
            )
            switch kind {
            case .alarm:
                let repeating = triggers.filter { $0.repeats }
                if let firstRepeating = repeating.first {
                    let days = Set(repeating.compactMap { trigger -> Int? in
                        guard let weekday = trigger.dateComponents.weekday else { return nil }
                        return ourWeekday(fromCalendar: weekday)
                    }).sorted()
                    record.hour = firstRepeating.dateComponents.hour
                    record.minute = firstRepeating.dateComponents.minute
                    record.repeatWeekdays = days
                    record.fixedDate = nil
                    record.nextFireDate = record.nextRepeatingOccurrence()
                } else if let trigger = triggers.first {
                    let components = trigger.dateComponents
                    let fireDate = trigger.nextTriggerDate() ?? Calendar.current.date(from: components)
                    record.hour = components.hour
                    record.minute = components.minute
                    record.fixedDate = fireDate
                    record.nextFireDate = fireDate
                    record.repeatWeekdays = []
                }
                record.label = content.body.isEmpty ? "闹钟" : content.body
            case .timer:
                if let trigger = intervalTriggers.first {
                    record.durationSeconds = max(1, Int(trigger.timeInterval.rounded()))
                    record.nextFireDate = trigger.nextTriggerDate()
                } else if let trigger = triggers.first, let fireDate = trigger.nextTriggerDate() {
                    record.durationSeconds = max(1, Int(fireDate.timeIntervalSinceNow.rounded()))
                    record.nextFireDate = fireDate
                }
                record.label = content.body.isEmpty ? "计时" : content.body
            case .reminder:
                record.label = content.title
                record.note = content.body == "提醒" ? nil : content.body
                if let trigger = triggers.first {
                    record.reminderDate = trigger.nextTriggerDate() ?? Calendar.current.date(from: trigger.dateComponents)
                    record.nextFireDate = record.reminderDate
                }
            }
            tasks.append(record)
            changed = true
        }
        if changed {
            saveTasks()
        }
    }

    private func ourWeekday(fromCalendar weekday: Int) -> Int {
        weekday == 1 ? 7 : weekday - 1
    }

    // MARK: - 通知排定

    private func makeContent(
        title: String,
        body: String,
        sound: UNNotificationSound?,
        category: String?,
        kind: String,
        mode: AlarmMode?,
        label: String,
        displayTime: String?,
        groupID: String? = nil
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let sound = sound {
            content.sound = sound
        }
        if let category = category {
            content.categoryIdentifier = category
        }
        var info: [AnyHashable: Any] = [
            UserInfoKey.kind: kind,
            UserInfoKey.label: label
        ]
        if let mode = mode {
            info[UserInfoKey.mode] = mode.rawValue
        }
        if let displayTime = displayTime {
            info[UserInfoKey.displayTime] = displayTime
        }
        if let groupID = groupID {
            info[UserInfoKey.group] = groupID
        }
        content.userInfo = info
        return content
    }

    /// 给「本地通知」模式排定闹钟。重复闹钟会为每个星期几各排一条每周重复的通知。
    private func scheduleNotificationAlarm(
        id: String,
        groupID: String,
        title: String,
        label: String,
        hour: Int,
        minute: Int,
        fireDate: Date,
        repeatDays: [Int],
        completion: @escaping (Error?) -> Void
    ) {
        let content = makeContent(
            title: title,
            body: label,
            sound: alarmSound,
            category: alarmCategory,
            kind: "alarm",
            mode: nil,
            label: label,
            displayTime: String(format: "%02d:%02d", hour, minute),
            groupID: groupID
        )

        if repeatDays.isEmpty {
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            center.add(request) { error in completion(error) }
            return
        }

        let group = DispatchGroup()
        let errorBox = ErrorBox()
        let lock = NSLock()

        for day in repeatDays {
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            components.weekday = calendarWeekday(day)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: "\(id).w\(day)", content: content, trigger: trigger)

            group.enter()
            center.add(request) { error in
                if let error = error {
                    lock.lock()
                    if errorBox.error == nil { errorBox.error = error }
                    lock.unlock()
                }
                group.leave()
            }
        }

        group.notify(queue: .main) { completion(errorBox.error) }
    }

    private func scheduleSnooze(from notification: UNNotification) {
        let original = notification.request.content
        let kind = original.userInfo[UserInfoKey.kind] as? String ?? ""
        let content = UNMutableNotificationContent()
        content.title = original.title
        content.body = original.body
        content.categoryIdentifier = original.categoryIdentifier
        var info = original.userInfo
        info[UserInfoKey.group] = UUID().uuidString
        content.userInfo = info
        content.sound = kind == "reminder" ? UNNotificationSound.default : alarmSound
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 300, repeats: false)
        let request = UNNotificationRequest(identifier: "snooze-\(UUID().uuidString)", content: content, trigger: trigger)
        center.add(request) { _ in }
    }

    // MARK: - 应用内响铃 / 来电式 排定

    @discardableResult
    private func enqueueInAppOccurrence(
        label: String,
        mode: AlarmMode,
        date: Date,
        repeatDays: [Int],
        title: String,
        taskID: String? = nil,
        kind: TaskKind? = nil
    ) -> ScheduledAlarm {
        let id = UUID().uuidString
        var silentID: String?
        let backupID = id + ".backup"

        if mode == .audio {
            let silent = id + ".silent"
            silentID = silent
            let silentContent = makeContent(
                title: title,
                body: label,
                sound: nil,
                category: nil,
                kind: "silent",
                mode: mode,
                label: label,
                displayTime: nil,
                groupID: id
            )
            let silentTrigger = UNCalendarNotificationTrigger(dateMatching: dateComponents(from: date), repeats: false)
            center.add(UNNotificationRequest(identifier: silent, content: silentContent, trigger: silentTrigger)) { _ in }
        }

        // 备用通知：正常情况由引擎在到点时撤销；App 被杀时由它兜底。
        let backupDate = date.addingTimeInterval(backupDelay(for: mode))
        let backupContent = makeContent(
            title: title,
            body: label,
            sound: alarmSound,
            category: alarmCategory,
            kind: "backup",
            mode: mode,
            label: label,
            displayTime: nil,
            groupID: id
        )
        let backupTrigger = UNCalendarNotificationTrigger(dateMatching: dateComponents(from: backupDate), repeats: false)
        center.add(UNNotificationRequest(identifier: backupID, content: backupContent, trigger: backupTrigger)) { _ in }

        let alarm = ScheduledAlarm(
            id: id,
            date: date,
            label: label,
            mode: mode,
            repeatWeekdays: repeatDays,
            silentNotificationID: silentID,
            backupNotificationID: backupID,
            taskID: taskID,
            kind: kind
        )
        pendingAlarms.append(alarm)
        saveAlarms()
        return alarm
    }

    private func backupDelay(for mode: AlarmMode) -> TimeInterval {
        mode == .callkit ? 15 : 8
    }

    private func removePendingNotifications(for alarm: ScheduledAlarm) {
        var ids: [String] = []
        if let silent = alarm.silentNotificationID { ids.append(silent) }
        if let backup = alarm.backupNotificationID { ids.append(backup) }
        guard !ids.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: - 持久化

    private func saveAlarms() {
        if let data = try? JSONEncoder().encode(pendingAlarms) {
            defaults.set(data, forKey: alarmsKey)
        }
    }

    private func loadAlarms() {
        guard let data = defaults.data(forKey: alarmsKey),
              let saved = try? JSONDecoder().decode([ScheduledAlarm].self, from: data) else {
            return
        }

        let now = Date()
        var future: [ScheduledAlarm] = []
        var needsReschedule: [ScheduledAlarm] = []

        for alarm in saved {
            if alarm.date > now {
                future.append(alarm)
            } else if !alarm.repeatWeekdays.isEmpty {
                needsReschedule.append(alarm)
                removePendingNotifications(for: alarm)
            } else {
                removePendingNotifications(for: alarm)
            }
        }

        pendingAlarms = future

        for alarm in needsReschedule {
            let components = Calendar.current.dateComponents([.hour, .minute], from: alarm.date)
            let hour = components.hour ?? 0
            let minute = components.minute ?? 0
            guard let next = nextRepeatingDate(hour: hour, minute: minute, weekdays: alarm.repeatWeekdays, after: now) else { continue }
            let title = "闹钟 \(String(format: "%02d:%02d", hour, minute))"
            _ = enqueueInAppOccurrence(label: alarm.label, mode: alarm.mode, date: next, repeatDays: alarm.repeatWeekdays, title: title, taskID: alarm.taskID, kind: alarm.kind)
        }

        saveAlarms()
    }

    // MARK: - 定时器与触发

    private func armTimer() {
        fireTimer?.invalidate()
        fireTimer = nil

        let now = Date()
        guard let next = pendingAlarms.map({ $0.date }).filter({ $0 > now }).min() else { return }
        let timer = Timer(timeInterval: max(0.2, next.timeIntervalSince(now)), repeats: false) { [weak self] _ in
            self?.fireDueAlarms()
        }
        RunLoop.main.add(timer, forMode: .common)
        fireTimer = timer
    }

    private func fireDueAlarms() {
        let now = Date()
        let due = pendingAlarms.filter { $0.date <= now.addingTimeInterval(0.5) }
        guard !due.isEmpty else {
            armTimer()
            return
        }

        pendingAlarms.removeAll { alarm in due.contains(where: { $0.id == alarm.id }) }
        saveAlarms()

        for alarm in due {
            // 当前已有响铃/来电或队列未清空时先排队，避免后到的闹钟覆盖正在响的闹钟。
            if ringingAlarm != nil || CallKitManager.shared.hasActiveCall || !queuedAlarms.isEmpty {
                queuedAlarms.append(alarm)
            } else {
                let lateness = now.timeIntervalSince(alarm.date)
                handleDue(alarm, onTime: lateness <= 300)
            }
        }

        armTimer()
        syncAudioSession()
        markExpiredTasks()
    }

    /// 当前闹钟结束后，依次触发之前排队的到期闹钟。
    private func drainQueuedAlarmsIfIdle() {
        guard ringingAlarm == nil, !CallKitManager.shared.hasActiveCall, !queuedAlarms.isEmpty else { return }
        let alarm = queuedAlarms.removeFirst()
        handleDue(alarm, onTime: true)
        armTimer()
        syncAudioSession()
        if ringingAlarm == nil, !CallKitManager.shared.hasActiveCall, !queuedAlarms.isEmpty {
            drainQueuedAlarmsIfIdle()
        }
    }

    private func handleDue(_ alarm: ScheduledAlarm, onTime: Bool) {
        if !onTime {
            removePendingNotifications(for: alarm)
        } else {
            switch alarm.mode {
            case .audio:
                // 保留到点的静音通知，让锁屏能显示是哪一个闹钟；只撤销备用通知。
                if let backup = alarm.backupNotificationID {
                    self.center.removePendingNotificationRequests(withIdentifiers: [backup])
                }
                beginRinging(alarm)

            case .callkit:
                CallKitManager.shared.reportIncomingCall(for: alarm) { [weak self] success in
                    guard let self = self else { return }
                    if !success {
                        self.onMain {
                            if let backup = alarm.backupNotificationID {
                                self.center.removePendingNotificationRequests(withIdentifiers: [backup])
                            }
                            self.beginRinging(alarm)
                        }
                    }
                }

            default:
                break
            }
        }

        // 重复的「应用内响铃 / 来电式」闹钟：排下一次。
        if !alarm.repeatWeekdays.isEmpty {
            let components = Calendar.current.dateComponents([.hour, .minute], from: alarm.date)
            let hour = components.hour ?? 0
            let minute = components.minute ?? 0
            if let next = nextRepeatingDate(hour: hour, minute: minute, weekdays: alarm.repeatWeekdays, after: alarm.date.addingTimeInterval(1)) {
                let title = "闹钟 \(String(format: "%02d:%02d", hour, minute))"
                _ = enqueueInAppOccurrence(label: alarm.label, mode: alarm.mode, date: next, repeatDays: alarm.repeatWeekdays, title: title, taskID: alarm.taskID, kind: alarm.kind)
            }
        }
    }

    private func beginRinging(_ alarm: ScheduledAlarm) {
        onMain { [weak self] in
            guard let self = self else { return }
            // 只撤销备用通知；静音通知留给锁屏显示当前闹钟。
            if let backup = alarm.backupNotificationID {
                self.center.removePendingNotificationRequests(withIdentifiers: [backup])
                self.center.removeDeliveredNotifications(withIdentifiers: [backup])
            }
            self.ringingAlarm = alarm
            self.startAlarmSound()
        }
    }

    /// 响铃界面上的「关闭闹钟」/「5 分钟后再响」。
    func stopRinging(snooze: Bool) {
        onMain { [weak self] in
            guard let self = self, let alarm = self.ringingAlarm else { return }

            self.stopAlarmSound()
            self.ringingAlarm = nil
            CallKitManager.shared.endActiveCall()
            if let silent = alarm.silentNotificationID {
                self.center.removePendingNotificationRequests(withIdentifiers: [silent])
                self.center.removeDeliveredNotifications(withIdentifiers: [silent])
            }

            if snooze {
                let next = Date().addingTimeInterval(300)
                let components = Calendar.current.dateComponents([.hour, .minute], from: alarm.date)
                let hour = components.hour ?? 0
                let minute = components.minute ?? 0
                let title = "闹钟 \(String(format: "%02d:%02d", hour, minute))"
                _ = self.enqueueInAppOccurrence(label: alarm.label, mode: alarm.mode, date: next, repeatDays: [], title: title)
            }

            self.saveAlarms()
            self.armTimer()
            self.syncAudioSession()
            self.drainQueuedAlarmsIfIdle()
        }
    }

    private func handleCallAnswered(_ alarm: ScheduledAlarm) {
        onMain { [weak self] in
            guard let self = self else { return }
            if let backup = alarm.backupNotificationID {
                self.center.removePendingNotificationRequests(withIdentifiers: [backup])
            }
            self.beginRinging(alarm)
        }
    }

    private func handleCallEnded(_ alarm: ScheduledAlarm) {
        onMain { [weak self] in
            guard let self = self else { return }
            if let backup = alarm.backupNotificationID {
                self.center.removePendingNotificationRequests(withIdentifiers: [backup])
            }
            if self.ringingAlarm?.id == alarm.id {
                self.stopRinging(snooze: false)
            } else {
                self.syncAudioSession()
                self.drainQueuedAlarmsIfIdle()
            }
        }
    }

    // MARK: - 后台保活与音频

    /// 设置变化时调用（切换提醒方式或后台保活开关）。
    func settingsDidChange() {
        onMain { [weak self] in
            self?.syncAudioSession()
            self?.armTimer()
        }
    }

    private func syncAudioSession() {
        let keepAliveEnabled = (defaults.object(forKey: "backgroundKeepAlive") as? Bool) ?? true
        let hasInAppAlarms = pendingAlarms.contains { $0.mode.requiresAppRunning }
        let needsKeepAlive = (keepAliveEnabled && (hasInAppAlarms || CallKitManager.shared.hasActiveCall)) || alarmPlayer != nil

        if needsKeepAlive {
            startKeepAlive()
        } else {
            stopKeepAlive()
        }
    }

    private func ensureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // CallKit 通话期间由系统管理音频会话，此时只激活、不覆盖分类。
            if !CallKitManager.shared.hasActiveCall {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            }
            try session.setActive(true)
        } catch {
            print("Audio session error: \(error)")
        }
    }

    private func startKeepAlive() {
        ensureAudioSession()
        if keepAlivePlayer == nil {
            guard let url = Bundle.main.url(forResource: "keepalive", withExtension: "wav") else { return }
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.numberOfLoops = -1
                player.volume = 1.0
                player.prepareToPlay()
                keepAlivePlayer = player
            } catch {
                print("Keep-alive player error: \(error)")
                return
            }
        }
        if let player = keepAlivePlayer, !player.isPlaying {
            _ = player.play()
        }
    }

    private func stopKeepAlive() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        if alarmPlayer == nil && !CallKitManager.shared.hasActiveCall {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    private func startAlarmSound() {
        startKeepAlive()
        if let player = alarmPlayer {
            if !player.isPlaying { _ = player.play() }
            return
        }
        guard let url = Bundle.main.url(forResource: "alarm", withExtension: "wav") else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            player.volume = 1.0
            player.prepareToPlay()
            _ = player.play()
            alarmPlayer = player
        } catch {
            print("Alarm player error: \(error)")
        }
    }

    private func stopAlarmSound() {
        alarmPlayer?.stop()
        alarmPlayer = nil
    }

    // MARK: - 快捷指令

    /// 用 URL Scheme 运行用户创建好的快捷指令；需要用户在快捷指令 App 里点确认。
    func openShortcut(payload: String) {
        let name = SettingsStore.shared.effectiveShortcutName
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: payload)
        ]
        guard let url = components.url else { return }
        Task { @MainActor in
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    // MARK: - 管理已排定项

    /// 删除一个应用内响铃/来电式闹钟，并撤销它的通知。
    func cancelAlarm(id: String) {
        onMain { [weak self] in
            guard let self = self else { return }

            if let queuedIndex = self.queuedAlarms.firstIndex(where: { $0.id == id }) {
                let alarm = self.queuedAlarms.remove(at: queuedIndex)
                self.removePendingNotifications(for: alarm)
            }

            if let index = self.pendingAlarms.firstIndex(where: { $0.id == id }) {
                let alarm = self.pendingAlarms.remove(at: index)
                self.removePendingNotifications(for: alarm)
                self.saveAlarms()
            }

            self.armTimer()
            self.syncAudioSession()
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        onMain { [weak self] in
            self?.markExpiredTasks()
        }
        let kind = notification.request.content.userInfo[UserInfoKey.kind] as? String ?? ""
        if kind == "silent" || kind == "backup" {
            // 静音通知只是给锁屏显示用；备用通知只应在 App 不在前台时兜底。
            completionHandler([])
        } else {
            completionHandler([.banner, .list, .sound])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo

        if response.actionIdentifier == snoozeAction {
            scheduleSnooze(from: response.notification)
        } else if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            let kind = info[UserInfoKey.kind] as? String ?? ""
            if kind == "backup" {
                handleBackupTap(info, notificationID: response.notification.request.identifier)
            }
        }

        completionHandler()
    }

    private func handleBackupTap(_ userInfo: [AnyHashable: Any], notificationID: String) {
        guard let modeRaw = userInfo[UserInfoKey.mode] as? String,
              let mode = AlarmMode(rawValue: modeRaw),
              mode.requiresAppRunning else { return }
        let label = userInfo[UserInfoKey.label] as? String ?? "闹钟"
        let alarm = ScheduledAlarm(
            id: "backup-" + UUID().uuidString,
            date: Date(),
            label: label,
            mode: mode,
            repeatWeekdays: [],
            silentNotificationID: nil,
            backupNotificationID: nil
        )
        onMain { [weak self] in
            guard let self = self else { return }
            self.center.removePendingNotificationRequests(withIdentifiers: [notificationID])
            self.center.removeDeliveredNotifications(withIdentifiers: [notificationID])
            CallKitManager.shared.endActiveCall()
            self.beginRinging(alarm)
        }
    }

    // MARK: - 解析与格式化

    private func onMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    private func cleaned(_ value: String?) -> String? {
        guard let value = value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func labelText(_ value: String?, fallback: String) -> String {
        let text = cleaned(value) ?? fallback
        return String(text.prefix(60))
    }

    private func parseTime(_ value: String?) -> (hour: Int, minute: Int)? {
        guard let raw = cleaned(value) else { return nil }
        let normalized = raw.replacingOccurrences(of: "：", with: ":")
        let parts = normalized.split(separator: ":").map(String.init)
        if parts.count == 1 {
            guard let hour = Int(parts[0]), (0..<24).contains(hour) else { return nil }
            return (hour, 0)
        }
        guard parts.count >= 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0..<24).contains(hour),
              (0..<60).contains(minute) else { return nil }
        return (hour, minute)
    }

    private func parseDateOnly(_ value: String?) -> DateComponents? {
        guard let raw = cleaned(value) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: raw) else { return nil }
        return Calendar.current.dateComponents([.year, .month, .day], from: date)
    }

    private func parseDateTime(_ value: String?) -> Date? {
        guard let raw = cleaned(value) else { return nil }
        let formats = ["yyyy-MM-dd HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss"]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) { return date }
        }
        return nil
    }

    private func resolveDate(hour: Int, minute: Int, dateString: String?) -> Date? {
        let calendar = Calendar.current
        let now = Date()
        if let dateString = cleaned(dateString) {
            guard let day = parseDateOnly(dateString) else { return nil }
            var components = day
            components.hour = hour
            components.minute = minute
            components.second = 0
            guard let date = calendar.date(from: components), date > now else { return nil }
            return date
        }
        return calendar.nextDate(
            after: now,
            matching: DateComponents(hour: hour, minute: minute),
            matchingPolicy: .nextTime
        )
    }

    private func nextRepeatingDate(hour: Int, minute: Int, weekdays: [Int], after now: Date) -> Date? {
        let calendar = Calendar.current
        var best: Date?
        for day in weekdays {
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            components.weekday = calendarWeekday(day)
            if let date = calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime) {
                if best == nil || date < best! { best = date }
            }
        }
        return best
    }

    private func calendarWeekday(_ ourWeekday: Int) -> Int {
        ourWeekday == 7 ? 1 : ourWeekday + 1
    }

    private func normalizeWeekdays(_ weekdays: [Int]?) -> [Int] {
        guard let weekdays = weekdays else { return [] }
        return Array(Set(weekdays.filter { (1...7).contains($0) })).sorted()
    }

    private func repeatDescription(_ days: [Int]) -> String {
        if days.isEmpty { return "" }
        if days.count == 7 { return "每天" }
        if days == [1, 2, 3, 4, 5] { return "工作日" }
        if days == [6, 7] { return "周末" }
        let names = ["一", "二", "三", "四", "五", "六", "日"]
        let joined = days.map { names[$0 - 1] }.joined(separator: "、")
        return "每周\(joined)"
    }

    private func formatDuration(_ total: Int) -> String {
        if total < 60 { return "\(total) 秒" }
        if total % 60 == 0 { return "\(total / 60) 分钟" }
        return "\(total / 60) 分 \(total % 60) 秒"
    }

    private func dateComponents(from date: Date) -> DateComponents {
        Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    }

    private func shortcutPayload(for date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
    }
}
