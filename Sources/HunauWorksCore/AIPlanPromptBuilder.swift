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
        let activeSorted = existingItems.filter { !$0.isCompleted }.sorted { $0.dueDate < $1.dueDate }.prefix(40)
        let completedSorted = existingItems.filter(\.isCompleted).sorted { ($0.completedAt ?? $0.dueDate) > ($1.completedAt ?? $1.dueDate) }.prefix(15)
        let indexedHomeworkList = Array(activeSorted) + Array(completedSorted)

        var homeworkByRef: [String: HomeworkItem] = [:]
        var homeworkContextLines: [String] = []
        for (idx, item) in indexedHomeworkList.enumerated() {
            let ref = "H\(idx + 1)"
            homeworkByRef[ref] = item
            let courseName = courses.first { $0.id == item.courseId }?.name ?? "未指定"
            let statusText = item.isCompleted ? "已完成" : "未完成"
            var line = "- [\(ref)] \(item.title) | 科目：\(courseName) | 截止：\(formatter.string(from: item.dueDate)) | 优先级：\(item.priority.label) | 状态：\(statusText)"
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

        【重要定位规则（新增 vs 修改/删除）】
        - 如果用户的意图是**完成、取消完成、推迟、修改或删除【已有作业列表】或【已有课表】中已有的项目**：
          千万不要在 "homework" / "schedule" 中重复创建一条新记录！必须使用 "homeworkUpdates" / "scheduleUpdates"，并在 "ref" 中填入对应编号（如 "H1"、"S2"），只填写需要变更的字段，未改动字段一律填 null。
        - 只有用户描述的是列表中不存在的新任务或新课程时，才放入 "homework" / "schedule"。

        【当前时间参考】
        - 当前本地时间：\(nowText)（\(todayWeekday.shortLabel)，时区 \(calendar.timeZone.identifier)）
        - 当前学期进度：\(weekDescription)

        【未来 35 天日期对照表（计算“明天/本周X/下周X/第N周”请直接查此表）】
        \(calendarLines.joined(separator: "\n"))

        【湖南农大大节作息表（每大节 = 2小节联排）】
        \(bigSlotsText)

        【已有科目标签列表】
        \(coursesText)

        【已有作业列表（按 ref 编号定位修改/完成/删除）】
        \(homeworkContextText)

        【已有课表（按 ref 编号定位修改/删除）】
        \(scheduleContextText)

        【严格提取规则与 json 输出格式】
        请只返回一个合法的 json 对象（不要输出 Markdown 代码块或任何额外解释文字），包含以下 5 个键：
        1. "homework"：新增作业数组，每项字段为：
           - "title": string（必填）
           - "course": string 或 null（优先从【已有科目标签列表】原样选用最贴近的一项；无匹配且明确提及科目可填新名称；未提填 null）
           - "due": string（必填，"YYYY-MM-DDTHH:mm" 本地24小时制；未提几点默认 "23:59"，上午 "09:00"，下午 "18:00"，未提日期默认明天 "23:59"）
           - "priority": "high" | "medium" | "low"
           - "subtasks": string 数组（无则 []）
           - "notes": string（无则 ""）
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
        3. "homeworkUpdates"：对【已有作业列表】的修改/完成/恢复/删除数组，每项字段为：
           - "ref": string（必填，对应 [H1] 中的 "H1"）
           - "targetTitle": string 或 null（目标原名校验提示）
           - "action": "update" | "complete" | "reopen" | "delete"
           - "title": string 或 null（不改填 null）
           - "course": string 或 null（不改填 null；清空填 ""）
           - "due": string 或 null（不改填 null；改动填 "YYYY-MM-DDTHH:mm"）
           - "postponeDays": int 或 null（若用户说“推迟N天”且未算具体日期时可用，否则填 null）
           - "priority": "high" | "medium" | "low" | null
           - "notes": string 或 null
           - "addSubtasks": string 数组（要追加的子任务，无则 []）
           - "completeSubtasks": string 数组（要勾选完成的子任务关键词，无则 []）
           - "removeSubtasks": string 数组（要移除的子任务关键词，无则 []）
           - "reason": string（简短说明原因，如 "截止顺延两天"）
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

        示例 json 输出：
        {
          "homework": [
            {
              "title": "离散数学第五章作业",
              "course": "数学",
              "due": "2026-12-09T23:59",
              "priority": "medium",
              "subtasks": [],
              "notes": ""
            }
          ],
          "schedule": [],
          "homeworkUpdates": [
            {
              "ref": "H1",
              "targetTitle": "班主任作业",
              "action": "update",
              "title": null,
              "course": null,
              "due": "2026-12-03T23:59",
              "postponeDays": null,
              "priority": "high",
              "notes": null,
              "addSubtasks": ["补充家长签字表"],
              "completeSubtasks": [],
              "removeSubtasks": [],
              "reason": "推迟截止并调高优先级"
            }
          ],
          "scheduleUpdates": [
            {
              "ref": "S1",
              "targetCourse": "创新创业实践",
              "action": "update",
              "course": null,
              "weekday": null,
              "bigPeriodStart": null,
              "bigPeriodEnd": null,
              "location": "十一教南 305",
              "teacher": null,
              "startWeek": null,
              "endWeek": null,
              "parity": null,
              "notes": null,
              "reason": "更换上课教室"
            }
          ],
          "clarifications": []
        }
        """

        let userPrompt = "请解析以下安排并返回 json：\n\(userInput)"
        return AIPlanPrompts(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            referenceIndex: referenceIndex
        )
    }
}
