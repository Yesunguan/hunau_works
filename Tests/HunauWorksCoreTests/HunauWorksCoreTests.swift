import Foundation
import HunauWorksCore

struct TestFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String = "", line: Int = #line) throws {
    if actual != expected {
        throw TestFailure(message: "Line \(line) \(label): expected \(expected), got \(actual)")
    }
}

func assertTrue(_ condition: Bool, _ message: String, line: Int = #line) throws {
    if !condition {
        throw TestFailure(message: "Line \(line): \(message)")
    }
}

func unwrap<T>(_ value: T?, _ message: String = "unexpected nil", line: Int = #line) throws -> T {
    guard let value else {
        throw TestFailure(message: "Line \(line): \(message)")
    }
    return value
}

func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("HunauWorksTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@MainActor
@main
enum HunauWorksTestRunner {
    static func main() {
        var passed = 0
        var failed = 0

        func run(_ name: String, _ body: () throws -> Void) {
            do {
                try body()
                passed += 1
                print("  [PASS] \(name)")
            } catch {
                failed += 1
                print("  [FAIL] \(name) -> \(error)")
            }
        }

        print("Running HunauWorksCore automated test suite...")

        run("紧急度分级与中文倒计时格式") {
            let now = Date(timeIntervalSince1970: 1_800_000_000)

            let overdue = HomeworkItem(title: "已逾期作业", dueDate: now.addingTimeInterval(-3 * 3600 - 15 * 60))
            try assertEqual(UrgencyCalculator.urgency(for: overdue, now: now), .overdue)
            try assertEqual(UrgencyCalculator.countdownText(for: overdue, now: now), "已逾期 3时15分")

            let critical = HomeworkItem(title: "临期作业", dueDate: now.addingTimeInterval(5 * 3600 + 25 * 60))
            try assertEqual(UrgencyCalculator.urgency(for: critical, now: now), .critical24h)
            try assertEqual(UrgencyCalculator.countdownText(for: critical, now: now), "剩 5时25分")

            let soon = HomeworkItem(title: "两天后作业", dueDate: now.addingTimeInterval(50 * 3600))
            try assertEqual(UrgencyCalculator.urgency(for: soon, now: now), .soon3Days)
            try assertEqual(UrgencyCalculator.countdownText(for: soon, now: now), "剩 2天2时")

            let comfortable = HomeworkItem(title: "下周作业", dueDate: now.addingTimeInterval(5 * 86400))
            try assertEqual(UrgencyCalculator.urgency(for: comfortable, now: now), .comfortable)
            try assertEqual(UrgencyCalculator.countdownText(for: comfortable, now: now), "剩 5天")

            let done = HomeworkItem(title: "已完成", dueDate: now.addingTimeInterval(-1000), isCompleted: true)
            try assertEqual(UrgencyCalculator.urgency(for: done, now: now), .completed)
            try assertEqual(UrgencyCalculator.countdownText(for: done, now: now), "已完成")
        }

        run("快捷截止日期计算（今晚/明天/后天/本周五/一周后）") {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            let wednesday = try unwrap(
                calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 14, minute: 0))
            )

            let tonight = QuickDateOption.tonight.resolveDate(from: wednesday, calendar: calendar)
            try assertEqual(calendar.component(.day, from: tonight), 25)
            try assertEqual(calendar.component(.hour, from: tonight), 23)
            try assertEqual(calendar.component(.minute, from: tonight), 59)

            let tomorrow = QuickDateOption.tomorrow.resolveDate(from: wednesday, calendar: calendar)
            try assertEqual(calendar.component(.day, from: tomorrow), 26)

            let inTwo = QuickDateOption.inTwoDays.resolveDate(from: wednesday, calendar: calendar)
            try assertEqual(calendar.component(.day, from: inTwo), 27)

            let friday = QuickDateOption.thisFriday.resolveDate(from: wednesday, calendar: calendar)
            try assertEqual(calendar.component(.day, from: friday), 27)
            try assertEqual(calendar.component(.weekday, from: friday), 6)

            let nextWeek = QuickDateOption.nextWeek.resolveDate(from: wednesday, calendar: calendar)
            try assertEqual(calendar.component(.month, from: nextWeek), 12)
            try assertEqual(calendar.component(.day, from: nextWeek), 2)
        }

        run("作业 CRUD、子任务进度、附件、完成撤销、删课解绑与磁盘持久化") {
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let storeURL = tempDir.appendingPathComponent("store.json")
            let persistence = PersistenceService(fileURL: storeURL)
            let now = Date(timeIntervalSince1970: 1_800_000_000)

            let store = HomeworkStore(persistence: persistence, now: now)
            try assertTrue(store.hasSampleItems, "initial DB should have sample items")
            try assertEqual(store.incompleteCount, 4)

            store.clearSampleItems()
            try assertTrue(!store.hasSampleItems, "samples should be cleared")
            try assertEqual(store.incompleteCount, 0)

            let course = try unwrap(store.courses.first)
            let added = try unwrap(
                store.addHomework(
                    title: "编译原理词法分析器",
                    courseId: course.id,
                    dueDate: now.addingTimeInterval(10 * 3600),
                    priority: .high,
                    notes: "支持注释与字符串转义",
                    now: now
                )
            )
            store.addSubtask(homeworkId: added.id, title: "实现状态机")
            store.addSubtask(homeworkId: added.id, title: "补充测试用例")
            let fetched1 = try unwrap(store.item(for: added.id))
            try assertEqual(fetched1.subtasks.count, 2)
            try assertTrue(abs(fetched1.subtaskProgress - 0.0) < 0.001, "expected 0% progress")

            store.toggleSubtask(homeworkId: added.id, subtaskId: fetched1.subtasks[0].id)
            let fetched2 = try unwrap(store.item(for: added.id))
            try assertTrue(abs(fetched2.subtaskProgress - 0.5) < 0.001, "expected 50% progress")

            store.addAttachment(
                homeworkId: added.id,
                attachment: HomeworkAttachment(title: "提交入口", location: "https://example.edu/submit", kind: .url)
            )
            try assertEqual(store.item(for: added.id)?.attachments.count, 1)

            // Postpone by 1 day
            let beforeDue = try unwrap(store.item(for: added.id)).dueDate
            store.postponeHomework(id: added.id, byDays: 1)
            let afterDue = try unwrap(store.item(for: added.id)).dueDate
            try assertTrue(afterDue > beforeDue, "postponed dueDate should advance")

            // Complete & undo
            store.toggleCompletion(id: added.id, now: now)
            try assertEqual(store.incompleteCount, 0)
            try assertEqual(store.completedCount, 1)

            store.toggleCompletion(id: added.id, now: now)
            try assertEqual(store.incompleteCount, 1)
            try assertEqual(store.completedCount, 0)

            // Delete course safely detaches courseId
            store.deleteCourse(id: course.id)
            try assertEqual(store.item(for: added.id)?.courseId, nil)

            // Reload verifies atomic disk persistence
            let reloaded = HomeworkStore(persistence: persistence, now: now)
            try assertEqual(reloaded.items.count, 1)
            try assertEqual(reloaded.items.first?.title, "编译原理词法分析器")
            try assertEqual(reloaded.items.first?.subtasks.count, 2)
        }

        run("JSON 备份导出与导入恢复往返一致性") {
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let storeURL = tempDir.appendingPathComponent("store.json")
            let backupURL = tempDir.appendingPathComponent("backup.json")
            let persistence = PersistenceService(fileURL: storeURL)
            let now = Date(timeIntervalSince1970: 1_800_000_000)

            let store = HomeworkStore(persistence: persistence, now: now)
            store.updateSettings {
                $0.glassStyle = .clear
                $0.tintPreset = .glacier
                $0.pinMode = .floating
            }
            try store.exportBackup(to: backupURL)

            store.clearSampleItems()
            store.updateSettings { $0.glassStyle = .regular }
            try assertTrue(store.items.isEmpty, "items should be empty before import")

            try store.importBackup(from: backupURL)
            try assertEqual(store.items.count, 4)
            try assertEqual(store.settings.glassStyle, .clear)
            try assertEqual(store.settings.tintPreset, .glacier)
            try assertEqual(store.settings.pinMode, .floating)
        }

        run("提醒计划器：静音、单条免打扰、已完成过滤与上限控制") {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let courses = [Course(name: "数学")]
            let item1 = HomeworkItem(
                title: "高数作业",
                courseId: courses[0].id,
                dueDate: now.addingTimeInterval(48 * 3600)
            )
            let itemMuted = HomeworkItem(
                title: "免打扰作业",
                courseId: courses[0].id,
                dueDate: now.addingTimeInterval(48 * 3600),
                customReminderMinutes: []
            )
            let itemCompleted = HomeworkItem(
                title: "已交作业",
                dueDate: now.addingTimeInterval(48 * 3600),
                isCompleted: true
            )

            let settings = AppSettings(
                notificationsEnabled: true,
                notificationsMuted: false,
                defaultReminderMinutes: [1440, 120]
            )

            let planned = ReminderScheduler.plannedReminders(
                items: [item1, itemMuted, itemCompleted],
                courses: courses,
                settings: settings,
                now: now
            )
            try assertEqual(planned.count, 2)
            try assertEqual(planned[0].leadMinutes, 1440)
            try assertEqual(planned[1].leadMinutes, 120)
            try assertTrue(planned[0].title.contains("[数学]"), "title should include course name")

            var mutedSettings = settings
            mutedSettings.notificationsMuted = true
            let mutedPlanned = ReminderScheduler.plannedReminders(
                items: [item1],
                courses: courses,
                settings: mutedSettings,
                now: now
            )
            try assertTrue(mutedPlanned.isEmpty, "muted settings should schedule no reminders")
        }

        run("排序与筛选（按科目、关键词、优先级排序）") {
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = HomeworkStore(persistence: PersistenceService(fileURL: tempDir.appendingPathComponent("s.json")))
            store.clearSampleItems()
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let c1 = store.courses[0]
            let c2 = store.courses[1]

            store.addHomework(title: "低优近截止", courseId: c1.id, dueDate: now.addingTimeInterval(3600), priority: .low, now: now)
            store.addHomework(title: "高优远截止", courseId: c2.id, dueDate: now.addingTimeInterval(86400 * 5), priority: .high, now: now)

            // Default dueDate sort
            try assertEqual(store.filteredActiveItems(now: now).first?.title, "低优近截止")

            // Priority sort
            store.updateSettings { $0.sortOrder = .priority }
            try assertEqual(store.filteredActiveItems(now: now).first?.title, "高优远截止")

            // Course filter
            store.selectedCourseId = c1.id
            try assertEqual(store.filteredActiveItems(now: now).count, 1)
            try assertEqual(store.filteredActiveItems(now: now).first?.title, "低优近截止")

            // Search filter
            store.selectedCourseId = nil
            store.searchText = "高优"
            try assertEqual(store.filteredActiveItems(now: now).count, 1)
            try assertEqual(store.filteredActiveItems(now: now).first?.title, "高优远截止")
        }

        run("旧版 store.json 兼容解码与默认湖南农大作息表") {
            let legacyJSON = """
            {
              "schemaVersion": 1,
              "courses": [{"id": "B6DD47D1-9A4C-4D9D-A624-26B927ED06D3", "name": "数学", "colorHex": "#4DA3FF", "iconName": "function"}],
              "items": [],
              "settings": {
                "pinMode": "desktopSticker",
                "glassStyle": "clear",
                "tintPreset": "none",
                "appearanceMode": "system",
                "notificationsEnabled": true,
                "notificationsMuted": false,
                "defaultReminderMinutes": [1440, 120],
                "globalHotKeyEnabled": true,
                "launchAtLoginEnabled": false,
                "sortOrder": "dueDate",
                "cornerRadius": 26
              }
            }
            """.data(using: .utf8)!

            let persistence = PersistenceService(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("unused-\(UUID().uuidString).json"))
            let decoded = try persistence.decode(data: legacyJSON)
            try assertEqual(decoded.courses.count, 1)
            try assertTrue(decoded.scheduleEntries.isEmpty, "legacy JSON should decode empty scheduleEntries")
            try assertEqual(decoded.scheduleSettings.periodSlots.count, 12)
            try assertEqual(decoded.scheduleSettings.slot(for: 1)?.startTimeText, "08:00")
            try assertEqual(decoded.scheduleSettings.slot(for: 5)?.startTimeText, "14:30")
            try assertEqual(decoded.scheduleSettings.preClassReminderEnabled, false)
        }

        run("学期周次、单双周匹配、今日状态与课前提醒排期") {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            // Week 1 Monday: 2026-09-07
            let week1Monday = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 0, minute: 0)))
            let settings = ScheduleSettings(
                semesterStartDate: week1Monday,
                totalWeeks: 20,
                showWeekend: false,
                showInactiveCourses: true,
                preClassReminderEnabled: true,
                preClassReminderMinutes: 15
            )

            // Week 3 Wednesday 08:20 (inside Period 1 08:00-08:45)
            let w3Wed820 = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 8, minute: 20)))
            try assertEqual(ScheduleCalculator.rawWeekNumber(for: w3Wed820, settings: settings, calendar: calendar), 3)

            let activeOdd = ScheduleEntry(
                courseName: "数据结构",
                location: "十教北201",
                weekday: .wednesday,
                startPeriod: 1,
                endPeriod: 2,
                startWeek: 1,
                endWeek: 16,
                weekParity: .odd
            )
            let inactiveEven = ScheduleEntry(
                courseName: "形势与政策",
                location: "大礼堂",
                weekday: .wednesday,
                startPeriod: 3,
                endPeriod: 4,
                startWeek: 1,
                endWeek: 16,
                weekParity: .even
            )

            try assertTrue(activeOdd.isActive(inWeek: 3), "odd course should be active in week 3")
            try assertTrue(!inactiveEven.isActive(inWeek: 3), "even course should be inactive in week 3")

            let status = ScheduleCalculator.todayStatus(entries: [activeOdd, inactiveEven], settings: settings, now: w3Wed820, calendar: calendar)
            if case let .inProgress(entry, endTime, remaining) = status {
                try assertEqual(entry.courseName, "数据结构")
                try assertEqual(endTime, "09:40")
                try assertEqual(remaining, 80)
            } else {
                throw TestFailure(message: "Expected .inProgress status, got \(status)")
            }

            // Upcoming before 08:00 (07:30)
            let w3Wed730 = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 7, minute: 30)))
            let upcomingStatus = ScheduleCalculator.todayStatus(entries: [activeOdd], settings: settings, now: w3Wed730, calendar: calendar)
            if case let .upcoming(entry, startTime, minsUntil) = upcomingStatus {
                try assertEqual(entry.courseName, "数据结构")
                try assertEqual(startTime, "08:00")
                try assertEqual(minsUntil, 30)
            } else {
                throw TestFailure(message: "Expected .upcoming status, got \(upcomingStatus)")
            }

            // Pre-class reminder test (enabled vs disabled)
            let appSettings = AppSettings(notificationsEnabled: true, notificationsMuted: false)
            let reminders = ScheduleCalculator.plannedClassReminders(
                entries: [activeOdd],
                scheduleSettings: settings,
                appSettings: appSettings,
                now: w3Wed730,
                calendar: calendar
            )
            try assertEqual(reminders.count, 1)
            try assertTrue(reminders[0].identifier.hasPrefix("hunau_works.class."), "expected hunau_works.class prefix")
            try assertTrue(reminders[0].body.contains("十教北201"), "expected classroom location in notification body")

            var disabledSchedule = settings
            disabledSchedule.preClassReminderEnabled = false
            let none = ScheduleCalculator.plannedClassReminders(
                entries: [activeOdd],
                scheduleSettings: disabledSchedule,
                appSettings: appSettings,
                now: w3Wed730,
                calendar: calendar
            )
            try assertTrue(none.isEmpty, "pre-class reminder off should schedule 0 reminders")
        }

        run("ICS 课表解析（支持 RRULE 双周与 WakeUp 重复事件合并）") {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            let week1Monday = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 0, minute: 0)))
            let settings = ScheduleSettings(semesterStartDate: week1Monday, totalWeeks: 20)

            let sampleICS = """
            BEGIN:VCALENDAR
            VERSION:2.0
            BEGIN:VEVENT
            SUMMARY:高等数学
            LOCATION:十教北102
            DESCRIPTION:教师：张老师\\n必修课
            DTSTART:20260907T080000
            DTEND:20260907T094000
            RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=8
            END:VEVENT
            BEGIN:VEVENT
            SUMMARY:大学英语
            LOCATION:八教305
            DESCRIPTION:老师：李老师
            DTSTART:20260908T143000
            DTEND:20260908T161000
            END:VEVENT
            BEGIN:VEVENT
            SUMMARY:大学英语
            LOCATION:八教305
            DESCRIPTION:老师：李老师
            DTSTART:20260915T143000
            DTEND:20260915T161000
            END:VEVENT
            END:VCALENDAR
            """

            let result = ICSParser.parse(icsString: sampleICS, settings: settings, calendar: calendar)
            try assertEqual(result.skippedEvents, 0)
            try assertEqual(result.entries.count, 2)

            let math = try unwrap(result.entries.first { $0.courseName == "高等数学" })
            try assertEqual(math.weekday, .monday)
            try assertEqual(math.startPeriod, 1)
            try assertEqual(math.endPeriod, 2)
            try assertEqual(math.startWeek, 1)
            try assertEqual(math.endWeek, 15)
            try assertEqual(math.weekParity, .odd)
            try assertEqual(math.teacher, "张老师")
            try assertEqual(math.location, "十教北102")

            let english = try unwrap(result.entries.first { $0.courseName == "大学英语" })
            try assertEqual(english.weekday, .tuesday)
            try assertEqual(english.startPeriod, 5)
            try assertEqual(english.endPeriod, 6)
            try assertEqual(english.startWeek, 1)
            try assertEqual(english.endWeek, 2)
            try assertEqual(english.weekParity, .all)
            try assertEqual(english.teacher, "李老师")
        }

        run("课表增删改与关联作业科目联动持久化") {
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let storeURL = tempDir.appendingPathComponent("s2.json")
            let store = HomeworkStore(persistence: PersistenceService(fileURL: storeURL))
            let entry = ScheduleEntry(
                courseName: "植物学实验",
                location: "生科楼B204",
                teacher: "陈老师",
                weekday: .thursday,
                startPeriod: 5,
                endPeriod: 6,
                colorHex: "#34D399"
            )
            store.addScheduleEntry(entry)
            try assertEqual(store.scheduleEntries.count, 1)

            let linkedCourse = store.ensureCourseForScheduleEntry(entry)
            try assertEqual(linkedCourse.name, "植物学实验")
            try assertEqual(store.scheduleEntry(for: entry.id)?.courseId, linkedCourse.id)

            let reloaded = HomeworkStore(persistence: PersistenceService(fileURL: storeURL))
            try assertEqual(reloaded.scheduleEntries.count, 1)
            try assertEqual(reloaded.scheduleEntries.first?.location, "生科楼B204")
        }

        run("独立课表窗口位置尺寸持久化与无 drawerFrame 旧数据兼容") {
            let legacyScheduleJSON = """
            {
              "schemaVersion": 2,
              "courses": [],
              "items": [],
              "settings": {
                "pinMode": "desktopSticker",
                "glassStyle": "clear",
                "tintPreset": "none",
                "appearanceMode": "system",
                "notificationsEnabled": true,
                "notificationsMuted": false,
                "defaultReminderMinutes": [1440, 120],
                "globalHotKeyEnabled": true,
                "launchAtLoginEnabled": false,
                "sortOrder": "dueDate",
                "cornerRadius": 26
              },
              "scheduleEntries": [],
              "scheduleSettings": {
                "semesterStartDate": "2026-09-07T00:00:00Z",
                "totalWeeks": 20,
                "showWeekend": false,
                "showInactiveCourses": true,
                "preClassReminderEnabled": false,
                "preClassReminderMinutes": 15,
                "periodSlots": [],
                "drawerWidth": 650
              }
            }
            """.data(using: .utf8)!

            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let storeURL = tempDir.appendingPathComponent("detached.json")
            let persistence = PersistenceService(fileURL: storeURL)

            let decodedLegacy = try persistence.decode(data: legacyScheduleJSON)
            try assertEqual(decodedLegacy.scheduleSettings.drawerFrame, nil)
            try assertEqual(decodedLegacy.scheduleSettings.periodSlots.count, 12)

            let store = HomeworkStore(persistence: persistence)
            let detachedFrame = WindowFrameRect(x: 160, y: 220, width: 720, height: 610)
            store.updateScheduleSettings {
                $0.drawerFrame = detachedFrame
                $0.drawerWidth = detachedFrame.width
            }

            let reloaded = HomeworkStore(persistence: persistence)
            try assertEqual(reloaded.scheduleSettings.drawerFrame, detachedFrame)
            try assertEqual(reloaded.scheduleSettings.drawerWidth, 720)
        }

        run("大课/小课模式、默认7天含周末、农大校准作息及旧配置无损升级") {
            let defaults = ScheduleSettings()
            try assertEqual(defaults.periodDisplayMode, .big)
            try assertEqual(defaults.showWeekend, true)

            let bigSlots = defaults.bigPeriodSlots()
            try assertEqual(bigSlots.count, 6)
            try assertEqual(bigSlots[0].timeRangeText, "08:00–09:40")
            try assertEqual(bigSlots[1].timeRangeText, "10:05–11:45")
            try assertEqual(bigSlots[2].timeRangeText, "14:30–16:10")
            try assertEqual(bigSlots[3].timeRangeText, "16:35–18:15")
            try assertEqual(bigSlots[4].timeRangeText, "19:30–21:10")
            try assertEqual(bigSlots[5].timeRangeText, "21:20–23:00")

            let entry = ScheduleEntry(courseName: "高等数学", weekday: .saturday, startPeriod: 3, endPeriod: 4)
            try assertEqual(entry.periodLabel(mode: .big), "第2大节")
            try assertEqual(entry.periodLabel(mode: .small), "3–4节")

            // Simulate upgrading a store saved before big/small mode existed (old legacy HUNAU bell times + showWeekend=false)
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let storeURL = tempDir.appendingPathComponent("upgrade.json")
            let persistence = PersistenceService(fileURL: storeURL)

            let legacySlotsJSON = try String(data: JSONEncoder().encode(PeriodSlot.legacyHunauDefaultSlots()), encoding: .utf8)!
            let oldStoreJSON = """
            {
              "schemaVersion": 2,
              "courses": [],
              "items": [],
              "settings": {
                "pinMode": "desktopSticker",
                "glassStyle": "clear",
                "tintPreset": "none",
                "appearanceMode": "system",
                "notificationsEnabled": true,
                "notificationsMuted": false,
                "defaultReminderMinutes": [1440, 120],
                "globalHotKeyEnabled": true,
                "launchAtLoginEnabled": false,
                "sortOrder": "dueDate",
                "cornerRadius": 26
              },
              "scheduleEntries": [],
              "scheduleSettings": {
                "semesterStartDate": "2026-09-07T00:00:00Z",
                "totalWeeks": 20,
                "showWeekend": false,
                "showInactiveCourses": true,
                "preClassReminderEnabled": false,
                "preClassReminderMinutes": 15,
                "periodSlots": \(legacySlotsJSON),
                "drawerWidth": 650,
                "drawerFrame": {"x": 900, "y": 500, "width": 650, "height": 580}
              }
            }
            """.data(using: .utf8)!

            let upgraded = try persistence.decode(data: oldStoreJSON)
            try assertEqual(upgraded.scheduleSettings.periodDisplayMode, .big)
            try assertEqual(upgraded.scheduleSettings.showWeekend, true)
            try assertEqual(upgraded.scheduleSettings.bigPeriodSlots()[1].endTimeText, "11:45")
            try assertEqual(upgraded.scheduleSettings.bigPeriodSlots()[3].timeRangeText, "16:35–18:15")
            try assertEqual(upgraded.scheduleSettings.bigPeriodSlots()[4].startTimeText, "19:30")
            try assertEqual(upgraded.scheduleSettings.drawerFrame?.x, 900)

            // Once saved with explicit user preferences (e.g. small mode + 5 days), reload must preserve them
            let store = HomeworkStore(persistence: persistence)
            store.updateScheduleSettings {
                $0.periodDisplayMode = .small
                $0.showWeekend = false
            }
            let reloaded = HomeworkStore(persistence: persistence)
            try assertEqual(reloaded.scheduleSettings.periodDisplayMode, .small)
            try assertEqual(reloaded.scheduleSettings.showWeekend, false)
        }

        print("Test Summary: \(passed) passed, \(failed) failed.")
        if failed > 0 {
            exit(1)
        }
    }
}
