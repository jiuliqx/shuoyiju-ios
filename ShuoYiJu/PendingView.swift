import SwiftUI
import UserNotifications

struct PendingView: View {
    @EnvironmentObject private var engine: AlarmEngine
    @State private var groups: [NotificationGroup] = []

    private struct NotificationGroup: Identifiable {
        let id: String
        let title: String
        let body: String
        let nextDate: Date?
        let count: Int
        let identifiers: [String]

        var subtitle: String {
            var parts: [String] = []
            if let nextDate = nextDate {
                parts.append("下次：" + DateFormatter.localizedString(from: nextDate, dateStyle: .short, timeStyle: .short))
            }
            if count > 1 {
                parts.append("重复 \(count) 条")
            }
            return parts.joined(separator: " · ")
        }
    }

    var body: some View {
        List {
            Section {
                if engine.pendingAlarms.isEmpty {
                    Text("暂无")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(engine.pendingAlarms) { alarm in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(displayTitle(for: alarm))
                                    .font(.body)
                                HStack(spacing: 4) {
                                    Text(alarm.mode.shortTitle)
                                    Text("·")
                                    Text(alarm.label)
                                    if !alarm.repeatWeekdays.isEmpty {
                                        Text("· 每周重复")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                engine.cancelAlarm(id: alarm.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text("应用内响铃 / 来电式（需保持 App 运行）")
            }

            Section {
                if groups.isEmpty {
                    Text("暂无")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(groups) { group in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(group.title)
                                    .font(.body)
                                if !group.body.isEmpty {
                                    Text(group.body)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if !group.subtitle.isEmpty {
                                    Text(group.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                UNUserNotificationCenter.current()
                                    .removePendingNotificationRequests(withIdentifiers: group.identifiers)
                                refresh()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text("系统通知（App 被关闭也会触发）")
            } footer: {
                Text("通知型闹钟和提醒归系统管理；删除这里会同时删掉对应的重复通知。应用内/来电式的备用通知不在此列出。")
            }
        }
        .navigationTitle("已设定")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refresh()
        }
    }

    private func displayTitle(for alarm: ScheduledAlarm) -> String {
        let time = DateFormatter.localizedString(from: alarm.date, dateStyle: .none, timeStyle: .short)
        return "\(time) · \(alarm.label)"
    }

    private func refresh() {
        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            let filtered = requests.filter { request in
                let kind = request.content.userInfo["alarmKind"] as? String ?? ""
                return kind != "silent" && kind != "backup"
            }

            let grouped = Dictionary(grouping: filtered) { request -> String in
                // 同一次重复闹钟的多个 weekday 请求共用一个 group ID；
                // 不同时间/不同提醒即使文案相同，也会因为 group ID 不同而分开。
                if let groupID = request.content.userInfo["alarmGroupID"] as? String {
                    return groupID
                }
                return request.identifier
            }

            let result: [NotificationGroup] = grouped.map { key, value in
                let next = value.compactMap { request -> Date? in
                    if let trigger = request.trigger as? UNCalendarNotificationTrigger {
                        return trigger.nextTriggerDate()
                    }
                    if let trigger = request.trigger as? UNTimeIntervalNotificationTrigger {
                        return trigger.nextTriggerDate()
                    }
                    return nil
                }.min()
                return NotificationGroup(
                    id: key,
                    title: value.first?.content.title ?? "通知",
                    body: value.first?.content.body ?? "",
                    nextDate: next,
                    count: value.count,
                    identifiers: value.map { $0.identifier }
                )
            }
            .sorted { lhs, rhs in
                (lhs.nextDate ?? Date.distantFuture) < (rhs.nextDate ?? Date.distantFuture)
            }

            DispatchQueue.main.async {
                self.groups = result
            }
        }
    }
}
