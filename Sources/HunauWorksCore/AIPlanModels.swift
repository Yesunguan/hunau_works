import Foundation

public enum AIPlanFocusHint: String, Sendable {
    case balanced
    case scheduleFirst
}

// MARK: - Raw LLM JSON DTOs (Tolerant Decoding)

public struct AIRawHomeworkItem: Codable, Equatable, Sendable {
    public var title: String?
    public var course: String?
    public var due: String?
    public var priority: String?
    public var subtasks: [String]
    public var notes: String?

    enum CodingKeys: String, CodingKey {
        case title
        case course
        case due
        case priority
        case subtasks
        case notes
    }

    public init(
        title: String? = nil,
        course: String? = nil,
        due: String? = nil,
        priority: String? = nil,
        subtasks: [String] = [],
        notes: String? = nil
    ) {
        self.title = title
        self.course = course
        self.due = due
        self.priority = priority
        self.subtasks = subtasks
        self.notes = notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try c.decodeIfPresent(String.self, forKey: .title)
        self.course = try c.decodeIfPresent(String.self, forKey: .course)
        self.due = try c.decodeIfPresent(String.self, forKey: .due)
        self.priority = try c.decodeIfPresent(String.self, forKey: .priority)
        self.subtasks = try c.decodeIfPresent([String].self, forKey: .subtasks) ?? []
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes)
    }
}

public struct AIRawScheduleItem: Codable, Equatable, Sendable {
    public var course: String?
    public var weekday: Int?
    public var bigPeriodStart: Int?
    public var bigPeriodEnd: Int?
    public var location: String?
    public var teacher: String?
    public var startWeek: Int?
    public var endWeek: Int?
    public var parity: String?
    public var notes: String?

    enum CodingKeys: String, CodingKey {
        case course
        case weekday
        case bigPeriodStart
        case bigPeriodEnd
        case location
        case teacher
        case startWeek
        case endWeek
        case parity
        case notes
    }

    public init(
        course: String? = nil,
        weekday: Int? = nil,
        bigPeriodStart: Int? = nil,
        bigPeriodEnd: Int? = nil,
        location: String? = nil,
        teacher: String? = nil,
        startWeek: Int? = nil,
        endWeek: Int? = nil,
        parity: String? = nil,
        notes: String? = nil
    ) {
        self.course = course
        self.weekday = weekday
        self.bigPeriodStart = bigPeriodStart
        self.bigPeriodEnd = bigPeriodEnd
        self.location = location
        self.teacher = teacher
        self.startWeek = startWeek
        self.endWeek = endWeek
        self.parity = parity
        self.notes = notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.course = try c.decodeIfPresent(String.self, forKey: .course)
        self.weekday = try c.decodeIfPresent(Int.self, forKey: .weekday)
        self.bigPeriodStart = try c.decodeIfPresent(Int.self, forKey: .bigPeriodStart)
        self.bigPeriodEnd = try c.decodeIfPresent(Int.self, forKey: .bigPeriodEnd)
        self.location = try c.decodeIfPresent(String.self, forKey: .location)
        self.teacher = try c.decodeIfPresent(String.self, forKey: .teacher)
        self.startWeek = try c.decodeIfPresent(Int.self, forKey: .startWeek)
        self.endWeek = try c.decodeIfPresent(Int.self, forKey: .endWeek)
        self.parity = try c.decodeIfPresent(String.self, forKey: .parity)
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes)
    }
}

public struct AIRawPlanResponse: Codable, Equatable, Sendable {
    public var homework: [AIRawHomeworkItem]
    public var schedule: [AIRawScheduleItem]
    public var clarifications: [String]

    enum CodingKeys: String, CodingKey {
        case homework
        case schedule
        case clarifications
    }

    public init(
        homework: [AIRawHomeworkItem] = [],
        schedule: [AIRawScheduleItem] = [],
        clarifications: [String] = []
    ) {
        self.homework = homework
        self.schedule = schedule
        self.clarifications = clarifications
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.homework = try c.decodeIfPresent([AIRawHomeworkItem].self, forKey: .homework) ?? []
        self.schedule = try c.decodeIfPresent([AIRawScheduleItem].self, forKey: .schedule) ?? []
        self.clarifications = try c.decodeIfPresent([String].self, forKey: .clarifications) ?? []
    }
}

// MARK: - Validated Draft Models for Review & Direct Apply

public struct AIPlanWarning: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let message: String
    /// When true (e.g. duplicate homework or schedule conflict), item starts unchecked in review UI.
    public let isBlockingByDefault: Bool

    public init(id: UUID = UUID(), message: String, isBlockingByDefault: Bool = false) {
        self.id = id
        self.message = message
        self.isBlockingByDefault = isBlockingByDefault
    }
}

public enum AICourseResolution: Equatable, Sendable {
    case matchedExact(courseId: UUID, courseName: String)
    case fuzzySuggested(courseId: UUID, matchedName: String, aiName: String)
    case createNew(name: String, colorHex: String)
    case unassigned

    public var existingCourseId: UUID? {
        switch self {
        case let .matchedExact(id, _), let .fuzzySuggested(id, _, _):
            return id
        case .createNew, .unassigned:
            return nil
        }
    }

    public var displayLabel: String {
        switch self {
        case let .matchedExact(_, name):
            return name
        case let .fuzzySuggested(_, matchedName, _):
            return "\(matchedName)（匹配）"
        case let .createNew(name, _):
            return "新建：\(name)"
        case .unassigned:
            return "未指定科目"
        }
    }
}

public struct AIHomeworkDraft: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var isSelected: Bool
    public var title: String
    public var courseResolution: AICourseResolution
    public var dueDate: Date
    public var priority: HomeworkPriority
    public var subtasks: [String]
    public var notes: String
    public var warnings: [AIPlanWarning]

    public init(
        id: UUID = UUID(),
        isSelected: Bool = true,
        title: String,
        courseResolution: AICourseResolution = .unassigned,
        dueDate: Date,
        priority: HomeworkPriority = .medium,
        subtasks: [String] = [],
        notes: String = "",
        warnings: [AIPlanWarning] = []
    ) {
        self.id = id
        self.isSelected = isSelected
        self.title = title
        self.courseResolution = courseResolution
        self.dueDate = dueDate
        self.priority = priority
        self.subtasks = subtasks
        self.notes = notes
        self.warnings = warnings
    }
}

public struct AIScheduleDraft: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var isSelected: Bool
    public var courseName: String
    public var weekday: Weekday
    public var startPeriod: Int
    public var endPeriod: Int
    public var location: String
    public var teacher: String
    public var startWeek: Int
    public var endWeek: Int
    public var weekParity: WeekParity
    public var colorHex: String
    public var linkedCourseId: UUID?
    public var notes: String
    public var warnings: [AIPlanWarning]

    public init(
        id: UUID = UUID(),
        isSelected: Bool = true,
        courseName: String,
        weekday: Weekday,
        startPeriod: Int,
        endPeriod: Int,
        location: String = "",
        teacher: String = "",
        startWeek: Int = 1,
        endWeek: Int = 16,
        weekParity: WeekParity = .all,
        colorHex: String = Course.paletteHexes[0],
        linkedCourseId: UUID? = nil,
        notes: String = "",
        warnings: [AIPlanWarning] = []
    ) {
        self.id = id
        self.isSelected = isSelected
        self.courseName = courseName
        self.weekday = weekday
        self.startPeriod = max(1, min(12, startPeriod))
        self.endPeriod = max(self.startPeriod, min(12, endPeriod))
        self.location = location
        self.teacher = teacher
        self.startWeek = max(1, startWeek)
        self.endWeek = max(self.startWeek, endWeek)
        self.weekParity = weekParity
        self.colorHex = colorHex
        self.linkedCourseId = linkedCourseId
        self.notes = notes
        self.warnings = warnings
    }

    public var startBigPeriod: Int {
        max(1, min(6, (startPeriod + 1) / 2))
    }

    public var endBigPeriod: Int {
        max(startBigPeriod, min(6, (endPeriod + 1) / 2))
    }

    public var bigPeriodLabel: String {
        startBigPeriod == endBigPeriod
            ? "第\(startBigPeriod)大节"
            : "第\(startBigPeriod)–\(endBigPeriod)大节"
    }

    public var weekRangeText: String {
        let base = startWeek == endWeek ? "第\(startWeek)周" : "\(startWeek)–\(endWeek)周"
        return weekParity == .all ? base : "\(base)(\(weekParity.shortTag))"
    }

    public func toScheduleEntry() -> ScheduleEntry {
        ScheduleEntry(
            courseName: courseName,
            location: location,
            teacher: teacher,
            weekday: weekday,
            startPeriod: startPeriod,
            endPeriod: endPeriod,
            startWeek: startWeek,
            endWeek: endWeek,
            weekParity: weekParity,
            colorHex: colorHex,
            courseId: linkedCourseId,
            notes: notes
        )
    }
}

public struct AIPlanDraft: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var originalInput: String
    public var homework: [AIHomeworkDraft]
    public var schedule: [AIScheduleDraft]
    public var clarifications: [String]
    public var droppedNotes: [String]

    public init(
        id: UUID = UUID(),
        originalInput: String,
        homework: [AIHomeworkDraft],
        schedule: [AIScheduleDraft],
        clarifications: [String] = [],
        droppedNotes: [String] = []
    ) {
        self.id = id
        self.originalInput = originalInput
        self.homework = homework
        self.schedule = schedule
        self.clarifications = clarifications
        self.droppedNotes = droppedNotes
    }

    public var totalItemCount: Int {
        homework.count + schedule.count
    }

    public var selectedCount: Int {
        homework.filter(\.isSelected).count + schedule.filter(\.isSelected).count
    }

    public var hasAnyWarning: Bool {
        !droppedNotes.isEmpty
            || homework.contains { !$0.warnings.isEmpty }
            || schedule.contains { !$0.warnings.isEmpty }
    }

    public var warningCount: Int {
        droppedNotes.count
            + homework.reduce(0) { $0 + $1.warnings.count }
            + schedule.reduce(0) { $0 + $1.warnings.count }
    }
}

public struct AIPlanApplyReceipt: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let originalInput: String
    public let addedHomeworkIds: [UUID]
    public let addedScheduleIds: [UUID]
    public let addedCourseIds: [UUID]
    public let homeworkTitles: [String]
    public let scheduleNames: [String]

    public init(
        id: UUID = UUID(),
        originalInput: String,
        addedHomeworkIds: [UUID],
        addedScheduleIds: [UUID],
        addedCourseIds: [UUID],
        homeworkTitles: [String],
        scheduleNames: [String]
    ) {
        self.id = id
        self.originalInput = originalInput
        self.addedHomeworkIds = addedHomeworkIds
        self.addedScheduleIds = addedScheduleIds
        self.addedCourseIds = addedCourseIds
        self.homeworkTitles = homeworkTitles
        self.scheduleNames = scheduleNames
    }

    public var summaryText: String {
        var parts: [String] = []
        if !homeworkTitles.isEmpty {
            let preview = homeworkTitles.prefix(2).joined(separator: "、")
            let suffix = homeworkTitles.count > 2 ? " 等" : ""
            parts.append("\(homeworkTitles.count) 项作业（\(preview)\(suffix)）")
        }
        if !scheduleNames.isEmpty {
            let preview = scheduleNames.prefix(2).joined(separator: "、")
            let suffix = scheduleNames.count > 2 ? " 等" : ""
            parts.append("\(scheduleNames.count) 门课程（\(preview)\(suffix)）")
        }
        return parts.isEmpty ? "没有添加内容" : "已添加 " + parts.joined(separator: " 与 ")
    }
}
