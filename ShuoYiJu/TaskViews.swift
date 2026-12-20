import SwiftUI

enum TaskFilter: String, CaseIterable, Identifiable, Hashable {
    case all
    case alarm
    case timer
    case reminder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .alarm: return "闹钟"
        case .timer: return "定时"
        case .reminder: return "提醒"
        }
    }

    var kind: TaskKind? {
        switch self {
        case .all: return nil
        case .alarm: return .alarm
        case .timer: return .timer
        case .reminder: return .reminder
        }
    }
}

struct TaskOverviewView: View {
    @EnvironmentObject private var engine: AlarmEngine
    @State private var filter: TaskFilter = .all
    @State private var editingTask: TaskRecord?

    private var visibleTasks: [TaskRecord] {
        engine.tasks
            .filter { filter.kind == nil || $0.kind == filter.kind }
            .sorted { lhs, rhs in
                let leftOrder = TaskKind.allCases.firstIndex(of: lhs.kind) ?? 0
                let rightOrder = TaskKind.allCases.firstIndex(of: rhs.kind) ?? 0
                if leftOrder != rightOrder { return leftOrder < rightOrder }
                let leftDate = lhs.displayNextDate() ?? lhs.createdAt
                let rightDate = rhs.displayNextDate() ?? rhs.createdAt
                return leftDate < rightDate
            }
    }

    private func tasks(for kind: TaskKind) -> [TaskRecord] {
        visibleTasks.filter { $0.kind == kind }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("我的任务")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Text("\(engine.tasks.count) 个")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.45))
            }

            Picker("分类", selection: $filter) {
                ForEach(TaskFilter.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)

            if visibleTasks.isEmpty {
                Text(engine.tasks.isEmpty ? "还没有任务。在上面输入一句需求试试。" : "这个分类下还没有任务。")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.vertical, 6)
            } else {
                ForEach(TaskKind.allCases) { kind in
                    if !tasks(for: kind).isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(kind.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.55))
                            ForEach(tasks(for: kind)) { task in
                                TaskRow(task: task) {
                                    editingTask = task
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .onAppear {
            engine.refreshTaskStates()
        }
        .sheet(item: $editingTask) { task in
            EditTaskView(task: task)
                .environmentObject(engine)
        }
        .alert(
            "操作失败",
            isPresented: Binding(
                get: { engine.taskActionMessage != nil },
                set: { newValue in
                    if !newValue { engine.clearTaskActionMessage() }
                }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(engine.taskActionMessage ?? "")
        }
    }
}

struct TaskRow: View {
    let task: TaskRecord
    var onEdit: () -> Void
    @EnvironmentObject private var engine: AlarmEngine

    private var isShortcutTask: Bool {
        task.mode == .shortcut && task.kind == .alarm
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: task.kind.icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(task.enabled ? Color(red: 0.55, green: 0.78, blue: 1.0) : Color.white.opacity(0.35))
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(primaryText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    if isShortcutTask {
                        Text("快捷指令")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.10), in: Capsule())
                    }
                }
                Text(secondaryText)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
                Text(statusText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(statusColor)
            }

            Spacer(minLength: 6)

            if !isShortcutTask {
                Toggle(
                    "",
                    isOn: Binding(
                        get: { task.enabled },
                        set: { newValue in
                            engine.setTaskEnabled(id: task.id, enabled: newValue)
                        }
                    )
                )
                .labelsHidden()
                .tint(.green)
            }

            Menu {
                if isShortcutTask {
                    Button {
                        engine.rerunTask(id: task.id)
                    } label: {
                        Label("运行快捷指令", systemImage: "arrow.up.right.square")
                    }
                } else {
                    Button {
                        engine.rerunTask(id: task.id)
                    } label: {
                        Label("重新运行", systemImage: "arrow.clockwise")
                    }
                }
                Button {
                    onEdit()
                } label: {
                    Label("编辑", systemImage: "pencil")
                }
                Divider()
                Button(role: .destructive) {
                    engine.deleteTask(id: task.id)
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
        .opacity(task.enabled || isShortcutTask ? 1 : 0.62)
    }

    private var primaryText: String {
        task.label.isEmpty ? task.kind.title : task.label
    }

    private var secondaryText: String {
        switch task.kind {
        case .alarm:
            let time = String(format: "%02d:%02d", task.hour ?? 0, task.minute ?? 0)
            if task.isRepeating {
                return [time, task.repeatDescription, task.mode.shortTitle]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
            }
            if let date = task.fixedDate ?? task.nextFireDate {
                return [formatDate(date), task.mode.shortTitle]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
            }
            return [time, task.mode.shortTitle].joined(separator: " · ")

        case .timer:
            var parts = [task.durationDescription, task.mode.shortTitle]
            if task.enabled, let next = task.nextFireDate, next > Date() {
                parts.append("结束于 \(formatDate(next))")
            }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")

        case .reminder:
            if let date = task.reminderDate ?? task.nextFireDate {
                return [formatDate(date), task.mode.shortTitle].joined(separator: " · ")
            }
            return task.mode.shortTitle
        }
    }

    private var statusText: String {
        if !task.enabled {
            return isShortcutTask ? "由快捷指令管理" : "已关闭"
        }
        if isShortcutTask {
            return "由快捷指令管理"
        }
        if task.kind == .timer {
            if let next = task.nextFireDate, next > Date() {
                return "计时中"
            }
            return "已完成"
        }
        if let next = task.displayNextDate(), next > Date() {
            return "已开启"
        }
        return "已完成"
    }

    private var statusColor: Color {
        if !task.enabled && !isShortcutTask {
            return .white.opacity(0.45)
        }
        if isShortcutTask {
            return Color(red: 0.55, green: 0.78, blue: 1.0)
        }
        if task.kind == .timer, let next = task.nextFireDate, next > Date() {
            return .green
        }
        if let next = task.displayNextDate(), next > Date() {
            return .green
        }
        return .orange
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}

struct EditTaskView: View {
    let original: TaskRecord
    @EnvironmentObject private var engine: AlarmEngine
    @Environment(\.dismiss) private var dismiss

    @State private var label: String
    @State private var time: Date
    @State private var date: Date
    @State private var repeatDays: Set<Int>
    @State private var minutes: Int
    @State private var seconds: Int
    @State private var reminderDate: Date
    @State private var note: String
    @State private var localError: String?

    private let weekdayNames = ["一", "二", "三", "四", "五", "六", "日"]

    init(task: TaskRecord) {
        self.original = task
        let calendar = Calendar.current
        let baseDate = task.fixedDate ?? task.nextFireDate ?? task.reminderDate ?? Date()
        let hour = task.hour ?? calendar.component(.hour, from: baseDate)
        let minute = task.minute ?? calendar.component(.minute, from: baseDate)
        _label = State(initialValue: task.label)
        _time = State(initialValue: calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date())
        _date = State(initialValue: max(baseDate, Date()))
        _repeatDays = State(initialValue: Set(task.repeatWeekdays))
        let duration = task.durationSeconds ?? 60
        _minutes = State(initialValue: duration / 60)
        _seconds = State(initialValue: duration % 60)
        let storedReminder = task.reminderDate ?? Date().addingTimeInterval(300)
        _reminderDate = State(initialValue: storedReminder > Date() ? storedReminder : Date().addingTimeInterval(300))
        _note = State(initialValue: task.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("名称") {
                    TextField("名称", text: $label)
                }

                if original.kind == .alarm {
                    alarmSection
                } else if original.kind == .timer {
                    timerSection
                } else {
                    reminderSection
                }

                Section("提醒方式") {
                    LabeledContent("当前方式", value: original.mode.shortTitle)
                    if original.mode == .shortcut && original.kind == .alarm {
                        Text("快捷指令闹钟由系统时钟管理，保存后会重新打开快捷指令设定。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("编辑\(original.kind.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                }
            }
            .alert(
                "无法保存",
                isPresented: Binding(
                    get: { localError != nil || engine.taskActionMessage != nil },
                    set: { newValue in
                        if !newValue {
                            localError = nil
                            engine.clearTaskActionMessage()
                        }
                    }
                )
            ) {
                Button("好", role: .cancel) {}
            } message: {
                Text(localError ?? engine.taskActionMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var alarmSection: some View {
        Section("时间") {
            DatePicker("时间", selection: $time, displayedComponents: .hourAndMinute)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("重复")
                    Spacer()
                    Button("每天") {
                        repeatDays = Set(1...7)
                    }
                    Button("不重复") {
                        repeatDays = []
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(1...7, id: \.self) { day in
                            Button {
                                toggleRepeat(day)
                            } label: {
                                Text(weekdayNames[day - 1])
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 36, height: 36)
                                    .foregroundStyle(.white)
                                    .background(
                                        repeatDays.contains(day) ? Color.accentColor : Color.white.opacity(0.10),
                                        in: Circle()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !repeatDays.isEmpty {
                    Text("重复：\(repeatDescription)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if repeatDays.isEmpty {
                DatePicker("日期", selection: $date, displayedComponents: .date)
            }
        }
    }

    private var timerSection: some View {
        Section("时长") {
            Stepper("分钟：\(minutes)", value: $minutes, in: 0...1440)
            Stepper("秒：\(seconds)", value: $seconds, in: 0...59)
            Text("合计：\(formattedDuration)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var reminderSection: some View {
        Section("提醒") {
            DatePicker("时间", selection: $reminderDate, displayedComponents: [.date, .hourAndMinute])
            TextField("备注", text: $note)
        }
    }

    private var repeatDescription: String {
        if repeatDays.isEmpty { return "不重复" }
        if repeatDays.count == 7 { return "每天" }
        if repeatDays == Set(1...5) { return "工作日" }
        if repeatDays == Set([6, 7]) { return "周末" }
        return "每周" + repeatDays.sorted().map { weekdayNames[$0 - 1] }.joined(separator: "、")
    }

    private var formattedDuration: String {
        let total = minutes * 60 + seconds
        if total < 60 { return "\(total) 秒" }
        if total % 60 == 0 { return "\(total / 60) 分钟" }
        return "\(total / 60) 分 \(total % 60) 秒"
    }

    private func toggleRepeat(_ day: Int) {
        if repeatDays.contains(day) {
            repeatDays.remove(day)
        } else {
            repeatDays.insert(day)
        }
    }

    private func save() {
        localError = nil
        engine.clearTaskActionMessage()

        var updated = original
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.label = trimmedLabel.isEmpty ? original.kind.title : trimmedLabel
        updated.updatedAt = Date()
        let calendar = Calendar.current

        switch original.kind {
        case .alarm:
            let hour = calendar.component(.hour, from: time)
            let minute = calendar.component(.minute, from: time)
            updated.hour = hour
            updated.minute = minute
            updated.repeatWeekdays = repeatDays.sorted()
            if repeatDays.isEmpty {
                var components = calendar.dateComponents([.year, .month, .day], from: date)
                components.hour = hour
                components.minute = minute
                components.second = 0
                guard let combined = calendar.date(from: components), combined > Date() else {
                    localError = "这个时间已经过去，请选择未来的日期和时间。"
                    return
                }
                updated.fixedDate = combined
                updated.nextFireDate = combined
            } else {
                updated.fixedDate = nil
                updated.nextFireDate = updated.nextRepeatingOccurrence()
            }

        case .timer:
            let total = minutes * 60 + seconds
            guard total > 0 else {
                localError = "时长必须大于 0 秒。"
                return
            }
            updated.durationSeconds = total
            updated.nextFireDate = Date().addingTimeInterval(TimeInterval(total))

        case .reminder:
            guard reminderDate > Date() else {
                localError = "提醒时间已经过去，请选择未来的时间。"
                return
            }
            updated.reminderDate = reminderDate
            updated.nextFireDate = reminderDate
            let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
            updated.note = trimmedNote.isEmpty ? nil : trimmedNote
        }

        engine.updateTask(updated) { success in
            if success {
                dismiss()
            }
        }
    }
}

struct TaskManagementView: View {
    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                TaskOverviewView()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
        .navigationTitle("我的任务")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }
}
