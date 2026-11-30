import Foundation

public enum Weekday: Int, Codable, CaseIterable, Identifiable, Comparable, Sendable {
    case monday = 1
    case tuesday = 2
    case wednesday = 3
    case thursday = 4
    case friday = 5
    case saturday = 6
    case sunday = 7

    public var id: Int { rawValue }

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var shortLabel: String {
        switch self {
        case .monday: return "周一"
        case .tuesday: return "周二"
        case .wednesday: return "周三"
        case .thursday: return "周四"
        case .friday: return "周五"
        case .saturday: return "周六"
        case .sunday: return "周日"
        }
    }

    public var isWeekend: Bool {
        self == .saturday || self == .sunday
    }

    /// Maps Calendar `.weekday` (1 = Sunday ... 7 = Saturday) to `Weekday` (1 = Monday ... 7 = Sunday).
    public static func from(date: Date, calendar: Calendar = .current) -> Weekday {
        let calWeekday = calendar.component(.weekday, from: date)
        let mapped = calWeekday == 1 ? 7 : calWeekday - 1
        return Weekday(rawValue: mapped) ?? .monday
    }
}

public enum WeekParity: String, Codable, CaseIterable, Sendable {
    case all
    case odd
    case even

    public var label: String {
        switch self {
        case .all: return "全周"
        case .odd: return "单周"
        case .even: return "双周"
        }
    }

    public var shortTag: String {
        switch self {
        case .all: return ""
        case .odd: return "单"
        case .even: return "双"
        }
    }

    public func matches(week: Int) -> Bool {
        switch self {
        case .all: return true
        case .odd: return week % 2 == 1
        case .even: return week % 2 == 0
        }
    }
}

public struct PeriodSlot: Identifiable, Codable, Hashable, Sendable {
    public var period: Int
    /// Minutes from midnight (e.g. 08:00 = 480)
    public var startMinutes: Int
    /// Minutes from midnight (e.g. 08:45 = 525)
    public var endMinutes: Int

    public var id: Int { period }

    public init(period: Int, startMinutes: Int, endMinutes: Int) {
        self.period = period
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }

    public var startTimeText: String {
        Self.formatMinutes(startMinutes)
    }

    public var endTimeText: String {
        Self.formatMinutes(endMinutes)
    }

    public var timeRangeText: String {
        "\(startTimeText)–\(endTimeText)"
    }

    public static func formatMinutes(_ minutes: Int) -> String {
        let clamped = max(0, min(23 * 60 + 59, minutes))
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    /// 湖南农业大学常规本科作息时间表（1–12 节），用户可在设置中自由微调
    public static func hunauDefaultSlots() -> [PeriodSlot] {
        [
            PeriodSlot(period: 1,  startMinutes: 8 * 60 + 0,   endMinutes: 8 * 60 + 45),
            PeriodSlot(period: 2,  startMinutes: 8 * 60 + 55,  endMinutes: 9 * 60 + 40),
            PeriodSlot(period: 3,  startMinutes: 10 * 60 + 10, endMinutes: 10 * 60 + 55),
            PeriodSlot(period: 4,  startMinutes: 11 * 60 + 5,  endMinutes: 11 * 60 + 50),
            PeriodSlot(period: 5,  startMinutes: 14 * 60 + 30, endMinutes: 15 * 60 + 15),
            PeriodSlot(period: 6,  startMinutes: 15 * 60 + 25, endMinutes: 16 * 60 + 10),
            PeriodSlot(period: 7,  startMinutes: 16 * 60 + 40, endMinutes: 17 * 60 + 25),
            PeriodSlot(period: 8,  startMinutes: 17 * 60 + 35, endMinutes: 18 * 60 + 20),
            PeriodSlot(period: 9,  startMinutes: 19 * 60 + 0,  endMinutes: 19 * 60 + 45),
            PeriodSlot(period: 10, startMinutes: 19 * 60 + 55, endMinutes: 20 * 60 + 40),
            PeriodSlot(period: 11, startMinutes: 20 * 60 + 50, endMinutes: 21 * 60 + 35),
            PeriodSlot(period: 12, startMinutes: 21 * 60 + 45, endMinutes: 22 * 60 + 30)
        ]
    }
}

public struct ScheduleEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var courseName: String
    public var location: String
    public var teacher: String
    public var weekday: Weekday
    public var startPeriod: Int
    public var endPeriod: Int
    public var startWeek: Int
    public var endWeek: Int
    public var weekParity: WeekParity
    public var colorHex: String
    /// Optional link to an existing `Course` tag for homework integration
    public var courseId: UUID?
    public var notes: String

    public init(
        id: UUID = UUID(),
        courseName: String,
        location: String = "",
        teacher: String = "",
        weekday: Weekday = .monday,
        startPeriod: Int = 1,
        endPeriod: Int = 2,
        startWeek: Int = 1,
        endWeek: Int = 16,
        weekParity: WeekParity = .all,
        colorHex: String = Course.paletteHexes[0],
        courseId: UUID? = nil,
        notes: String = ""
    ) {
        self.id = id
        self.courseName = courseName
        self.location = location
        self.teacher = teacher
        self.weekday = weekday
        let normalizedStart = max(1, min(12, startPeriod))
        let normalizedEnd = max(normalizedStart, min(12, endPeriod))
        self.startPeriod = normalizedStart
        self.endPeriod = normalizedEnd
        let wStart = max(1, startWeek)
        let wEnd = max(wStart, endWeek)
        self.startWeek = wStart
        self.endWeek = wEnd
        self.weekParity = weekParity
        self.colorHex = colorHex
        self.courseId = courseId
        self.notes = notes
    }

    public var periodSpan: Int {
        max(1, endPeriod - startPeriod + 1)
    }

    public var periodRangeText: String {
        startPeriod == endPeriod ? "第\(startPeriod)节" : "\(startPeriod)–\(endPeriod)节"
    }

    public var weekRangeText: String {
        let base = startWeek == endWeek ? "第\(startWeek)周" : "\(startWeek)–\(endWeek)周"
        return weekParity == .all ? base : "\(base)(\(weekParity.shortTag))"
    }

    public func isActive(inWeek week: Int) -> Bool {
        guard week >= startWeek && week <= endWeek else { return false }
        return weekParity.matches(week: week)
    }
}

public struct ScheduleSettings: Codable, Equatable, Sendable {
    public var semesterStartDate: Date
    public var totalWeeks: Int
    public var showWeekend: Bool
    public var showInactiveCourses: Bool
    public var preClassReminderEnabled: Bool
    public var preClassReminderMinutes: Int
    public var periodSlots: [PeriodSlot]
    public var drawerWidth: Double
    public var drawerFrame: WindowFrameRect?

    public init(
        semesterStartDate: Date = ScheduleSettings.defaultSemesterMonday(),
        totalWeeks: Int = 20,
        showWeekend: Bool = false,
        showInactiveCourses: Bool = true,
        preClassReminderEnabled: Bool = false,
        preClassReminderMinutes: Int = 15,
        periodSlots: [PeriodSlot] = PeriodSlot.hunauDefaultSlots(),
        drawerWidth: Double = 650,
        drawerFrame: WindowFrameRect? = nil
    ) {
        self.semesterStartDate = semesterStartDate
        self.totalWeeks = max(1, min(30, totalWeeks))
        self.showWeekend = showWeekend
        self.showInactiveCourses = showInactiveCourses
        self.preClassReminderEnabled = preClassReminderEnabled
        self.preClassReminderMinutes = max(5, min(60, preClassReminderMinutes))
        self.periodSlots = periodSlots.isEmpty ? PeriodSlot.hunauDefaultSlots() : periodSlots
        self.drawerWidth = max(460, min(1200, drawerWidth))
        self.drawerFrame = drawerFrame
    }

    enum CodingKeys: String, CodingKey {
        case semesterStartDate
        case totalWeeks
        case showWeekend
        case showInactiveCourses
        case preClassReminderEnabled
        case preClassReminderMinutes
        case periodSlots
        case drawerWidth
        case drawerFrame
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let semesterStartDate = try container.decodeIfPresent(Date.self, forKey: .semesterStartDate)
            ?? ScheduleSettings.defaultSemesterMonday()
        let totalWeeks = try container.decodeIfPresent(Int.self, forKey: .totalWeeks) ?? 20
        let showWeekend = try container.decodeIfPresent(Bool.self, forKey: .showWeekend) ?? false
        let showInactiveCourses = try container.decodeIfPresent(Bool.self, forKey: .showInactiveCourses) ?? true
        let preClassReminderEnabled = try container.decodeIfPresent(Bool.self, forKey: .preClassReminderEnabled) ?? false
        let preClassReminderMinutes = try container.decodeIfPresent(Int.self, forKey: .preClassReminderMinutes) ?? 15
        let periodSlots = try container.decodeIfPresent([PeriodSlot].self, forKey: .periodSlots)
            ?? PeriodSlot.hunauDefaultSlots()
        let drawerWidth = try container.decodeIfPresent(Double.self, forKey: .drawerWidth) ?? 650
        let drawerFrame = try container.decodeIfPresent(WindowFrameRect.self, forKey: .drawerFrame)

        self.init(
            semesterStartDate: semesterStartDate,
            totalWeeks: totalWeeks,
            showWeekend: showWeekend,
            showInactiveCourses: showInactiveCourses,
            preClassReminderEnabled: preClassReminderEnabled,
            preClassReminderMinutes: preClassReminderMinutes,
            periodSlots: periodSlots,
            drawerWidth: drawerWidth,
            drawerFrame: drawerFrame
        )
    }

    public static func defaultSemesterMonday(reference: Date = Date(), calendar: Calendar = .current) -> Date {
        let year = calendar.component(.year, from: reference)
        let month = calendar.component(.month, from: reference)
        let anchorMonth = (month >= 8 || month == 1) ? 9 : 3
        let anchorYear = (month == 1) ? year - 1 : year
        let anchor = calendar.date(from: DateComponents(year: anchorYear, month: anchorMonth, day: 1)) ?? reference
        return mondayOfWeek(containing: anchor, calendar: calendar)
    }

    public static func mondayOfWeek(containing date: Date, calendar: Calendar = .current) -> Date {
        let weekday = Weekday.from(date: date, calendar: calendar)
        let startOfDay = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -(weekday.rawValue - 1), to: startOfDay) ?? startOfDay
    }

    public func slot(for period: Int) -> PeriodSlot? {
        periodSlots.first { $0.period == period }
    }

    public func timeRangeText(startPeriod: Int, endPeriod: Int) -> String {
        guard let start = slot(for: startPeriod), let end = slot(for: endPeriod) else {
            return "\(startPeriod)–\(endPeriod)节"
        }
        return "\(start.startTimeText)–\(end.endTimeText)"
    }
}

public enum TodayClassStatus: Equatable, Sendable {
    case inProgress(entry: ScheduleEntry, endTimeText: String, remainingMinutes: Int)
    case upcoming(entry: ScheduleEntry, startTimeText: String, minutesUntil: Int)
    case finishedToday(completedCount: Int)
    case noClassToday
}

public enum ScheduleCalculator {
    /// Returns 1-based semester week number (can be <= 0 if before semester start, or > totalWeeks after).
    public static func rawWeekNumber(
        for date: Date,
        settings: ScheduleSettings,
        calendar: Calendar = .current
    ) -> Int {
        let startMonday = ScheduleSettings.mondayOfWeek(containing: settings.semesterStartDate, calendar: calendar)
        let targetDay = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: startMonday, to: targetDay).day ?? 0
        if days < 0 {
            return ((days - 6) / 7)
        }
        return (days / 7) + 1
    }

    /// Clamped to `1...settings.totalWeeks` for grid display.
    public static func clampedWeekNumber(
        for date: Date,
        settings: ScheduleSettings,
        calendar: Calendar = .current
    ) -> Int {
        let raw = rawWeekNumber(for: date, settings: settings, calendar: calendar)
        return max(1, min(settings.totalWeeks, raw))
    }

    public static func date(
        for weekday: Weekday,
        inWeek week: Int,
        settings: ScheduleSettings,
        calendar: Calendar = .current
    ) -> Date {
        let startMonday = ScheduleSettings.mondayOfWeek(containing: settings.semesterStartDate, calendar: calendar)
        let offsetDays = (week - 1) * 7 + (weekday.rawValue - 1)
        return calendar.date(byAdding: .day, value: offsetDays, to: startMonday) ?? startMonday
    }

    public static func shortMonthDay(_ date: Date, calendar: Calendar = .current) -> String {
        let m = calendar.component(.month, from: date)
        let d = calendar.component(.day, from: date)
        return "\(m)/\(d)"
    }

    public static func todayClasses(
        entries: [ScheduleEntry],
        settings: ScheduleSettings,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ScheduleEntry] {
        let week = rawWeekNumber(for: now, settings: settings, calendar: calendar)
        let today = Weekday.from(date: now, calendar: calendar)
        return entries
            .filter { $0.weekday == today && $0.isActive(inWeek: week) }
            .sorted { $0.startPeriod < $1.startPeriod }
    }

    public static func todayStatus(
        entries: [ScheduleEntry],
        settings: ScheduleSettings,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TodayClassStatus {
        let classes = todayClasses(entries: entries, settings: settings, now: now, calendar: calendar)
        guard !classes.isEmpty else { return .noClassToday }

        let comps = calendar.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)

        for entry in classes {
            guard let startSlot = settings.slot(for: entry.startPeriod),
                  let endSlot = settings.slot(for: entry.endPeriod) else { continue }
            if nowMinutes >= startSlot.startMinutes && nowMinutes < endSlot.endMinutes {
                return .inProgress(
                    entry: entry,
                    endTimeText: endSlot.endTimeText,
                    remainingMinutes: max(1, endSlot.endMinutes - nowMinutes)
                )
            }
        }

        for entry in classes {
            guard let startSlot = settings.slot(for: entry.startPeriod) else { continue }
            if startSlot.startMinutes > nowMinutes {
                return .upcoming(
                    entry: entry,
                    startTimeText: startSlot.startTimeText,
                    minutesUntil: startSlot.startMinutes - nowMinutes
                )
            }
        }

        return .finishedToday(completedCount: classes.count)
    }

    /// Generates upcoming pre-class notifications for the next 7 days when enabled.
    public static func plannedClassReminders(
        entries: [ScheduleEntry],
        scheduleSettings: ScheduleSettings,
        appSettings: AppSettings,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ReminderRequest] {
        guard appSettings.notificationsEnabled,
              !appSettings.notificationsMuted,
              scheduleSettings.preClassReminderEnabled,
              !entries.isEmpty else {
            return []
        }

        let lead = scheduleSettings.preClassReminderMinutes
        let todayStart = calendar.startOfDay(for: now)
        var results: [ReminderRequest] = []

        for dayOffset in 0..<7 {
            guard let dayDate = calendar.date(byAdding: .day, value: dayOffset, to: todayStart) else { continue }
            let week = rawWeekNumber(for: dayDate, settings: scheduleSettings, calendar: calendar)
            let weekday = Weekday.from(date: dayDate, calendar: calendar)

            for entry in entries where entry.weekday == weekday && entry.isActive(inWeek: week) {
                guard let startSlot = scheduleSettings.slot(for: entry.startPeriod) else { continue }
                let classStart = dayDate.addingTimeInterval(Double(startSlot.startMinutes) * 60)
                let fireDate = classStart.addingTimeInterval(-Double(lead) * 60)
                guard fireDate > now else { continue }

                let locationPart = entry.location.isEmpty ? "" : " · 地点：\(entry.location)"
                let title = "上课提醒 · \(entry.courseName)"
                let body = "\(lead) 分钟后上课（\(startSlot.startTimeText)，\(entry.periodRangeText)）\(locationPart)"
                let id = "hunau_works.class.\(entry.id.uuidString).w\(week).d\(weekday.rawValue)"
                results.append(
                    ReminderRequest(
                        identifier: id,
                        homeworkId: entry.id,
                        title: title,
                        body: body,
                        fireDate: fireDate,
                        leadMinutes: lead
                    )
                )
            }
        }

        return results.sorted { $0.fireDate < $1.fireDate }
    }
}
