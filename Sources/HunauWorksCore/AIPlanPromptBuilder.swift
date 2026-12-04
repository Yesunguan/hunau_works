import Foundation

public struct AIPlanPrompts: Equatable, Sendable {
    public let systemPrompt: String
    public let userPrompt: String
    public let referenceIndex: AIPlanReferenceIndex

    public init(
        systemPrompt: String,
        userPrompt: String,
        referenceIndex: AIPlanReferenceIndex = .empty
    ) {
        self.systemPrompt = systemPrompt
        self.userPrompt = userPrompt
        self.referenceIndex = referenceIndex
    }
}

public enum AIPlanPromptBuilder {
    public static func build(
        userInput: String,
        focusHint: AIPlanFocusHint = .balanced,
        courses: [Course],
        existingItems: [HomeworkItem],
        existingSchedule: [ScheduleEntry],
        scheduleSettings: ScheduleSettings,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> AIPlanPrompts {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let nowText = formatter.string(from: now)

        let dateOnlyFormatter = DateFormatter()
        dateOnlyFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateOnlyFormatter.timeZone = calendar.timeZone
        dateOnlyFormatter.dateFormat = "yyyy-MM-dd"

        let todayWeekday = Weekday.from(date: now, calendar: calendar)
        let rawWeek = ScheduleCalculator.rawWeekNumber(for: now, settings: scheduleSettings, calendar: calendar)
        let weekDescription: String = {
            if rawWeek < 1 {
                return "尚未开学（第1周尚未开始，学期共 \(scheduleSettings.totalWeeks) 周）"
            } else if rawWeek > scheduleSettings.totalWeeks {
                return "已过第 \(scheduleSettings.totalWeeks) 周"
            } else {
                return "第 \(rawWeek) 周（共 \(scheduleSettings.totalWeeks) 周）"
            }
        }()

        // Build 35-day lookup table so relative Chinese phrases map accurately without guessing
        let todayStart = calendar.startOfDay(for: now)
        var calendarLines: [String] = []
        for offset in 0..<35 {
            guard let dayDate = calendar.date(byAdding: .day, value: offset, to: todayStart) else { continue }
            let dayStr = dateOnlyFormatter.string(from: dayDate)
            let wd = Weekday.from(date: dayDate, calendar: calendar)
            let wNum = ScheduleCalculator.rawWeekNumber(for: dayDate, settings: scheduleSettings, calendar: calendar)
            let tag: String
            switch offset {
            case 0: tag = "今天, "
            case 1: tag = "明天, "
            case 2: tag = "后天, "
            default: tag = ""
            }
            calendarLines.append("- \(dayStr) (\(tag)\(wd.shortLabel), 第\(wNum)周)")
        }

        let bigSlotsText = scheduleSettings.bigPeriodSlots().map { slot in
            "  - 第\(slot.index)大节（\(slot.periodRangeText)）：\(slot.timeRangeText)"
        }.joined(separator: "\n")

        let coursesText = courses.isEmpty
            ? "（暂无科目）"
            : courses.map(\.name).joined(separator: "、")

        // Index existing homework items with compact ref IDs H1, H2, ...
        let activeSorted = existingItems.filter { !$0.isCompleted }.sorted {
            ($0.effectiveTargetDate ?? .distantFuture) < ($1.effectiveTargetDate ?? .distantFuture)
        }.prefix(40)
        let completedSorted = existingItems.filter(\.isCompleted).sorted {
            ($0.completedAt ?? $0.effectiveTargetDate ?? $0.createdAt) > ($1.completedAt ?? $1.effectiveTargetDate ?? $1.createdAt)
        }.prefix(15)
        let indexedHomeworkList = Array(activeSorted) + Array(completedSorted)

        var homeworkByRef: [String: HomeworkItem] = [:]
        var homeworkContextLines: [String] = []
        for (idx, item) in indexedHomeworkList.enumerated() {
            let ref = "H\(idx + 1)"
            homeworkByRef[ref] = item
            let courseName = courses.first { $0.id == item.courseId }?.name ?? "未指定"
            let statusText = item.isCompleted ? "已完成" : "未完成"
            let startText = item.startDate.map { formatter.string(from: $0) } ?? "未设置"
            let dueText = item.dueDate.map { formatter.string(from: $0) } ?? "未设置"
            let reminderText: String = {
                guard let custom = item.customReminderMinutes else { return "默认提醒" }
                if custom.isEmpty { return "已静音" }
                return "提前 " + custom.sorted(by: >).map { UrgencyCalculator.leadTimeLabel(minutes: $0) }.joined(separator: "/")
            }()
            let locText = item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未填" : item.location
            var line = "- [\(ref)] \(item.title) | 科目：\(courseName) | 地点：\(locText) | 开始：\(startText) | 截止：\(dueText) | 优先级：\(item.priority.label) | 状态：\(statusText) | 提醒：\(reminderText)"
            let trimmedNotes = item.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedNotes.isEmpty {
                let shortNotes = trimmedNotes.count > 60 ? String(trimmedNotes.prefix(60)) + "…" : trimmedNotes
                line += " | 备注：\(shortNotes)"
            }
            if !item.subtasks.isEmpty {
                let subs = item.subtasks.map { ($0.isCompleted ? "[x]" : "[ ]") + $0.title }.joined(separator: "、")
                line += " | 子任务：\(subs)"
            }
            homeworkContextLines.append(line)
        }
        let homeworkContextText = homeworkContextLines.isEmpty
            ? "（暂无作业记录）"
            : homeworkContextLines.joined(separator: "\n")

        // Index existing schedule entries with compact ref IDs S1, S2, ...
        let scheduleSorted = existingSchedule.sorted { lhs, rhs in
            if lhs.weekday != rhs.weekday { return lhs.weekday < rhs.weekday }
            if lhs.startPeriod != rhs.startPeriod { return lhs.startPeriod < rhs.startPeriod }
            return lhs.courseName < rhs.courseName
        }.prefix(45)

        var scheduleByRef: [String: ScheduleEntry] = [:]
        var scheduleContextLines: [String] = []
        for (idx, entry) in scheduleSorted.enumerated() {
            let ref = "S\(idx + 1)"
            scheduleByRef[ref] = entry
            let loc = entry.location.isEmpty ? "未填" : entry.location
            let teacher = entry.teacher.isEmpty ? "未填" : entry.teacher
            scheduleContextLines.append(
                "- [\(ref)] \(entry.courseName) | \(entry.weekday.shortLabel) \(entry.periodLabel(mode: .big))(\(entry.periodRangeText)) | 地点：\(loc) | 教师：\(teacher) | \(entry.weekRangeText)"
            )
        }
        let scheduleContextText = scheduleContextLines.isEmpty
            ? "（课表暂无课程）"
            : scheduleContextLines.joined(separator: "\n")

        let referenceIndex = AIPlanReferenceIndex(
            homeworkByRef: homeworkByRef,
            scheduleByRef: scheduleByRef
        )

        let focusInstruction: String = {
            switch focusHint {
            case .balanced:
                return "请准确区分【新增一次性作业（homework）】、【新增周期性课程（schedule）】、【修改/完成/删除已有作业（homeworkUpdates）】与【修改/删除已有课程（scheduleUpdates）】。"
            case .scheduleFirst:
                return "当前用户在课表窗口中输入，请优先识别课程的新增（schedule）或已有课程的修改/删除（scheduleUpdates）；如同时提及作业操作，也一并提取到 homework / homeworkUpdates。"
            }
        }()

        let systemPrompt = """
        你是「湘农作业（湖南农业大学桌面作业与课表助手）」的智能日程解析引擎。
        你的任务是分析用户输入的自然语言，精准提取要**新增**或**修改/完成/删除**的作业与课程安排，并严格以 json 格式返回结果。
        \(focusInstruction)

        【重要定位规则（新增 vs 修改/删除，务必严格遵守）】
        - 以下【已有作业/通知列表（H1..）】和【已有课表（S1..）】包含用户在软件中手动创建的，以及以前通过 AI 添加的所有记录，一视同仁，**全部支持修改、完成、恢复、调整提醒时间或删除**。
        - 当用户提到的事情已经存在于【已有作业/通知列表】或【已有课表】中（**哪怕用户口语省略了原标题中的日期、地点或用了不同标点**，例如原标题是「12月5日金岸食堂，暖冬计划，加志愿时长」，用户只说「把暖冬计划时间改到 15:30–18:30」或「暖冬计划提前1小时提醒我」）：
          **绝对不要在 "homework" / "schedule" 中新建一条重复记录！** 必须放入 "homeworkUpdates" / "scheduleUpdates"，填入对应的 "ref"（如 "H3"、"S1"），只在变更字段填新值（也可顺便优化 title），未改动字段一律填 null。
        - 只有用户描述的是列表中完全不存在的新事项或新课程时，才放入 "homework" / "schedule"。

        【日程与课程协同校验规则】
        - 课表在小课模式下会在对应时段展示带具体时间与地点的日程安排；提取活动地点（如 "金岸食堂"、"大活 102"）时请优先放入 "location" 字段，不要混进 title 或 notes。
        - 安排带具体时间段的新增/修改日程，或新增/调整课程时间时，请主动对照【已有课表】和【已有作业/通知列表】尽量避开冲突；若用户明确要求了与课程（或已有日程）重叠的时间，仍应按用户原话如实提取，由本地校验弹窗提醒确认。

        【当前时间参考】
        - 当前本地时间：\(nowText)（\(todayWeekday.shortLabel)，时区 \(calendar.timeZone.identifier)）
        - 当前学期进度：\(weekDescription)

        【未来 35 天日期对照表（计算“明天/本周X/下周X/第N周”请直接查此表）】
        \(calendarLines.joined(separator: "\n"))

        【湖南农大大节作息表（每大节 = 2小节联排）】
        \(bigSlotsText)

        【已有科目标签列表】
        \(coursesText)

        【已有作业 / 通知列表（按 ref 编号定位修改/完成/删除）】
        \(homeworkContextText)

        【已有课表（按 ref 编号定位修改/删除）】
        \(scheduleContextText)

        【严格提取规则与 json 输出格式】
        请只返回一个合法的 json 对象（不要输出 Markdown 代码块或任何额外解释文字），包含以下 5 个键：
        1. "homework"：新增作业/通知数组，每项字段为：
           - "title": string（必填）
           - "course": string 或 null（优先从【已有科目标签列表】原样选用最贴近的一项；无匹配且明确提及科目可填新名称；未提填 null）
           - "start": string 或 null（若计划/活动明确提及开始时间，如 "15:30开始，18:30结束"，填入 "YYYY-MM-DDTHH:mm"；仅有截止时间时填 null，不要把开始时间塞进 notes）
           - "due": string 或 null（若有截止或结束时间填入 "YYYY-MM-DDTHH:mm"，本地24小时制，日期明确未提几点默认 "23:59"；若用户**仅提供开始时间、明确没有结束/截止时间**，due 填 null；若普通作业未提具体日期默认明天 "23:59"）
           - "location": string（活动/日程的具体地点，如 "金岸食堂"、"一教302"，不要混进 title 或 notes；无则 ""）
           - "priority": "high" | "medium" | "low"
           - "subtasks": string 数组（无则 []）
           - "notes": string（除起止时间与地点外的补充要求，无则 ""）
           - "reminderMinutes": int 数组或 null（仅当用户明确要求“提前X分钟/小时提醒”或“在X点提醒”时换算为距离截止时间（无截止时距离开始时间）的提前分钟数，如 [60, 15]；否则填 null 表示使用默认提醒）
           - "muteReminder": bool 或 null（明确要求不提醒/静音填 true；否则填 null）
        2. "schedule"：新增周期性课程数组，每项字段为：
           - "course": string（必填）
           - "weekday": int（1=周一 ... 7=周日）
           - "bigPeriodStart": int（1..6）
           - "bigPeriodEnd": int（1..6，>= bigPeriodStart）
           - "location": string（无则 ""）
           - "teacher": string（无则 ""）
           - "startWeek": int（1..\(scheduleSettings.totalWeeks)，未提默认 1）
           - "endWeek": int（1..\(scheduleSettings.totalWeeks)，未提默认 \(min(16, scheduleSettings.totalWeeks))）
           - "parity": "all" | "odd" | "even"
           - "notes": string（无则 ""）
        3. "homeworkUpdates"：对【已有作业/通知列表】中任意记录（无论是用户手动创建还是AI创建）的修改/完成/恢复/删除数组，每项字段为：
           - "ref": string（必填，对应 [H1] 中的 "H1"）
           - "targetTitle": string 或 null（原列表标题，用于双重校验）
           - "action": "update" | "complete" | "reopen" | "delete"
           - "title": string 或 null（不改填 null）
           - "course": string 或 null（不改填 null；清空填 ""）
           - "start": string 或 null（修改或补充开始时间填 "YYYY-MM-DDTHH:mm"；不改填 null）
           - "clearStart": bool 或 null（明确要求删除开始时间时填 true，否则填 null）
           - "due": string 或 null（不改填 null；改动填 "YYYY-MM-DDTHH:mm"）
           - "clearDue": bool 或 null（明确要求取消截止时间时填 true，否则填 null）
           - "postponeDays": int 或 null（若用户说“推迟N天”且未算具体日期时可用，否则填 null）
           - "location": string 或 null（不改填 null；修改填新地点；清空填 ""）
           - "priority": "high" | "medium" | "low" | null
           - "notes": string 或 null
           - "addSubtasks": string 数组（要追加的子任务，无则 []）
           - "completeSubtasks": string 数组（要勾选完成的子任务关键词，无则 []）
           - "removeSubtasks": string 数组（要移除的子任务关键词，无则 []）
           - "reminderMinutes": int 数组或 null（用户要求修改提前提醒时间时填如 [180, 30]；若用户指定了具体“X点提醒”可换算为 due 减去该时刻的分钟数；不改提醒填 null）
           - "muteReminder": bool 或 null（true=静音该条通知，false=恢复默认通知，不改填 null）
           - "reason": string（简短说明原因，如 "修改活动时间与提醒"）
        4. "scheduleUpdates"：对【已有课表】的修改/删除数组，每项字段为：
           - "ref": string（必填，对应 [S1] 中的 "S1"）
           - "targetCourse": string 或 null
           - "action": "update" | "delete"
           - "course": string 或 null（不改填 null）
           - "weekday": int 或 null
           - "bigPeriodStart": int 或 null
           - "bigPeriodEnd": int 或 null
           - "location": string 或 null
           - "teacher": string 或 null
           - "startWeek": int 或 null
           - "endWeek": int 或 null
           - "parity": "all" | "odd" | "even" | null
           - "notes": string 或 null
           - "reason": string
        5. "clarifications"：string 数组，简短记录默认假定（无则 []）。

        示例 json 输出（注意：修改用户自己原先设置的“12月5日金岸食堂，暖冬计划”也必须走 homeworkUpdates）：
        {
          "homework": [],
          "schedule": [],
          "homeworkUpdates": [
            {
              "ref": "H3",
              "targetTitle": "12月5日金岸食堂，暖冬计划，加志愿时长",
              "action": "update",
              "title": "暖冬计划（金岸食堂，加志愿时长）",
              "course": null,
              "start": "2026-12-05T15:30",
              "clearStart": null,
              "due": "2026-12-05T18:30",
              "clearDue": null,
              "postponeDays": null,
              "location": "金岸食堂",
              "priority": null,
              "notes": "加志愿时长",
              "addSubtasks": [],
              "completeSubtasks": [],
              "removeSubtasks": [],
              "reminderMinutes": [180, 30],
              "muteReminder": null,
              "reason": "更新活动时间与提前提醒"
            }
          ],
          "scheduleUpdates": [],
          "clarifications": []
        }
        """

        let userPrompt = """
        请先核对下方当前列表与编号；凡涉及已有条目（无论用户手动添加或 AI 添加），必须用对应的 H#/S# 放入 homeworkUpdates / scheduleUpdates，切勿重复新增。

        【当前作业与通知列表】
        \(homeworkContextText)

        【当前课表】
        \(scheduleContextText)

        请解析以下用户指令并返回 json：
        \(userInput)
        """
        return AIPlanPrompts(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            referenceIndex: referenceIndex
        )
    }
}
