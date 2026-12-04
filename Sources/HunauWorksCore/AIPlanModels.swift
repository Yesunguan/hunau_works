import Foundation

public enum AIPlanFocusHint: String, Sendable {
    case balanced
    case scheduleFirst
}

// MARK: - Raw LLM JSON DTOs (Tolerant Decoding)

public struct AIRawHomeworkItem: Codable, Equatable, Sendable {
    public var title: String?
    public var course: String?
    public var start: String?
    public var due: String?
    public var location: String?
    public var priority: String?
    public var subtasks: [String]
    public var notes: String?
    public var reminderMinutes: [Int]?
    public var muteReminder: Bool?

    enum CodingKeys: String, CodingKey {
        case title
        case course
        case start
        case due
        case location
        case priority
        case subtasks
        case notes
        case reminderMinutes
        case muteReminder
    }

    public init(
        title: String? = nil,
        course: String? = nil,
        start: String? = nil,
        due: String? = nil,
        location: String? = nil,
        priority: String? = nil,
        subtasks: [String] = [],
        notes: String? = nil,
        reminderMinutes: [Int]? = nil,
        muteReminder: Bool? = nil
    ) {
        self.title = title
        self.course = course
        self.start = start
        self.due = due
        self.location = location
        self.priority = priority
        self.subtasks = subtasks
        self.notes = notes
        self.reminderMinutes = reminderMinutes
        self.muteReminder = muteReminder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try c.decodeIfPresent(String.self, forKey: .title)
        self.course = try c.decodeIfPresent(String.self, forKey: .course)
        self.start = try c.decodeIfPresent(String.self, forKey: .start)
        self.due = try c.decodeIfPresent(String.self, forKey: .due)
        self.location = try c.decodeIfPresent(String.self, forKey: .location)
        self.priority = try c.decodeIfPresent(String.self, forKey: .priority)
        self.subtasks = try c.decodeIfPresent([String].self, forKey: .subtasks) ?? []
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes)
        self.reminderMinutes = try c.decodeIfPresent([Int].self, forKey: .reminderMinutes)
        self.muteReminder = try c.decodeIfPresent(Bool.self, forKey: .muteReminder)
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

public struct AIRawHomeworkUpdate: Codable, Equatable, Sendable {
    public var ref: String?
    public var targetTitle: String?
    public var action: String?
    public var title: String?
    public var course: String?
    public var start: String?
    public var clearStart: Bool?
    public var due: String?
    public var clearDue: Bool?
    public var postponeDays: Int?
    public var location: String?
    public var priority: String?
    public var notes: String?
    public var addSubtasks: [String]
    public var completeSubtasks: [String]
    public var removeSubtasks: [String]
    public var reminderMinutes: [Int]?
    public var muteReminder: Bool?
    public var reason: String?

    enum CodingKeys: String, CodingKey {
        case ref
        case targetTitle
        case action
        case title
        case course
        case start
        case clearStart
        case due
        case clearDue
        case postponeDays
        case location
        case priority
        case notes
        case addSubtasks
        case completeSubtasks
        case removeSubtasks
        case reminderMinutes
        case muteReminder
        case reason
    }

    public init(
        ref: String? = nil,
        targetTitle: String? = nil,
        action: String? = nil,
        title: String? = nil,
        course: String? = nil,
        start: String? = nil,
        clearStart: Bool? = nil,
        due: String? = nil,
        clearDue: Bool? = nil,
        postponeDays: Int? = nil,
        location: String? = nil,
        priority: String? = nil,
        notes: String? = nil,
        addSubtasks: [String] = [],
        completeSubtasks: [String] = [],
        removeSubtasks: [String] = [],
        reminderMinutes: [Int]? = nil,
        muteReminder: Bool? = nil,
        reason: String? = nil
    ) {
        self.ref = ref
        self.targetTitle = targetTitle
        self.action = action
        self.title = title
        self.course = course
        self.start = start
        self.clearStart = clearStart
        self.due = due
        self.clearDue = clearDue
        self.postponeDays = postponeDays
        self.location = location
        self.priority = priority
        self.notes = notes
        self.addSubtasks = addSubtasks
        self.completeSubtasks = completeSubtasks
        self.removeSubtasks = removeSubtasks
        self.reminderMinutes = reminderMinutes
        self.muteReminder = muteReminder
        self.reason = reason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ref = try c.decodeIfPresent(String.self, forKey: .ref)
        self.targetTitle = try c.decodeIfPresent(String.self, forKey: .targetTitle)
        self.action = try c.decodeIfPresent(String.self, forKey: .action)
        self.title = try c.decodeIfPresent(String.self, forKey: .title)
        self.course = try c.decodeIfPresent(String.self, forKey: .course)
        self.start = try c.decodeIfPresent(String.self, forKey: .start)
        self.clearStart = try c.decodeIfPresent(Bool.self, forKey: .clearStart)
        self.due = try c.decodeIfPresent(String.self, forKey: .due)
        self.clearDue = try c.decodeIfPresent(Bool.self, forKey: .clearDue)
        self.postponeDays = try c.decodeIfPresent(Int.self, forKey: .postponeDays)
        self.location = try c.decodeIfPresent(String.self, forKey: .location)
        self.priority = try c.decodeIfPresent(String.self, forKey: .priority)
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes)
        self.addSubtasks = try c.decodeIfPresent([String].self, forKey: .addSubtasks) ?? []
        self.completeSubtasks = try c.decodeIfPresent([String].self, forKey: .completeSubtasks) ?? []
        self.removeSubtasks = try c.decodeIfPresent([String].self, forKey: .removeSubtasks) ?? []
        self.reminderMinutes = try c.decodeIfPresent([Int].self, forKey: .reminderMinutes)
        self.muteReminder = try c.decodeIfPresent(Bool.self, forKey: .muteReminder)
        self.reason = try c.decodeIfPresent(String.self, forKey: .reason)
    }
}

public struct AIRawScheduleUpdate: Codable, Equatable, Sendable {
    public var ref: String?
    public var targetCourse: String?
    public var action: String?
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
    public var reason: String?

    enum CodingKeys: String, CodingKey {
        case ref
        case targetCourse
        case action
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
        case reason
    }

    public init(
        ref: String? = nil,
        targetCourse: String? = nil,
        action: String? = nil,
        course: String? = nil,
        weekday: Int? = nil,
        bigPeriodStart: Int? = nil,
        bigPeriodEnd: Int? = nil,
        location: String? = nil,
        teacher: String? = nil,
        startWeek: Int? = nil,
        endWeek: Int? = nil,
        parity: String? = nil,
        notes: String? = nil,
        reason: String? = nil
    ) {
        self.ref = ref
        self.targetCourse = targetCourse
        self.action = action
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
        self.reason = reason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ref = try c.decodeIfPresent(String.self, forKey: .ref)
        self.targetCourse = try c.decodeIfPresent(String.self, forKey: .targetCourse)
        self.action = try c.decodeIfPresent(String.self, forKey: .action)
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
        self.reason = try c.decodeIfPresent(String.self, forKey: .reason)
    }
}

public struct AIRawPlanResponse: Codable, Equatable, Sendable {
    public var homework: [AIRawHomeworkItem]
    public var schedule: [AIRawScheduleItem]
    public var homeworkUpdates: [AIRawHomeworkUpdate]
    public var scheduleUpdates: [AIRawScheduleUpdate]
    public var clarifications: [String]

    enum CodingKeys: String, CodingKey {
        case homework
        case schedule
        case homeworkUpdates
        case scheduleUpdates
        case clarifications
    }

    public init(
        homework: [AIRawHomeworkItem] = [],
        schedule: [AIRawScheduleItem] = [],
        homeworkUpdates: [AIRawHomeworkUpdate] = [],
        scheduleUpdates: [AIRawScheduleUpdate] = [],
        clarifications: [String] = []
    ) {
        self.homework = homework
        self.schedule = schedule
        self.homeworkUpdates = homeworkUpdates
        self.scheduleUpdates = scheduleUpdates
        self.clarifications = clarifications
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.homework = try c.decodeIfPresent([AIRawHomeworkItem].self, forKey: .homework) ?? []
        self.schedule = try c.decodeIfPresent([AIRawScheduleItem].self, forKey: .schedule) ?? []
        self.homeworkUpdates = try c.decodeIfPresent([AIRawHomeworkUpdate].self, forKey: .homeworkUpdates) ?? []
        self.scheduleUpdates = try c.decodeIfPresent([AIRawScheduleUpdate].self, forKey: .scheduleUpdates) ?? []
        self.clarifications = try c.decodeIfPresent([String].self, forKey: .clarifications) ?? []
    }
}

public struct AIPlanReferenceIndex: Equatable, Sendable {
    public let homeworkByRef: [String: HomeworkItem]
    public let scheduleByRef: [String: ScheduleEntry]

    public static let empty = AIPlanReferenceIndex(homeworkByRef: [:], scheduleByRef: [:])

    public init(
        homeworkByRef: [String: HomeworkItem],
        scheduleByRef: [String: ScheduleEntry]
    ) {
        self.homeworkByRef = homeworkByRef
        self.scheduleByRef = scheduleByRef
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
    public var startDate: Date?
    public var dueDate: Date?
    public var location: String
    public var priority: HomeworkPriority
    public var subtasks: [String]
    public var notes: String
    public var customReminderMinutes: [Int]?
    public var similarExistingItem: HomeworkItem?
    public var warnings: [AIPlanWarning]

    public init(
        id: UUID = UUID(),
        isSelected: Bool = true,
        title: String,
        courseResolution: AICourseResolution = .unassigned,
        startDate: Date? = nil,
        dueDate: Date? = nil,
        location: String = "",
        priority: HomeworkPriority = .medium,
        subtasks: [String] = [],
        notes: String = "",
        customReminderMinutes: [Int]? = nil,
        similarExistingItem: HomeworkItem? = nil,
        warnings: [AIPlanWarning] = []
    ) {
        self.id = id
        self.isSelected = isSelected
        self.title = title
        self.courseResolution = courseResolution
        self.startDate = startDate
        self.dueDate = dueDate
        self.location = location
        self.priority = priority
        self.subtasks = subtasks
        self.notes = notes
        self.customReminderMinutes = customReminderMinutes
        self.similarExistingItem = similarExistingItem
        self.warnings = warnings
    }

    public var reminderSummaryText: String? {
        guard let customReminderMinutes else { return nil }
        if customReminderMinutes.isEmpty { return "已静音提醒" }
        let labels = customReminderMinutes.sorted(by: >).map { UrgencyCalculator.leadTimeLabel(minutes: $0) }
        return "提前 " + labels.joined(separator: " / ") + "提醒"
    }

    public func toProbeHomeworkItem() -> HomeworkItem {
        HomeworkItem(
            id: id,
            title: title,
            courseId: courseResolution.existingCourseId,
            startDate: startDate,
            dueDate: dueDate,
            location: location,
            priority: priority,
            notes: notes
        )
    }

    /// Converts a new-homework draft that matched an existing item into an in-place update draft.
    public func convertedToUpdate(targeting existing: HomeworkItem, courses: [Course] = []) -> AIHomeworkUpdateDraft {
        let mergedNotes: String = {
            let trimmedNew = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedNew.isEmpty { return existing.notes }
            return trimmedNew
        }()
        let mergedLocation: String = {
            let trimmedNew = location.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedNew.isEmpty { return existing.location }
            return trimmedNew
        }()
        let resolvedCourse: AICourseResolution = {
            if case .unassigned = courseResolution,
               let cid = existing.courseId,
               let cName = courses.first(where: { $0.id == cid })?.name {
                return .matchedExact(courseId: cid, courseName: cName)
            }
            return courseResolution
        }()
        let cleanedWarnings = warnings.filter {
            !$0.message.contains("疑似") && !$0.message.contains("相似") && !$0.message.contains("重复")
        }
        return AIHomeworkUpdateDraft(
            isSelected: true,
            originalItem: existing,
            action: .update,
            updatedTitle: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? existing.title : title,
            updatedCourseResolution: resolvedCourse,
            updatedStartDate: startDate ?? existing.startDate,
            updatedDueDate: dueDate ?? existing.dueDate,
            updatedLocation: mergedLocation,
            updatedPriority: priority,
            updatedNotes: mergedNotes,
            addedSubtasks: subtasks,
            updatedCustomReminderMinutes: customReminderMinutes ?? existing.customReminderMinutes,
            reason: "转为更新已有待办「\(existing.title)」",
            warnings: cleanedWarnings
        )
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

public enum AIHomeworkAction: String, Codable, CaseIterable, Sendable {
    case update
    case complete
    case reopen
    case delete

    public var label: String {
        switch self {
        case .update: return "修改作业"
        case .complete: return "标为已完成"
        case .reopen: return "恢复待办"
        case .delete: return "删除作业"
        }
    }
}

public struct AIHomeworkUpdateDraft: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var isSelected: Bool
    public let originalItem: HomeworkItem
    public var action: AIHomeworkAction
    public var updatedTitle: String
    public var updatedCourseResolution: AICourseResolution
    public var updatedStartDate: Date?
    public var updatedDueDate: Date?
    public var updatedLocation: String
    public var updatedPriority: HomeworkPriority
    public var updatedNotes: String
    public var addedSubtasks: [String]
    public var completedSubtaskTitles: [String]
    public var removedSubtaskTitles: [String]
    public var updatedCustomReminderMinutes: [Int]?
    public var reason: String
    public var warnings: [AIPlanWarning]

    public init(
        id: UUID = UUID(),
        isSelected: Bool = true,
        originalItem: HomeworkItem,
        action: AIHomeworkAction,
        updatedTitle: String? = nil,
        updatedCourseResolution: AICourseResolution,
        updatedStartDate: Date? = nil,
        didExplicitlySetStartDate: Bool = false,
        updatedDueDate: Date? = nil,
        didExplicitlySetDueDate: Bool = false,
        updatedLocation: String? = nil,
        updatedPriority: HomeworkPriority? = nil,
        updatedNotes: String? = nil,
        addedSubtasks: [String] = [],
        completedSubtaskTitles: [String] = [],
        removedSubtaskTitles: [String] = [],
        updatedCustomReminderMinutes: [Int]? = nil,
        reason: String = "",
        warnings: [AIPlanWarning] = []
    ) {
        self.id = id
        self.isSelected = isSelected
        self.originalItem = originalItem
        self.action = action
        self.updatedTitle = updatedTitle ?? originalItem.title
        self.updatedCourseResolution = updatedCourseResolution
        self.updatedStartDate = didExplicitlySetStartDate ? updatedStartDate : (updatedStartDate ?? originalItem.startDate)
        self.updatedDueDate = didExplicitlySetDueDate ? updatedDueDate : (updatedDueDate ?? originalItem.dueDate)
        self.updatedLocation = updatedLocation ?? originalItem.location
        self.updatedPriority = updatedPriority ?? originalItem.priority
        self.updatedNotes = updatedNotes ?? originalItem.notes
        self.addedSubtasks = addedSubtasks
        self.completedSubtaskTitles = completedSubtaskTitles
        self.removedSubtaskTitles = removedSubtaskTitles
        self.updatedCustomReminderMinutes = updatedCustomReminderMinutes
        self.reason = reason
        self.warnings = warnings
    }

    public func resultingItem(resolvedCourseId: UUID?, now: Date = Date()) -> HomeworkItem {
        var next = originalItem
        next.isSample = false
        next.title = updatedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if next.title.isEmpty { next.title = originalItem.title }
        next.courseId = resolvedCourseId
        next.startDate = updatedStartDate
        next.dueDate = updatedDueDate
        next.location = updatedLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        next.priority = updatedPriority
        next.notes = updatedNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        next.customReminderMinutes = updatedCustomReminderMinutes

        switch action {
        case .complete:
            next.isCompleted = true
            next.completedAt = next.completedAt ?? now
        case .reopen:
            next.isCompleted = false
            next.completedAt = nil
        case .update, .delete:
            break
        }

        // Apply subtask updates cleanly while preserving existing completion states
        for removeTarget in removedSubtaskTitles {
            let needle = removeTarget.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !needle.isEmpty else { continue }
            next.subtasks.removeAll { sub in
                let cur = sub.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return cur == needle || cur.contains(needle)
            }
        }
        for completeTarget in completedSubtaskTitles {
            let needle = completeTarget.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !needle.isEmpty else { continue }
            for idx in next.subtasks.indices {
                let cur = next.subtasks[idx].title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if cur == needle || cur.contains(needle) {
                    next.subtasks[idx].isCompleted = true
                }
            }
        }
        for addTitle in addedSubtasks {
            let clean = addTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            if !next.subtasks.contains(where: { $0.title.caseInsensitiveCompare(clean) == .orderedSame }) {
                next.subtasks.append(Subtask(title: clean))
            }
        }

        return next
    }

    public func changeSummaryLines(courses: [Course]) -> [String] {
        if action == .delete {
            return ["删除已有作业（开始：\(UrgencyCalculator.timeDisplayText(originalItem.startDate)) · 截止：\(UrgencyCalculator.timeDisplayText(originalItem.dueDate))）"]
        }
        var lines: [String] = []
        if action == .complete && !originalItem.isCompleted {
            lines.append("状态：未完成 → 已完成")
        } else if action == .reopen && originalItem.isCompleted {
            lines.append("状态：已完成 → 未完成待办")
        }
        if updatedTitle.trimmingCharacters(in: .whitespacesAndNewlines) != originalItem.title {
            lines.append("标题：「\(originalItem.title)」→「\(updatedTitle)」")
        }
        let origCourseName = courses.first { $0.id == originalItem.courseId }?.name ?? "未指定"
        let newCourseName: String = {
            switch updatedCourseResolution {
            case let .matchedExact(_, name), let .fuzzySuggested(_, name, _): return name
            case let .createNew(name, _): return "新建「\(name)」"
            case .unassigned: return "未指定"
            }
        }()
        if updatedCourseResolution.existingCourseId != originalItem.courseId || {
            if case .createNew = updatedCourseResolution { return true }
            return false
        }() {
            lines.append("科目：\(origCourseName) → \(newCourseName)")
        }
        let startChanged: Bool = {
            switch (originalItem.startDate, updatedStartDate) {
            case (nil, nil): return false
            case let (a?, b?): return abs(a.timeIntervalSince(b)) >= 60
            default: return true
            }
        }()
        if startChanged {
            lines.append("开始时间：\(UrgencyCalculator.timeDisplayText(originalItem.startDate)) → \(UrgencyCalculator.timeDisplayText(updatedStartDate))")
        }
        let dueChanged: Bool = {
            switch (originalItem.dueDate, updatedDueDate) {
            case (nil, nil): return false
            case let (a?, b?): return abs(a.timeIntervalSince(b)) >= 60
            default: return true
            }
        }()
        if dueChanged {
            lines.append("截止时间：\(UrgencyCalculator.timeDisplayText(originalItem.dueDate)) → \(UrgencyCalculator.timeDisplayText(updatedDueDate))")
        }
        let cleanNewLocation = updatedLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanOldLocation = originalItem.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanNewLocation != cleanOldLocation {
            let oldText = cleanOldLocation.isEmpty ? "未填" : cleanOldLocation
            let newText = cleanNewLocation.isEmpty ? "清空" : cleanNewLocation
            lines.append("地点：\(oldText) → \(newText)")
        }
        if updatedPriority != originalItem.priority {
            lines.append("优先级：\(originalItem.priority.label) → \(updatedPriority.label)")
        }
        if updatedNotes.trimmingCharacters(in: .whitespacesAndNewlines) != originalItem.notes.trimmingCharacters(in: .whitespacesAndNewlines) {
            lines.append(updatedNotes.isEmpty ? "清空备注" : "备注更新为：\(updatedNotes)")
        }
        if updatedCustomReminderMinutes != originalItem.customReminderMinutes {
            lines.append("提醒：\(Self.describeReminders(originalItem.customReminderMinutes)) → \(Self.describeReminders(updatedCustomReminderMinutes))")
        }
        if !addedSubtasks.isEmpty {
            lines.append("新增子任务：\(addedSubtasks.joined(separator: "、"))")
        }
        if !completedSubtaskTitles.isEmpty {
            lines.append("完成子任务：\(completedSubtaskTitles.joined(separator: "、"))")
        }
        if !removedSubtaskTitles.isEmpty {
            lines.append("移除子任务：\(removedSubtaskTitles.joined(separator: "、"))")
        }
        return lines
    }

    private static func describeReminders(_ minutes: [Int]?) -> String {
        guard let minutes else { return "全局默认" }
        if minutes.isEmpty { return "已静音" }
        return "提前 " + minutes.sorted(by: >).map { UrgencyCalculator.leadTimeLabel(minutes: $0) }.joined(separator: "/")
    }
}

public enum AIScheduleAction: String, Codable, CaseIterable, Sendable {
    case update
    case delete

    public var label: String {
        switch self {
        case .update: return "修改课程"
        case .delete: return "删除课程"
        }
    }
}

public struct AIScheduleUpdateDraft: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var isSelected: Bool
    public let originalEntry: ScheduleEntry
    public var action: AIScheduleAction
    public var updatedCourseName: String
    public var updatedWeekday: Weekday
    public var updatedStartPeriod: Int
    public var updatedEndPeriod: Int
    public var updatedLocation: String
    public var updatedTeacher: String
    public var updatedStartWeek: Int
    public var updatedEndWeek: Int
    public var updatedWeekParity: WeekParity
    public var updatedNotes: String
    public var reason: String
    public var warnings: [AIPlanWarning]

    public init(
        id: UUID = UUID(),
        isSelected: Bool = true,
        originalEntry: ScheduleEntry,
        action: AIScheduleAction,
        updatedCourseName: String? = nil,
        updatedWeekday: Weekday? = nil,
        updatedStartPeriod: Int? = nil,
        updatedEndPeriod: Int? = nil,
        updatedLocation: String? = nil,
        updatedTeacher: String? = nil,
        updatedStartWeek: Int? = nil,
        updatedEndWeek: Int? = nil,
        updatedWeekParity: WeekParity? = nil,
        updatedNotes: String? = nil,
        reason: String = "",
        warnings: [AIPlanWarning] = []
    ) {
        self.id = id
        self.isSelected = isSelected
        self.originalEntry = originalEntry
        self.action = action
        self.updatedCourseName = updatedCourseName ?? originalEntry.courseName
        self.updatedWeekday = updatedWeekday ?? originalEntry.weekday
        let sP = max(1, min(12, updatedStartPeriod ?? originalEntry.startPeriod))
        let eP = max(sP, min(12, updatedEndPeriod ?? originalEntry.endPeriod))
        self.updatedStartPeriod = sP
        self.updatedEndPeriod = eP
        self.updatedLocation = updatedLocation ?? originalEntry.location
        self.updatedTeacher = updatedTeacher ?? originalEntry.teacher
        let sW = max(1, updatedStartWeek ?? originalEntry.startWeek)
        let eW = max(sW, updatedEndWeek ?? originalEntry.endWeek)
        self.updatedStartWeek = sW
        self.updatedEndWeek = eW
        self.updatedWeekParity = updatedWeekParity ?? originalEntry.weekParity
        self.updatedNotes = updatedNotes ?? originalEntry.notes
        self.reason = reason
        self.warnings = warnings
    }

    public var startBigPeriod: Int {
        max(1, min(6, (updatedStartPeriod + 1) / 2))
    }

    public var endBigPeriod: Int {
        max(startBigPeriod, min(6, (updatedEndPeriod + 1) / 2))
    }

    public var updatedWeekRangeText: String {
        let base = updatedStartWeek == updatedEndWeek ? "第\(updatedStartWeek)周" : "\(updatedStartWeek)–\(updatedEndWeek)周"
        return updatedWeekParity == .all ? base : "\(base)(\(updatedWeekParity.shortTag))"
    }

    public func toUpdatedEntry() -> ScheduleEntry {
        var next = originalEntry
        let cleanName = updatedCourseName.trimmingCharacters(in: .whitespacesAndNewlines)
        next.courseName = cleanName.isEmpty ? originalEntry.courseName : cleanName
        next.weekday = updatedWeekday
        next.startPeriod = updatedStartPeriod
        next.endPeriod = max(updatedStartPeriod, updatedEndPeriod)
        next.location = updatedLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        next.teacher = updatedTeacher.trimmingCharacters(in: .whitespacesAndNewlines)
        next.startWeek = max(1, updatedStartWeek)
        next.endWeek = max(next.startWeek, updatedEndWeek)
        next.weekParity = updatedWeekParity
        next.notes = updatedNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        return next
    }

    public func changeSummaryLines() -> [String] {
        if action == .delete {
            return ["删除课程：\(originalEntry.weekday.shortLabel) · \(originalEntry.periodLabel(mode: .big)) · \(originalEntry.weekRangeText)"]
        }
        var lines: [String] = []
        if updatedCourseName.trimmingCharacters(in: .whitespacesAndNewlines) != originalEntry.courseName {
            lines.append("课名：「\(originalEntry.courseName)」→「\(updatedCourseName)」")
        }
        if updatedWeekday != originalEntry.weekday || updatedStartPeriod != originalEntry.startPeriod || updatedEndPeriod != originalEntry.endPeriod {
            let next = toUpdatedEntry()
            lines.append("时间：\(originalEntry.weekday.shortLabel) \(originalEntry.periodLabel(mode: .big)) → \(next.weekday.shortLabel) \(next.periodLabel(mode: .big))")
        }
        if updatedLocation.trimmingCharacters(in: .whitespacesAndNewlines) != originalEntry.location {
            let oldLoc = originalEntry.location.isEmpty ? "未填" : originalEntry.location
            let newLoc = updatedLocation.isEmpty ? "清空" : updatedLocation
            lines.append("教室：\(oldLoc) → \(newLoc)")
        }
        if updatedTeacher.trimmingCharacters(in: .whitespacesAndNewlines) != originalEntry.teacher {
            let oldT = originalEntry.teacher.isEmpty ? "未填" : originalEntry.teacher
            let newT = updatedTeacher.isEmpty ? "清空" : updatedTeacher
            lines.append("教师：\(oldT) → \(newT)")
        }
        if updatedStartWeek != originalEntry.startWeek || updatedEndWeek != originalEntry.endWeek || updatedWeekParity != originalEntry.weekParity {
            lines.append("周次：\(originalEntry.weekRangeText) → \(updatedWeekRangeText)")
        }
        if updatedNotes.trimmingCharacters(in: .whitespacesAndNewlines) != originalEntry.notes {
            lines.append(updatedNotes.isEmpty ? "清空备注" : "备注：\(updatedNotes)")
        }
        return lines
    }
}

public struct AIPlanDraft: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var originalInput: String
    public var homework: [AIHomeworkDraft]
    public var schedule: [AIScheduleDraft]
    public var homeworkUpdates: [AIHomeworkUpdateDraft]
    public var scheduleUpdates: [AIScheduleUpdateDraft]
    public var clarifications: [String]
    public var droppedNotes: [String]

    public init(
        id: UUID = UUID(),
        originalInput: String,
        homework: [AIHomeworkDraft] = [],
        schedule: [AIScheduleDraft] = [],
        homeworkUpdates: [AIHomeworkUpdateDraft] = [],
        scheduleUpdates: [AIScheduleUpdateDraft] = [],
        clarifications: [String] = [],
        droppedNotes: [String] = []
    ) {
        self.id = id
        self.originalInput = originalInput
        self.homework = homework
        self.schedule = schedule
        self.homeworkUpdates = homeworkUpdates
        self.scheduleUpdates = scheduleUpdates
        self.clarifications = clarifications
        self.droppedNotes = droppedNotes
    }

    public var totalItemCount: Int {
        homework.count + schedule.count + homeworkUpdates.count + scheduleUpdates.count
    }

    public var selectedCount: Int {
        homework.filter(\.isSelected).count
            + schedule.filter(\.isSelected).count
            + homeworkUpdates.filter(\.isSelected).count
            + scheduleUpdates.filter(\.isSelected).count
    }

    public var hasAnyWarning: Bool {
        !droppedNotes.isEmpty
            || homework.contains { !$0.warnings.isEmpty }
            || schedule.contains { !$0.warnings.isEmpty }
            || homeworkUpdates.contains { !$0.warnings.isEmpty }
            || scheduleUpdates.contains { !$0.warnings.isEmpty }
    }

    public var warningCount: Int {
        droppedNotes.count
            + homework.reduce(0) { $0 + $1.warnings.count }
            + schedule.reduce(0) { $0 + $1.warnings.count }
            + homeworkUpdates.reduce(0) { $0 + $1.warnings.count }
            + scheduleUpdates.reduce(0) { $0 + $1.warnings.count }
    }
}

public struct AIPlanApplyReceipt: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let originalInput: String
    public let addedHomeworkIds: [UUID]
    public let addedScheduleIds: [UUID]
    public let addedCourseIds: [UUID]
    public let previousHomeworkSnapshots: [HomeworkItem]
    public let previousScheduleSnapshots: [ScheduleEntry]
    public let homeworkTitles: [String]
    public let scheduleNames: [String]
    public let updatedHomeworkTitles: [String]
    public let deletedHomeworkTitles: [String]
    public let updatedScheduleNames: [String]
    public let deletedScheduleNames: [String]

    public init(
        id: UUID = UUID(),
        originalInput: String,
        addedHomeworkIds: [UUID] = [],
        addedScheduleIds: [UUID] = [],
        addedCourseIds: [UUID] = [],
        previousHomeworkSnapshots: [HomeworkItem] = [],
        previousScheduleSnapshots: [ScheduleEntry] = [],
        homeworkTitles: [String] = [],
        scheduleNames: [String] = [],
        updatedHomeworkTitles: [String] = [],
        deletedHomeworkTitles: [String] = [],
        updatedScheduleNames: [String] = [],
        deletedScheduleNames: [String] = []
    ) {
        self.id = id
        self.originalInput = originalInput
        self.addedHomeworkIds = addedHomeworkIds
        self.addedScheduleIds = addedScheduleIds
        self.addedCourseIds = addedCourseIds
        self.previousHomeworkSnapshots = previousHomeworkSnapshots
        self.previousScheduleSnapshots = previousScheduleSnapshots
        self.homeworkTitles = homeworkTitles
        self.scheduleNames = scheduleNames
        self.updatedHomeworkTitles = updatedHomeworkTitles
        self.deletedHomeworkTitles = deletedHomeworkTitles
        self.updatedScheduleNames = updatedScheduleNames
        self.deletedScheduleNames = deletedScheduleNames
    }

    public var hasScheduleChanges: Bool {
        !scheduleNames.isEmpty || !updatedScheduleNames.isEmpty || !deletedScheduleNames.isEmpty
    }

    public var summaryText: String {
        var parts: [String] = []
        if !homeworkTitles.isEmpty {
            parts.append("新增 \(homeworkTitles.count) 项作业")
        }
        if !scheduleNames.isEmpty {
            parts.append("新增 \(scheduleNames.count) 门课程")
        }
        if !updatedHomeworkTitles.isEmpty {
            parts.append("更新 \(updatedHomeworkTitles.count) 项作业")
        }
        if !deletedHomeworkTitles.isEmpty {
            parts.append("删除 \(deletedHomeworkTitles.count) 项作业")
        }
        if !updatedScheduleNames.isEmpty {
            parts.append("更新 \(updatedScheduleNames.count) 门课程")
        }
        if !deletedScheduleNames.isEmpty {
            parts.append("删除 \(deletedScheduleNames.count) 门课程")
        }
        return parts.isEmpty ? "没有执行变更" : "已完成：" + parts.joined(separator: "、")
    }
}
