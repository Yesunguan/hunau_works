import Foundation

public enum AIPlanValidationError: Error, LocalizedError, Equatable, Sendable {
    case invalidJSON

    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "模型返回的结果不是有效的 JSON 格式。"
        }
    }
}

public enum AIPlanValidator {
    /// Extracts the outermost JSON object from text (handles optional markdown code fences).
    public static func extractJSONString(from rawText: String) -> String {
        var text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            let lines = text.components(separatedBy: .newlines)
            var body = Array(lines.dropFirst())
            if let last = body.last, last.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                body.removeLast()
            }
            text = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let firstBrace = text.firstIndex(of: "{"),
           let lastBrace = text.lastIndex(of: "}") ,
           firstBrace <= lastBrace {
            return String(text[firstBrace...lastBrace])
        }
        return text
    }

    public static func decodeRawPlan(from rawText: String) throws -> AIRawPlanResponse {
        let jsonString = extractJSONString(from: rawText)
        guard let data = jsonString.data(using: .utf8) else {
            throw AIPlanValidationError.invalidJSON
        }
        do {
            return try JSONDecoder().decode(AIRawPlanResponse.self, from: data)
        } catch {
            throw AIPlanValidationError.invalidJSON
        }
    }

    public static func parseLocalDate(
        _ rawString: String,
        calendar: Calendar = .current
    ) -> Date? {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let formats = [
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        for fmt in formats {
            formatter.dateFormat = fmt
            if let parsed = formatter.date(from: trimmed) {
                return parsed
            }
        }

        // Handle date-only strings like "2026-12-09" -> default 23:59 local time
        formatter.dateFormat = "yyyy-MM-dd"
        if let dayDate = formatter.date(from: trimmed) {
            let start = calendar.startOfDay(for: dayDate)
            return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: start) ?? start
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: trimmed) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: trimmed)
    }

    public static func validate(
        rawJSON: String,
        originalInput: String,
        courses: [Course],
        existingItems: [HomeworkItem],
        existingSchedule: [ScheduleEntry],
        scheduleSettings: ScheduleSettings,
        referenceIndex: AIPlanReferenceIndex = .empty,
        notificationsMuted: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> AIPlanDraft {
        let decoded = try decodeRawPlan(from: rawJSON)
        return validate(
            response: decoded,
            originalInput: originalInput,
            courses: courses,
            existingItems: existingItems,
            existingSchedule: existingSchedule,
            scheduleSettings: scheduleSettings,
            referenceIndex: referenceIndex,
            notificationsMuted: notificationsMuted,
            now: now,
            calendar: calendar
        )
    }

    public static func validate(
        response: AIRawPlanResponse,
        originalInput: String,
        courses: [Course],
        existingItems: [HomeworkItem],
        existingSchedule: [ScheduleEntry],
        scheduleSettings: ScheduleSettings,
        referenceIndex: AIPlanReferenceIndex = .empty,
        notificationsMuted: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> AIPlanDraft {
        var droppedNotes: [String] = []
        var hwDrafts: [AIHomeworkDraft] = []
        var scheduleDrafts: [AIScheduleDraft] = []
        var hwUpdateDrafts: [AIHomeworkUpdateDraft] = []
        var scheduleUpdateDrafts: [AIScheduleUpdateDraft] = []
        var colorOffset = courses.count + existingSchedule.count
        var requestedActiveReminderNotification = false

        // Track IDs explicitly targeted by homeworkUpdates so we don't flag update-related entries unexpectedly
        let explicitlyUpdatedIds = Set(
            response.homeworkUpdates.compactMap { raw -> UUID? in
                resolveHomeworkTarget(
                    ref: raw.ref,
                    targetTitle: raw.targetTitle,
                    referenceIndex: referenceIndex,
                    existingItems: existingItems
                ).item?.id
            }
        )

        // 1. Validate homework items
        for (idx, raw) in response.homework.enumerated() {
            let title = (raw.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                droppedNotes.append("第 \(idx + 1) 条识别出的作业缺少标题，已跳过")
                continue
            }

            var startDate: Date? = nil
            if let startStr = raw.start, !startStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let parsedStart = parseLocalDate(startStr, calendar: calendar) else {
                    droppedNotes.append("作业「\(title)」的开始时间格式无法识别（\(startStr)），已跳过")
                    continue
                }
                startDate = parsedStart
            }

            var dueDate: Date? = nil
            if let dueStr = raw.due, !dueStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               dueStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "null" {
                guard let parsedDue = parseLocalDate(dueStr, calendar: calendar) else {
                    droppedNotes.append("作业「\(title)」的截止时间格式无法识别（\(dueStr)），已跳过")
                    continue
                }
                dueDate = parsedDue
            }

            var warnings: [AIPlanWarning] = []
            let resolution = resolveCourse(raw.course, existingCourses: courses, colorOffset: colorOffset)
            switch resolution {
            case let .fuzzySuggested(_, matchedName, aiName):
                warnings.append(
                    AIPlanWarning(
                        message: "「\(aiName)」已模糊匹配到已有科目「\(matchedName)」，请确认",
                        isBlockingByDefault: false
                    )
                )
            case let .createNew(name, _):
                colorOffset += 1
                warnings.append(
                    AIPlanWarning(
                        message: "将自动新建科目标签「\(name)」",
                        isBlockingByDefault: false
                    )
                )
            case .matchedExact, .unassigned:
                break
            }

            if let s = startDate, let d = dueDate, d < s {
                warnings.append(
                    AIPlanWarning(
                        message: "截止时间早于开始时间，请检查时间设置",
                        isBlockingByDefault: false
                    )
                )
            }

            if let target = dueDate ?? startDate, target < now {
                warnings.append(
                    AIPlanWarning(
                        message: "时间早于当前时间（已逾期），请确认日期",
                        isBlockingByDefault: false
                    )
                )
            }

            let parsedReminders = resolveCustomReminders(
                reminderMinutes: raw.reminderMinutes,
                muteReminder: raw.muteReminder,
                fallbackExisting: nil
            )
            if let parsedReminders, !parsedReminders.isEmpty {
                requestedActiveReminderNotification = true
            }

            // Smart duplicate / similar-existing-item check (prevents silent duplicates of manually-created items!)
            let normalizedTitle = normalizeComparisonText(title)
            var matchedSimilarItem: HomeworkItem? = nil

            let exactSameDayDup = existingItems.first { item in
                guard !item.isCompleted else { return false }
                guard normalizeComparisonText(item.title) == normalizedTitle else { return false }
                switch (item.effectiveTargetDate, dueDate ?? startDate) {
                case let (a?, b?):
                    return calendar.isDate(a, inSameDayAs: b)
                case (nil, nil):
                    return true
                default:
                    return false
                }
            }
            if let dup = exactSameDayDup {
                matchedSimilarItem = dup
                warnings.append(
                    AIPlanWarning(
                        message: "与已有待办「\(dup.title)」同一天且标题相同，疑似重复",
                        isBlockingByDefault: true
                    )
                )
            } else if let batchDup = hwDrafts.first(where: {
                guard normalizeComparisonText($0.title) == normalizedTitle else { return false }
                switch ($0.dueDate ?? $0.startDate, dueDate ?? startDate) {
                case let (a?, b?): return calendar.isDate(a, inSameDayAs: b)
                case (nil, nil): return true
                default: return false
                }
            }) {
                warnings.append(
                    AIPlanWarning(
                        message: "与本次解析的「\(batchDup.title)」重复",
                        isBlockingByDefault: true
                    )
                )
            } else if let similar = findSimilarExistingHomework(
                proposedTitle: title,
                existingItems: existingItems.filter { !explicitlyUpdatedIds.contains($0.id) }
            ) {
                matchedSimilarItem = similar
                warnings.append(
                    AIPlanWarning(
                        message: "与已有待办「\(similar.title)」高度相似（如要修改原记录，可点下方转为更新）",
                        isBlockingByDefault: false
                    )
                )
            }

            let priority = parsePriority(raw.priority)
            let cleanLocation = (raw.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanSubtasks = raw.subtasks
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let cleanNotes = (raw.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let defaultSelected = !warnings.contains(where: \.isBlockingByDefault)

            hwDrafts.append(
                AIHomeworkDraft(
                    isSelected: defaultSelected,
                    title: title,
                    courseResolution: resolution,
                    startDate: startDate,
                    dueDate: dueDate,
                    location: cleanLocation,
                    priority: priority,
                    subtasks: cleanSubtasks,
                    notes: cleanNotes,
                    customReminderMinutes: parsedReminders,
                    similarExistingItem: matchedSimilarItem,
                    warnings: warnings
                )
            )
        }

        // 2. Validate schedule entries
        for (idx, raw) in response.schedule.enumerated() {
            let courseName = (raw.course ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !courseName.isEmpty else {
                droppedNotes.append("第 \(idx + 1) 条识别出的课程缺少课程名称，已跳过")
                continue
            }
            guard let weekdayRaw = raw.weekday, let weekday = Weekday(rawValue: weekdayRaw) else {
                droppedNotes.append("课程「\(courseName)」缺少有效的星期（1–7），已跳过")
                continue
            }

            var warnings: [AIPlanWarning] = []
            let rawBigStart = raw.bigPeriodStart ?? 1
            let rawBigEnd = raw.bigPeriodEnd ?? rawBigStart
            if raw.bigPeriodStart == nil || rawBigStart < 1 || rawBigStart > 6 || rawBigEnd < 1 || rawBigEnd > 6 {
                warnings.append(
                    AIPlanWarning(
                        message: "大节节次已自动校准为 1–6 大节范围内，请确认",
                        isBlockingByDefault: false
                    )
                )
            }
            let clampedBigStart = max(1, min(6, rawBigStart))
            let clampedBigEnd = max(clampedBigStart, min(6, rawBigEnd))
            let startPeriod = (clampedBigStart - 1) * 2 + 1
            let endPeriod = clampedBigEnd * 2

            let maxWeeks = max(1, scheduleSettings.totalWeeks)
            let startWeek = max(1, min(maxWeeks, raw.startWeek ?? 1))
            let defaultEndWeek = min(16, maxWeeks)
            let endWeek = max(startWeek, min(maxWeeks, raw.endWeek ?? max(startWeek, defaultEndWeek)))
            let parity = parseParity(raw.parity)

            let location = (raw.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let teacher = (raw.teacher ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let notes = (raw.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            // Reuse color from matching Course or existing ScheduleEntry if available
            let matchedCourse = courses.first { $0.name.caseInsensitiveCompare(courseName) == .orderedSame }
            let matchedSchedule = existingSchedule.first { $0.courseName.caseInsensitiveCompare(courseName) == .orderedSame }
            let colorHex: String
            if let mc = matchedCourse {
                colorHex = mc.colorHex
            } else if let ms = matchedSchedule {
                colorHex = ms.colorHex
            } else {
                colorHex = Course.paletteHexes[colorOffset % Course.paletteHexes.count]
                colorOffset += 1
            }

            let candidateEntry = ScheduleEntry(
                courseName: courseName,
                location: location,
                teacher: teacher,
                weekday: weekday,
                startPeriod: startPeriod,
                endPeriod: endPeriod,
                startWeek: startWeek,
                endWeek: endWeek,
                weekParity: parity,
                colorHex: colorHex,
                courseId: matchedCourse?.id,
                notes: notes
            )

            // Exact duplicate check against existing schedule
            if existingSchedule.contains(where: { existing in
                existing.courseName.caseInsensitiveCompare(courseName) == .orderedSame
                    && existing.weekday == weekday
                    && existing.startPeriod == startPeriod
                    && existing.endPeriod == endPeriod
                    && existing.startWeek == startWeek
                    && existing.endWeek == endWeek
                    && existing.weekParity == parity
            }) {
                warnings.append(
                    AIPlanWarning(
                        message: "课表中已存在完全相同的「\(courseName)」安排",
                        isBlockingByDefault: true
                    )
                )
            } else if let conflict = findScheduleConflict(
                for: candidateEntry,
                against: existingSchedule,
                totalWeeks: maxWeeks
            ) {
                warnings.append(
                    AIPlanWarning(
                        message: "与已有课程「\(conflict.courseName)」（\(conflict.weekRangeText)）时间冲突",
                        isBlockingByDefault: true
                    )
                )
            } else {
                let priorBatchEntries = scheduleDrafts.map { $0.toScheduleEntry() }
                if let batchConflict = findScheduleConflict(
                    for: candidateEntry,
                    against: priorBatchEntries,
                    totalWeeks: maxWeeks
                ) {
                    warnings.append(
                        AIPlanWarning(
                            message: "与本次识别的「\(batchConflict.courseName)」时间冲突",
                            isBlockingByDefault: true
                        )
                    )
                }
            }

            let defaultSelected = !warnings.contains(where: \.isBlockingByDefault)
            scheduleDrafts.append(
                AIScheduleDraft(
                    isSelected: defaultSelected,
                    courseName: courseName,
                    weekday: weekday,
                    startPeriod: startPeriod,
                    endPeriod: endPeriod,
                    location: location,
                    teacher: teacher,
                    startWeek: startWeek,
                    endWeek: endWeek,
                    weekParity: parity,
                    colorHex: colorHex,
                    linkedCourseId: matchedCourse?.id,
                    notes: notes,
                    warnings: warnings
                )
            )
        }

        // 3. Validate existing homework updates / completions / deletions
        let isBulkMutationBatch = (response.homeworkUpdates.count + response.scheduleUpdates.count) > 2

        for (idx, raw) in response.homeworkUpdates.enumerated() {
            let (targetItem, usedAmbiguousFallback, candidateCount) = resolveHomeworkTarget(
                ref: raw.ref,
                targetTitle: raw.targetTitle,
                referenceIndex: referenceIndex,
                existingItems: existingItems
            )
            guard let original = targetItem else {
                let label = raw.targetTitle ?? raw.ref ?? "第 \(idx + 1) 项"
                droppedNotes.append("未能在现有作业中找到「\(label)」，已跳过修改")
                continue
            }

            // Avoid duplicate update targeting same item inside one response
            if hwUpdateDrafts.contains(where: { $0.originalItem.id == original.id }) {
                droppedNotes.append("同一作业「\(original.title)」存在多条冲突更新指令，仅保留首条")
                continue
            }

            let action = parseHomeworkAction(raw.action)
            var warnings: [AIPlanWarning] = []

            if usedAmbiguousFallback {
                let msg = candidateCount > 1
                    ? "存在 \(candidateCount) 条相似作业，请核对目标是否为「\(original.title)」"
                    : "未提供精确编号，按标题匹配到「\(original.title)」，请确认目标是否正确"
                warnings.append(AIPlanWarning(message: msg, isBlockingByDefault: candidateCount > 1))
            }

            if action == .delete {
                warnings.append(
                    AIPlanWarning(
                        message: "将删除已有作业「\(original.title)」，请确认（执行后仍支持撤销恢复）",
                        isBlockingByDefault: false
                    )
                )
            } else if isBulkMutationBatch {
                warnings.append(
                    AIPlanWarning(
                        message: "本次批量修改多个已有项目，请核对变更前后对比",
                        isBlockingByDefault: false
                    )
                )
            }

            let nextTitle: String
            if let rawTitle = raw.title?.trimmingCharacters(in: .whitespacesAndNewlines), !rawTitle.isEmpty {
                nextTitle = rawTitle
            } else {
                nextTitle = original.title
            }

            let nextCourseResolution: AICourseResolution
            if let rawCourse = raw.course {
                let trimmedCourse = rawCourse.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedCourse.isEmpty || trimmedCourse == "不指定" || trimmedCourse.lowercased() == "null" {
                    nextCourseResolution = .unassigned
                } else {
                    let res = resolveCourse(trimmedCourse, existingCourses: courses, colorOffset: colorOffset)
                    switch res {
                    case let .fuzzySuggested(_, matchedName, aiName):
                        warnings.append(
                            AIPlanWarning(
                                message: "科目「\(aiName)」已模糊匹配到「\(matchedName)」，请确认",
                                isBlockingByDefault: false
                            )
                        )
                    case let .createNew(name, _):
                        colorOffset += 1
                        warnings.append(
                            AIPlanWarning(
                                message: "将自动新建科目标签「\(name)」",
                                isBlockingByDefault: false
                            )
                        )
                    case .matchedExact, .unassigned:
                        break
                    }
                    nextCourseResolution = res
                }
            } else if let existingCourse = courses.first(where: { $0.id == original.courseId }) {
                nextCourseResolution = .matchedExact(courseId: existingCourse.id, courseName: existingCourse.name)
            } else {
                nextCourseResolution = .unassigned
            }

            var nextStartDate = original.startDate
            var didExplicitlyChangeStart = false
            if raw.clearStart == true {
                nextStartDate = nil
                didExplicitlyChangeStart = true
            } else if let startStr = raw.start,
                      !startStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      startStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "null" {
                if let parsedStart = parseLocalDate(startStr, calendar: calendar) {
                    nextStartDate = parsedStart
                    didExplicitlyChangeStart = true
                } else {
                    warnings.append(
                        AIPlanWarning(
                            message: "新开始时间格式（\(startStr)）无法识别，暂保留原开始时间",
                            isBlockingByDefault: false
                        )
                    )
                }
            } else if let postponeDays = raw.postponeDays, postponeDays != 0, let origStart = original.startDate {
                if let shifted = calendar.date(byAdding: .day, value: postponeDays, to: origStart) {
                    nextStartDate = shifted
                    didExplicitlyChangeStart = true
                }
            }

            var nextDueDate = original.dueDate
            var didExplicitlyChangeDue = false
            if raw.clearDue == true {
                nextDueDate = nil
                didExplicitlyChangeDue = true
            } else if let dueStr = raw.due,
                      !dueStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      dueStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "null" {
                if let parsedDue = parseLocalDate(dueStr, calendar: calendar) {
                    nextDueDate = parsedDue
                    didExplicitlyChangeDue = true
                } else {
                    warnings.append(
                        AIPlanWarning(
                            message: "新截止日期格式（\(dueStr)）无法识别，暂保留原截止时间",
                            isBlockingByDefault: false
                        )
                    )
                }
            } else if let postponeDays = raw.postponeDays, postponeDays != 0, let origDue = original.dueDate {
                if let shifted = calendar.date(byAdding: .day, value: postponeDays, to: origDue) {
                    nextDueDate = shifted
                    didExplicitlyChangeDue = true
                }
            }

            if let s = nextStartDate, let d = nextDueDate, d < s {
                warnings.append(
                    AIPlanWarning(
                        message: "调整后的截止时间早于开始时间，请确认",
                        isBlockingByDefault: false
                    )
                )
            }

            if action == .update,
               let newTarget = nextDueDate ?? nextStartDate,
               newTarget != original.effectiveTargetDate,
               newTarget < now {
                warnings.append(
                    AIPlanWarning(
                        message: "调整后的时间早于当前时间，请确认",
                        isBlockingByDefault: false
                    )
                )
            }

            let nextPriority = raw.priority.map { parsePriority($0) } ?? original.priority
            let nextLocation = raw.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? original.location
            let nextNotes = raw.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? original.notes

            let addSubtasks = raw.addSubtasks
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let completeSubtasks = raw.completeSubtasks
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let removeSubtasks = raw.removeSubtasks
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            let nextCustomReminders = resolveCustomReminders(
                reminderMinutes: raw.reminderMinutes,
                muteReminder: raw.muteReminder,
                fallbackExisting: original.customReminderMinutes
            )
            if (raw.reminderMinutes != nil && !(raw.reminderMinutes?.isEmpty ?? true)) || raw.muteReminder == false {
                requestedActiveReminderNotification = true
            }

            let defaultSelected = !warnings.contains(where: \.isBlockingByDefault)
            hwUpdateDrafts.append(
                AIHomeworkUpdateDraft(
                    isSelected: defaultSelected,
                    originalItem: original,
                    action: action,
                    updatedTitle: nextTitle,
                    updatedCourseResolution: nextCourseResolution,
                    updatedStartDate: nextStartDate,
                    didExplicitlySetStartDate: didExplicitlyChangeStart,
                    updatedDueDate: nextDueDate,
                    didExplicitlySetDueDate: didExplicitlyChangeDue,
                    updatedLocation: nextLocation,
                    updatedPriority: nextPriority,
                    updatedNotes: nextNotes,
                    addedSubtasks: addSubtasks,
                    completedSubtaskTitles: completeSubtasks,
                    removedSubtaskTitles: removeSubtasks,
                    updatedCustomReminderMinutes: nextCustomReminders,
                    reason: (raw.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    warnings: warnings
                )
            )
        }

        // 4. Validate existing schedule updates / deletions
        let deletedScheduleIds = Set(
            response.scheduleUpdates.compactMap { raw -> UUID? in
                guard parseScheduleAction(raw.action) == .delete else { return nil }
                return resolveScheduleTarget(
                    ref: raw.ref,
                    targetCourse: raw.targetCourse,
                    referenceIndex: referenceIndex,
                    existingSchedule: existingSchedule
                ).entry?.id
            }
        )

        for (idx, raw) in response.scheduleUpdates.enumerated() {
            let (targetEntry, usedAmbiguousFallback, candidateCount) = resolveScheduleTarget(
                ref: raw.ref,
                targetCourse: raw.targetCourse,
                referenceIndex: referenceIndex,
                existingSchedule: existingSchedule
            )
            guard let original = targetEntry else {
                let label = raw.targetCourse ?? raw.ref ?? "第 \(idx + 1) 门课"
                droppedNotes.append("未能在现有课表中找到「\(label)」，已跳过修改")
                continue
            }

            if scheduleUpdateDrafts.contains(where: { $0.originalEntry.id == original.id }) {
                droppedNotes.append("同一课程「\(original.courseName)」存在多条更新指令，仅保留首条")
                continue
            }

            let action = parseScheduleAction(raw.action)
            var warnings: [AIPlanWarning] = []

            if usedAmbiguousFallback {
                let msg = candidateCount > 1
                    ? "课表中有 \(candidateCount) 节同名课程，请确认是否修改「\(original.courseName)（\(original.weekday.shortLabel) \(original.periodLabel(mode: .big))）」"
                    : "未提供精确编号，按课名匹配到「\(original.courseName)」，请确认目标是否正确"
                warnings.append(AIPlanWarning(message: msg, isBlockingByDefault: candidateCount > 1))
            }

            if action == .delete {
                warnings.append(
                    AIPlanWarning(
                        message: "将删除已有课程「\(original.courseName)」，请确认（执行后仍支持撤销恢复）",
                        isBlockingByDefault: false
                    )
                )
            } else if isBulkMutationBatch {
                warnings.append(
                    AIPlanWarning(
                        message: "本次批量修改多个已有项目，请核对变更前后对比",
                        isBlockingByDefault: false
                    )
                )
            }

            let nextCourseName: String
            if let rawName = raw.course?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty {
                nextCourseName = rawName
            } else {
                nextCourseName = original.courseName
            }

            let nextWeekday: Weekday
            if let wdRaw = raw.weekday, let parsedWd = Weekday(rawValue: wdRaw) {
                nextWeekday = parsedWd
            } else {
                nextWeekday = original.weekday
            }

            let nextStartPeriod: Int
            let nextEndPeriod: Int
            if raw.bigPeriodStart != nil || raw.bigPeriodEnd != nil {
                let origBigStart = max(1, min(6, (original.startPeriod + 1) / 2))
                let rawBigS = raw.bigPeriodStart ?? origBigStart
                let rawBigE = raw.bigPeriodEnd ?? rawBigS
                if rawBigS < 1 || rawBigS > 6 || rawBigE < 1 || rawBigE > 6 {
                    warnings.append(
                        AIPlanWarning(
                            message: "大节节次已自动校准为 1–6 大节范围内，请确认",
                            isBlockingByDefault: false
                        )
                    )
                }
                let bS = max(1, min(6, rawBigS))
                let bE = max(bS, min(6, rawBigE))
                nextStartPeriod = (bS - 1) * 2 + 1
                nextEndPeriod = bE * 2
            } else {
                nextStartPeriod = original.startPeriod
                nextEndPeriod = original.endPeriod
            }

            let maxWeeks = max(1, scheduleSettings.totalWeeks)
            let nextStartWeek = max(1, min(maxWeeks, raw.startWeek ?? original.startWeek))
            let nextEndWeek = max(nextStartWeek, min(maxWeeks, raw.endWeek ?? original.endWeek))
            let nextParity = raw.parity.map { parseParity($0) } ?? original.weekParity
            let nextLocation = raw.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? original.location
            let nextTeacher = raw.teacher?.trimmingCharacters(in: .whitespacesAndNewlines) ?? original.teacher
            let nextNotes = raw.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? original.notes

            let draftItem = AIScheduleUpdateDraft(
                isSelected: true,
                originalEntry: original,
                action: action,
                updatedCourseName: nextCourseName,
                updatedWeekday: nextWeekday,
                updatedStartPeriod: nextStartPeriod,
                updatedEndPeriod: nextEndPeriod,
                updatedLocation: nextLocation,
                updatedTeacher: nextTeacher,
                updatedStartWeek: nextStartWeek,
                updatedEndWeek: nextEndWeek,
                updatedWeekParity: nextParity,
                updatedNotes: nextNotes,
                reason: (raw.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                warnings: warnings
            )

            if action == .update {
                let candidateEntry = draftItem.toUpdatedEntry()
                // Conflict check against other existing entries (excluding self and deleted entries in this batch)
                let otherExisting = existingSchedule.filter {
                    $0.id != original.id && !deletedScheduleIds.contains($0.id)
                }
                if let conflict = findScheduleConflict(
                    for: candidateEntry,
                    against: otherExisting,
                    totalWeeks: maxWeeks
                ) {
                    var updatedWarnings = draftItem.warnings
                    updatedWarnings.append(
                        AIPlanWarning(
                            message: "调整后与「\(conflict.courseName)」（\(conflict.weekRangeText)）时间冲突",
                            isBlockingByDefault: true
                        )
                    )
                    var flagged = draftItem
                    flagged.warnings = updatedWarnings
                    flagged.isSelected = false
                    scheduleUpdateDrafts.append(flagged)
                    continue
                }
            }

            var finalized = draftItem
            finalized.isSelected = !finalized.warnings.contains(where: \.isBlockingByDefault)
            scheduleUpdateDrafts.append(finalized)
        }

        // 5. Bidirectional Agenda <-> Course conflict checks across existing + newly proposed items
        annotateAgendaCourseConflicts(
            hwDrafts: &hwDrafts,
            hwUpdateDrafts: &hwUpdateDrafts,
            scheduleDrafts: &scheduleDrafts,
            scheduleUpdateDrafts: &scheduleUpdateDrafts,
            existingItems: existingItems,
            existingSchedule: existingSchedule,
            deletedScheduleIds: deletedScheduleIds,
            scheduleSettings: scheduleSettings,
            calendar: calendar
        )

        var cleanClarifications = response.clarifications
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if notificationsMuted && requestedActiveReminderNotification {
            cleanClarifications.append("提示：当前全局系统通知处于静音状态，若需要按时弹窗，请在菜单栏或设置中取消静音。")
        }

        return AIPlanDraft(
            originalInput: originalInput,
            homework: hwDrafts,
            schedule: scheduleDrafts,
            homeworkUpdates: hwUpdateDrafts,
            scheduleUpdates: scheduleUpdateDrafts,
            clarifications: cleanClarifications,
            droppedNotes: droppedNotes
        )
    }

    // MARK: - Helpers

    private static func annotateAgendaCourseConflicts(
        hwDrafts: inout [AIHomeworkDraft],
        hwUpdateDrafts: inout [AIHomeworkUpdateDraft],
        scheduleDrafts: inout [AIScheduleDraft],
        scheduleUpdateDrafts: inout [AIScheduleUpdateDraft],
        existingItems: [HomeworkItem],
        existingSchedule: [ScheduleEntry],
        deletedScheduleIds: Set<UUID>,
        scheduleSettings: ScheduleSettings,
        calendar: Calendar
    ) {
        let updatedScheduleById = Dictionary(
            uniqueKeysWithValues: scheduleUpdateDrafts
                .filter { $0.action == .update }
                .map { ($0.originalEntry.id, $0.toUpdatedEntry()) }
        )
        var effectiveSchedules: [ScheduleEntry] = []
        for entry in existingSchedule {
            if deletedScheduleIds.contains(entry.id) { continue }
            effectiveSchedules.append(updatedScheduleById[entry.id] ?? entry)
        }
        effectiveSchedules.append(contentsOf: scheduleDrafts.map { $0.toScheduleEntry() })

        let mutatedHomeworkIds = Set(hwUpdateDrafts.map { $0.originalItem.id })
        var effectiveAgendas: [HomeworkItem] = existingItems.filter {
            !$0.isCompleted && !mutatedHomeworkIds.contains($0.id)
        }
        for upd in hwUpdateDrafts where upd.action != .delete && upd.action != .complete {
            effectiveAgendas.append(upd.resultingItem(resolvedCourseId: upd.updatedCourseResolution.existingCourseId))
        }
        effectiveAgendas.append(contentsOf: hwDrafts.map { $0.toProbeHomeworkItem() })

        for idx in hwDrafts.indices {
            let conflicts = ScheduleCalculator.conflictsForHomework(
                hwDrafts[idx].toProbeHomeworkItem(),
                scheduleEntries: effectiveSchedules,
                settings: scheduleSettings,
                calendar: calendar
            )
            var seen = Set<String>()
            for conflict in conflicts {
                let key = "\(conflict.entry.id.uuidString)-\(conflict.shortDateLabel)"
                guard seen.insert(key).inserted else { continue }
                hwDrafts[idx].warnings.append(
                    AIPlanWarning(
                        message: "与课程「\(conflict.entry.courseName)」（\(conflict.weekdayLabel) \(conflict.shortDateLabel) \(conflict.courseTimeText)）时间冲突",
                        isBlockingByDefault: true
                    )
                )
            }
            if !conflicts.isEmpty {
                hwDrafts[idx].isSelected = false
            }
        }

        for idx in hwUpdateDrafts.indices where hwUpdateDrafts[idx].action != .delete && hwUpdateDrafts[idx].action != .complete {
            let probe = hwUpdateDrafts[idx].resultingItem(resolvedCourseId: hwUpdateDrafts[idx].updatedCourseResolution.existingCourseId)
            let conflicts = ScheduleCalculator.conflictsForHomework(
                probe,
                scheduleEntries: effectiveSchedules,
                settings: scheduleSettings,
                calendar: calendar
            )
            var seen = Set<String>()
            for conflict in conflicts {
                let key = "\(conflict.entry.id.uuidString)-\(conflict.shortDateLabel)"
                guard seen.insert(key).inserted else { continue }
                hwUpdateDrafts[idx].warnings.append(
                    AIPlanWarning(
                        message: "调整后与课程「\(conflict.entry.courseName)」（\(conflict.weekdayLabel) \(conflict.shortDateLabel) \(conflict.courseTimeText)）时间冲突",
                        isBlockingByDefault: true
                    )
                )
            }
            if !conflicts.isEmpty {
                hwUpdateDrafts[idx].isSelected = false
            }
        }

        for idx in scheduleDrafts.indices {
            let conflicts = ScheduleCalculator.conflictsForScheduleEntry(
                scheduleDrafts[idx].toScheduleEntry(),
                items: effectiveAgendas,
                settings: scheduleSettings,
                calendar: calendar
            )
            var seen = Set<String>()
            for conflict in conflicts {
                let key = "\(conflict.homework.id.uuidString)-\(conflict.shortDateLabel)"
                guard seen.insert(key).inserted else { continue }
                scheduleDrafts[idx].warnings.append(
                    AIPlanWarning(
                        message: "与日程「\(conflict.homework.title)」（\(conflict.shortDateLabel) \(conflict.agendaTimeText)）时间冲突",
                        isBlockingByDefault: true
                    )
                )
            }
            if !conflicts.isEmpty {
                scheduleDrafts[idx].isSelected = false
            }
        }

        for idx in scheduleUpdateDrafts.indices where scheduleUpdateDrafts[idx].action == .update {
            let conflicts = ScheduleCalculator.conflictsForScheduleEntry(
                scheduleUpdateDrafts[idx].toUpdatedEntry(),
                items: effectiveAgendas,
                settings: scheduleSettings,
                calendar: calendar
            )
            var seen = Set<String>()
            for conflict in conflicts {
                let key = "\(conflict.homework.id.uuidString)-\(conflict.shortDateLabel)"
                guard seen.insert(key).inserted else { continue }
                scheduleUpdateDrafts[idx].warnings.append(
                    AIPlanWarning(
                        message: "调整后与日程「\(conflict.homework.title)」（\(conflict.shortDateLabel) \(conflict.agendaTimeText)）时间冲突",
                        isBlockingByDefault: true
                    )
                )
            }
            if !conflicts.isEmpty {
                scheduleUpdateDrafts[idx].isSelected = false
            }
        }
    }

    public static func findScheduleConflict(
        for candidate: ScheduleEntry,
        against entries: [ScheduleEntry],
        totalWeeks: Int
    ) -> ScheduleEntry? {
        for other in entries where other.weekday == candidate.weekday {
            let periodOverlaps = candidate.startPeriod <= other.endPeriod && other.startPeriod <= candidate.endPeriod
            guard periodOverlaps else { continue }

            let minW = max(1, min(candidate.startWeek, other.startWeek))
            let maxW = min(max(totalWeeks, max(candidate.endWeek, other.endWeek)), 30)
            guard minW <= maxW else { continue }
            for w in minW...maxW {
                if candidate.isActive(inWeek: w) && other.isActive(inWeek: w) {
                    return other
                }
            }
        }
        return nil
    }

    private static func resolveCourse(
        _ rawCourse: String?,
        existingCourses: [Course],
        colorOffset: Int
    ) -> AICourseResolution {
        let trimmed = (rawCourse ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "null" else {
            return .unassigned
        }
        if let exact = existingCourses.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return .matchedExact(courseId: exact.id, courseName: exact.name)
        }
        let lower = trimmed.lowercased()
        if let fuzzy = existingCourses.first(where: {
            let candidateLower = $0.name.lowercased()
            return candidateLower.contains(lower) || lower.contains(candidateLower)
        }) {
            return .fuzzySuggested(courseId: fuzzy.id, matchedName: fuzzy.name, aiName: trimmed)
        }
        let hex = Course.paletteHexes[colorOffset % Course.paletteHexes.count]
        return .createNew(name: trimmed, colorHex: hex)
    }

    private static func parsePriority(_ raw: String?) -> HomeworkPriority {
        switch (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "high", "高": return .high
        case "low", "低": return .low
        default: return .medium
        }
    }

    private static func parseParity(_ raw: String?) -> WeekParity {
        switch (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "odd", "单", "单周": return .odd
        case "even", "双", "双周": return .even
        default: return .all
        }
    }

    private static func resolveCustomReminders(
        reminderMinutes: [Int]?,
        muteReminder: Bool?,
        fallbackExisting: [Int]?
    ) -> [Int]? {
        if muteReminder == true {
            return []
        }
        if let mins = reminderMinutes {
            let clean = Array(Set(mins.map { max(0, min(10080, $0)) })).sorted(by: >)
            if !clean.isEmpty {
                return clean
            }
            if muteReminder == false {
                return nil
            }
            return []
        }
        if muteReminder == false {
            return nil
        }
        return fallbackExisting
    }

    private static func findSimilarExistingHomework(
        proposedTitle: String,
        existingItems: [HomeworkItem]
    ) -> HomeworkItem? {
        let activeItems = existingItems.filter { !$0.isCompleted }
        guard !activeItems.isEmpty else { return nil }

        var bestItem: HomeworkItem? = nil
        var bestScore: Double = 0.0

        for item in activeItems {
            let score = titleSimilarityScore(proposedTitle, item.title)
            if score >= 0.55 && score > bestScore {
                bestScore = score
                bestItem = item
            }
        }
        return bestItem
    }

    public static func titleSimilarityScore(_ lhs: String, _ rhs: String) -> Double {
        let normA = normalizeComparisonText(lhs)
        let normB = normalizeComparisonText(rhs)
        guard !normA.isEmpty, !normB.isEmpty else { return 0 }
        if normA == normB { return 1.0 }

        // If both titles explicitly carry different numeric/ordinal chapter identifiers (e.g. 第6章 vs 第7章, 1 vs 2), treat as distinct items
        let digitsA = extractDigitsAndOrdinals(normA)
        let digitsB = extractDigitsAndOrdinals(normB)
        if !digitsA.isEmpty && !digitsB.isEmpty && digitsA != digitsB {
            // Only collide if date prefixes differed while actual non-date core is nearly identical
            let coreOnlyA = extractDistinctiveCore(lhs)
            let coreOnlyB = extractDistinctiveCore(rhs)
            if coreOnlyA != coreOnlyB {
                return 0.0
            }
        }

        let coreA = extractDistinctiveCore(lhs)
        let coreB = extractDistinctiveCore(rhs)
        guard coreA.count >= 2, coreB.count >= 2 else {
            return 0.0
        }
        if coreA == coreB { return 0.96 }
        if min(coreA.count, coreB.count) >= 3 && (coreA.contains(coreB) || coreB.contains(coreA)) {
            return max(0.75, diceBigramSimilarity(coreA, coreB))
        }
        return diceBigramSimilarity(coreA, coreB)
    }

    private static func extractDigitsAndOrdinals(_ text: String) -> [String] {
        // Ignore calendar dates (e.g. 12月5日) when comparing assignment numbers
        let withoutDates = text.replacingOccurrences(
            of: #"(\d{4}年)?\d{1,2}月\d{1,2}[日号]?"#,
            with: "",
            options: .regularExpression
        )
        let nsRange = NSRange(withoutDates.startIndex..<withoutDates.endIndex, in: withoutDates)
        guard let regex = try? NSRegularExpression(pattern: #"\d+|第[一二三四五六七八九十百]+[章节次周回讲篇部]?"#) else {
            return []
        }
        return regex.matches(in: withoutDates, range: nsRange).compactMap { match in
            Range(match.range, in: withoutDates).map { String(withoutDates[$0]) }
        }
    }

    private static func extractDistinctiveCore(_ raw: String) -> String {
        var s = raw.lowercased()
        s = s.replacingOccurrences(of: #"(\d{4}年)?\d{1,2}月\d{1,2}[日号]?"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\b\d{1,2}[./-]\d{1,2}\b"#, with: "", options: .regularExpression)

        // Keep only letters and digits (strips spaces, commas, Chinese punctuation, emojis like ➕)
        s = String(s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })

        for filler in ["作业", "待办", "任务", "报告", "网课", "线上", "线下", "提交", "还有", "的"] {
            s = s.replacingOccurrences(of: filler, with: "")
        }
        return s
    }

    private static func diceBigramSimilarity(_ a: String, _ b: String) -> Double {
        let charsA = Array(a)
        let charsB = Array(b)
        guard charsA.count >= 2, charsB.count >= 2 else {
            return a == b ? 1.0 : 0.0
        }
        var bigramsA: [String: Int] = [:]
        for i in 0..<(charsA.count - 1) {
            let g = String(charsA[i...i+1])
            bigramsA[g, default: 0] += 1
        }
        var intersection = 0
        for i in 0..<(charsB.count - 1) {
            let g = String(charsB[i...i+1])
            if let cnt = bigramsA[g], cnt > 0 {
                intersection += 1
                bigramsA[g] = cnt - 1
            }
        }
        return Double(2 * intersection) / Double((charsA.count - 1) + (charsB.count - 1))
    }

    private static func resolveHomeworkTarget(
        ref: String?,
        targetTitle: String?,
        referenceIndex: AIPlanReferenceIndex,
        existingItems: [HomeworkItem]
    ) -> (item: HomeworkItem?, ambiguousFallback: Bool, candidateCount: Int) {
        if let rawRef = ref?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
           !rawRef.isEmpty,
           let exactRefItem = referenceIndex.homeworkByRef[rawRef] {
            // Cross-check against targetTitle when provided so a hallucinated ref doesn't edit the wrong item silently
            if let hintTitle = targetTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !hintTitle.isEmpty {
                let normHint = normalizeComparisonText(hintTitle)
                let normRef = normalizeComparisonText(exactRefItem.title)
                let directContain = normRef.contains(normHint) || normHint.contains(normRef)
                if directContain || titleSimilarityScore(hintTitle, exactRefItem.title) >= 0.30 {
                    return (exactRefItem, false, 1)
                }
                // Ref contradicts targetTitle -> search best targetTitle match across existingItems and ask user to confirm
                let fallback = resolveHomeworkByTitle(hintTitle, existingItems: existingItems)
                if let matched = fallback.item {
                    return (matched, true, max(1, fallback.candidateCount))
                }
            }
            return (exactRefItem, false, 1)
        }

        guard let targetTitle, !targetTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (nil, false, 0)
        }
        return resolveHomeworkByTitle(targetTitle, existingItems: existingItems)
    }

    private static func resolveHomeworkByTitle(
        _ targetTitle: String,
        existingItems: [HomeworkItem]
    ) -> (item: HomeworkItem?, ambiguousFallback: Bool, candidateCount: Int) {
        let needle = normalizeComparisonText(targetTitle)
        guard !needle.isEmpty else { return (nil, false, 0) }

        let exactMatches = existingItems.filter { normalizeComparisonText($0.title) == needle }
        if !exactMatches.isEmpty {
            let activeFirst = exactMatches.first(where: { !$0.isCompleted }) ?? exactMatches[0]
            return (activeFirst, true, exactMatches.count)
        }

        let fuzzyMatches = existingItems.filter {
            let norm = normalizeComparisonText($0.title)
            return norm.contains(needle) || needle.contains(norm)
        }
        if !fuzzyMatches.isEmpty {
            let activeFirst = fuzzyMatches.first(where: { !$0.isCompleted }) ?? fuzzyMatches[0]
            return (activeFirst, true, fuzzyMatches.count)
        }

        let scoredMatches = existingItems
            .map { (item: $0, score: titleSimilarityScore(targetTitle, $0.title)) }
            .filter { $0.score >= 0.35 }
            .sorted { lhs, rhs in
                if lhs.item.isCompleted != rhs.item.isCompleted {
                    return !lhs.item.isCompleted && rhs.item.isCompleted
                }
                return lhs.score > rhs.score
            }
        if let best = scoredMatches.first {
            return (best.item, true, scoredMatches.count)
        }
        return (nil, false, 0)
    }

    private static func resolveScheduleTarget(
        ref: String?,
        targetCourse: String?,
        referenceIndex: AIPlanReferenceIndex,
        existingSchedule: [ScheduleEntry]
    ) -> (entry: ScheduleEntry?, ambiguousFallback: Bool, candidateCount: Int) {
        if let rawRef = ref?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
           !rawRef.isEmpty,
           let exactRefEntry = referenceIndex.scheduleByRef[rawRef] {
            if let hintCourse = targetCourse?.trimmingCharacters(in: .whitespacesAndNewlines), !hintCourse.isEmpty {
                let normHint = normalizeComparisonText(hintCourse)
                let normRef = normalizeComparisonText(exactRefEntry.courseName)
                let directContain = normRef.contains(normHint) || normHint.contains(normRef)
                if directContain || titleSimilarityScore(hintCourse, exactRefEntry.courseName) >= 0.30 {
                    return (exactRefEntry, false, 1)
                }
                let fallback = resolveScheduleByCourse(hintCourse, existingSchedule: existingSchedule)
                if let matched = fallback.entry {
                    return (matched, true, max(1, fallback.candidateCount))
                }
            }
            return (exactRefEntry, false, 1)
        }

        guard let targetCourse, !targetCourse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (nil, false, 0)
        }
        return resolveScheduleByCourse(targetCourse, existingSchedule: existingSchedule)
    }

    private static func resolveScheduleByCourse(
        _ targetCourse: String,
        existingSchedule: [ScheduleEntry]
    ) -> (entry: ScheduleEntry?, ambiguousFallback: Bool, candidateCount: Int) {
        let needle = normalizeComparisonText(targetCourse)
        guard !needle.isEmpty else { return (nil, false, 0) }

        let exactMatches = existingSchedule.filter { normalizeComparisonText($0.courseName) == needle }
        if !exactMatches.isEmpty {
            return (exactMatches[0], true, exactMatches.count)
        }

        let fuzzyMatches = existingSchedule.filter {
            let norm = normalizeComparisonText($0.courseName)
            return norm.contains(needle) || needle.contains(norm)
        }
        if !fuzzyMatches.isEmpty {
            return (fuzzyMatches[0], true, fuzzyMatches.count)
        }
        return (nil, false, 0)
    }

    private static func parseHomeworkAction(_ raw: String?) -> AIHomeworkAction {
        switch (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "complete", "done", "finish", "已完成": return .complete
        case "reopen", "incomplete", "undo", "恢复": return .reopen
        case "delete", "remove", "删除": return .delete
        default: return .update
        }
    }

    private static func parseScheduleAction(_ raw: String?) -> AIScheduleAction {
        switch (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "delete", "remove", "删除": return .delete
        default: return .update
        }
    }

    private static func normalizeComparisonText(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
    }
}
