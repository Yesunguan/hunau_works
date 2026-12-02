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
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> AIPlanDraft {
        var droppedNotes: [String] = []
        var hwDrafts: [AIHomeworkDraft] = []
        var scheduleDrafts: [AIScheduleDraft] = []
        var colorOffset = courses.count + existingSchedule.count

        // 1. Validate homework items
        for (idx, raw) in response.homework.enumerated() {
            let title = (raw.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                droppedNotes.append("第 \(idx + 1) 条识别出的作业缺少标题，已跳过")
                continue
            }
            guard let dueStr = raw.due, let dueDate = parseLocalDate(dueStr, calendar: calendar) else {
                droppedNotes.append("作业「\(title)」的截止日期格式无法识别（\(raw.due ?? "空")），已跳过")
                continue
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

            if dueDate < now {
                warnings.append(
                    AIPlanWarning(
                        message: "截止时间早于当前时间（已逾期），请确认日期",
                        isBlockingByDefault: false
                    )
                )
            }

            let normalizedTitle = normalizeComparisonText(title)
            let duplicateExisting = existingItems.first { item in
                guard !item.isCompleted else { return false }
                let existingNorm = normalizeComparisonText(item.title)
                let sameTitle = existingNorm == normalizedTitle
                let sameDay = calendar.isDate(item.dueDate, inSameDayAs: dueDate)
                return sameTitle && sameDay
            }
            if let dup = duplicateExisting {
                warnings.append(
                    AIPlanWarning(
                        message: "与已有待办「\(dup.title)」同一天截止且标题相同，疑似重复",
                        isBlockingByDefault: true
                    )
                )
            } else if let batchDup = hwDrafts.first(where: {
                normalizeComparisonText($0.title) == normalizedTitle
                    && calendar.isDate($0.dueDate, inSameDayAs: dueDate)
            }) {
                warnings.append(
                    AIPlanWarning(
                        message: "与本次解析的「\(batchDup.title)」重复",
                        isBlockingByDefault: true
                    )
                )
            }

            let priority = parsePriority(raw.priority)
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
                    dueDate: dueDate,
                    priority: priority,
                    subtasks: cleanSubtasks,
                    notes: cleanNotes,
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

        let cleanClarifications = response.clarifications
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return AIPlanDraft(
            originalInput: originalInput,
            homework: hwDrafts,
            schedule: scheduleDrafts,
            clarifications: cleanClarifications,
            droppedNotes: droppedNotes
        )
    }

    // MARK: - Helpers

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

    private static func normalizeComparisonText(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
    }
}
