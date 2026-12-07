import Foundation
import HunauWorksCore
import Security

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

        // MARK: - HUNAU Edu Sync & Timetable Parser Tests

        run("教务同步配置向后兼容解码、零凭据持久化与学期推荐") {
            let legacyV2WithoutEduSync = """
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
                "showWeekend": true,
                "showInactiveCourses": true,
                "preClassReminderEnabled": false,
                "preClassReminderMinutes": 15,
                "periodSlots": [],
                "periodDisplayMode": "big",
                "drawerWidth": 700
              }
            }
            """.data(using: .utf8)!

            let tempDir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let storeURL = tempDir.appendingPathComponent("edu_compat.json")
            let persistence = PersistenceService(fileURL: storeURL)

            let decoded = try persistence.decode(data: legacyV2WithoutEduSync)
            try assertEqual(decoded.scheduleSettings.eduSync.portalURLString, "http://jwxt.hunau.edu.cn/jsxsd/")
            try assertEqual(decoded.scheduleSettings.eduSync.semesterTerm, "")
            try assertEqual(decoded.scheduleSettings.eduSync.lastSyncedAt, nil)

            // Round-trip persistence must only write non-secret EduSyncConfig fields
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let store = HomeworkStore(persistence: persistence, now: now)
            store.updateScheduleSettings {
                $0.eduSync = EduSyncConfig(
                    portalURLString: "http://jwxt.hunau.edu.cn/jsxsd/",
                    semesterTerm: "2026-2027-1",
                    lastSyncedAt: now
                )
            }
            let rawJSON = try String(contentsOf: storeURL, encoding: .utf8)
            try assertTrue(rawJSON.contains("2026-2027-1"), "eduSync semesterTerm should persist")
            try assertTrue(!rawJSON.contains("password"), "store.json must NEVER contain password fields")
            try assertTrue(!rawJSON.contains("studentId"), "store.json must NEVER contain studentId fields")

            let reloaded = HomeworkStore(persistence: persistence, now: now)
            try assertEqual(reloaded.scheduleSettings.eduSync.semesterTerm, "2026-2027-1")
            try assertEqual(reloaded.scheduleSettings.eduSync.portalURLString, EduSyncConfig.defaultPortalURLString)

            // Credentials description must redact sensitive data
            let creds = EduCredentials(studentId: "202340123456", password: "SuperSecretPassword!")
            let desc = String(describing: creds)
            try assertTrue(!desc.contains("202340123456"), "credentials description must redact studentId")
            try assertTrue(!desc.contains("SuperSecretPassword!"), "credentials description must redact password")

            // Semester term suggestions for Fall, January, and Spring dates
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            let oct2026 = try unwrap(cal.date(from: DateComponents(year: 2026, month: 10, day: 15)))
            let fallOptions = EduSyncConfig.suggestedSemesterTerms(reference: oct2026, calendar: cal)
            try assertEqual(fallOptions.first(where: \.isCurrent)?.id, "2026-2027-1")
            try assertTrue(fallOptions.contains { $0.id == "2026-2027-2" }, "should suggest upcoming spring term")
            try assertTrue(fallOptions.contains { $0.id == "2025-2026-2" }, "should suggest prior spring term")

            let jan2027 = try unwrap(cal.date(from: DateComponents(year: 2027, month: 1, day: 10)))
            let janOptions = EduSyncConfig.suggestedSemesterTerms(reference: jan2027, calendar: cal)
            try assertEqual(janOptions.first(where: \.isCurrent)?.id, "2026-2027-1")

            let apr2027 = try unwrap(cal.date(from: DateComponents(year: 2027, month: 4, day: 10)))
            let springOptions = EduSyncConfig.suggestedSemesterTerms(reference: apr2027, calendar: cal)
            try assertEqual(springOptions.first(where: \.isCurrent)?.id, "2026-2027-2")
        }

        run("EduCrypto RSA-1024 SPKI 加密往返、AES-CBC NIST KAT 与强智编码 KAT") {
            // Helper to wrap PKCS#1 RSAPublicKey DER into X.509 SubjectPublicKeyInfo (SPKI) DER
            func wrapPKCS1ToSPKI(_ pkcs1: Data) -> Data {
                func derLen(_ n: Int) -> Data {
                    if n < 0x80 { return Data([UInt8(n)]) }
                    var len = n
                    var bytes: [UInt8] = []
                    while len > 0 { bytes.insert(UInt8(len & 0xFF), at: 0); len >>= 8 }
                    return Data([UInt8(0x80 | bytes.count)]) + Data(bytes)
                }
                // rsaEncryption OID 1.2.840.113549.1.1.1 + NULL
                let algId = Data([0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00])
                var bitStringBody = Data([0x00])
                bitStringBody.append(pkcs1)
                var bitString = Data([0x03])
                bitString.append(derLen(bitStringBody.count))
                bitString.append(bitStringBody)
                var seqBody = Data()
                seqBody.append(algId)
                seqBody.append(bitString)
                var spki = Data([0x30])
                spki.append(derLen(seqBody.count))
                spki.append(seqBody)
                return spki
            }

            // Generate ephemeral in-memory RSA-1024 keypair (never stored in Keychain)
            let keyParams: [CFString: Any] = [
                kSecAttrKeyType: kSecAttrKeyTypeRSA,
                kSecAttrKeySizeInBits: 1024,
                kSecAttrIsPermanent: false
            ]
            var keyErr: Unmanaged<CFError>?
            let privateKey = try unwrap(SecKeyCreateRandomKey(keyParams as CFDictionary, &keyErr), "failed to generate RSA-1024 key")
            let publicKey = try unwrap(SecKeyCopyPublicKey(privateKey), "failed to derive RSA public key")
            var exportErr: Unmanaged<CFError>?
            let pkcs1DER = try unwrap(SecKeyCopyExternalRepresentation(publicKey, &exportErr) as Data?, "failed to export PKCS#1 DER")
            let spkiDER = wrapPKCS1ToSPKI(pkcs1DER)

            // Format with 64-char newlines matching HUNAU CIMS `othertype` publicKey string
            let rawB64 = spkiDER.base64EncodedString()
            var multilineB64 = ""
            for (idx, ch) in rawB64.enumerated() {
                multilineB64.append(ch)
                if (idx + 1) % 64 == 0 { multilineB64.append("\n") }
            }
            multilineB64.append("\n")

            let encryptedBase64 = try EduCrypto.encryptCIMSPassword(
                password: "MyP@ss|2026",
                token: "tok_998877",
                publicKeyBase64: multilineB64
            )
            let cipherData = try unwrap(Data(base64Encoded: encryptedBase64), "expected valid base64 ciphertext")
            try assertEqual(cipherData.count, 128, "RSA-1024 block size should be 128 bytes")

            var decErr: Unmanaged<CFError>?
            let decryptedData = try unwrap(
                SecKeyCreateDecryptedData(privateKey, .rsaEncryptionPKCS1, cipherData as CFData, &decErr) as Data?,
                "private key decryption must succeed"
            )
            try assertEqual(String(data: decryptedData, encoding: .utf8), "MyP@ss|2026|tok_998877")

            // Direct modulus+exponent DER builder test
            let reconstructedKey = try EduCrypto.createRSAPublicKey(fromBase64DER: pkcs1DER.base64EncodedString())
            let cipher2 = try EduCrypto.rsaEncryptPKCS1(plaintext: Data("hello-hunau".utf8), publicKey: reconstructedKey)
            let dec2 = try unwrap(SecKeyCreateDecryptedData(privateKey, .rsaEncryptionPKCS1, cipher2 as CFData, &decErr) as Data?)
            try assertEqual(String(data: dec2, encoding: .utf8), "hello-hunau")

            // NIST SP 800-38A AES-128-CBC KAT
            func hexData(_ hex: String) -> Data {
                var data = Data()
                var idx = hex.startIndex
                while idx < hex.endIndex {
                    let next = hex.index(idx, offsetBy: 2)
                    if let byte = UInt8(hex[idx..<next], radix: 16) { data.append(byte) }
                    idx = next
                }
                return data
            }
            let aesKey = hexData("2b7e151628aed2a6abf7158809cf4f3c")
            let aesIV = hexData("000102030405060708090a0b0c0d0e0f")
            let aesPlain = hexData("6bc1bee22e409f96e93d7e117393172a")
            let expectedFirstBlock = hexData("7649abac8119b246cee98e9b12e9197d")
            let aesCipher = try EduCrypto.aesCBCEncrypt(plaintext: aesPlain, key: aesKey, iv: aesIV)
            try assertEqual(Data(aesCipher.prefix(16)), expectedFirstBlock, "AES-128-CBC NIST first block mismatch")
            let aesDecrypted = try EduCrypto.aesCBCDecrypt(ciphertext: aesCipher, key: aesKey, iv: aesIV)
            try assertEqual(aesDecrypted, aesPlain)

            // 强智 fallback encoders KAT
            try assertEqual(
                EduCrypto.encodeQiangzhiJsxsdCredentials(account: "20230001", password: "abc"),
                "MjAyMzAwMDE=%%%YWJj"
            )
            try assertEqual(
                EduCrypto.encodeQiangzhiSessInterleaved(
                    account: "123",
                    password: "45",
                    scode: "ABCDEFGHIJ",
                    sxh: "21011000"
                ),
                "1AB2C3%D%E%45"
            )
        }

        run("CIMS 登录页解析、转义斜杠、灵活 Int/String 状态解码与会话失效检测") {
            let casHTML = #"""
            <!DOCTYPE html>
            <html><body>
            <form id="cims_form" method="post" action="https://sso.hunau.edu.cn/cas/login">
              <input type="hidden" name="execution" value="e1s1_token_xyz==" />
              <input value="login" name="_eventId" type="hidden" />
              <input type="hidden" name="geolocation" value="" />
              <input type="hidden" name="username" value="aaaaaaa" />
            </form>
            <script>
            CIMS.init({
              "host": "https:\/\/sso.hunau.edu.cn\/authn",
              "postaction": "https:\/\/sso.hunau.edu.cn\/cas\/login",
              "postArgument": "signedCimsResponse",
              "sig_request": "XD|cimsPayload|12345:APP|appPayload|67890"
            });
            </script>
            </body></html>
            """#

            let parsed = try EduTimetableParser.parseCIMSLoginPage(html: casHTML)
            try assertEqual(parsed.execution, "e1s1_token_xyz==")
            try assertEqual(parsed.eventId, "login")
            try assertEqual(parsed.geolocation, "")
            try assertEqual(parsed.formUsername, "aaaaaaa")
            try assertEqual(parsed.cimsHost, "https://sso.hunau.edu.cn/authn")
            try assertEqual(parsed.postAction, "https://sso.hunau.edu.cn/cas/login")
            try assertEqual(parsed.postArgument, "signedCimsResponse")
            try assertEqual(parsed.cimsSig, "XD|cimsPayload|12345")
            try assertEqual(parsed.appSig, "APP|appPayload|67890")

            // Single-quoted JS object syntax fallback
            let jsVariantHTML = """
            <form id='cims_form'>
              <input name='execution' value='e2s1' type='hidden'>
            </form>
            <script>CIMS.init({ host: 'https:\\/\\/sso.hunau.edu.cn\\/authn\\/', sig_request: 'XD|1:APP|2' });</script>
            """
            let parsedVariant = try EduTimetableParser.parseCIMSLoginPage(html: jsVariantHTML)
            try assertEqual(parsedVariant.cimsHost, "https://sso.hunau.edu.cn/authn")
            try assertEqual(parsedVariant.cimsSig, "XD|1")
            try assertEqual(parsedVariant.appSig, "APP|2")

            // Flexible JSON status decoding: String in getqrcode, Int in othertype, empty-string response_body on error
            let qrData = #"{"status":"1000","policy":"1","authtypes":"8,0,3,5,9","token":"qr_tok"}"#.data(using: .utf8)!
            let qr = try JSONDecoder().decode(CIMSQRCodeResponse.self, from: qrData)
            try assertEqual(qr.status.stringValue, "1000")
            try assertEqual(qr.status.intValue, 1000)
            try assertEqual(qr.policy, "1")

            let otherData = #"{"status":1000,"msg":"","response_body":{"serialNumber":"s1","encryptor":"INTERNATIONAL","publicKey":"PUBKEY","token":"t1"}}"#.data(using: .utf8)!
            let other = try JSONDecoder().decode(CIMSOtherTypeResponse.self, from: otherData)
            try assertEqual(other.status.intValue, 1000)
            try assertEqual(other.responseBody?.encryptor, "INTERNATIONAL")

            let errCheckData = #"{"status":90091,"msg":"Need Captcha","response_body":""}"#.data(using: .utf8)!
            let errCheck = try JSONDecoder().decode(CIMSCheckAuthcodeResponse.self, from: errCheckData)
            try assertEqual(errCheck.status.stringValue, "90091")
            try assertEqual(errCheck.responseBody, nil)

            // Real HUNAU unauthenticated JS redirect (note 强智 typo `languge`)
            let redirectHTML = "<script languge='javascript'>window.location.href='https://sso.hunau.edu.cn/cas/login?service=http%3A%2F%2Fjwxt.hunau.edu.cn%2Fjsxsd%2F'</script>"
            try assertTrue(EduTimetableParser.isSessionExpiredHTML(redirectHTML), "JS redirect to CAS must be flagged as session expired")
            let extractedRedirect = EduTimetableParser.extractTopLevelJSRedirectURL(from: redirectHTML)
            try assertEqual(
                extractedRedirect?.absoluteString,
                "https://sso.hunau.edu.cn/cas/login?service=http%3A%2F%2Fjwxt.hunau.edu.cn%2Fjsxsd%2F"
            )
            try assertTrue(
                EduTimetableParser.isSessionExpiredHTML("<div>用户没有登录，请先登录</div>"),
                "expected session expired for unauthenticated message"
            )
        }

        run("强智 #kbtable 课表 HTML 解析（忽略 .kbcontent1、不连续周次、单双周、4节连排去重、备注过滤）") {
            let sampleHTML = """
            <!DOCTYPE html>
            <html><body>
            <div class="Nsb_top">
              <div id="Top1_divLoginName">李华(202340123456)</div>
            </div>
            <select id="xnxq01id" name="xnxq01id">
              <option value="">---请选择---</option>
              <option value="2026-2027-1" selected="selected">2026-2027-1</option>
              <option value="2025-2026-2">2025-2026-2</option>
            </select>
            <table class="layout_wrapper"><tr><td>
            <table id="kbtable">
              <tr>
                <th>节次</th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th>
              </tr>
              <tr>
                <th>第一大节<br/>0102</th>
                <td>
                  <div class="kbcontent1" style="display:none;">高等数学(重复缩写)<br/><font title="周次(节次)">1-16(周)</font></div>
                  <div class="kbcontent">
                    高等数学A(一)<br/>
                    <font title="老师">张伟</font><br/>
                    <font title="周次(节次)">1-4,6-16(周)[01-02节]</font><br/>
                    <font title="教室">十教北101</font><br/>
                    ---------------------<br/>
                    线性代数<br/>
                    <font title="老师">李明</font><br/>
                    <font title="周次(节次)">5(周)[01-02节]</font><br/>
                    <font title="上课地点">十教北202</font>
                  </div>
                </td>
                <td>
                  <div class="kbcontent1" style="display:none;">仅缩写无全量应忽略</div>
                </td>
                <td>
                  <div class="kbcontent">
                    作物栽培学实验<br/>
                    <font title="老师">王芳</font><br/>
                    <font title="周次(节次)">1-15(单周)[01-02-03-04节]</font><br/>
                    <font title="教室">生科楼B301</font>
                  </div>
                </td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
              </tr>
              <tr>
                <th>第二大节<br/>0304</th>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td>
                  <div class="kbcontent">
                    大学英语<br/>
                    <font title="老师">陈静</font><br/>
                    <font title="周次(节次)">2-16(双周)[03-04节]</font><br/>
                    <font title="教室">八教305</font>
                    <hr/>
                    高等数学A(一)<br/>
                    <font title="老师">张伟</font><br/>
                    <font title="周次(节次)">1-16周</font><br/>
                    <font title="教室">十教北101</font>
                  </div>
                </td>
                <td>
                  <div class="kbcontent">
                    作物栽培学实验<br/>
                    <font title="老师">王芳</font><br/>
                    <font title="周次(节次)">1-15(单周)[01-02-03-04节]</font><br/>
                    <font title="教室">生科楼B301</font>
                  </div>
                </td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
              </tr>
              <tr>
                <th>第六大节<br/>1112</th>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td>
                  <div class="kbcontent">
                    学术前沿讲座<br/>
                    <font title="老师">赵教授</font><br/>
                    <font title="周次(节次)">8周[11-12节]</font><br/>
                    <font title="教室">图书馆报告厅</font>
                  </div>
                </td>
                <td><div class="kbcontent">&nbsp;</div></td>
                <td><div class="kbcontent">&nbsp;</div></td>
              </tr>
              <tr>
                <th>备注</th>
                <td colspan="7">课程设计 17-18周 另行安排</td>
              </tr>
            </table>
            </td></tr></table>
            </body></html>
            """

            let result = try EduTimetableParser.parseQiangzhiTimetableHTML(sampleHTML)
            try assertEqual(result.studentName, "李华", "student ID suffix must be stripped from studentName")
            try assertEqual(result.semesterTerm, "2026-2027-1")
            try assertEqual(result.availableSemesters.count, 2)
            try assertEqual(result.availableSemesters[0].isCurrent, true)

            // Verify `.kbcontent1` was strictly ignored
            try assertTrue(!result.entries.contains { $0.courseName.contains("重复缩写") }, ".kbcontent1 must be ignored")
            try assertTrue(!result.entries.contains { $0.courseName.contains("仅缩写") }, "standalone .kbcontent1 must be ignored")
            try assertTrue(!result.entries.contains { $0.courseName.contains("课程设计") }, "备注 row must be ignored")

            // Discontinuous week range `1-4,6-16(周)` split into 2 segments with IDENTICAL color across all 高等数学A(一) entries
            let mathEntries = result.entries.filter { $0.courseName == "高等数学A(一)" }
            try assertEqual(mathEntries.count, 3, "2 segments on Mon + 1 entry on Tue")
            let monMath = mathEntries.filter { $0.weekday == .monday }.sorted { $0.startWeek < $1.startWeek }
            try assertEqual(monMath.count, 2)
            try assertEqual(monMath[0].startWeek, 1)
            try assertEqual(monMath[0].endWeek, 4)
            try assertEqual(monMath[1].startWeek, 6)
            try assertEqual(monMath[1].endWeek, 16)
            try assertEqual(Set(mathEntries.map(\.colorHex)).count, 1, "all segments of same course must share deterministic color")

            // Tuesday `<hr/>` split: 大学英语 (even weeks 2-16) + 高等数学A(一) (row fallback 3-4节)
            let eng = try unwrap(result.entries.first { $0.courseName == "大学英语" })
            try assertEqual(eng.weekday, .tuesday)
            try assertEqual(eng.startPeriod, 3)
            try assertEqual(eng.endPeriod, 4)
            try assertEqual(eng.weekParity, .even)
            try assertEqual(eng.startWeek, 2)
            try assertEqual(eng.endWeek, 16)

            // Single week `5(周)` + `title="上课地点"`
            let linalg = try unwrap(result.entries.first { $0.courseName == "线性代数" })
            try assertEqual(linalg.startWeek, 5)
            try assertEqual(linalg.endWeek, 5)
            try assertEqual(linalg.weekParity, .all)
            try assertEqual(linalg.location, "十教北202")

            // 4-period lab `[01-02-03-04节]` appeared in row 1 & row 2 -> deduplicated to 1 entry!
            let labEntries = result.entries.filter { $0.courseName == "作物栽培学实验" }
            try assertEqual(labEntries.count, 1, "4-period course repeated across rows must deduplicate")
            try assertEqual(labEntries[0].startPeriod, 1)
            try assertEqual(labEntries[0].endPeriod, 4)
            try assertEqual(labEntries[0].weekParity, .odd)

            // Evening period `11-12`
            let lecture = try unwrap(result.entries.first { $0.courseName == "学术前沿讲座" })
            try assertEqual(lecture.startPeriod, 11)
            try assertEqual(lecture.endPeriod, 12)
            try assertEqual(lecture.startWeek, 8)
            try assertEqual(lecture.endWeek, 8)

            // Direct period spec test for `01020304` and shared parity `1-4,6-14(双)`
            let spec = EduTimetableParser.parseWeekAndPeriodSpec(
                "1-4,6-14(双)[01020304]",
                defaultStartPeriod: 1,
                defaultEndPeriod: 2
            )
            try assertEqual(spec.startPeriod, 1)
            try assertEqual(spec.endPeriod, 4)
            try assertEqual(spec.segments.count, 2)
            try assertEqual(spec.segments[0].parity, .even)
            try assertEqual(spec.segments[1].parity, .even)

            // Malformed HTML without `#kbtable` throws `.parseError`
            do {
                _ = try EduTimetableParser.parseQiangzhiTimetableHTML("<html><body>nothing here</body></html>")
                throw TestFailure(message: "expected .parseError for HTML without #kbtable")
            } catch let err as EduSyncError {
                if case .parseError = err {
                    // expected
                } else {
                    throw TestFailure(message: "expected .parseError, got \(err)")
                }
            }
        }

        await runAsync("EduSystemClient 完整 5 步 CIMS/CAS 登录、错误密码、CAPTCHA 重试、网络异常、空课表与切换学期") {
            actor MockEduHTTPSession: EduHTTPSession {
                var recordedRequests: [URLRequest] = []
                var resetCount = 0
                private var handler: @Sendable (URLRequest, Bool, Int) async throws -> EduHTTPResponse
                private var callIndex = 0

                init(handler: @escaping @Sendable (URLRequest, Bool, Int) async throws -> EduHTTPResponse) {
                    self.handler = handler
                }

                func send(_ request: URLRequest, followRedirects: Bool) async throws -> EduHTTPResponse {
                    let idx = callIndex
                    callIndex += 1
                    recordedRequests.append(request)
                    return try await handler(request, followRedirects, idx)
                }

                func cookies(for url: URL) async -> [HTTPCookie] { [] }

                func resetCookies() async {
                    resetCount += 1
                }
            }

            // Generate ephemeral RSA-1024 pair so mock verifies REAL RSA encryption of "password|token"
            let keyParams: [CFString: Any] = [
                kSecAttrKeyType: kSecAttrKeyTypeRSA,
                kSecAttrKeySizeInBits: 1024,
                kSecAttrIsPermanent: false
            ]
            let privKey = try unwrap(SecKeyCreateRandomKey(keyParams as CFDictionary, nil))
            let pubKey = try unwrap(SecKeyCopyPublicKey(privKey))
            let pkcs1DER = try unwrap(SecKeyCopyExternalRepresentation(pubKey, nil) as Data?)
            let pubKeyB64 = pkcs1DER.base64EncodedString()

            struct SendableSecKey: @unchecked Sendable {
                let key: SecKey
            }
            let privKeyBox = SendableSecKey(key: privKey)

            @Sendable func parseFormBody(_ request: URLRequest) -> [String: String] {
                guard let body = request.httpBody, let str = String(data: body, encoding: .utf8) else { return [:] }
                var map: [String: String] = [:]
                for pair in str.split(separator: "&") {
                    let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                    let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                    let v = kv.count > 1 ? (String(kv[1]).removingPercentEncoding ?? String(kv[1])) : ""
                    map[k] = v
                }
                return map
            }

            let casLoginHTML = #"""
            <form id="cims_form" method="post">
              <input type="hidden" name="execution" value="exec_001" />
              <input type="hidden" name="_eventId" value="login" />
              <input type="hidden" name="geolocation" value="" />
              <input type="hidden" name="username" value="aaaaaaa" />
            </form>
            <script>
            CIMS.init({
              "host": "https:\/\/sso.hunau.edu.cn\/authn",
              "postaction": "https:\/\/sso.hunau.edu.cn\/cas\/login",
              "postArgument": "signedCimsResponse",
              "sig_request": "XD|cims1|aaa:APP|app1|bbb"
            });
            </script>
            """#

            @Sendable func timetableHTML(semester: String, courseName: String) -> String {
                """
                <html><body>
                <div id="Top1_divLoginName">王小明(202340001)</div>
                <select id="xnxq01id">
                  <option value="2026-2027-1" \(semester == "2026-2027-1" ? "selected=\"selected\"" : "")>2026-2027-1</option>
                  <option value="2025-2026-2" \(semester == "2025-2026-2" ? "selected=\"selected\"" : "")>2025-2026-2</option>
                </select>
                <table id="kbtable">
                  <tr><th>节次</th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
                  <tr>
                    <th>1-2节</th>
                    <td><div class="kbcontent">\(courseName)<br/><font title="老师">刘老师</font><br/><font title="周次(节次)">1-16(周)[01-02节]</font><br/><font title="教室">九教201</font></div></td>
                    <td></td><td></td><td></td><td></td><td></td><td></td>
                  </tr>
                </table>
                </body></html>
                """
            }

            let redirectToCAS = "<script languge='javascript'>window.location.href='https://sso.hunau.edu.cn/cas/login?service=http%3A%2F%2Fjwxt.hunau.edu.cn%2Fjsxsd%2F'</script>"
            let config = EduSyncConfig(portalURLString: "http://jwxt.hunau.edu.cn/jsxsd/", semesterTerm: "")
            let creds = EduCredentials(studentId: "202340001", password: "HunauPassword!99")

            // 1. Happy path + RSA verification + single-encoded urlCode + semester switch without re-login
            let happyMock = MockEduHTTPSession { req, _, _ in
                let urlStr = req.url?.absoluteString ?? ""
                if urlStr == "http://jwxt.hunau.edu.cn/jsxsd/" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(redirectToCAS.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") && req.httpMethod == "GET" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(casLoginHTML.utf8))
                }
                if urlStr.contains("/api/verify/getqrcode") {
                    // Assert single-encoded urlCode (must NOT be double-encoded `%253A`)
                    try assertTrue(urlStr.contains("urlCode=http%3A%2F%2Fjwxt.hunau.edu.cn%2Fjsxsd%2F"), "urlCode must be single-encoded")
                    try assertTrue(!urlStr.contains("%253A"), "urlCode must NEVER be double-encoded")
                    let json = #"{"status":"1000","policy":"1","authtypes":"8,0,3,5,9","token":"qr1"}"#
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(json.utf8))
                }
                if urlStr.contains("/api/verify/othertype") {
                    let fields = parseFormBody(req)
                    try assertEqual(fields["username"], "202340001")
                    try assertEqual(fields["type"], "8")
                    try assertEqual(fields["appUrl"], "http://jwxt.hunau.edu.cn/jsxsd/")
                    let json = """
                    {"status":1000,"msg":"","response_body":{"serialNumber":"sn1","encryptor":"INTERNATIONAL","publicKey":"\(pubKeyB64)","token":"tok_live_42"}}
                    """
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(json.utf8))
                }
                if urlStr.contains("/api/verify/checkAuthcode") {
                    let fields = parseFormBody(req)
                    let authcodeB64 = try unwrap(fields["authcode"])
                    let cipher = try unwrap(Data(base64Encoded: authcodeB64))
                    let decrypted = try unwrap(SecKeyCreateDecryptedData(privKeyBox.key, .rsaEncryptionPKCS1, cipher as CFData, nil) as Data?)
                    try assertEqual(String(data: decrypted, encoding: .utf8), "HunauPassword!99|tok_live_42")
                    let json = #"{"status":1000,"msg":"","response_body":{"usersign":"AUTH|u1|sig99"}}"#
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(json.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") && req.httpMethod == "POST" {
                    let fields = parseFormBody(req)
                    try assertEqual(fields["execution"], "exec_001")
                    try assertEqual(fields["_eventId"], "login")
                    try assertEqual(fields["signedCimsResponse"], "AUTH|u1|sig99:APP|app1|bbb")
                    return EduHTTPResponse(
                        url: URL(string: "http://jwxt.hunau.edu.cn/jsxsd/framework/xsMain.jsp")!,
                        statusCode: 200,
                        data: Data("<html><body>main</body></html>".utf8)
                    )
                }
                if urlStr.contains("/xskb/xskb_list.do") {
                    if req.httpMethod == "POST" {
                        let fields = parseFormBody(req)
                        try assertEqual(fields["xnxq01id"], "2025-2026-2")
                        return EduHTTPResponse(
                            url: req.url!,
                            statusCode: 200,
                            data: Data(timetableHTML(semester: "2025-2026-2", courseName: "植物生理学").utf8)
                        )
                    }
                    return EduHTTPResponse(
                        url: req.url!,
                        statusCode: 200,
                        data: Data(timetableHTML(semester: "2026-2027-1", courseName: "土壤学").utf8)
                    )
                }
                throw TestFailure(message: "Unexpected URL in happyMock: \(urlStr)")
            }

            let happyClient = EduSystemClient(session: happyMock)
            let result1 = try await happyClient.syncTimetable(config: config, credentials: creds)
            try assertEqual(result1.studentName, "王小明")
            try assertEqual(result1.semesterTerm, "2026-2027-1")
            try assertEqual(result1.entries.count, 1)
            try assertEqual(result1.entries[0].courseName, "土壤学")

            // Switch semester on SAME session without re-logging in
            let reqCountBeforeSwitch = await happyMock.recordedRequests.count
            let result2 = try await happyClient.fetchSemesterTimetable(config: config, semesterTerm: "2025-2026-2")
            try assertEqual(result2.semesterTerm, "2025-2026-2")
            try assertEqual(result2.entries[0].courseName, "植物生理学")
            let reqCountAfterSwitch = await happyMock.recordedRequests.count
            try assertEqual(reqCountAfterSwitch - reqCountBeforeSwitch, 1, "semester switch should make exactly 1 POST without re-login")

            // 2. Wrong password (9052) -> .invalidCredentials
            let wrongPwdMock = MockEduHTTPSession { req, _, _ in
                let urlStr = req.url?.absoluteString ?? ""
                if urlStr == "http://jwxt.hunau.edu.cn/jsxsd/" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(redirectToCAS.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(casLoginHTML.utf8))
                }
                if urlStr.contains("/api/verify/getqrcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":"1000","policy":"1","authtypes":"8"}"#.utf8))
                }
                if urlStr.contains("/api/verify/othertype") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data("""
                    {"status":1000,"response_body":{"encryptor":"INTERNATIONAL","publicKey":"\(pubKeyB64)","token":"tok_wrong"}}
                    """.utf8))
                }
                if urlStr.contains("/api/verify/checkAuthcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":9052,"msg":"Bad Password","response_body":""}"#.utf8))
                }
                throw TestFailure(message: "Unexpected URL in wrongPwdMock: \(urlStr)")
            }
            let wrongPwdClient = EduSystemClient(session: wrongPwdMock)
            do {
                _ = try await wrongPwdClient.syncTimetable(config: config, credentials: creds)
                throw TestFailure(message: "expected .invalidCredentials")
            } catch let err as EduSyncError {
                if case .invalidCredentials = err {
                    // expected
                } else {
                    throw TestFailure(message: "expected .invalidCredentials, got \(err)")
                }
            }

            // 3. Dynamic CAPTCHA (90091) -> refreshCaptcha -> retry with code succeeds on SAME session
            let fakePNG1 = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01])
            let fakePNG2 = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x02])
            actor CaptchaTracker {
                var lastIssuedUUID = ""
                var getcodeCalls = 0
                func recordUUID(_ u: String) -> Int {
                    lastIssuedUUID = u
                    getcodeCalls += 1
                    return getcodeCalls
                }
            }
            let tracker = CaptchaTracker()

            let captchaMock = MockEduHTTPSession { req, _, _ in
                let urlStr = req.url?.absoluteString ?? ""
                if urlStr == "http://jwxt.hunau.edu.cn/jsxsd/" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(redirectToCAS.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") && req.httpMethod == "GET" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(casLoginHTML.utf8))
                }
                if urlStr.contains("/api/verify/getqrcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":"1000","policy":"1","authtypes":"8"}"#.utf8))
                }
                if urlStr.contains("/api/verify/othertype") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data("""
                    {"status":1000,"response_body":{"encryptor":"INTERNATIONAL","publicKey":"\(pubKeyB64)","token":"tok_cap"}}
                    """.utf8))
                }
                if urlStr.contains("/api/verify/getcode") {
                    let comps = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)
                    let uuid = comps?.queryItems?.first(where: { $0.name == "uuid" })?.value ?? ""
                    try assertEqual(uuid.count, 32, "CIMS captcha uuid must be 32 lowercase hex chars")
                    let count = await tracker.recordUUID(uuid)
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: count == 1 ? fakePNG1 : fakePNG2)
                }
                if urlStr.contains("/api/verify/checkAuthcode") {
                    let fields = parseFormBody(req)
                    let code = fields["verificationcode"] ?? ""
                    let uuid = fields["uuid"] ?? ""
                    if code.isEmpty {
                        return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":90091,"msg":"Need Captcha","response_body":""}"#.utf8))
                    }
                    let expectedUUID = await tracker.lastIssuedUUID
                    try assertEqual(uuid, expectedUUID, "retry must submit latest refreshed captcha UUID")
                    try assertEqual(code, "7K9P")
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":1000,"response_body":{"usersign":"AUTH|cap|ok"}}"#.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") && req.httpMethod == "POST" {
                    return EduHTTPResponse(
                        url: URL(string: "http://jwxt.hunau.edu.cn/jsxsd/framework/xsMain.jsp")!,
                        statusCode: 200,
                        data: Data("<html>ok</html>".utf8)
                    )
                }
                if urlStr.contains("/xskb/xskb_list.do") {
                    return EduHTTPResponse(
                        url: req.url!,
                        statusCode: 200,
                        data: Data(timetableHTML(semester: "2026-2027-1", courseName: "分子生物学").utf8)
                    )
                }
                throw TestFailure(message: "Unexpected URL in captchaMock: \(urlStr)")
            }

            let captchaClient = EduSystemClient(session: captchaMock)
            do {
                _ = try await captchaClient.syncTimetable(config: config, credentials: creds)
                throw TestFailure(message: "expected .captchaRequired on first attempt")
            } catch let EduSyncError.captchaRequired(challenge) {
                try assertEqual(challenge.imageData, fakePNG1)
            }

            // Refresh captcha updates image & uuid without wiping session cookies
            let refreshed = try await captchaClient.refreshCaptcha(config: config)
            try assertEqual(refreshed.imageData, fakePNG2)

            let resetsBeforeRetry = await captchaMock.resetCount
            let afterCaptcha = try await captchaClient.syncTimetable(
                config: config,
                credentials: creds,
                captchaCode: "7K9P"
            )
            let resetsAfterRetry = await captchaMock.resetCount
            try assertEqual(resetsAfterRetry, resetsBeforeRetry, "CAPTCHA retry must retain the same ephemeral session")
            try assertEqual(afterCaptcha.entries[0].courseName, "分子生物学")

            // 3b. Stale CAPTCHA code passed on a fresh session (after resetSession / no pendingAuth)
            //     must NOT be forwarded with an empty uuid.
            let staleCaptchaMock = MockEduHTTPSession { req, _, _ in
                let urlStr = req.url?.absoluteString ?? ""
                if urlStr == "http://jwxt.hunau.edu.cn/jsxsd/" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(redirectToCAS.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") && req.httpMethod == "GET" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(casLoginHTML.utf8))
                }
                if urlStr.contains("/api/verify/getqrcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":"1000","policy":"1","authtypes":"8"}"#.utf8))
                }
                if urlStr.contains("/api/verify/othertype") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data("""
                    {"status":1000,"response_body":{"encryptor":"INTERNATIONAL","publicKey":"\(pubKeyB64)","token":"tok_stale"}}
                    """.utf8))
                }
                if urlStr.contains("/api/verify/checkAuthcode") {
                    let fields = parseFormBody(req)
                    try assertEqual(fields["verificationcode"], "", "fresh session must discard stale captchaCode")
                    try assertEqual(fields["uuid"], "", "fresh session must send empty uuid")
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":1000,"response_body":{"usersign":"AUTH|fresh|ok"}}"#.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") && req.httpMethod == "POST" {
                    return EduHTTPResponse(
                        url: URL(string: "http://jwxt.hunau.edu.cn/jsxsd/framework/xsMain.jsp")!,
                        statusCode: 200,
                        data: Data("<html>ok</html>".utf8)
                    )
                }
                if urlStr.contains("/xskb/xskb_list.do") {
                    return EduHTTPResponse(
                        url: req.url!,
                        statusCode: 200,
                        data: Data(timetableHTML(semester: "2026-2027-1", courseName: "生态学").utf8)
                    )
                }
                throw TestFailure(message: "Unexpected URL in staleCaptchaMock: \(urlStr)")
            }
            let staleCaptchaClient = EduSystemClient(session: staleCaptchaMock)
            let staleResult = try await staleCaptchaClient.syncTimetable(
                config: config,
                credentials: creds,
                captchaCode: "STALE999"
            )
            try assertEqual(staleResult.entries[0].courseName, "生态学")

            // 4. Timeout / unreachable -> .campusNetworkRequired
            let timeoutMock = MockEduHTTPSession { _, _, _ in
                throw URLError(.timedOut)
            }
            let timeoutClient = EduSystemClient(session: timeoutMock)
            do {
                _ = try await timeoutClient.syncTimetable(config: config, credentials: creds)
                throw TestFailure(message: "expected .campusNetworkRequired on timeout")
            } catch let err as EduSyncError {
                if case .campusNetworkRequired = err {
                    // expected
                } else {
                    throw TestFailure(message: "expected .campusNetworkRequired, got \(err)")
                }
            }

            // 5. Session expired on semester switch -> .sessionExpired
            let expiredMock = MockEduHTTPSession { req, _, _ in
                EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(redirectToCAS.utf8))
            }
            let expiredClient = EduSystemClient(session: expiredMock)
            do {
                _ = try await expiredClient.fetchSemesterTimetable(config: config, semesterTerm: "2026-2027-1")
                throw TestFailure(message: "expected .sessionExpired")
            } catch EduSyncError.sessionExpired {
                // expected
            }

            // 6. Empty timetable HTML -> .emptyTimetable
            let emptyTableHTML = """
            <html><body>
            <select id="xnxq01id"><option value="2026-2027-2" selected="selected">2026-2027-2</option></select>
            <table id="kbtable">
              <tr><th>节次</th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
              <tr><th>1-2节</th><td><div class="kbcontent">&nbsp;</div></td><td></td><td></td><td></td><td></td><td></td><td></td></tr>
            </table>
            </body></html>
            """
            let emptyMock = MockEduHTTPSession { req, _, _ in
                EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(emptyTableHTML.utf8))
            }
            let emptyClient = EduSystemClient(session: emptyMock)
            do {
                _ = try await emptyClient.fetchSemesterTimetable(config: config, semesterTerm: "2026-2027-2")
                throw TestFailure(message: "expected .emptyTimetable")
            } catch let EduSyncError.emptyTimetable(semester) {
                try assertEqual(semester, "2026-2027-2")
            }

            // 7. Wrong CAPTCHA (9011 "Verification Code Error") -> refreshes image & throws .captchaRequired;
            //    MFA (policy == "2") & SM2 (encryptor == "NATIONAL") -> .unsupportedAuthChallenge;
            //    Empty credentials / invalid URL validation.
            let wrongCaptchaMock = MockEduHTTPSession { req, _, _ in
                let urlStr = req.url?.absoluteString ?? ""
                if urlStr == "http://jwxt.hunau.edu.cn/jsxsd/" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(redirectToCAS.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(casLoginHTML.utf8))
                }
                if urlStr.contains("/api/verify/getqrcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":"1000","policy":"1","authtypes":"8"}"#.utf8))
                }
                if urlStr.contains("/api/verify/othertype") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data("""
                    {"status":1000,"response_body":{"encryptor":"INTERNATIONAL","publicKey":"\(pubKeyB64)","token":"tok_wc"}}
                    """.utf8))
                }
                if urlStr.contains("/api/verify/getcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: fakePNG2)
                }
                if urlStr.contains("/api/verify/checkAuthcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":9011,"msg":"Verification Code Error","response_body":""}"#.utf8))
                }
                throw TestFailure(message: "Unexpected URL in wrongCaptchaMock: \(urlStr)")
            }
            let wrongCaptchaClient = EduSystemClient(session: wrongCaptchaMock)
            do {
                _ = try await wrongCaptchaClient.syncTimetable(config: config, credentials: creds)
                throw TestFailure(message: "expected .captchaRequired on Verification Code Error")
            } catch let EduSyncError.captchaRequired(challenge) {
                try assertEqual(challenge.imageData, fakePNG2)
                try assertTrue(challenge.prompt.contains("验证码错误"), "prompt should explain wrong captcha")
            }

            let mfaMock = MockEduHTTPSession { req, _, _ in
                let urlStr = req.url?.absoluteString ?? ""
                if urlStr == "http://jwxt.hunau.edu.cn/jsxsd/" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(redirectToCAS.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(casLoginHTML.utf8))
                }
                if urlStr.contains("/api/verify/getqrcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":"1000","policy":"2","authtypes":"8"}"#.utf8))
                }
                throw TestFailure(message: "Unexpected URL in mfaMock: \(urlStr)")
            }
            let mfaClient = EduSystemClient(session: mfaMock)
            do {
                _ = try await mfaClient.syncTimetable(config: config, credentials: creds)
                throw TestFailure(message: "expected .unsupportedAuthChallenge for MFA policy=2")
            } catch let err as EduSyncError {
                if case .unsupportedAuthChallenge = err {
                    // expected
                } else {
                    throw TestFailure(message: "expected .unsupportedAuthChallenge, got \(err)")
                }
            }

            let sm2Mock = MockEduHTTPSession { req, _, _ in
                let urlStr = req.url?.absoluteString ?? ""
                if urlStr == "http://jwxt.hunau.edu.cn/jsxsd/" {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(redirectToCAS.utf8))
                }
                if urlStr.hasPrefix("https://sso.hunau.edu.cn/cas/login") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(casLoginHTML.utf8))
                }
                if urlStr.contains("/api/verify/getqrcode") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":"1000","policy":"1","authtypes":"8"}"#.utf8))
                }
                if urlStr.contains("/api/verify/othertype") {
                    return EduHTTPResponse(url: req.url!, statusCode: 200, data: Data(#"{"status":1000,"response_body":{"encryptor":"NATIONAL","publicKey":"SM2KEY","token":"t"}}"#.utf8))
                }
                throw TestFailure(message: "Unexpected URL in sm2Mock: \(urlStr)")
            }
            let sm2Client = EduSystemClient(session: sm2Mock)
            do {
                _ = try await sm2Client.syncTimetable(config: config, credentials: creds)
                throw TestFailure(message: "expected .unsupportedAuthChallenge for SM2 NATIONAL encryptor")
            } catch let err as EduSyncError {
                if case .unsupportedAuthChallenge = err {
                    // expected
                } else {
                    throw TestFailure(message: "expected .unsupportedAuthChallenge, got \(err)")
                }
            }

            do {
                _ = try await sm2Client.syncTimetable(
                    config: EduSyncConfig(portalURLString: "ftp://invalid.host"),
                    credentials: creds
                )
                throw TestFailure(message: "expected .invalidURL")
            } catch let err as EduSyncError {
                if case .invalidURL = err {
                    // expected
                } else {
                    throw TestFailure(message: "expected .invalidURL, got \(err)")
                }
            }

            do {
                _ = try await sm2Client.syncTimetable(
                    config: config,
                    credentials: EduCredentials(studentId: " ", password: "")
                )
                throw TestFailure(message: "expected .emptyCredentials")
            } catch EduSyncError.emptyCredentials {
                // expected
            }

            // 8. EphemeralEduHTTPSession isolated storage does not leak into HTTPCookieStorage.shared
            let ephemeralSession = EphemeralEduHTTPSession()
            let sharedCountBefore = HTTPCookieStorage.shared.cookies?.count ?? 0
            await ephemeralSession.resetCookies()
            try assertEqual(HTTPCookieStorage.shared.cookies?.count ?? 0, sharedCountBefore)
        }

        run("ScheduleCalculator.conflictsForScheduleEntries 批量冲突检测") {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try unwrap(TimeZone(secondsFromGMT: 8 * 3600))
            // Week 1 Monday: 2026-09-07 (Week 1 = odd, Week 2 = even)
            let week1Monday = try unwrap(cal.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 0, minute: 0)))
            let settings = ScheduleSettings(semesterStartDate: week1Monday, totalWeeks: 20)

            // Active timed events on Week 1 Mon 08:30-09:30 and Week 1 Wed 14:45-16:00
            let monEvent = HomeworkItem(
                title: "班级早会",
                startDate: try unwrap(cal.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 8, minute: 30))),
                dueDate: try unwrap(cal.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 9, minute: 30)))
            )
            let wedEvent = HomeworkItem(
                title: "实验答辩",
                startDate: try unwrap(cal.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 14, minute: 45))),
                dueDate: try unwrap(cal.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 16, minute: 0)))
            )
            let completedEvent = HomeworkItem(
                title: "已完成会议",
                startDate: try unwrap(cal.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 8, minute: 15))),
                dueDate: try unwrap(cal.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 9, minute: 0))),
                isCompleted: true
            )
            let midnightDeadline = HomeworkItem(
                title: "普通截止作业",
                dueDate: try unwrap(cal.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 23, minute: 59)))
            )

            let monClass = ScheduleEntry(
                courseName: "高等数学",
                location: "十教101",
                weekday: .monday,
                startPeriod: 1,
                endPeriod: 2,
                startWeek: 1,
                endWeek: 16,
                weekParity: .all
            )
            let wedOddClass = ScheduleEntry(
                courseName: "作物栽培学",
                location: "生科楼201",
                weekday: .wednesday,
                startPeriod: 5,
                endPeriod: 6,
                startWeek: 1,
                endWeek: 16,
                weekParity: .odd
            )
            let wedEvenClass = ScheduleEntry(
                courseName: "双周讨论课",
                weekday: .wednesday,
                startPeriod: 5,
                endPeriod: 6,
                startWeek: 1,
                endWeek: 16,
                weekParity: .even
            )
            let nonOverlappingClass = ScheduleEntry(
                courseName: "大学体育",
                weekday: .monday,
                startPeriod: 7,
                endPeriod: 8,
                startWeek: 1,
                endWeek: 16
            )

            let conflicts = ScheduleCalculator.conflictsForScheduleEntries(
                [wedOddClass, wedEvenClass, nonOverlappingClass, monClass],
                items: [wedEvent, completedEvent, midnightDeadline, monEvent],
                settings: settings,
                calendar: cal
            )

            try assertEqual(conflicts.count, 2, "only Mon 高等数学 and Wed odd 作物栽培学 should conflict")
            // Must be sorted chronologically (Mon before Wed)
            try assertEqual(conflicts[0].entry.courseName, "高等数学")
            try assertEqual(conflicts[0].homework.title, "班级早会")
            try assertEqual(conflicts[1].entry.courseName, "作物栽培学")
            try assertEqual(conflicts[1].homework.title, "实验答辩")
        }

        run("湖南农大实际 #timetable 表格、时钟行头（第一大节 08:00-09:40）与双 kbcontent 兼容解析") {
            let hunauTimetableHTML = """
            <html><body>
            <select name="xnxq01id" id="xnxq01id"　style="width:180px;">
              <option value="2026-2027-2">2026-2027-2</option>
              <option value="2026-2027-1" selected="selected">2026-2027-1</option>
            </select>
            <table border="1" width="100%" id="timetable">
              <tr>
                <th>&nbsp;</th>
                <th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th>
              </tr>
              <tr>
                <th>第一大节&nbsp;<br/>08:00-09:40</th>
                <td>
                  <div id="A-1-1" class="kbcontent1">示例导论<br/><font title='周次(节次)'>4-6(周)</font><br/></div>
                  <div id="A-1-2" style="display: none;" class="kbcontent">示例导论<br/><font title='教师'>张老师</font><br/><font title='周次(节次)'>4-6,9-12(周)</font><br/><font title='教学楼' style='display:none;'>【八教】</font><font title='教室'>八教北203</font><br/></div>
                  <div id="A-1-4" style="display:none;" class="kbcontent"></div>
                </td>
                <td></td><td></td><td></td><td></td><td></td><td></td>
              </tr>
              <tr>
                <th>第二大节&nbsp;<br/>10:05-11:45</th>
                <td>
                  <div id="B-1-1" class="kbcontent1">高等数学<br/></div>
                  <div id="B-1-2" style="display: none;" class="kbcontent">高等数学<br/><font title='教师'>李老师</font><br/><font title='周次(节次)'>9-16(周)[03-04节]</font><br/><font title='教室'>九教北101</font><br/></div>
                  <div id="B-1-4" style="display:none;" class="kbcontent"></div>
                </td>
                <td></td><td></td><td></td><td></td><td></td><td></td>
              </tr>
            </table>
            <table id="dataTables"><tr><td>ignored</td></tr></table>
            </body></html>
            """

            let result = try EduTimetableParser.parseQiangzhiTimetableHTML(hunauTimetableHTML)
            try assertEqual(result.semesterTerm, "2026-2027-1")
            try assertEqual(result.availableSemesters.count, 2)
            try assertEqual(result.entries.count, 3)

            // Row 1 without bracketed period must map to P1-2 (NOT misparse "00-09" from "08:00-09:40")
            let introSegments = result.entries.filter { $0.courseName == "示例导论" }
            try assertEqual(introSegments.count, 2)
            try assertEqual(introSegments[0].startPeriod, 1)
            try assertEqual(introSegments[0].endPeriod, 2)
            try assertEqual(introSegments[0].startWeek, 4)
            try assertEqual(introSegments[0].endWeek, 6)
            try assertEqual(introSegments[0].teacher, "张老师")
            try assertEqual(introSegments[0].location, "八教北203")
            try assertEqual(introSegments[1].startWeek, 9)
            try assertEqual(introSegments[1].endWeek, 12)

            let mathEntry = try unwrap(result.entries.first { $0.courseName == "高等数学" })
            try assertEqual(mathEntry.startPeriod, 3)
            try assertEqual(mathEntry.endPeriod, 4)
            try assertEqual(mathEntry.location, "九教北101")
        }

        print("Test Summary: \(counter.passed) passed, \(counter.failed) failed.")
        if counter.failed > 0 {
            exit(1)
        }
    }
}
