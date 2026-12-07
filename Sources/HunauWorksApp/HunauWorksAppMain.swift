import AppKit
import HunauWorksCore
import SwiftUI

@MainActor
final class AppCoordinator: NSObject, NSApplicationDelegate {
    private var store: HomeworkStore!
    private var notificationService: NotificationService!
    private var hotKeyService: GlobalHotKeyService!
    private var launchService: LaunchAtLoginService!
    private var windowController: DesktopGlassWindowController!
    private var scheduleDrawerController: ScheduleDrawerWindowController!
    private var quickCaptureController: QuickCapturePanelController!
    private var aiCoordinator: AIPlanCoordinator!
    private var aiReviewController: AIPlanReviewPanelController!
    private var menuBarController: MenuBarController!
    private var refreshTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installMinimalMainMenu()

        let args = ProcessInfo.processInfo.arguments
        let storePathArg = args.first { $0.hasPrefix("--store-path=") }?.replacingOccurrences(of: "--store-path=", with: "")
        let persistence = storePathArg.map { PersistenceService(fileURL: URL(fileURLWithPath: $0)) } ?? PersistenceService()

        let store = HomeworkStore(persistence: persistence)
        self.store = store
        self.notificationService = NotificationService()
        self.hotKeyService = GlobalHotKeyService()
        self.launchService = LaunchAtLoginService()

        // Sync LaunchAtLogin setting with actual disk state
        let actualLaunchState = launchService.isInstalled
        if actualLaunchState {
            launchService.syncPathIfInstalled()
        }
        if store.settings.launchAtLoginEnabled != actualLaunchState {
            store.settings.launchAtLoginEnabled = actualLaunchState
            store.saveSilently()
        }

        // Optional CLI arguments for automated visual verification
        let forceFloating = args.contains("--preview-floating")
        let forceClear = args.contains("--preview-clear")
        let forceDark = args.contains("--preview-dark")
        let presetArg = args.first { $0.hasPrefix("--preview-size=") }?.replacingOccurrences(of: "--preview-size=", with: "")
        let showQuickCaptureOnStart = args.contains("--preview-quick-capture")
        let showScheduleOnStart = args.contains("--preview-schedule")
        let seedScheduleDemo = args.contains("--preview-schedule-demo")
        let previewEduSync = args.contains("--preview-edu-sync")
        let previewAIBar = args.contains("--preview-ai-bar")
        let previewAIReview = args.contains("--preview-ai-review")

        if forceFloating {
            store.settings.pinMode = .floating
        }
        if forceClear {
            store.settings.glassStyle = .clear
        }
        if forceDark {
            store.settings.appearanceMode = .dark
        }
        if seedScheduleDemo && store.scheduleEntries.isEmpty {
            store.scheduleSettings.semesterStartDate = ScheduleSettings.mondayOfWeek(containing: Date())
            store.scheduleEntries = [
                ScheduleEntry(courseName: "高等数学", location: "十教北 201", teacher: "张教授", weekday: .monday, startPeriod: 1, endPeriod: 2, startWeek: 1, endWeek: 16, weekParity: .all, colorHex: "#4DA3FF"),
                ScheduleEntry(courseName: "数据结构与算法", location: "十一教南 305", teacher: "李老师", weekday: .tuesday, startPeriod: 3, endPeriod: 4, startWeek: 1, endWeek: 16, weekParity: .all, colorHex: "#A78BFA"),
                ScheduleEntry(courseName: "大学英语", location: "八教 402", teacher: "王老师", weekday: .wednesday, startPeriod: 5, endPeriod: 6, startWeek: 1, endWeek: 16, weekParity: .all, colorHex: "#34D399"),
                ScheduleEntry(courseName: "植物学实验", location: "生科楼 B204", teacher: "陈老师", weekday: .thursday, startPeriod: 7, endPeriod: 8, startWeek: 1, endWeek: 16, weekParity: .odd, colorHex: "#F472B6"),
                ScheduleEntry(courseName: "军事理论", location: "大礼堂", teacher: "赵老师", weekday: .friday, startPeriod: 9, endPeriod: 10, startWeek: 1, endWeek: 12, weekParity: .even, colorHex: "#FB923C"),
                ScheduleEntry(courseName: "创新创业实践", location: "创新楼 108", teacher: "周老师", weekday: .saturday, startPeriod: 3, endPeriod: 4, startWeek: 1, endWeek: 16, weekParity: .all, colorHex: "#38BDF8")
            ]
        }

        let actions = AppActions(
            applySizePreset: { [weak self] preset in
                self?.windowController.applySizePreset(preset, animated: true)
            },
            toggleScheduleDrawer: { [weak self] in
                guard let self else { return }
                self.scheduleDrawerController.toggle(
                    fallbackMainFrame: self.windowController.isVisible ? self.windowController.window.frame : nil
                )
            },
            openQuickCapture: { [weak self] in
                self?.quickCaptureController.present()
            },
            toggleLaunchAtLogin: { [weak self] enabled in
                guard let self else { return }
                do {
                    try self.launchService.setEnabled(enabled)
                    self.store.updateSettings { $0.launchAtLoginEnabled = enabled }
                } catch {
                    self.store.statusBannerMessage = "设置开机自启失败：\(error.localizedDescription)"
                }
            },
            sendTestNotification: { [weak self] completion in
                self?.notificationService.sendTestNotification(completion: completion)
            },
            notificationStatusText: { [weak self] in
                self?.notificationService.authorizationStatusText ?? "未知"
            }
        )

        self.aiCoordinator = AIPlanCoordinator(store: store)
        if previewAIBar {
            store.hasConfiguredAIKey = true
        } else {
            self.aiCoordinator.syncKeyStateOnLaunch()
        }

        let rootView = MainGlassRootView(store: store, aiCoordinator: aiCoordinator, actions: actions)
        self.windowController = DesktopGlassWindowController(store: store, rootView: rootView)
        self.scheduleDrawerController = ScheduleDrawerWindowController(
            store: store,
            aiCoordinator: aiCoordinator,
            autoOpenEduSync: previewEduSync
        ) { [weak self] entry in
            guard let self else { return }
            let linkedCourse = self.store.ensureCourseForScheduleEntry(entry)
            self.quickCaptureController.present(prefillCourseId: linkedCourse.id, prefillTitle: "")
        }
        self.quickCaptureController = QuickCapturePanelController(store: store)
        self.aiReviewController = AIPlanReviewPanelController(store: store, coordinator: aiCoordinator)
        self.menuBarController = MenuBarController(store: store)

        if let presetArg, let preset = WindowSizePreset(rawValue: presetArg) {
            windowController.applySizePreset(preset, animated: false)
        }

        // Wire callbacks (schedule window is fully detached and manages its own frame & visibility)
        aiCoordinator.onPresentReview = { [weak self] draft, focusHint in
            self?.aiReviewController.present(draft: draft, focusHint: focusHint)
        }
        aiCoordinator.onOpenScheduleWindow = { [weak self] in
            guard let self else { return }
            if !self.scheduleDrawerController.isVisible {
                self.scheduleDrawerController.open(
                    fallbackMainFrame: self.windowController.isVisible ? self.windowController.window.frame : nil,
                    animated: true
                )
            } else {
                self.scheduleDrawerController.window.orderFrontRegardless()
            }
            self.menuBarController.refresh()
        }
        aiCoordinator.onShowMainWindowForSettings = { [weak self] in
            self?.windowController.showWindow(activate: true)
        }
        scheduleDrawerController.onVisibilityChanged = { [weak self] _ in
            self?.menuBarController.refresh()
        }
        store.onDataChanged = { [weak self] in
            guard let self else { return }
            self.menuBarController.refresh()
            self.notificationService.syncReminders(for: self.store)
        }
        store.onSettingsChanged = { [weak self] in
            guard let self else { return }
            self.windowController.applySettings(self.store.settings)
            self.scheduleDrawerController.applySettings(self.store.settings)
            self.quickCaptureController.applySettings(self.store.settings)
            self.aiReviewController.applySettings(self.store.settings)
            self.hotKeyService.setEnabled(self.store.settings.globalHotKeyEnabled) { [weak self] in
                self?.quickCaptureController.toggle()
            }
            self.menuBarController.refresh()
            self.notificationService.syncReminders(for: self.store)
        }

        menuBarController.onToggleMainWindow = { [weak self] in
            self?.windowController.toggleVisibility()
            self?.menuBarController.refresh()
        }
        menuBarController.onToggleScheduleDrawer = { [weak self] in
            guard let self else { return }
            self.scheduleDrawerController.toggle(
                fallbackMainFrame: self.windowController.isVisible ? self.windowController.window.frame : nil
            )
        }
        menuBarController.onOpenQuickCapture = { [weak self] in
            self?.quickCaptureController.toggle()
        }
        menuBarController.onOpenAIPlanner = { [weak self] in
            guard let self else { return }
            self.store.showCompletedArchive = false
            self.windowController.showWindow(activate: true)
            self.aiCoordinator.requestFocusInput()
        }
        menuBarController.onTogglePinMode = { [weak self] in
            guard let self else { return }
            self.store.updateSettings {
                $0.pinMode = ($0.pinMode == .desktopSticker) ? .floating : .desktopSticker
            }
        }
        menuBarController.onApplySizePreset = { [weak self] preset in
            self?.windowController.showWindow(activate: true)
            self?.windowController.applySizePreset(preset, animated: true)
        }
        menuBarController.onToggleMute = { [weak self] in
            self?.store.updateSettings { $0.notificationsMuted.toggle() }
        }
        menuBarController.onQuit = {
            NSApp.terminate(nil)
        }

        notificationService.onOpenHomework = { [weak self] id in
            guard let self else { return }
            self.store.showCompletedArchive = false
            self.store.selectedItemId = id
            self.windowController.showWindow(activate: true)
        }

        // Enable global hotkey & notifications
        hotKeyService.setEnabled(store.settings.globalHotKeyEnabled) { [weak self] in
            self?.quickCaptureController.toggle()
        }
        if store.settings.notificationsEnabled {
            notificationService.requestAuthorizationIfNeeded()
        }
        notificationService.syncReminders(for: store)

        // Periodic menu bar badge refresh (every 60s for overdue transitions)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.menuBarController.refresh()
            }
        }

        windowController.showWindow(activate: forceFloating)
        if showScheduleOnStart || previewEduSync {
            scheduleDrawerController.open(fallbackMainFrame: windowController.window.frame, animated: false)
        }
        if showQuickCaptureOnStart {
            quickCaptureController.present()
        }
        if previewAIReview {
            let sampleExisting = store.items.first ?? HomeworkItem(title: "班主任作业", dueDate: Date().addingTimeInterval(3600 * 24))
            let previewDraft = AIPlanDraft(
                originalInput: "下周三前交高数第七章习题，周六第2大节上创新创业实践，把班主任作业标为高优并顺延两天",
                homework: [
                    AIHomeworkDraft(
                        isSelected: true,
                        title: "高数第七章习题",
                        courseResolution: store.courses.first.map { .matchedExact(courseId: $0.id, courseName: $0.name) } ?? .unassigned,
                        startDate: nil,
                        dueDate: QuickDateOption.nextWeek.resolveDate(),
                        priority: .high,
                        subtasks: ["完成 1–10 题", "整理为 PDF 提交"]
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
                        endWeek: 16,
                        weekParity: .all,
                        colorHex: "#38BDF8",
                        warnings: [AIPlanWarning(message: "示例预览：确认时间无冲突后可一键导入", isBlockingByDefault: false)]
                    )
                ],
                homeworkUpdates: [
                    AIHomeworkUpdateDraft(
                        isSelected: true,
                        originalItem: sampleExisting,
                        action: .update,
                        updatedTitle: sampleExisting.title,
                        updatedCourseResolution: store.course(for: sampleExisting.courseId).map { .matchedExact(courseId: $0.id, courseName: $0.name) } ?? .unassigned,
                        updatedStartDate: sampleExisting.startDate,
                        didExplicitlySetStartDate: false,
                        updatedDueDate: (sampleExisting.dueDate ?? Date()).addingTimeInterval(48 * 3600),
                        didExplicitlySetDueDate: true,
                        updatedPriority: .high,
                        reason: "推迟两天并调高优先级"
                    )
                ],
                clarifications: ["未指定具体时刻，已默认当天 23:59 截止"]
            )
            aiReviewController.present(draft: previewDraft, focusHint: .balanced)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController.showWindow(activate: true)
        return true
    }

    /// Provides standard Cmd+C/V/X/A/Z editing shortcuts for TextField & TextEditor in a nib-less AppKit app.
    private func installMinimalMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出湘农作业", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}

@MainActor
struct AppActions {
    let applySizePreset: @MainActor (WindowSizePreset) -> Void
    let toggleScheduleDrawer: @MainActor () -> Void
    let openQuickCapture: @MainActor () -> Void
    let toggleLaunchAtLogin: @MainActor (Bool) -> Void
    let sendTestNotification: @MainActor (@escaping @MainActor (String) -> Void) -> Void
    let notificationStatusText: @MainActor () -> String
}

@main
enum HunauWorksEntry {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let coordinator = AppCoordinator()
        app.delegate = coordinator
        withExtendedLifetime(coordinator) {
            app.run()
        }
    }
}
