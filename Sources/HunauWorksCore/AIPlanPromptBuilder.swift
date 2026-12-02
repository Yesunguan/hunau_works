import Foundation

public struct AIPlanPrompts: Equatable, Sendable {
    public let systemPrompt: String
    public let userPrompt: String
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

        let activeItems = existingItems.filter { !$0.isCompleted }.sorted { $0.dueDate < $1.dueDate }.prefix(20)
        let activeItemsText: String
        if activeItems.isEmpty {
            activeItemsText = "（暂无未完成作业）"
        } else {
            activeItemsText = activeItems.map { item in
                "- \(item.title)（截止 \(formatter.string(from: item.dueDate))）"
            }.joined(separator: "\n")
        }

        let existingScheduleLines = existingSchedule.prefix(25).map { entry in
            "- \(entry.courseName) · \(entry.weekday.shortLabel) · \(entry.periodLabel(mode: .big)) · \(entry.weekRangeText)"
        }
        let scheduleContextText = existingScheduleLines.isEmpty
            ? "（课表暂无课程）"
            : existingScheduleLines.joined(separator: "\n")

        let focusInstruction: String = {
            switch focusHint {
            case .balanced:
                return "请准确区分一次性的待办/作业（放入 homework）与每周固定时间上课的课程安排（放入 schedule）。"
            case .scheduleFirst:
                return "当前用户在课表窗口中输入，请优先将上课安排识别为 schedule；如同时明确提及作业/任务截止要求，也一并提取到 homework。"
            }
        }()

        let systemPrompt = """
        你是「湘农作业（湖南农业大学桌面作业与课表助手）」的智能日程解析引擎。
        你的任务是分析用户输入的自然语言安排，精准提取其中要新增的「作业待办（homework）」和「课程安排（schedule）」，并严格以 json 格式返回结果。
        \(focusInstruction)

        【当前时间参考】
        - 当前本地时间：\(nowText)（\(todayWeekday.shortLabel)，时区 \(calendar.timeZone.identifier)）
        - 当前学期进度：\(weekDescription)

        【未来 35 天日期对照表（计算“明天/本周X/下周X/第N周”请直接查此表）】
        \(calendarLines.joined(separator: "\n"))

        【湖南农大大节作息表（每大节 = 2小节联排）】
        \(bigSlotsText)

        【已有科目标签列表】
        \(coursesText)

        【已有未完成作业（用于参考上下文）】
        \(activeItemsText)

        【已有课表（用于参考上下文）】
        \(scheduleContextText)

        【严格提取规则与 json 输出格式】
        请只返回一个合法的 json 对象（不要输出 Markdown 代码块或任何额外解释文字），包含以下三个键：
        1. "homework"：数组，每项字段为：
           - "title": string（必填，简明具体的作业名称）
           - "course": string 或 null（必须优先从【已有科目标签列表】原样选用最贴近的一项，例如高数/微积分/线代→"数学"，编程/数据结构/人工智能→"计算机"，英语作文/听力→"英语"，实验报告→"实验实践"；若均不合适且用户明确提及科目名可填新名称；未提及填 null）
           - "due": string（必填，严格格式 "YYYY-MM-DDTHH:mm"，本地24小时制；若某天未说明具体几点默认 "23:59"，上午默认 "09:00"，下午默认 "18:00"，完全未提日期默认明天 "23:59"）
           - "priority": "high" | "medium" | "low"（重要/紧急/实验报告截止/考试复习填 "high"，常规填 "medium"，不急/选做填 "low"）
           - "subtasks": string 数组（如文本包含多个步骤可拆分，否则为 []）
           - "notes": string（补充提交方式、地点或要求，无则 ""）
        2. "schedule"：数组（仅限周期性课程安排，不要把单次交作业放进这里），每项字段为：
           - "course": string（必填，课程名称）
           - "weekday": int（1=周一 ... 7=周日）
           - "bigPeriodStart": int（1 到 6）
           - "bigPeriodEnd": int（1 到 6，且 >= bigPeriodStart；单一大节两值相同）
           - "location": string（教室地点，无则 ""）
           - "teacher": string（任课教师，无则 ""）
           - "startWeek": int（1 到 \(scheduleSettings.totalWeeks)，未提默认 1）
           - "endWeek": int（startWeek 到 \(scheduleSettings.totalWeeks)，未提默认 \(min(16, scheduleSettings.totalWeeks))）
           - "parity": "all" | "odd" | "even"（全周/单周/双周，未提默认 "all"）
           - "notes": string（无则 ""）
        3. "clarifications"：string 数组，简短记录你采用的默认假定（例如"英语演讲稿未提具体时间，默认当天 23:59"），无则 []。

        示例 json 输出：
        {
          "homework": [
            {
              "title": "高数第七章习题",
              "course": "数学",
              "due": "2026-12-09T23:59",
              "priority": "high",
              "subtasks": ["完成 1–10 题", "整理为 PDF 提交"],
              "notes": ""
            }
          ],
          "schedule": [
            {
              "course": "创新创业实践",
              "weekday": 6,
              "bigPeriodStart": 2,
              "bigPeriodEnd": 2,
              "location": "创新楼 108",
              "teacher": "",
              "startWeek": 1,
              "endWeek": 16,
              "parity": "all",
              "notes": ""
            }
          ],
          "clarifications": []
        }
        """

        let userPrompt = "请解析以下安排并返回 json：\n\(userInput)"
        return AIPlanPrompts(systemPrompt: systemPrompt, userPrompt: userPrompt)
    }
}
