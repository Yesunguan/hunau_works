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

public enum SchedulePeriodDisplayMode: String, Codable, CaseIterable, Sendable {
    case big
    case small

    public var label: String {
        switch self {
        case .big: return "大课"
        case .small: return "小课"
        }
    }

    public var detailLabel: String {
        switch self {
        case .big: return "大课（6大节 · 2节联排）"
        case .small: return "小课（12小节 · 45分钟）"
        }
    }
}

public struct BigPeriodSlot: Identifiable, Hashable, Sendable {
    public let index: Int
    public let startPeriod: Int
    public let endPeriod: Int
    public let startMinutes: Int
    public let endMinutes: Int

    public var id: Int { index }

    public init(index: Int, startPeriod: Int, endPeriod: Int, startMinutes: Int, endMinutes: Int) {
        self.index = index
        self.startPeriod = startPeriod
        self.endPeriod = endPeriod
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }

    public var titleText: String {
        "第\(index)大节"
    }

    public var periodRangeText: String {
        "\(startPeriod)–\(endPeriod)节"
    }

    public var startTimeText: String {
        PeriodSlot.formatMinutes(startMinutes)
    }

    public var endTimeText: String {
        PeriodSlot.formatMinutes(endMinutes)
    }

    public var timeRangeText: String {
        "\(startTimeText)–\(endTimeText)"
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

    /// 湖南农业大学本科作息时间表（1–12 小节 / 6 大节，每大节 45+10+45 分钟），用户可在设置中自由微调
    public static func hunauDefaultSlots() -> [PeriodSlot] {
        [
            // 第1大节 08:00–09:40
            PeriodSlot(period: 1,  startMinutes: 8 * 60 + 0,   endMinutes: 8 * 60 + 45),
            PeriodSlot(period: 2,  startMinutes: 8 * 60 + 55,  endMinutes: 9 * 60 + 40),
            // 第2大节 10:05–11:45
            PeriodSlot(period: 3,  startMinutes: 10 * 60 + 5,  endMinutes: 10 * 60 + 50),
            PeriodSlot(period: 4,  startMinutes: 11 * 60 + 0,  endMinutes: 11 * 60 + 45),
            // 第3大节 14:30–16:10
            PeriodSlot(period: 5,  startMinutes: 14 * 60 + 30, endMinutes: 15 * 60 + 15),
            PeriodSlot(period: 6,  startMinutes: 15 * 60 + 25, endMinutes: 16 * 60 + 10),
            // 第4大节 16:35–18:15
            PeriodSlot(period: 7,  startMinutes: 16 * 60 + 35, endMinutes: 17 * 60 + 20),
            PeriodSlot(period: 8,  startMinutes: 17 * 60 + 30, endMinutes: 18 * 60 + 15),
            // 第5大节 19:30–21:10
            PeriodSlot(period: 9,  startMinutes: 19 * 60 + 30, endMinutes: 20 * 60 + 15),
            PeriodSlot(period: 10, startMinutes: 20 * 60 + 25, endMinutes: 21 * 60 + 10),
            // 第6大节 21:20–23:00
            PeriodSlot(period: 11, startMinutes: 21 * 60 + 20, endMinutes: 22 * 60 + 5),
            PeriodSlot(period: 12, startMinutes: 22 * 60 + 15, endMinutes: 23 * 60 + 0)
        ]
    }

    /// Previous default slots used before the HUNAU bell schedule calibration, for seamless migration.
    public static func legacyHunauDefaultSlots() -> [PeriodSlot] {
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

    public func periodLabel(mode: SchedulePeriodDisplayMode) -> String {
        if mode == .big && startPeriod % 2 == 1 && endPeriod % 2 == 0 {
            let startBig = (startPeriod + 1) / 2
            let endBig = endPeriod / 2
            return startBig == endBig ? "第\(startBig)大节" : "第\(startBig)–\(endBig)大节"
        }
        return periodRangeText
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
    public var periodDisplayMode: SchedulePeriodDisplayMode
    public var drawerWidth: Double
    public var drawerFrame: WindowFrameRect?
    public var eduSync: EduSyncConfig

    public init(
        semesterStartDate: Date = ScheduleSettings.defaultSemesterMonday(),
        totalWeeks: Int = 20,
        showWeekend: Bool = true,
        showInactiveCourses: Bool = true,
        preClassReminderEnabled: Bool = false,
        preClassReminderMinutes: Int = 15,
        periodSlots: [PeriodSlot] = PeriodSlot.hunauDefaultSlots(),
        periodDisplayMode: SchedulePeriodDisplayMode = .big,
        drawerWidth: Double = 700,
        drawerFrame: WindowFrameRect? = nil,
        eduSync: EduSyncConfig = EduSyncConfig()
    ) {
        self.semesterStartDate = semesterStartDate
        self.totalWeeks = max(1, min(30, totalWeeks))
        self.showWeekend = showWeekend
        self.showInactiveCourses = showInactiveCourses
        self.preClassReminderEnabled = preClassReminderEnabled
        self.preClassReminderMinutes = max(5, min(60, preClassReminderMinutes))
        self.periodSlots = periodSlots.isEmpty ? PeriodSlot.hunauDefaultSlots() : periodSlots
        self.periodDisplayMode = periodDisplayMode
        self.drawerWidth = max(460, min(1200, drawerWidth))
        self.drawerFrame = drawerFrame
        self.eduSync = eduSync
    }

    enum CodingKeys: String, CodingKey {
        case semesterStartDate
        case totalWeeks
        case showWeekend
        case showInactiveCourses
        case preClassReminderEnabled
        case preClassReminderMinutes
        case periodSlots
        case periodDisplayMode
        case drawerWidth
        case drawerFrame
        case eduSync
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let semesterStartDate = try container.decodeIfPresent(Date.self, forKey: .semesterStartDate)
            ?? ScheduleSettings.defaultSemesterMonday()
        let totalWeeks = try container.decodeIfPresent(Int.self, forKey: .totalWeeks) ?? 20
        let decodedDisplayMode = try container.decodeIfPresent(SchedulePeriodDisplayMode.self, forKey: .periodDisplayMode)
        let isUpgradingBeforeDisplayMode = (decodedDisplayMode == nil)

        // One-time upgrade for pre-big-mode stores: default to 7-day view and calibrated HUNAU bell times
        // while preserving any custom user-edited periodSlots and respecting future showWeekend toggles.
        let decodedShowWeekend = try container.decodeIfPresent(Bool.self, forKey: .showWeekend)
        let showWeekend = isUpgradingBeforeDisplayMode ? true : (decodedShowWeekend ?? true)
        let showInactiveCourses = try container.decodeIfPresent(Bool.self, forKey: .showInactiveCourses) ?? true
        let preClassReminderEnabled = try container.decodeIfPresent(Bool.self, forKey: .preClassReminderEnabled) ?? false
        let preClassReminderMinutes = try container.decodeIfPresent(Int.self, forKey: .preClassReminderMinutes) ?? 15

        let rawSlots = try container.decodeIfPresent([PeriodSlot].self, forKey: .periodSlots) ?? []
        let periodSlots: [PeriodSlot]
        if rawSlots.isEmpty || (isUpgradingBeforeDisplayMode && rawSlots == PeriodSlot.legacyHunauDefaultSlots()) {
            periodSlots = PeriodSlot.hunauDefaultSlots()
        } else {
            periodSlots = rawSlots
        }

        let drawerWidth = try container.decodeIfPresent(Double.self, forKey: .drawerWidth) ?? 700
        let drawerFrame = try container.decodeIfPresent(WindowFrameRect.self, forKey: .drawerFrame)
        let eduSync = try container.decodeIfPresent(EduSyncConfig.self, forKey: .eduSync) ?? EduSyncConfig()

        self.init(
            semesterStartDate: semesterStartDate,
            totalWeeks: totalWeeks,
            showWeekend: showWeekend,
            showInactiveCourses: showInactiveCourses,
            preClassReminderEnabled: preClassReminderEnabled,
            preClassReminderMinutes: preClassReminderMinutes,
            periodSlots: periodSlots,
            periodDisplayMode: decodedDisplayMode ?? .big,
            drawerWidth: drawerWidth,
            drawerFrame: drawerFrame,
            eduSync: eduSync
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

    /// Groups 1–12 small periods into 6 paired big periods (1–2, 3–4, 5–6, 7–8, 9–10, 11–12).
    public func bigPeriodSlots() -> [BigPeriodSlot] {
        let defaults = PeriodSlot.hunauDefaultSlots()
        return (1...6).map { bigIndex in
            let pStart = (bigIndex - 1) * 2 + 1
            let pEnd = bigIndex * 2
            let first = slot(for: pStart) ?? defaults[pStart - 1]
            let second = slot(for: pEnd) ?? defaults[pEnd - 1]
            return BigPeriodSlot(
                index: bigIndex,
                startPeriod: pStart,
                endPeriod: pEnd,
                startMinutes: first.startMinutes,
                endMinutes: second.endMinutes
            )
        }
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
                let periodText = entry.periodLabel(mode: scheduleSettings.periodDisplayMode)
                let body = "\(lead) 分钟后上课（\(startSlot.startTimeText)，\(periodText)）\(locationPart)"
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

    // MARK: - Agenda Timetable Placement & Course-Agenda Conflict Detection

    public static func agendaPlacements(
        for dayDate: Date,
        items: [HomeworkItem],
        settings: ScheduleSettings,
        calendar: Calendar = .current
    ) -> [ScheduleAgendaPlacement] {
        let slots = settings.periodSlots.sorted { $0.period < $1.period }
        guard !slots.isEmpty else { return [] }
        let dayStart = calendar.startOfDay(for: dayDate)

        var placements: [ScheduleAgendaPlacement] = []
        for item in items where !item.isCompleted {
            guard let session = extractTimedDaySession(
                for: item,
                onDay: dayStart,
                settings: settings,
                calendar: calendar
            ) else { continue }

            let (smallS, smallE) = mapMinutesToPeriods(
                startMinutes: session.startMinutes,
                endMinutes: session.endMinutes,
                slots: slots
            )
            let bigS = ((smallS - 1) / 2) * 2 + 1
            let bigE = ((smallE - 1) / 2) * 2 + 2

            placements.append(
                ScheduleAgendaPlacement(
                    item: item,
                    dayDate: dayStart,
                    smallStartPeriod: smallS,
                    smallEndPeriod: smallE,
                    bigStartPeriod: bigS,
                    bigEndPeriod: bigE,
                    startMinutes: session.startMinutes,
                    endMinutes: session.endMinutes,
                    timeText: session.timeText
                )
            )
        }

        return placements.sorted { lhs, rhs in
            if lhs.startMinutes != rhs.startMinutes { return lhs.startMinutes < rhs.startMinutes }
            return lhs.item.title < rhs.item.title
        }
    }

    public static func conflictsForHomework(
        _ item: HomeworkItem,
        scheduleEntries: [ScheduleEntry],
        settings: ScheduleSettings,
        calendar: Calendar = .current
    ) -> [AgendaCourseConflict] {
        guard !item.isCompleted, !scheduleEntries.isEmpty else { return [] }
        let slots = settings.periodSlots.sorted { $0.period < $1.period }
        guard !slots.isEmpty else { return [] }

        var candidateDays: [Date] = []
        for dt in [item.startDate, item.dueDate].compactMap({ $0 }) {
            let dayStart = calendar.startOfDay(for: dt)
            if !candidateDays.contains(where: { calendar.isDate($0, inSameDayAs: dayStart) }) {
                candidateDays.append(dayStart)
            }
        }

        var conflicts: [AgendaCourseConflict] = []
        for dayStart in candidateDays {
            guard let session = extractTimedDaySession(
                for: item,
                onDay: dayStart,
                settings: settings,
                calendar: calendar
            ) else { continue }

            let week = rawWeekNumber(for: dayStart, settings: settings, calendar: calendar)
            let weekday = Weekday.from(date: dayStart, calendar: calendar)

            for entry in scheduleEntries where entry.weekday == weekday && entry.isActive(inWeek: week) {
                guard let eStartSlot = settings.slot(for: entry.startPeriod),
                      let eEndSlot = settings.slot(for: entry.endPeriod) else { continue }
                let eStart = eStartSlot.startMinutes
                let eEnd = eEndSlot.endMinutes

                guard max(session.startMinutes, eStart) < min(session.endMinutes, eEnd) else { continue }
                conflicts.append(
                    AgendaCourseConflict(
                        homework: item,
                        entry: entry,
                        date: dayStart,
                        semesterWeek: week,
                        agendaTimeText: session.timeText,
                        courseTimeText: "\(eStartSlot.startTimeText)–\(eEndSlot.endTimeText)"
                    )
                )
            }
        }

        return conflicts
    }

    public static func conflictsForScheduleEntry(
        _ entry: ScheduleEntry,
        items: [HomeworkItem],
        settings: ScheduleSettings,
        calendar: Calendar = .current
    ) -> [AgendaCourseConflict] {
        conflictsForScheduleEntries([entry], items: items, settings: settings, calendar: calendar)
    }

    public static func conflictsForScheduleEntries(
        _ entries: [ScheduleEntry],
        items: [HomeworkItem],
        settings: ScheduleSettings,
        calendar: Calendar = .current
    ) -> [AgendaCourseConflict] {
        guard !entries.isEmpty, !items.isEmpty else { return [] }
        var results: [AgendaCourseConflict] = []
        for item in items where !item.isCompleted {
            results.append(contentsOf: conflictsForHomework(
                item,
                scheduleEntries: entries,
                settings: settings,
                calendar: calendar
            ))
        }
        return results.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            if lhs.entry.startPeriod != rhs.entry.startPeriod { return lhs.entry.startPeriod < rhs.entry.startPeriod }
            return lhs.homework.title < rhs.homework.title
        }
    }

    private static func extractTimedDaySession(
        for item: HomeworkItem,
        onDay dayStart: Date,
        settings: ScheduleSettings,
        calendar: Calendar
    ) -> (startMinutes: Int, endMinutes: Int, timeText: String)? {
        let slots = settings.periodSlots.sorted { $0.period < $1.period }
        let gridMinStart = max(0, (slots.first?.startMinutes ?? 8 * 60) - 30)
        let gridMaxEnd = min(1440, slots.last?.endMinutes ?? 23 * 60)

        func clockMinutes(_ date: Date) -> Int {
            let comps = calendar.dateComponents([.hour, .minute], from: date)
            return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        }

        func formatHM(_ date: Date) -> String {
            let comps = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
        }

        switch (item.startDate, item.dueDate) {
        case let (s?, rawD?):
            let d = max(s, rawD)
            if d.timeIntervalSince(s) <= 24 * 3600 {
                guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return nil }
                let effectiveEnd = max(s.addingTimeInterval(15 * 60), d)
                guard s < nextDay && effectiveEnd > dayStart else { return nil }

                let startMin = calendar.isDate(s, inSameDayAs: dayStart) ? clockMinutes(s) : 0
                let rawEndMin: Int = {
                    if calendar.isDate(d, inSameDayAs: dayStart) {
                        return clockMinutes(d)
                    } else if d <= dayStart {
                        return 0
                    } else {
                        return 1440
                    }
                }()
                let endMin = max(startMin + 15, min(1440, rawEndMin))
                guard endMin > gridMinStart && startMin < gridMaxEnd else { return nil }

                let label = calendar.isDate(s, inSameDayAs: d)
                    ? "\(formatHM(s))–\(formatHM(d))"
                    : "\(formatHM(s)) 起"
                return (startMin, endMin, label)
            } else {
                // Multi-day spans (>24h): show timed kickoff / daytime deadline on matching day without blocking entire days
                if calendar.isDate(s, inSameDayAs: dayStart) {
                    let sMin = clockMinutes(s)
                    if sMin >= gridMinStart && sMin < gridMaxEnd {
                        return (sMin, min(gridMaxEnd, sMin + 45), "\(formatHM(s)) 开始")
                    }
                }
                if calendar.isDate(d, inSameDayAs: dayStart) {
                    let dMin = clockMinutes(d)
                    if dMin >= gridMinStart && dMin <= gridMaxEnd {
                        return (max(gridMinStart, dMin - 45), dMin, "\(formatHM(d)) 截止")
                    }
                }
                return nil
            }

        case let (s?, nil):
            guard calendar.isDate(s, inSameDayAs: dayStart) else { return nil }
            let sMin = clockMinutes(s)
            guard sMin >= gridMinStart && sMin < gridMaxEnd else { return nil }
            let eMin = min(gridMaxEnd, sMin + 90)
            return (sMin, max(sMin + 15, eMin), "\(formatHM(s)) 开始")

        case let (nil, d?):
            guard calendar.isDate(d, inSameDayAs: dayStart) else { return nil }
            let dMin = clockMinutes(d)
            // Ignore late-night default deadlines (e.g. 23:59) outside class hours so they don't collide with evening classes
            guard dMin >= gridMinStart && dMin <= gridMaxEnd else { return nil }
            let sMin = max(gridMinStart, dMin - 45)
            return (sMin, max(sMin + 15, dMin), "\(formatHM(d)) 截止")

        case (nil, nil):
            return nil
        }
    }

    private static func mapMinutesToPeriods(
        startMinutes: Int,
        endMinutes: Int,
        slots: [PeriodSlot]
    ) -> (Int, Int) {
        let overlapping = slots.filter { slot in
            max(startMinutes, slot.startMinutes) < min(endMinutes, slot.endMinutes)
        }
        if let first = overlapping.first, let last = overlapping.last {
            return (first.period, last.period)
        }
        // Event sits inside a break gap between periods: pick the closest upcoming/adjacent period
        let mid = (startMinutes + endMinutes) / 2
        if let closest = slots.min(by: { lhs, rhs in
            let lMid = (lhs.startMinutes + lhs.endMinutes) / 2
            let rMid = (rhs.startMinutes + rhs.endMinutes) / 2
            return abs(lMid - mid) < abs(rMid - mid)
        }) {
            return (closest.period, closest.period)
        }
        return (1, 1)
    }
}

public struct ScheduleAgendaPlacement: Identifiable, Equatable, Sendable {
    public let item: HomeworkItem
    public let dayDate: Date
    public let smallStartPeriod: Int
    public let smallEndPeriod: Int
    public let bigStartPeriod: Int
    public let bigEndPeriod: Int
    public let startMinutes: Int
    public let endMinutes: Int
    public let timeText: String

    public var id: UUID { item.id }

    public func periodSpan(isBigMode: Bool) -> Int {
        if isBigMode {
            return max(1, bigEndPeriod - bigStartPeriod + 1)
        }
        return max(1, smallEndPeriod - smallStartPeriod + 1)
    }

    public func effectiveStartPeriod(isBigMode: Bool) -> Int {
        isBigMode ? bigStartPeriod : smallStartPeriod
    }

    public func effectiveEndPeriod(isBigMode: Bool) -> Int {
        isBigMode ? bigEndPeriod : smallEndPeriod
    }
}

public struct AgendaCourseConflict: Identifiable, Equatable, Sendable {
    public let homework: HomeworkItem
    public let entry: ScheduleEntry
    public let date: Date
    public let semesterWeek: Int
    public let agendaTimeText: String
    public let courseTimeText: String

    public var id: String {
        "\(homework.id.uuidString)-\(entry.id.uuidString)-\(Int(date.timeIntervalSince1970))"
    }

    public var shortDateLabel: String {
        ScheduleCalculator.shortMonthDay(date)
    }

    public var weekdayLabel: String {
        Weekday.from(date: date).shortLabel
    }

    public var summaryDescription: String {
        let locPart = entry.location.isEmpty ? "" : " @\(entry.location)"
        return "\(weekdayLabel)（\(shortDateLabel)）课程「\(entry.courseName)\(locPart)」\(courseTimeText) 与日程「\(homework.title)」\(agendaTimeText) 时间冲突"
    }
}
