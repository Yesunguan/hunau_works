import Foundation
import Observation

@MainActor
@Observable
public final class HomeworkStore {
    public var courses: [Course]
    public var items: [HomeworkItem]
    public var settings: AppSettings
    public var scheduleEntries: [ScheduleEntry]
    public var scheduleSettings: ScheduleSettings

    // UI transient filter/selection state
    public var selectedCourseId: UUID? = nil
    public var searchText: String = ""
    public var showCompletedArchive: Bool = false
    public var selectedItemId: UUID? = nil
    public var statusBannerMessage: String? = nil
    public var isScheduleDrawerOpen: Bool = false
    public var quickCaptureToken: Int = 0
    public var quickCapturePrefillCourseId: UUID? = nil
    public var quickCapturePrefillTitle: String = ""
    public var hasConfiguredAIKey: Bool = false

    public var shouldShowAIInputBar: Bool {
        hasConfiguredAIKey && settings.aiAssistant.enabled
    }

    public let persistence: PersistenceService
    public var onDataChanged: (@MainActor () -> Void)?
    public var onSettingsChanged: (@MainActor () -> Void)?

    public init(persistence: PersistenceService = PersistenceService(), now: Date = Date()) {
        self.persistence = persistence
        let db = persistence.loadOrCreateDefault(now: now)
        self.courses = db.courses
        self.items = db.items
        self.settings = db.settings
        self.scheduleEntries = db.scheduleEntries
        self.scheduleSettings = db.scheduleSettings
        self.selectedItemId = db.items.first(where: { !$0.isCompleted })?.id
    }

    // MARK: - Queries

    public var incompleteCount: Int {
        items.filter { !$0.isCompleted }.count
    }

    public var completedCount: Int {
        items.filter(\.isCompleted).count
    }

    public var hasSampleItems: Bool {
        items.contains(where: \.isSample)
    }

    public func overdueCount(now: Date = Date()) -> Int {
        items.filter { !$0.isCompleted && UrgencyCalculator.urgency(for: $0, now: now) == .overdue }.count
    }

    public func dueSoon24hCount(now: Date = Date()) -> Int {
        items.filter {
            !$0.isCompleted && UrgencyCalculator.urgency(for: $0, now: now) == .critical24h
        }.count
    }

    public func course(for id: UUID?) -> Course? {
        guard let id else { return nil }
        return courses.first { $0.id == id }
    }

    public func item(for id: UUID?) -> HomeworkItem? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    public func filteredActiveItems(now: Date = Date()) -> [HomeworkItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = items.filter { item in
            guard !item.isCompleted else { return false }
            if let selectedCourseId, item.courseId != selectedCourseId {
                return false
            }
            if !query.isEmpty {
                let courseName = course(for: item.courseId)?.name.lowercased() ?? ""
                let matchTitle = item.title.lowercased().contains(query)
                let matchNotes = item.notes.lowercased().contains(query)
                let matchCourse = courseName.contains(query)
                if !(matchTitle || matchNotes || matchCourse) {
                    return false
                }
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            let lhsTarget = lhs.effectiveTargetDate ?? .distantFuture
            let rhsTarget = rhs.effectiveTargetDate ?? .distantFuture
            switch settings.sortOrder {
            case .dueDate:
                if lhsTarget != rhsTarget {
                    return lhsTarget < rhsTarget
                }
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                return lhs.createdAt < rhs.createdAt
            case .priority:
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                if lhsTarget != rhsTarget {
                    return lhsTarget < rhsTarget
                }
                return lhs.createdAt < rhs.createdAt
            }
        }
    }

    public func groupedActiveItems(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [(bucket: HomeworkBucket, items: [HomeworkItem])] {
        let active = filteredActiveItems(now: now)
        var groups: [HomeworkBucket: [HomeworkItem]] = [:]
        for item in active {
            let bucket = UrgencyCalculator.bucket(for: item, now: now, calendar: calendar)
            groups[bucket, default: []].append(item)
        }
        return HomeworkBucket.allCases.compactMap { bucket in
            guard let list = groups[bucket], !list.isEmpty else { return nil }
            return (bucket: bucket, items: list)
        }
    }

    public var filteredCompletedItems: [HomeworkItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items
            .filter { item in
                guard item.isCompleted else { return false }
                if let selectedCourseId, item.courseId != selectedCourseId {
                    return false
                }
                if !query.isEmpty {
                    let courseName = course(for: item.courseId)?.name.lowercased() ?? ""
                    return item.title.lowercased().contains(query)
                        || item.notes.lowercased().contains(query)
                        || courseName.contains(query)
                }
                return true
            }
            .sorted { ($0.completedAt ?? $0.effectiveTargetDate ?? $0.createdAt) > ($1.completedAt ?? $1.effectiveTargetDate ?? $1.createdAt) }
    }

    // MARK: - Homework Mutations

    @discardableResult
    public func addHomework(
        title: String,
        courseId: UUID? = nil,
        startDate: Date? = nil,
        dueDate: Date? = nil,
        location: String = "",
        priority: HomeworkPriority = .medium,
        notes: String = "",
        subtasks: [Subtask] = [],
        attachments: [HomeworkAttachment] = [],
        customReminderMinutes: [Int]? = nil,
        now: Date = Date()
    ) -> HomeworkItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let newItem = HomeworkItem(
            title: trimmed,
            courseId: courseId,
            startDate: startDate,
            dueDate: dueDate,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            priority: priority,
            notes: notes,
            subtasks: subtasks,
            attachments: attachments,
            isCompleted: false,
            completedAt: nil,
            createdAt: now,
            customReminderMinutes: customReminderMinutes,
            isSample: false
        )
        items.append(newItem)
        selectedItemId = newItem.id
        persistAndNotify()
        return newItem
    }

    public func updateHomework(_ updated: HomeworkItem) {
        guard let idx = items.firstIndex(where: { $0.id == updated.id }) else { return }
        var sanitized = updated
        sanitized.isSample = false
        items[idx] = sanitized
        persistAndNotify()
    }

    public func deleteHomework(id: UUID) {
        items.removeAll { $0.id == id }
        if selectedItemId == id {
            selectedItemId = filteredActiveItems().first?.id
        }
        persistAndNotify()
    }

    public func toggleCompletion(id: UUID, now: Date = Date()) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isCompleted.toggle()
        items[idx].completedAt = items[idx].isCompleted ? now : nil
        persistAndNotify()
    }

    public func postponeHomework(id: UUID, byDays days: Int = 1, calendar: Calendar = .current) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        if let due = items[idx].dueDate,
           let newDue = calendar.date(byAdding: .day, value: days, to: due) {
            items[idx].dueDate = newDue
            if let start = items[idx].startDate,
               let newStart = calendar.date(byAdding: .day, value: days, to: start) {
                items[idx].startDate = newStart
            }
            persistAndNotify()
        } else if let start = items[idx].startDate,
                  let newStart = calendar.date(byAdding: .day, value: days, to: start) {
            items[idx].startDate = newStart
            persistAndNotify()
        }
    }

    public func toggleSubtask(homeworkId: UUID, subtaskId: UUID) {
        guard let itemIdx = items.firstIndex(where: { $0.id == homeworkId }),
              let subIdx = items[itemIdx].subtasks.firstIndex(where: { $0.id == subtaskId })
        else { return }
        items[itemIdx].subtasks[subIdx].isCompleted.toggle()
        persistAndNotify()
    }

    public func addSubtask(homeworkId: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let itemIdx = items.firstIndex(where: { $0.id == homeworkId })
        else { return }
        items[itemIdx].subtasks.append(Subtask(title: trimmed))
        items[itemIdx].isSample = false
        persistAndNotify()
    }

    public func deleteSubtask(homeworkId: UUID, subtaskId: UUID) {
        guard let itemIdx = items.firstIndex(where: { $0.id == homeworkId }) else { return }
        items[itemIdx].subtasks.removeAll { $0.id == subtaskId }
        persistAndNotify()
    }

    public func addAttachment(homeworkId: UUID, attachment: HomeworkAttachment) {
        guard let itemIdx = items.firstIndex(where: { $0.id == homeworkId }) else { return }
        items[itemIdx].attachments.append(attachment)
        items[itemIdx].isSample = false
        persistAndNotify()
    }

    public func deleteAttachment(homeworkId: UUID, attachmentId: UUID) {
        guard let itemIdx = items.firstIndex(where: { $0.id == homeworkId }) else { return }
        items[itemIdx].attachments.removeAll { $0.id == attachmentId }
        persistAndNotify()
    }

    public func clearSampleItems() {
        items.removeAll(where: \.isSample)
        if let selectedItemId, !items.contains(where: { $0.id == selectedItemId }) {
            self.selectedItemId = filteredActiveItems().first?.id
        }
        persistAndNotify()
    }

    public func clearCompletedItems() {
        items.removeAll(where: \.isCompleted)
        if let selectedItemId, !items.contains(where: { $0.id == selectedItemId }) {
            self.selectedItemId = filteredActiveItems().first?.id
        }
        persistAndNotify()
    }

    // MARK: - Course Mutations

    @discardableResult
    public func addCourse(name: String, colorHex: String, iconName: String = "book.closed.fill") -> Course? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let course = Course(name: trimmed, colorHex: colorHex, iconName: iconName)
        courses.append(course)
        persistAndNotify()
        return course
    }

    public func updateCourse(_ updated: Course) {
        guard let idx = courses.firstIndex(where: { $0.id == updated.id }) else { return }
        courses[idx] = updated
        persistAndNotify()
    }

    public func deleteCourse(id: UUID) {
        courses.removeAll { $0.id == id }
        for idx in items.indices where items[idx].courseId == id {
            items[idx].courseId = nil
        }
        for idx in scheduleEntries.indices where scheduleEntries[idx].courseId == id {
            scheduleEntries[idx].courseId = nil
        }
        if selectedCourseId == id {
            selectedCourseId = nil
        }
        persistAndNotify()
    }

    // MARK: - Schedule Mutations

    public func scheduleEntry(for id: UUID?) -> ScheduleEntry? {
        guard let id else { return nil }
        return scheduleEntries.first { $0.id == id }
    }

    public func addScheduleEntry(_ entry: ScheduleEntry) {
        let trimmed = entry.courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var sanitized = entry
        sanitized.courseName = trimmed
        scheduleEntries.append(sanitized)
        persistAndNotify()
    }

    public func updateScheduleEntry(_ updated: ScheduleEntry) {
        guard let idx = scheduleEntries.firstIndex(where: { $0.id == updated.id }) else { return }
        var sanitized = updated
        sanitized.courseName = updated.courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitized.courseName.isEmpty else { return }
        scheduleEntries[idx] = sanitized
        persistAndNotify()
    }

    public func deleteScheduleEntry(id: UUID) {
        scheduleEntries.removeAll { $0.id == id }
        persistAndNotify()
    }

    public func importScheduleEntries(_ entries: [ScheduleEntry], replaceExisting: Bool) {
        if replaceExisting {
            scheduleEntries = entries
        } else {
            scheduleEntries.append(contentsOf: entries)
        }
        persistAndNotify()
    }

    public func clearScheduleEntries() {
        scheduleEntries.removeAll()
        persistAndNotify()
    }

    public func updateScheduleSettings(_ mutate: (inout ScheduleSettings) -> Void) {
        mutate(&scheduleSettings)
        persistAndNotify()
    }

    /// Finds an existing linked or matching `Course` tag for a timetable entry, or creates one automatically.
    @discardableResult
    public func ensureCourseForScheduleEntry(_ entry: ScheduleEntry) -> Course {
        if let linked = course(for: entry.courseId) {
            return linked
        }
        let targetName = entry.courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = courses.first(where: {
            $0.name.caseInsensitiveCompare(targetName) == .orderedSame
        }) {
            if let idx = scheduleEntries.firstIndex(where: { $0.id == entry.id }) {
                scheduleEntries[idx].courseId = existing.id
                persistAndNotify()
            }
            return existing
        }
        let created = Course(name: targetName, colorHex: entry.colorHex, iconName: "book.closed.fill")
        courses.append(created)
        if let idx = scheduleEntries.firstIndex(where: { $0.id == entry.id }) {
            scheduleEntries[idx].courseId = created.id
        }
        persistAndNotify()
        return created
    }

    // MARK: - AI Plan Batch Apply & Undo

    @discardableResult
    public func applyAIPlanDraft(_ draft: AIPlanDraft, now: Date = Date()) -> AIPlanApplyReceipt {
        var addedHomeworkIds: [UUID] = []
        var addedScheduleIds: [UUID] = []
        var addedCourseIds: [UUID] = []
        var previousHomeworkSnapshots: [HomeworkItem] = []
        var previousScheduleSnapshots: [ScheduleEntry] = []
        var homeworkTitles: [String] = []
        var scheduleNames: [String] = []
        var updatedHomeworkTitles: [String] = []
        var deletedHomeworkTitles: [String] = []
        var updatedScheduleNames: [String] = []
        var deletedScheduleNames: [String] = []

        func resolveOrCreateCourse(_ resolution: AICourseResolution) -> UUID? {
            switch resolution {
            case let .matchedExact(id, _), let .fuzzySuggested(id, _, _):
                return course(for: id) != nil ? id : nil
            case let .createNew(name, colorHex):
                let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanName.isEmpty else { return nil }
                if let existing = courses.first(where: { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame }) {
                    return existing.id
                }
                let newCourse = Course(name: cleanName, colorHex: colorHex, iconName: "book.closed.fill")
                courses.append(newCourse)
                addedCourseIds.append(newCourse.id)
                return newCourse.id
            case .unassigned:
                return nil
            }
        }

        // 1. Add new homework items
        for hw in draft.homework where hw.isSelected {
            let trimmedTitle = hw.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedTitle.isEmpty else { continue }

            let resolvedCourseId = resolveOrCreateCourse(hw.courseResolution)
            let subtasks = hw.subtasks
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { Subtask(title: $0) }

            let item = HomeworkItem(
                title: trimmedTitle,
                courseId: resolvedCourseId,
                startDate: hw.startDate,
                dueDate: hw.dueDate,
                location: hw.location.trimmingCharacters(in: .whitespacesAndNewlines),
                priority: hw.priority,
                notes: hw.notes.trimmingCharacters(in: .whitespacesAndNewlines),
                subtasks: subtasks,
                isCompleted: false,
                createdAt: now,
                customReminderMinutes: hw.customReminderMinutes,
                isSample: false
            )
            items.append(item)
            addedHomeworkIds.append(item.id)
            homeworkTitles.append(item.title)
            selectedItemId = item.id
        }

        if !addedHomeworkIds.isEmpty {
            showCompletedArchive = false
        }

        // 2. Add new schedule entries
        for sc in draft.schedule where sc.isSelected {
            let cleanName = sc.courseName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { continue }

            let linkedId = sc.linkedCourseId
                ?? courses.first(where: { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame })?.id

            var entry = sc.toScheduleEntry()
            entry.courseName = cleanName
            entry.courseId = linkedId
            scheduleEntries.append(entry)
            addedScheduleIds.append(entry.id)
            scheduleNames.append(entry.courseName)
        }

        // 3. Apply updates / completions / deletions to existing homework
        for hwUpdate in draft.homeworkUpdates where hwUpdate.isSelected {
            guard let idx = items.firstIndex(where: { $0.id == hwUpdate.originalItem.id }) else { continue }
            let snapshot = items[idx]
            previousHomeworkSnapshots.append(snapshot)

            switch hwUpdate.action {
            case .delete:
                items.remove(at: idx)
                deletedHomeworkTitles.append(snapshot.title)
                if selectedItemId == snapshot.id {
                    selectedItemId = filteredActiveItems(now: now).first?.id
                }
            case .update, .complete, .reopen:
                let resolvedCourseId = resolveOrCreateCourse(hwUpdate.updatedCourseResolution)
                let updated = hwUpdate.resultingItem(resolvedCourseId: resolvedCourseId, now: now)
                items[idx] = updated
                updatedHomeworkTitles.append(updated.title)
                if hwUpdate.action == .reopen {
                    showCompletedArchive = false
                }
                if !updated.isCompleted {
                    selectedItemId = updated.id
                }
            }
        }

        // 4. Apply updates / deletions to existing schedule entries
        for scUpdate in draft.scheduleUpdates where scUpdate.isSelected {
            guard let idx = scheduleEntries.firstIndex(where: { $0.id == scUpdate.originalEntry.id }) else { continue }
            let snapshot = scheduleEntries[idx]
            previousScheduleSnapshots.append(snapshot)

            switch scUpdate.action {
            case .delete:
                scheduleEntries.remove(at: idx)
                deletedScheduleNames.append(snapshot.courseName)
            case .update:
                var updated = scUpdate.toUpdatedEntry()
                updated.courseId = courses.first(where: { $0.name.caseInsensitiveCompare(updated.courseName) == .orderedSame })?.id
                    ?? snapshot.courseId
                scheduleEntries[idx] = updated
                updatedScheduleNames.append(updated.courseName)
            }
        }

        let didMutate = !addedHomeworkIds.isEmpty
            || !addedScheduleIds.isEmpty
            || !addedCourseIds.isEmpty
            || !previousHomeworkSnapshots.isEmpty
            || !previousScheduleSnapshots.isEmpty

        if didMutate {
            persistAndNotify()
        }

        return AIPlanApplyReceipt(
            originalInput: draft.originalInput,
            addedHomeworkIds: addedHomeworkIds,
            addedScheduleIds: addedScheduleIds,
            addedCourseIds: addedCourseIds,
            previousHomeworkSnapshots: previousHomeworkSnapshots,
            previousScheduleSnapshots: previousScheduleSnapshots,
            homeworkTitles: homeworkTitles,
            scheduleNames: scheduleNames,
            updatedHomeworkTitles: updatedHomeworkTitles,
            deletedHomeworkTitles: deletedHomeworkTitles,
            updatedScheduleNames: updatedScheduleNames,
            deletedScheduleNames: deletedScheduleNames
        )
    }

    public func undoAIPlanApply(_ receipt: AIPlanApplyReceipt) {
        let hwSet = Set(receipt.addedHomeworkIds)
        let scSet = Set(receipt.addedScheduleIds)
        let courseSet = Set(receipt.addedCourseIds)

        items.removeAll { hwSet.contains($0.id) }
        scheduleEntries.removeAll { scSet.contains($0.id) }

        // Restore pre-edit / pre-delete snapshots identically
        for oldItem in receipt.previousHomeworkSnapshots {
            if let idx = items.firstIndex(where: { $0.id == oldItem.id }) {
                items[idx] = oldItem
            } else {
                items.append(oldItem)
            }
        }

        for oldEntry in receipt.previousScheduleSnapshots {
            if let idx = scheduleEntries.firstIndex(where: { $0.id == oldEntry.id }) {
                scheduleEntries[idx] = oldEntry
            } else {
                scheduleEntries.append(oldEntry)
            }
        }

        for courseId in courseSet {
            // Only remove newly created course if user hasn't manually attached other items to it
            let stillReferenced = items.contains { $0.courseId == courseId }
                || scheduleEntries.contains { $0.courseId == courseId }
            if !stillReferenced {
                courses.removeAll { $0.id == courseId }
                if selectedCourseId == courseId {
                    selectedCourseId = nil
                }
            }
        }

        if let selectedItemId, !items.contains(where: { $0.id == selectedItemId }) {
            self.selectedItemId = filteredActiveItems().first?.id
        }
        persistAndNotify()
    }

    // MARK: - Settings & Backup

    public func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        saveSilently()
        onSettingsChanged?()
        onDataChanged?()
    }

    public func makeDatabaseSnapshot() -> HomeworkDatabase {
        HomeworkDatabase(
            schemaVersion: HomeworkDatabase.currentSchemaVersion,
            courses: courses,
            items: items,
            settings: settings,
            scheduleEntries: scheduleEntries,
            scheduleSettings: scheduleSettings
        )
    }

    public func exportBackup(to url: URL) throws {
        try persistence.exportDatabase(makeDatabaseSnapshot(), to: url)
    }

    public func importBackup(from url: URL) throws {
        let imported = try persistence.importDatabase(from: url)
        self.courses = imported.courses.isEmpty ? Course.defaultCourses() : imported.courses
        self.items = imported.items
        self.settings = imported.settings
        self.scheduleEntries = imported.scheduleEntries
        self.scheduleSettings = imported.scheduleSettings
        self.selectedCourseId = nil
        self.selectedItemId = filteredActiveItems().first?.id
        saveSilently()
        onSettingsChanged?()
        onDataChanged?()
    }

    public func saveSilently() {
        do {
            try persistence.save(makeDatabaseSnapshot())
        } catch {
            statusBannerMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    private func persistAndNotify() {
        saveSilently()
        onDataChanged?()
    }
}
