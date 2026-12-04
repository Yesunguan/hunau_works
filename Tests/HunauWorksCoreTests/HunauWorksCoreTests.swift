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
final class TestCounter {
    var passed = 0
    var failed = 0
}

@MainActor
@main
enum HunauWorksTestRunner {
    static func main() async {
        let counter = TestCounter()

        func run(_ name: String, _ body: () throws -> Void) {
            do {
                try body()
                counter.passed += 1
                print("  [PASS] \(name)")
            } catch {
                counter.failed += 1
                print("  [FAIL] \(name) -> \(error)")
            }
        }

        func runAsync(_ name: String, _ body: () async throws -> Void) async {
            do {
                try await body()
                counter.passed += 1
                print("  [PASS] \(name)")
            } catch {
                counter.failed += 1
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
            let beforeDue = try unwrap(try unwrap(store.item(for: added.id)).dueDate)
            store.postponeHomework(id: added.id, byDays: 1)
            let afterDue = try unwrap(try unwrap(store.item(for: added.id)).dueDate)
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

        run("AI 提示词日期表生成与无警告直通 vs ⚠ 冲突/重复/模糊科目校验") {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            let week1Monday = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 0, minute: 0)))
            let now = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12, minute: 0))) // Week 13 Wed
            let scheduleSettings = ScheduleSettings(semesterStartDate: week1Monday, totalWeeks: 20)
            let courses = Course.defaultCourses() // includes 数学, 计算机, 英语, 专业课, 实验实践, 通识选修

            let prompts = AIPlanPromptBuilder.build(
                userInput: "下周三交高数作业，每周六第2大节上创新创业实践",
                focusHint: .balanced,
                courses: courses,
                existingItems: [],
                existingSchedule: [],
                scheduleSettings: scheduleSettings,
                now: now,
                calendar: calendar
            )
            try assertTrue(prompts.systemPrompt.contains("json"), "prompt must include 'json' for DeepSeek JSON Output")
            try assertTrue(prompts.systemPrompt.contains("2026-12-02 (今天, 周三, 第13周)"), "prompt must include today lookup row")
            try assertTrue(prompts.systemPrompt.contains("2026-12-09 (周三, 第14周)"), "prompt must include next Wednesday lookup row")
            try assertTrue(prompts.systemPrompt.contains("10:05–11:45"), "prompt must embed calibrated HUNAU bell schedule")

            // Clean response with exact course match -> zero warnings (qualifies for auto-apply)
            let cleanJSON = """
            ```json
            {
              "homework": [
                {
                  "title": "高数第七章习题",
                  "course": "数学",
                  "due": "2026-12-09T23:59",
                  "priority": "high",
                  "subtasks": ["完成 1–10 题", "导出 PDF"],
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
                  "teacher": "周老师",
                  "startWeek": 1,
                  "endWeek": 16,
                  "parity": "all",
                  "notes": ""
                }
              ],
              "clarifications": ["未写具体时间，默认 23:59 截止"]
            }
            ```
            """

            let cleanDraft = try AIPlanValidator.validate(
                rawJSON: cleanJSON,
                originalInput: "测试输入",
                courses: courses,
                existingItems: [],
                existingSchedule: [],
                scheduleSettings: scheduleSettings,
                now: now,
                calendar: calendar
            )
            try assertTrue(!cleanDraft.hasAnyWarning, "clean draft should have zero warnings for auto-apply")
            try assertEqual(cleanDraft.homework.count, 1)
            try assertEqual(cleanDraft.schedule.count, 1)
            try assertEqual(cleanDraft.schedule[0].startPeriod, 3)
            try assertEqual(cleanDraft.schedule[0].endPeriod, 4)

            // Warning checks: past due, fuzzy course, duplicate homework, schedule conflict vs odd/even non-conflict
            let existingHW = HomeworkItem(
                title: "英语作文",
                courseId: courses[2].id,
                dueDate: try unwrap(AIPlanValidator.parseLocalDate("2026-12-05T23:59", calendar: calendar))
            )
            let existingOddClass = ScheduleEntry(
                courseName: "嵌入式实验",
                weekday: .thursday,
                startPeriod: 3,
                endPeriod: 4,
                startWeek: 1,
                endWeek: 16,
                weekParity: .odd
            )

            let mixedJSON = """
            {
              "homework": [
                {
                  "title": "英语作文",
                  "course": "大学英语",
                  "due": "2026-12-05T18:00",
                  "priority": "medium",
                  "subtasks": []
                },
                {
                  "title": "物理预习报告",
                  "course": "大学物理",
                  "due": "2026-11-30T23:59",
                  "priority": "low"
                }
              ],
              "schedule": [
                {
                  "course": "形势与政策",
                  "weekday": 4,
                  "bigPeriodStart": 2,
                  "bigPeriodEnd": 2,
                  "startWeek": 1,
                  "endWeek": 16,
                  "parity": "even"
                },
                {
                  "course": "数字逻辑",
                  "weekday": 4,
                  "bigPeriodStart": 2,
                  "bigPeriodEnd": 2,
                  "startWeek": 1,
                  "endWeek": 16,
                  "parity": "odd"
                }
              ],
              "clarifications": []
            }
            """

            let mixedDraft = try AIPlanValidator.validate(
                rawJSON: mixedJSON,
                originalInput: "冲突测试",
                courses: courses,
                existingItems: [existingHW],
                existingSchedule: [existingOddClass],
                scheduleSettings: scheduleSettings,
                now: now,
                calendar: calendar
            )
            try assertTrue(mixedDraft.hasAnyWarning, "mixed draft must flag warnings")
            // Homework 0: fuzzy match + duplicate same-day -> unchecked by default
            try assertEqual(mixedDraft.homework[0].isSelected, false)
            try assertEqual(mixedDraft.homework[0].warnings.count, 2)
            // Homework 1: new course + past due -> selected but warned
            try assertEqual(mixedDraft.homework[1].isSelected, true)
            try assertEqual(mixedDraft.homework[1].warnings.count, 2)
            // Schedule 0: even week vs existing odd week -> NO conflict
            try assertEqual(mixedDraft.schedule[0].isSelected, true)
            try assertEqual(mixedDraft.schedule[0].warnings.count, 0)
            // Schedule 1: odd week vs existing odd week -> conflict warning & unchecked
            try assertEqual(mixedDraft.schedule[1].isSelected, false)
            try assertEqual(mixedDraft.schedule[1].warnings.count, 1)
        }

        await runAsync("DeepSeekClient 请求构造、空内容自动重试与错误状态码映射") {
            actor MockTransport: HTTPTransport {
                var recordedRequests: [URLRequest] = []
                var responses: [(Int, String)]

                init(responses: [(Int, String)]) {
                    self.responses = responses
                }

                func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                    recordedRequests.append(request)
                    let next = responses.isEmpty ? (500, "{}") : responses.removeFirst()

                    let data = next.1.data(using: .utf8) ?? Data()
                    let http = HTTPURLResponse(
                        url: request.url!,
                        statusCode: next.0,
                        httpVersion: "HTTP/1.1",
                        headerFields: nil
                    )!
                    return (data, http)
                }

                func requests() -> [URLRequest] {
                    recordedRequests
                }
            }

            // 1. Blank whitespace content on attempt 0 triggers 1 automatic retry per DeepSeek JSON docs
            let validPayload = #"{"choices":[{"message":{"content":"{\"homework\":[{\"title\":\"AI测试作业\",\"course\":\"数学\",\"due\":\"2026-12-10T23:59\",\"priority\":\"high\",\"subtasks\":[\"步骤1\"]}],\"schedule\":[],\"clarifications\":[]}"}}]}"#
            let blankPayload = #"{"choices":[{"message":{"content":"    \n   "}}]}"#
            let mockRetry = MockTransport(responses: [(200, blankPayload), (200, validPayload)])
            let client = DeepSeekClient(transport: mockRetry)

            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            let now = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12, minute: 0)))

            let draft = try await client.parsePlan(
                apiKey: "sk-mock-secret",
                userInput: "明天交数学测试作业",
                model: .flash,
                enableThinking: false,
                courses: Course.defaultCourses(),
                existingItems: [],
                existingSchedule: [],
                scheduleSettings: ScheduleSettings(),
                now: now,
                calendar: calendar
            )
            let sentRequests = await mockRetry.requests()
            try assertEqual(sentRequests.count, 2)
            try assertEqual(draft.homework.first?.title, "AI测试作业")

            let req = try unwrap(sentRequests.first)
            try assertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer sk-mock-secret")
            let bodyObj = try unwrap(JSONSerialization.jsonObject(with: try unwrap(req.httpBody)) as? [String: Any])
            try assertEqual(bodyObj["model"] as? String, "deepseek-flash")
            try assertEqual((bodyObj["thinking"] as? [String: Any])?["type"] as? String, "disabled")
            try assertEqual((bodyObj["response_format"] as? [String: Any])?["type"] as? String, "json_object")

            // 2. HTTP 401 -> invalidAPIKey
            let mock401 = MockTransport(responses: [(401, #"{"error":{"message":"Authentication Fails"}}"#)])
            let client401 = DeepSeekClient(transport: mock401)
            do {
                _ = try await client401.testConnection(apiKey: "sk-bad", model: .flash)
                throw TestFailure(message: "Expected DeepSeekError.invalidAPIKey")
            } catch let err as DeepSeekError {
                try assertEqual(err, .invalidAPIKey)
            }
        }

        run("AI 计划批量部署、一键撤销与旧版 AppSettings 无 aiAssistant 兼容解码") {
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let storeURL = tempDir.appendingPathComponent("ai_apply.json")
            let persistence = PersistenceService(fileURL: storeURL)

            // Verify legacy AppSettings JSON without aiAssistant key still decodes cleanly
            let legacyJSON = """
            {
              "schemaVersion": 2,
              "courses": [{"id": "B6DD47D1-9A4C-4D9D-A624-26B927ED06D3", "name": "数学", "colorHex": "#4DA3FF", "iconName": "function"}],
              "items": [],
              "settings": {
                "pinMode": "floating",
                "glassStyle": "regular",
                "tintPreset": "glacier",
                "appearanceMode": "dark",
                "notificationsEnabled": true,
                "notificationsMuted": false,
                "defaultReminderMinutes": [1440, 120],
                "globalHotKeyEnabled": true,
                "launchAtLoginEnabled": false,
                "sortOrder": "priority",
                "cornerRadius": 24
              }
            }
            """.data(using: .utf8)!

            let decoded = try persistence.decode(data: legacyJSON)
            try assertEqual(decoded.settings.pinMode, .floating)
            try assertEqual(decoded.settings.tintPreset, .glacier)
            try assertEqual(decoded.settings.aiAssistant.enabled, true)
            try assertEqual(decoded.settings.aiAssistant.model, .flash)
            try assertEqual(decoded.settings.aiAssistant.enableThinking, false)
            try assertEqual(decoded.settings.aiAssistant.autoApplyWhenNoWarnings, true)

            let store = HomeworkStore(persistence: persistence)
            store.clearSampleItems()
            let initialCourseCount = store.courses.count

            let draft = AIPlanDraft(
                originalInput: "添加物理实验与周末创业课",
                homework: [
                    AIHomeworkDraft(
                        isSelected: true,
                        title: "物理实验报告",
                        courseResolution: .createNew(name: "大学物理", colorHex: "#F472B6"),
                        dueDate: Date().addingTimeInterval(48 * 3600),
                        priority: .high,
                        subtasks: ["整理实验数据", "绘制作图曲线"]
                    ),
                    AIHomeworkDraft(
                        isSelected: false,
                        title: "未选中的干扰任务",
                        courseResolution: .unassigned,
                        dueDate: Date().addingTimeInterval(72 * 3600)
                    )
                ],
                schedule: [
                    AIScheduleDraft(
                        isSelected: true,
                        courseName: "创新创业实践",
                        weekday: .saturday,
                        startPeriod: 3,
                        endPeriod: 4,
                        location: "创新楼 108",
                        startWeek: 1,
                        endWeek: 16
                    )
                ]
            )

            let receipt = store.applyAIPlanDraft(draft)
            try assertEqual(receipt.addedHomeworkIds.count, 1)
            try assertEqual(receipt.addedScheduleIds.count, 1)
            try assertEqual(receipt.addedCourseIds.count, 1)
            try assertEqual(store.items.count, 1)
            try assertEqual(store.items.first?.subtasks.count, 2)
            try assertEqual(store.scheduleEntries.count, 1)
            try assertEqual(store.courses.count, initialCourseCount + 1)

            // Undo removes newly added items, schedule entries, and orphan new course
            store.undoAIPlanApply(receipt)
            try assertEqual(store.items.count, 0)
            try assertEqual(store.scheduleEntries.count, 0)
            try assertEqual(store.courses.count, initialCourseCount)
        }

        run("AI 短编号定位修改/完成/子任务补丁/删除、冲突自排除与快照无损撤销") {
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let storeURL = tempDir.appendingPathComponent("ai_mutate.json")
            let store = HomeworkStore(persistence: PersistenceService(fileURL: storeURL))
            store.clearSampleItems()

            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            let now = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12, minute: 0)))

            let mathCourse = store.courses[0]
            let hwDue = try unwrap(AIPlanValidator.parseLocalDate("2026-12-04T23:59", calendar: calendar))
            let hw1 = try unwrap(
                store.addHomework(
                    title: "高数定积分习题",
                    courseId: mathCourse.id,
                    dueDate: hwDue,
                    priority: .medium,
                    notes: "教材 P184，保留原备注",
                    subtasks: [Subtask(title: "基础题"), Subtask(title: "证明题")],
                    attachments: [HomeworkAttachment(title: "网课入口", location: "https://example.com", kind: .url)],
                    now: now
                )
            )
            let hw2 = try unwrap(
                store.addHomework(
                    title: "英语作文初稿",
                    courseId: store.courses[2].id,
                    dueDate: hwDue.addingTimeInterval(24 * 3600),
                    priority: .low,
                    now: now
                )
            )

            let sc1 = ScheduleEntry(
                courseName: "数据结构",
                location: "十教北 201",
                teacher: "张老师",
                weekday: .tuesday,
                startPeriod: 1,
                endPeriod: 2,
                startWeek: 1,
                endWeek: 16
            )
            let sc2 = ScheduleEntry(
                courseName: "大学英语",
                location: "八教 305",
                teacher: "李老师",
                weekday: .tuesday,
                startPeriod: 5,
                endPeriod: 6,
                startWeek: 1,
                endWeek: 16
            )
            store.addScheduleEntry(sc1)
            store.addScheduleEntry(sc2)

            let prompts = AIPlanPromptBuilder.build(
                userInput: "把高数推迟两天调成高优、完成基础题并加个提交PDF步骤，英语作文标为已完成，数据结构教室改到十一教南305",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: store.scheduleEntries,
                scheduleSettings: store.scheduleSettings,
                now: now,
                calendar: calendar
            )
            try assertEqual(prompts.referenceIndex.homeworkByRef["H1"]?.id, hw1.id)
            try assertEqual(prompts.referenceIndex.homeworkByRef["H2"]?.id, hw2.id)
            try assertEqual(prompts.referenceIndex.scheduleByRef["S1"]?.id, sc1.id)
            try assertEqual(prompts.referenceIndex.scheduleByRef["S2"]?.id, sc2.id)

            // 1. Clean 2-item update via exact ref IDs (0 warnings, preserves existing notes & attachments)
            let updateJSON = """
            {
              "homework": [],
              "schedule": [],
              "homeworkUpdates": [
                {
                  "ref": "H1",
                  "targetTitle": "高数定积分习题",
                  "action": "update",
                  "postponeDays": 2,
                  "priority": "high",
                  "addSubtasks": ["提交 PDF"],
                  "completeSubtasks": ["基础题"],
                  "removeSubtasks": [],
                  "reason": "顺延两天并更新子任务"
                }
              ],
              "scheduleUpdates": [
                {
                  "ref": "S1",
                  "targetCourse": "数据结构",
                  "action": "update",
                  "location": "十一教南 305",
                  "reason": "变更教室"
                }
              ],
              "clarifications": []
            }
            """

            let cleanUpdateDraft = try AIPlanValidator.validate(
                rawJSON: updateJSON,
                originalInput: "测试修改",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: store.scheduleEntries,
                scheduleSettings: store.scheduleSettings,
                referenceIndex: prompts.referenceIndex,
                now: now,
                calendar: calendar
            )
            try assertTrue(!cleanUpdateDraft.hasAnyWarning, "clean 2-item ref-matched updates without delete/conflict should have 0 warnings")
            try assertEqual(cleanUpdateDraft.homeworkUpdates.count, 1)
            try assertEqual(cleanUpdateDraft.scheduleUpdates.count, 1)

            let receipt = store.applyAIPlanDraft(cleanUpdateDraft, now: now)
            try assertEqual(receipt.updatedHomeworkTitles.count, 1)
            try assertEqual(receipt.updatedScheduleNames.count, 1)

            let modifiedHW1 = try unwrap(store.item(for: hw1.id))
            try assertEqual(modifiedHW1.priority, .high)
            try assertEqual(modifiedHW1.notes, "教材 P184，保留原备注")
            try assertEqual(modifiedHW1.attachments.count, 1)
            try assertEqual(modifiedHW1.subtasks.count, 3)
            try assertEqual(modifiedHW1.subtasks[0].isCompleted, true)
            try assertEqual(modifiedHW1.subtasks[2].title, "提交 PDF")
            let modifiedDue = try unwrap(modifiedHW1.dueDate)
            try assertTrue(modifiedDue > hwDue, "postponeDays should move dueDate forward")

            let modifiedSC1 = try unwrap(store.scheduleEntry(for: sc1.id))
            try assertEqual(modifiedSC1.location, "十一教南 305")
            try assertEqual(modifiedSC1.teacher, "张老师")

            // 2. Snapshot Undo must revert every single field, subtask & schedule entry identically
            store.undoAIPlanApply(receipt)
            let restoredHW1 = try unwrap(store.item(for: hw1.id))
            try assertEqual(restoredHW1.priority, .medium)
            try assertEqual(restoredHW1.dueDate, hwDue)
            try assertEqual(restoredHW1.subtasks.count, 2)
            try assertEqual(restoredHW1.subtasks[0].isCompleted, false)
            try assertEqual(try unwrap(store.scheduleEntry(for: sc1.id)).location, "十教北 201")

            // 2b. Bulk (>2) updates trigger safety review warning, and completing hw2 also works cleanly
            let bulkJSON = """
            {
              "homeworkUpdates": [
                {"ref": "H1", "action": "update", "priority": "high"},
                {"ref": "H2", "action": "complete", "reason": "已完成"}
              ],
              "scheduleUpdates": [
                {"ref": "S1", "action": "update", "location": "十一教南 306"}
              ]
            }
            """
            let bulkDraft = try AIPlanValidator.validate(
                rawJSON: bulkJSON,
                originalInput: "批量修改",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: store.scheduleEntries,
                scheduleSettings: store.scheduleSettings,
                referenceIndex: prompts.referenceIndex,
                now: now,
                calendar: calendar
            )
            try assertTrue(bulkDraft.hasAnyWarning, "bulk (>2) mutations should trigger confirmation warning")
            let bulkReceipt = store.applyAIPlanDraft(bulkDraft, now: now)
            try assertEqual(try unwrap(store.item(for: hw2.id)).isCompleted, true)
            store.undoAIPlanApply(bulkReceipt)
            try assertEqual(try unwrap(store.item(for: hw2.id)).isCompleted, false)

            // 3. Safety checks: delete always triggers ⚠, schedule update moving onto sc2 detects conflict, deleting preserves snapshot undo
            let riskyJSON = """
            {
              "homeworkUpdates": [
                {
                  "ref": "H2",
                  "action": "delete",
                  "reason": "不需要了"
                }
              ],
              "scheduleUpdates": [
                {
                  "ref": "S1",
                  "action": "update",
                  "weekday": 2,
                  "bigPeriodStart": 3,
                  "bigPeriodEnd": 3,
                  "reason": "尝试调到周二第3大节"
                }
              ]
            }
            """
            let riskyDraft = try AIPlanValidator.validate(
                rawJSON: riskyJSON,
                originalInput: "删除和冲突调课",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: store.scheduleEntries,
                scheduleSettings: store.scheduleSettings,
                referenceIndex: prompts.referenceIndex,
                now: now,
                calendar: calendar
            )
            try assertTrue(riskyDraft.hasAnyWarning, "delete and conflict must trigger warnings")
            try assertEqual(riskyDraft.homeworkUpdates[0].isSelected, true)
            try assertEqual(riskyDraft.homeworkUpdates[0].warnings.count, 1)
            try assertEqual(riskyDraft.scheduleUpdates[0].isSelected, false)
            try assertEqual(riskyDraft.scheduleUpdates[0].warnings.count, 1)

            // Confirm deleting hw2, then undo to prove deleted item comes back intact
            let deleteReceipt = store.applyAIPlanDraft(riskyDraft, now: now)
            try assertEqual(deleteReceipt.deletedHomeworkTitles, ["英语作文初稿"])
            try assertEqual(store.item(for: hw2.id), nil)
            store.undoAIPlanApply(deleteReceipt)
            try assertEqual(store.item(for: hw2.id)?.title, "英语作文初稿")
        }

        run("手动条目识别强化：相似度防重与转更新、ref 交叉校验及自定义提醒修改") {
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let store = HomeworkStore(persistence: PersistenceService(fileURL: tempDir.appendingPathComponent("sim.json")))
            store.clearSampleItems()

            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            let now = try unwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 17, minute: 30)))

            let manualDue = try unwrap(AIPlanValidator.parseLocalDate("2026-12-05T23:59", calendar: calendar))
            let manualEvent = try unwrap(
                store.addHomework(
                    title: "12月5日金岸食堂，暖冬计划，加志愿时长",
                    courseId: store.courses[4].id,
                    dueDate: manualDue,
                    priority: .medium,
                    notes: "手动设置",
                    now: now
                )
            )
            let chapter6 = try unwrap(
                store.addHomework(
                    title: "高数第6章习题",
                    courseId: store.courses[0].id,
                    dueDate: manualDue.addingTimeInterval(24 * 3600),
                    now: now
                )
            )

            let prompts = AIPlanPromptBuilder.build(
                userInput: "暖冬计划改为15:30开始18:30结束，提前3小时提醒",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: [],
                scheduleSettings: store.scheduleSettings,
                now: now,
                calendar: calendar
            )
            // User prompt now carries the active ref index directly beside user instructions + notes
            try assertTrue(prompts.userPrompt.contains("[H1] 12月5日金岸食堂，暖冬计划，加志愿时长"), "userPrompt must inline H1")
            try assertTrue(prompts.userPrompt.contains("备注：手动设置"), "prompt must expose existing notes")
            try assertEqual(prompts.referenceIndex.homeworkByRef["H2"]?.id, chapter6.id)

            // 1. If AI mistakenly emits a renamed NEW homework instead of updating manualEvent, validator catches similarity & stops silent duplicate
            let accidentalDuplicateJSON = """
            {
              "homework": [
                {
                  "title": "暖冬计划（金岸食堂，加志愿时长）",
                  "course": "实验实践",
                  "due": "2026-12-05T18:30",
                  "priority": "medium",
                  "notes": "开始时间15:30，结束时间18:30",
                  "reminderMinutes": [180, 30]
                },
                {
                  "title": "高数第7章习题",
                  "course": "数学",
                  "due": "2026-12-09T23:59",
                  "priority": "medium"
                }
              ],
              "homeworkUpdates": []
            }
            """
            var dupDraft = try AIPlanValidator.validate(
                rawJSON: accidentalDuplicateJSON,
                originalInput: "暖冬计划改为15:30到18:30，并新增高数第7章习题",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: [],
                scheduleSettings: store.scheduleSettings,
                referenceIndex: prompts.referenceIndex,
                notificationsMuted: true,
                now: now,
                calendar: calendar
            )
            // First item matched similar manualEvent -> flags warning; second item (第7章 vs 第6章) has 0 warnings!
            try assertTrue(dupDraft.hasAnyWarning, "similar manual item must flag review warning instead of silently duplicating")
            try assertEqual(dupDraft.homework[0].similarExistingItem?.id, manualEvent.id)
            try assertEqual(dupDraft.homework[0].customReminderMinutes, [180, 30])
            try assertEqual(dupDraft.homework[1].similarExistingItem, nil)
            try assertEqual(dupDraft.homework[1].warnings.count, 0)
            try assertTrue(dupDraft.clarifications.contains { $0.contains("静音") }, "must warn when notificationsMuted is true")

            // 1-click convert in review UI merges onto manualEvent cleanly without leaving duplicates
            let convertedUpdate = dupDraft.homework.removeFirst().convertedToUpdate(targeting: manualEvent, courses: store.courses)
            dupDraft.homeworkUpdates.append(convertedUpdate)
            let convertReceipt = store.applyAIPlanDraft(dupDraft, now: now)
            try assertEqual(store.items.count, 3) // manualEvent (updated) + chapter6 + 高数第7章习题
            try assertEqual(convertReceipt.updatedHomeworkTitles, ["暖冬计划（金岸食堂，加志愿时长）"])
            try assertEqual(convertReceipt.homeworkTitles, ["高数第7章习题"])
            let updatedManual = try unwrap(store.item(for: manualEvent.id))
            try assertEqual(updatedManual.customReminderMinutes, [180, 30])
            try assertEqual(updatedManual.notes, "开始时间15:30，结束时间18:30")

            // Undo restores original manual title & nil reminder
            store.undoAIPlanApply(convertReceipt)
            let reverted = try unwrap(store.item(for: manualEvent.id))
            try assertEqual(reverted.title, "12月5日金岸食堂，暖冬计划，加志愿时长")
            try assertEqual(reverted.customReminderMinutes, nil)

            // 2. Contradictory ref ("H2" chapter6) + targetTitle ("暖冬计划") resolves to manualEvent with ambiguity warning
            let mismatchRefJSON = """
            {
              "homeworkUpdates": [
                {
                  "ref": "H2",
                  "targetTitle": "暖冬计划",
                  "action": "update",
                  "muteReminder": true,
                  "reason": "静音该条通知"
                }
              ]
            }
            """
            let resolvedMismatch = try AIPlanValidator.validate(
                rawJSON: mismatchRefJSON,
                originalInput: "把暖冬计划的通知关掉",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: [],
                scheduleSettings: store.scheduleSettings,
                referenceIndex: prompts.referenceIndex,
                now: now,
                calendar: calendar
            )
            try assertEqual(resolvedMismatch.homeworkUpdates.first?.originalItem.id, manualEvent.id)
            try assertTrue(resolvedMismatch.hasAnyWarning, "hallucinated ref cross-check mismatch must warn")
            try assertEqual(resolvedMismatch.homeworkUpdates.first?.updatedCustomReminderMinutes, [])
        }

        run("Optional Start & Due Times, Display Formatting, AI Start/Due Parsing & Legacy Decode") {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            let baseNow = try unwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12, minute: 0)))

            // 1. Display text & start-only / unset urgency & reminders
            try assertEqual(UrgencyCalculator.timeDisplayText(nil, now: baseNow, calendar: cal), "未设置")

            let startOnlyDate = try unwrap(cal.date(byAdding: .hour, value: 3, to: baseNow))
            let startOnlyItem = HomeworkItem(
                title: "志愿者培训",
                startDate: startOnlyDate,
                dueDate: nil,
                customReminderMinutes: [30]
            )
            try assertEqual(startOnlyItem.effectiveTargetDate, startOnlyDate)
            let startCountdown = UrgencyCalculator.countdownText(for: startOnlyItem, now: baseNow)
            try assertTrue(startCountdown.hasPrefix("距开始"), "expected 距开始 prefix, got \(startCountdown)")

            let reminderSettings = AppSettings(
                notificationsEnabled: true,
                notificationsMuted: false,
                defaultReminderMinutes: [60]
            )
            let startOnlyReminders = ReminderScheduler.plannedReminders(
                items: [startOnlyItem],
                courses: [],
                settings: reminderSettings,
                now: baseNow
            )
            try assertEqual(startOnlyReminders.count, 1)
            try assertTrue(startOnlyReminders[0].body.contains("距离开始"), "expected 距离开始 body, got \(startOnlyReminders[0].body)")

            let unsetItem = HomeworkItem(title: "长期开放练习", startDate: nil, dueDate: nil)
            try assertEqual(unsetItem.effectiveTargetDate, nil)
            try assertEqual(UrgencyCalculator.bucket(for: unsetItem, now: baseNow, calendar: cal), .later)
            try assertEqual(UrgencyCalculator.urgency(for: unsetItem, now: baseNow), .comfortable)
            try assertEqual(UrgencyCalculator.countdownText(for: unsetItem, now: baseNow), "未设时间")
            try assertTrue(
                ReminderScheduler.plannedReminders(items: [unsetItem], courses: [], settings: reminderSettings, now: baseNow).isEmpty,
                "item without start or due should produce no reminders"
            )

            // 2. Legacy HomeworkItem JSON without startDate decodes cleanly
            let legacyJSON = """
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "title": "旧版数据作业",
              "dueDate": 818164800,
              "priority": 1,
              "isCompleted": false,
              "notes": "",
              "subtasks": [],
              "attachments": [],
              "createdAt": 818160000
            }
            """
            let decodedLegacy = try JSONDecoder().decode(HomeworkItem.self, from: Data(legacyJSON.utf8))
            try assertEqual(decodedLegacy.startDate, nil)
            try assertTrue(decodedLegacy.dueDate != nil, "legacy item dueDate should remain decoded")

            // 3. AI Validator parses start + due, start-only, reversed time warning, and clearStart/clearDue
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let store = HomeworkStore(persistence: PersistenceService(fileURL: tempDir.appendingPathComponent("start_due.json")), now: baseNow)
            store.clearSampleItems()
            let course = try unwrap(store.courses.first)
            let existingDue = try unwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 23, minute: 59)))
            let existing = try unwrap(
                store.addHomework(
                    title: "暖冬计划",
                    courseId: course.id,
                    startDate: nil,
                    dueDate: existingDue,
                    now: baseNow
                )
            )

            let prompts = AIPlanPromptBuilder.build(
                userInput: "明天15:30到18:30参加暖冬计划，新增高数复习12月6日9点开始不设截止",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: [],
                scheduleSettings: store.scheduleSettings,
                now: baseNow,
                calendar: cal
            )
            try assertTrue(prompts.userPrompt.contains("开始：未设置"), "prompt context must surface 开始：未设置")
            try assertTrue(prompts.userPrompt.contains("截止："), "prompt context must surface 截止：")

            let aiJSON = """
            {
              "homework": [
                {
                  "title": "高数复习（不设截止）",
                  "course": "高等数学",
                  "start": "2026-12-06 09:00",
                  "due": null,
                  "priority": "medium"
                },
                {
                  "title": "起止倒置测试",
                  "course": "高等数学",
                  "start": "2026-12-05 18:00",
                  "due": "2026-12-05 15:00",
                  "priority": "low"
                }
              ],
              "homeworkUpdates": [
                {
                  "ref": "H1",
                  "action": "update",
                  "start": "2026-12-05 15:30",
                  "due": "2026-12-05 18:30",
                  "reason": "补全活动起止时间"
                }
              ]
            }
            """
            let validated = try AIPlanValidator.validate(
                rawJSON: aiJSON,
                originalInput: "test",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: [],
                scheduleSettings: store.scheduleSettings,
                referenceIndex: prompts.referenceIndex,
                now: baseNow,
                calendar: cal
            )
            try assertEqual(validated.homework.count, 2)
            let hwStartOnly = validated.homework[0]
            try assertEqual(hwStartOnly.startDate, cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 9, minute: 0)))
            try assertEqual(hwStartOnly.dueDate, nil)

            let hwReversed = validated.homework[1]
            try assertTrue(hwReversed.warnings.contains { $0.message.contains("早于开始时间") }, "reversed start/due must emit warning")

            let upd = try unwrap(validated.homeworkUpdates.first)
            try assertEqual(upd.updatedStartDate, cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 15, minute: 30)))
            try assertEqual(upd.updatedDueDate, cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 18, minute: 30)))
            let summaryText = upd.changeSummaryLines(courses: store.courses).joined(separator: " | ")
            try assertTrue(summaryText.contains("开始时间"), "expected 开始时间 in summary, got \(summaryText)")
            try assertTrue(summaryText.contains("截止时间"), "expected 截止时间 in summary, got \(summaryText)")

            let clearDueJSON = """
            {
              "homeworkUpdates": [
                {
                  "ref": "H1",
                  "action": "update",
                  "start": "2026-12-05 15:30",
                  "clearDue": true,
                  "reason": "改为只保留开始时间"
                }
              ]
            }
            """
            let clearedDraft = try AIPlanValidator.validate(
                rawJSON: clearDueJSON,
                originalInput: "clear due",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: [],
                scheduleSettings: store.scheduleSettings,
                referenceIndex: prompts.referenceIndex,
                now: baseNow,
                calendar: cal
            )
            let clearReceipt = store.applyAIPlanDraft(clearedDraft, now: baseNow)
            let updatedExisting = try unwrap(store.item(for: existing.id))
            try assertEqual(updatedExisting.startDate, cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 15, minute: 30)))
            try assertEqual(updatedExisting.dueDate, nil)

            store.undoAIPlanApply(clearReceipt)
            let undoneExisting = try unwrap(store.item(for: existing.id))
            try assertEqual(undoneExisting.startDate, nil)
            try assertEqual(undoneExisting.dueDate, existingDue)
        }

        run("Schedule Agenda Placement (Big vs Small), Location Persistence, Bidirectional Conflicts & AI Adaptation") {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            // Semester Monday = 2026-11-30 (Week 1). Friday 2026-12-04 is Week 1, weekday .friday (5).
            let semesterMonday = try unwrap(cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 0, minute: 0)))
            let scheduleSettings = ScheduleSettings(
                semesterStartDate: semesterMonday,
                totalWeeks: 16,
                showWeekend: true,
                showInactiveCourses: true,
                preClassReminderEnabled: false,
                preClassReminderMinutes: 15,
                periodSlots: PeriodSlot.hunauDefaultSlots(),
                periodDisplayMode: .big
            )

            let fridayDay = try unwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 0, minute: 0)))
            let warmupStart = try unwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 15, minute: 30)))
            let warmupEnd = try unwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 18, minute: 30)))
            let midnightDeadline = try unwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 23, minute: 59)))
            let doneEventStart = try unwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 10, minute: 10)))

            let warmupEvent = HomeworkItem(
                title: "暖冬计划",
                startDate: warmupStart,
                dueDate: warmupEnd,
                location: "金岸食堂",
                notes: "加志愿时长"
            )
            let homeworkOnly = HomeworkItem(
                title: "普通23:59作业",
                startDate: nil,
                dueDate: midnightDeadline,
                location: ""
            )
            let completedEvent = HomeworkItem(
                title: "已完成上午活动",
                startDate: doneEventStart,
                dueDate: doneEventStart.addingTimeInterval(3600),
                isCompleted: true
            )

            // 1. Legacy JSON without location decodes cleanly to ""
            let legacyJSON = """
            {
              "id": "22222222-2222-2222-2222-222222222222",
              "title": "旧版日程",
              "dueDate": 818164800
            }
            """
            let decodedLegacy = try JSONDecoder().decode(HomeworkItem.self, from: Data(legacyJSON.utf8))
            try assertEqual(decodedLegacy.location, "")

            // 2. Placement mapping: 15:30–18:30 covers Small periods 6..8, snaps in Big mode to periods 5..8
            let placements = ScheduleCalculator.agendaPlacements(
                for: fridayDay,
                items: [warmupEvent, homeworkOnly, completedEvent],
                settings: scheduleSettings,
                calendar: cal
            )
            try assertEqual(placements.count, 1, "completed items and 23:59 deadlines should not crowd class periods")
            let p = try unwrap(placements.first)
            try assertEqual(p.smallStartPeriod, 6)
            try assertEqual(p.smallEndPeriod, 8)
            try assertEqual(p.bigStartPeriod, 5)
            try assertEqual(p.bigEndPeriod, 8)
            try assertEqual(p.timeText, "15:30–18:30")
            try assertEqual(p.item.location, "金岸食堂")

            // 3. Bidirectional conflicts:
            // Period 5 class (14:30-15:15) should NOT conflict with 15:30-18:30
            let period5Course = ScheduleEntry(
                courseName: "毛概",
                location: "十教101",
                weekday: .friday,
                startPeriod: 5,
                endPeriod: 5,
                startWeek: 1,
                endWeek: 16
            )
            try assertTrue(
                ScheduleCalculator.conflictsForHomework(warmupEvent, scheduleEntries: [period5Course], settings: scheduleSettings, calendar: cal).isEmpty,
                "14:30-15:15 class must not conflict with 15:30-18:30 event"
            )

            // Even-week-only Period 5-6 course MUST NOT conflict on Week 1 (odd)
            let evenWeekCourse = ScheduleEntry(
                courseName: "双周实验",
                weekday: .friday,
                startPeriod: 5,
                endPeriod: 6,
                startWeek: 1,
                endWeek: 16,
                weekParity: .even
            )
            try assertTrue(
                ScheduleCalculator.conflictsForHomework(warmupEvent, scheduleEntries: [evenWeekCourse], settings: scheduleSettings, calendar: cal).isEmpty,
                "even-week course should not conflict with Week 1 event"
            )

            // Active Friday Period 5-6 course (14:30-16:10) overlaps 15:30-18:30!
            let overlappingCourse = ScheduleEntry(
                courseName: "Python程序设计",
                location: "机房402",
                weekday: .friday,
                startPeriod: 5,
                endPeriod: 6,
                startWeek: 1,
                endWeek: 16,
                weekParity: .all
            )
            let hwConflicts = ScheduleCalculator.conflictsForHomework(
                warmupEvent,
                scheduleEntries: [overlappingCourse],
                settings: scheduleSettings,
                calendar: cal
            )
            try assertEqual(hwConflicts.count, 1)
            try assertEqual(hwConflicts[0].entry.id, overlappingCourse.id)

            let scConflicts = ScheduleCalculator.conflictsForScheduleEntry(
                overlappingCourse,
                items: [warmupEvent, homeworkOnly, completedEvent],
                settings: scheduleSettings,
                calendar: cal
            )
            try assertEqual(scConflicts.count, 1)
            try assertEqual(scConflicts[0].homework.id, warmupEvent.id)

            // 4. AI location extraction, persistence, and bidirectional conflict blocking
            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let store = HomeworkStore(persistence: PersistenceService(fileURL: tempDir.appendingPathComponent("ai_sched.json")), now: warmupStart)
            store.clearSampleItems()
            store.updateScheduleSettings { $0 = scheduleSettings }
            store.addScheduleEntry(overlappingCourse)

            let baseNow = try unwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12, minute: 0)))
            let prompts = AIPlanPromptBuilder.build(
                userInput: "今天下午15:30到18:30去金岸食堂参加暖冬计划，周日上午10:05到11:45去体育馆打羽毛球",
                courses: store.courses,
                existingItems: [warmupEvent],
                existingSchedule: store.scheduleEntries,
                scheduleSettings: store.scheduleSettings,
                now: baseNow,
                calendar: cal
            )
            try assertTrue(prompts.userPrompt.contains("地点：金岸食堂"), "prompt must expose item location")

            let crossConflictJSON = """
            {
              "homework": [
                {
                  "title": "周五临时讲座",
                  "start": "2026-12-04T15:30",
                  "due": "2026-12-04T17:00",
                  "location": "大礼堂",
                  "priority": "medium"
                },
                {
                  "title": "周末羽毛球",
                  "start": "2026-12-06T10:05",
                  "due": "2026-12-06T11:45",
                  "location": "体育馆",
                  "priority": "low"
                }
              ],
              "schedule": [
                {
                  "course": "羽毛球选修",
                  "weekday": 7,
                  "bigPeriodStart": 2,
                  "bigPeriodEnd": 2,
                  "location": "体育馆"
                }
              ]
            }
            """
            let validated = try AIPlanValidator.validate(
                rawJSON: crossConflictJSON,
                originalInput: "conflict test",
                courses: store.courses,
                existingItems: store.items,
                existingSchedule: store.scheduleEntries,
                scheduleSettings: store.scheduleSettings,
                referenceIndex: prompts.referenceIndex,
                now: baseNow,
                calendar: cal
            )
            try assertTrue(validated.hasAnyWarning, "cross conflicts must surface warnings to trigger confirmation sheet")
            try assertEqual(validated.homework[0].location, "大礼堂")
            try assertEqual(validated.homework[0].isSelected, false, "Friday lecture conflicting with Python must default unselected")
            try assertTrue(
                validated.homework[0].warnings.contains { $0.message.contains("Python程序设计") && $0.isBlockingByDefault },
                "expected blocking conflict warning mentioning Python程序设计"
            )
            // Both weekend badminton event & new weekend course inside same batch mutually detect conflict!
            try assertEqual(validated.homework[1].isSelected, false, "weekend event colliding with batch course must warn & unselect")
            try assertEqual(validated.schedule[0].isSelected, false, "new weekend course colliding with batch event must warn & unselect")

            // Confirming & applying preserves location and Undo cleans up
            var approved = validated
            approved.homework[1].isSelected = true
            let receipt = store.applyAIPlanDraft(approved, now: baseNow)
            let savedBadminton = try unwrap(store.items.first { $0.title == "周末羽毛球" })
            try assertEqual(savedBadminton.location, "体育馆")
            store.undoAIPlanApply(receipt)
            try assertTrue(!store.items.contains { $0.id == savedBadminton.id }, "undo should remove AI-added agenda item")
        }

        print("Test Summary: \(counter.passed) passed, \(counter.failed) failed.")
        if counter.failed > 0 {
            exit(1)
        }
    }
}
