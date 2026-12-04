import Foundation

public struct ReminderRequest: Equatable, Hashable, Sendable {
    public let identifier: String
    public let homeworkId: UUID
    public let title: String
    public let body: String
    public let fireDate: Date
    public let leadMinutes: Int

    public init(
        identifier: String,
        homeworkId: UUID,
        title: String,
        body: String,
        fireDate: Date,
        leadMinutes: Int
    ) {
        self.identifier = identifier
        self.homeworkId = homeworkId
        self.title = title
        self.body = body
        self.fireDate = fireDate
        self.leadMinutes = leadMinutes
    }
}

public enum ReminderScheduler {
    /// macOS/Apple allows up to 64 pending local notifications per app; keep headroom for test notifications.
    public static let maxPendingNotifications = 60

    public static func plannedReminders(
        items: [HomeworkItem],
        courses: [Course],
        settings: AppSettings,
        now: Date = Date()
    ) -> [ReminderRequest] {
        guard settings.notificationsEnabled, !settings.notificationsMuted else {
            return []
        }

        let courseMap = Dictionary(uniqueKeysWithValues: courses.map { ($0.id, $0.name) })
        var requests: [ReminderRequest] = []

        for item in items where !item.isCompleted {
            guard let targetDate = item.effectiveTargetDate else { continue }
            let isStartOnly = (item.dueDate == nil && item.startDate != nil)
            let leadList = item.customReminderMinutes ?? settings.defaultReminderMinutes
            let uniqueLeads = Array(Set(leadList)).sorted(by: >)
            let courseName = item.courseId.flatMap { courseMap[$0] }

            for lead in uniqueLeads {
                let fireDate = targetDate.addingTimeInterval(-Double(lead) * 60)
                guard fireDate > now else { continue }

                let titlePrefix = courseName.map { "[\($0)] " } ?? ""
                let title = "作业提醒 · \(titlePrefix)\(item.title)"
                let leadText = UrgencyCalculator.leadTimeLabel(minutes: lead)
                let dueStr = UrgencyCalculator.dueDateFormatted(targetDate, now: fireDate)
                let body: String
                if isStartOnly {
                    body = lead > 0
                        ? "距离开始还有 \(leadText)（开始：\(dueStr)）"
                        : "该日程即将开始（\(dueStr)），请注意安排！"
                } else {
                    body = lead > 0
                        ? "距离截止还有 \(leadText)（截止：\(dueStr)）"
                        : "该作业即将截止（\(dueStr)），请检查提交！"
                }

                let id = "hunau_works.\(item.id.uuidString).lead\(lead)"
                requests.append(
                    ReminderRequest(
                        identifier: id,
                        homeworkId: item.id,
                        title: title,
                        body: body,
                        fireDate: fireDate,
                        leadMinutes: lead
                    )
                )
            }
        }

        requests.sort { $0.fireDate < $1.fireDate }
        if requests.count > maxPendingNotifications {
            return Array(requests.prefix(maxPendingNotifications))
        }
        return requests
    }

    public static func plannedAllReminders(
        items: [HomeworkItem],
        courses: [Course],
        scheduleEntries: [ScheduleEntry],
        scheduleSettings: ScheduleSettings,
        appSettings: AppSettings,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ReminderRequest] {
        var combined = plannedReminders(
            items: items,
            courses: courses,
            settings: appSettings,
            now: now
        )
        let classReminders = ScheduleCalculator.plannedClassReminders(
            entries: scheduleEntries,
            scheduleSettings: scheduleSettings,
            appSettings: appSettings,
            now: now,
            calendar: calendar
        )
        combined.append(contentsOf: classReminders)
        combined.sort { $0.fireDate < $1.fireDate }
        if combined.count > maxPendingNotifications {
            return Array(combined.prefix(maxPendingNotifications))
        }
        return combined
    }
}
