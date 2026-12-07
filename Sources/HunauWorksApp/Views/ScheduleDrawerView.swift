import AppKit
import HunauWorksCore
import SwiftUI
import UniformTypeIdentifiers

private struct EditorDraft: Identifiable {
    let id = UUID()
    var existingEntry: ScheduleEntry?
    var weekday: Weekday
    var startPeriod: Int
    var endPeriod: Int
}

struct ScheduleDrawerView: View {
    @Bindable var store: HomeworkStore
    @Bindable var aiCoordinator: AIPlanCoordinator
    var autoOpenEduSync: Bool = false
    let onClose: () -> Void
    let onCreateHomeworkForEntry: (ScheduleEntry) -> Void

    @Namespace private var drawerNamespace
    @State private var displayWeek: Int = 1
    @State private var didInitializeWeek = false
    @State private var didAutoOpenEduSync = false
    @State private var editorDraft: EditorDraft? = nil
    @State private var selectedAgendaItemId: UUID? = nil
    @State private var showSettingsPopover = false
    @State private var showAIPopover = false
    @State private var showEduSyncSheet = false
    @State private var importFeedback: String? = nil

    private let smallRowHeight: CGFloat = 46
    private let bigRowHeight: CGFloat = 78
    private let gutterWidth: CGFloat = 54

    private var isBigMode: Bool {
        store.scheduleSettings.periodDisplayMode == .big
    }

    private var visibleWeekdays: [Weekday] {
        store.scheduleSettings.showWeekend
            ? Weekday.allCases
            : Array(Weekday.allCases.prefix(5))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let now = timeline.date
            let rawCurrentWeek = ScheduleCalculator.rawWeekNumber(for: now, settings: store.scheduleSettings)
            let clampedCurrentWeek = ScheduleCalculator.clampedWeekNumber(for: now, settings: store.scheduleSettings)

            ZStack(alignment: .bottomTrailing) {
                VStack(spacing: 0) {
                    topHeader(now: now, rawCurrentWeek: rawCurrentWeek, clampedCurrentWeek: clampedCurrentWeek)
                        .padding(.horizontal, 15)
                        .padding(.top, 14)
                        .padding(.bottom, 8)

                    todayStatusBanner(now: now, rawCurrentWeek: rawCurrentWeek)
                        .padding(.horizontal, 15)
                        .padding(.bottom, 8)

                    if let importFeedback {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(Color(hex: "#60A5FA"))
                                .font(.system(size: 11.5))
                            Text(importFeedback)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                self.importFeedback = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .glassContentCard(cornerRadius: 10)
                        .padding(.horizontal, 15)
                        .padding(.bottom, 8)
                    }

                    timetableGrid(now: now, rawCurrentWeek: rawCurrentWeek)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                }

                SubtleResizeGrip()
                    .padding(6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                if !didInitializeWeek {
                    displayWeek = clampedCurrentWeek
                    didInitializeWeek = true
                }
                if autoOpenEduSync && !didAutoOpenEduSync {
                    didAutoOpenEduSync = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 150_000_000)
                        showEduSyncSheet = true
                    }
                }
            }
            .sheet(isPresented: $showEduSyncSheet) {
                EduSyncSheetView(store: store) { feedback in
                    importFeedback = feedback
                }
            }
            .sheet(item: $editorDraft) { draft in
                ScheduleEntryEditorSheet(
                    store: store,
                    draft: draft,
                    onCreateHomework: { entry in
                        editorDraft = nil
                        onCreateHomeworkForEntry(entry)
                    }
                )
            }
            .sheet(isPresented: Binding(
                get: { selectedAgendaItemId != nil },
                set: { if !$0 { selectedAgendaItemId = nil } }
            )) {
                if let agendaId = selectedAgendaItemId {
                    ScheduleAgendaDetailSheet(store: store, homeworkId: agendaId)
                }
            }
        }
    }

    // MARK: - Top Header

    private func topHeader(now: Date, rawCurrentWeek: Int, clampedCurrentWeek: Int) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "calendar.day.timeline.left")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: "#60A5FA"))

                Text("课程表")
                    .font(.system(size: 14.5, weight: .bold))

                // Week Switcher Pill
                HStack(spacing: 2) {
                    Button {
                        if displayWeek > 1 { displayWeek -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .disabled(displayWeek <= 1)

                    Button {
                        displayWeek = clampedCurrentWeek
                    } label: {
                        HStack(spacing: 4) {
                            Text("第 \(displayWeek) 周")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            if displayWeek != rawCurrentWeek {
                                Text("非本周")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(Color(hex: "#FF9438"))
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)
                    .help("点击返回当前周")

                    Button {
                        if displayWeek < store.scheduleSettings.totalWeeks { displayWeek += 1 }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .disabled(displayWeek >= store.scheduleSettings.totalWeeks)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .glassEffect(.regular.interactive(), in: .capsule)

                if displayWeek != clampedCurrentWeek {
                    Button("回本周") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            displayWeek = clampedCurrentWeek
                        }
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .buttonStyle(.glass)
                }
            }

            Spacer(minLength: 4)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 5) {
                    // Big / Small period mode switcher (defaults to 大课 6-block mode)
                    HStack(spacing: 2) {
                        ForEach(SchedulePeriodDisplayMode.allCases, id: \.self) { mode in
                            let selected = store.scheduleSettings.periodDisplayMode == mode
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    store.updateScheduleSettings { $0.periodDisplayMode = mode }
                                }
                            } label: {
                                Text(mode.label)
                                    .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? .primary : .secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3.5)
                                    .background {
                                        if selected {
                                            Capsule().fill(Color.accentColor.opacity(0.32))
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .fixedSize()
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID("periodModeToggle", in: drawerNamespace)
                    .help("切换大课（6大节联排）与小课（12小节）视图")

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            store.updateScheduleSettings { $0.showWeekend.toggle() }
                        }
                    } label: {
                        Text(store.scheduleSettings.showWeekend ? "含周末" : "周一–五")
                            .font(.system(size: 11, weight: .medium))
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .glassEffect(
                                store.scheduleSettings.showWeekend
                                    ? .regular.tint(.accentColor.opacity(0.35)).interactive()
                                    : .regular.interactive(),
                                in: .capsule
                            )
                    }
                    .buttonStyle(.plain)
                    .glassEffectID("weekendToggle", in: drawerNamespace)
                    .help("切换显示 7 天（含周末）或 5 天（周一至周五）")

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            store.updateScheduleSettings { $0.showInactiveCourses.toggle() }
                        }
                    } label: {
                        Text(store.scheduleSettings.showInactiveCourses ? "含非本周" : "仅本周")
                            .font(.system(size: 11, weight: .medium))
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .glassEffect(
                                !store.scheduleSettings.showInactiveCourses
                                    ? .regular.tint(Color(hex: "#34D399").opacity(0.38)).interactive()
                                    : .regular.interactive(),
                                in: .capsule
                            )
                    }
                    .buttonStyle(.plain)
                    .glassEffectID("inactiveToggle", in: drawerNamespace)
                    .help("切换隐藏或半透明显示非本周课程")

                    Button {
                        showEduSyncSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10.5))
                            Text("教务")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .glassEffect(.regular.tint(Color(hex: "#60A5FA").opacity(0.28)).interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffectID("eduSyncBtn", in: drawerNamespace)
                    .help("登录湖南农大教务系统自动同步课表")

                    Button {
                        importICSFile()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 10.5))
                            Text(".ics")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffectID("importICSBtn", in: drawerNamespace)
                    .help("导入 WakeUp / 教务处导出的 .ics 日历课表")

                    Button {
                        showSettingsPopover.toggle()
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 26, height: 26)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffectID("scheduleSettingsBtn", in: drawerNamespace)
                    .help("开学日期、作息时间与课前提醒设置")
                    .popover(isPresented: $showSettingsPopover, arrowEdge: .bottom) {
                        ScheduleSettingsPopoverView(store: store, currentDisplayWeek: $displayWeek)
                    }

                    if store.shouldShowAIInputBar {
                        Button {
                            showAIPopover.toggle()
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color(hex: "#A78BFA"))
                                .frame(width: 26, height: 26)
                                .glassEffect(.regular.tint(Color(hex: "#A78BFA").opacity(0.32)).interactive(), in: .circle)
                        }
                        .buttonStyle(.plain)
                        .glassEffectID("scheduleAIBtn", in: drawerNamespace)
                        .help("用自然语言 AI 添加课程或作业")
                        .popover(isPresented: $showAIPopover, arrowEdge: .bottom) {
                            AIPlanBarView(
                                store: store,
                                coordinator: aiCoordinator,
                                focusHint: .scheduleFirst,
                                autoFocusOnAppear: true
                            )
                            .padding(12)
                            .frame(width: 380)
                        }
                    }

                    Button {
                        editorDraft = EditorDraft(
                            existingEntry: nil,
                            weekday: Weekday.from(date: now),
                            startPeriod: 1,
                            endPeriod: 2
                        )
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .bold))
                            .frame(width: 26, height: 26)
                            .glassEffect(.regular.tint(.accentColor.opacity(0.45)).interactive(), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffectID("addCourseBtn", in: drawerNamespace)
                    .help("手动添加一门课程")

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 26, height: 26)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffectID("closeDrawerBtn", in: drawerNamespace)
                    .keyboardShortcut(.escape, modifiers: [])
                    .help("关闭课程表窗口 (Esc)")
                }
            }
        }
    }

    // MARK: - Today Status Banner

    private func todayStatusBanner(now: Date, rawCurrentWeek: Int) -> some View {
        let status = ScheduleCalculator.todayStatus(
            entries: store.scheduleEntries,
            settings: store.scheduleSettings,
            now: now
        )
        let weekNote: String = {
            if rawCurrentWeek < 1 {
                return "尚未开学（距第 1 周）"
            } else if rawCurrentWeek > store.scheduleSettings.totalWeeks {
                return "已过第 \(store.scheduleSettings.totalWeeks) 周"
            } else {
                return "第 \(rawCurrentWeek) 周 · \(Weekday.from(date: now).shortLabel)"
            }
        }()

        return HStack(spacing: 8) {
            switch status {
            case let .inProgress(entry, endTimeText, remainingMinutes):
                Circle()
                    .fill(Color(hex: "#34D399"))
                    .frame(width: 7, height: 7)
                Text("正在上课：\(entry.courseName)")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if !entry.location.isEmpty {
                    Text("@\(entry.location)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text("· \(endTimeText) 下课（剩 \(remainingMinutes) 分钟）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: "#34D399"))
                    .lineLimit(1)

            case let .upcoming(entry, startTimeText, minutesUntil):
                Circle()
                    .fill(Color(hex: "#4DA3FF"))
                    .frame(width: 7, height: 7)
                Text("下节课：\(entry.courseName)")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if !entry.location.isEmpty {
                    Text("@\(entry.location)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text("· \(startTimeText) 开始（\(formatDurationMinutes(minutesUntil))后）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: "#4DA3FF"))
                    .lineLimit(1)

            case let .finishedToday(count):
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: "#34D399"))
                Text("今日 \(count) 节课已全部结束，好好休息或推进作业吧")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

            case .noClassToday:
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: "#FBBF24"))
                Text(store.scheduleEntries.isEmpty ? "还没有添加课程 · 点击空格子或右上角 + 即可排课" : "今日无课，自由安排自习与作业时间")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            Text(weekNote)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
                .fixedSize()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .glassContentCard(cornerRadius: 12)
    }

    // MARK: - Weekly Period Grid

    private func timetableGrid(now: Date, rawCurrentWeek: Int) -> some View {
        let today = Weekday.from(date: now)
        let smallSlots = store.scheduleSettings.periodSlots.sorted { $0.period < $1.period }
        let bigSlots = store.scheduleSettings.bigPeriodSlots()

        return VStack(spacing: 4) {
            // Weekday Header Row
            HStack(spacing: 4) {
                Text(isBigMode ? "大节" : "小节")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: gutterWidth, height: 32)

                ForEach(visibleWeekdays) { day in
                    let dayDate = ScheduleCalculator.date(
                        for: day,
                        inWeek: displayWeek,
                        settings: store.scheduleSettings
                    )
                    let isToday = (day == today && displayWeek == rawCurrentWeek)

                    VStack(spacing: 1) {
                        Text(day.shortLabel)
                            .font(.system(size: 11.5, weight: isToday ? .bold : .semibold))
                            .foregroundStyle(isToday ? Color(hex: "#4DA3FF") : .primary)
                        Text(ScheduleCalculator.shortMonthDay(dayDate))
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(isToday ? Color(hex: "#4DA3FF") : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background {
                        if isToday {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color(hex: "#4DA3FF").opacity(0.16))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(Color(hex: "#4DA3FF").opacity(0.45), lineWidth: 0.8)
                                }
                        }
                    }
                }
            }

            // Grid Body (Scrollable)
            ZStack {
                ScrollView {
                    HStack(alignment: .top, spacing: 4) {
                        // Left Period & Bell Time Gutter
                        if isBigMode {
                            VStack(spacing: 0) {
                                ForEach(bigSlots) { bigSlot in
                                    VStack(spacing: 1.5) {
                                        Text("第\(bigSlot.index)大节")
                                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(.primary)
                                        Text(bigSlot.startTimeText)
                                            .font(.system(size: 9, weight: .medium, design: .rounded))
                                            .foregroundStyle(.secondary)
                                        Text(bigSlot.endTimeText)
                                            .font(.system(size: 8.5, design: .rounded))
                                            .foregroundStyle(.tertiary)
                                        Text(bigSlot.periodRangeText)
                                            .font(.system(size: 8, design: .rounded))
                                            .foregroundStyle(.quaternary)
                                    }
                                    .frame(width: gutterWidth, height: bigRowHeight)
                                    .overlay(alignment: .bottom) {
                                        if bigSlot.index == 2 || bigSlot.index == 4 {
                                            Rectangle()
                                                .fill(Color.primary.opacity(0.18))
                                                .frame(height: 1)
                                        } else {
                                            Rectangle()
                                                .fill(Color.primary.opacity(0.06))
                                                .frame(height: 0.5)
                                        }
                                    }
                                }
                            }
                        } else {
                            VStack(spacing: 0) {
                                ForEach(smallSlots) { slot in
                                    VStack(spacing: 1) {
                                        Text("\(slot.period)")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundStyle(.primary)
                                        Text(slot.startTimeText)
                                            .font(.system(size: 8.5, design: .rounded))
                                            .foregroundStyle(.secondary)
                                        Text(slot.endTimeText)
                                            .font(.system(size: 8, design: .rounded))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .frame(width: gutterWidth, height: smallRowHeight)
                                    .overlay(alignment: .bottom) {
                                        if slot.period == 4 || slot.period == 8 {
                                            Rectangle()
                                                .fill(Color.primary.opacity(0.18))
                                                .frame(height: 1)
                                        } else {
                                            Rectangle()
                                                .fill(Color.primary.opacity(0.06))
                                                .frame(height: 0.5)
                                        }
                                    }
                                }
                            }
                        }

                        // Weekday Columns
                        ForEach(visibleWeekdays) { day in
                            weekdayColumn(day: day, smallSlots: smallSlots, bigSlots: bigSlots)
                        }
                    }
                    .padding(.bottom, 6)
                }
                .scrollIndicators(.never)

                if store.scheduleEntries.isEmpty && !hasAnyAgendaInDisplayWeek {
                    emptyOverlay
                }
            }
        }
    }

    private var hasAnyAgendaInDisplayWeek: Bool {
        visibleWeekdays.contains { day in
            let dayDate = ScheduleCalculator.date(
                for: day,
                inWeek: displayWeek,
                settings: store.scheduleSettings
            )
            return !ScheduleCalculator.agendaPlacements(
                for: dayDate,
                items: store.items,
                settings: store.scheduleSettings
            ).isEmpty
        }
    }

    private enum TimetableCardKind {
        case course(entry: ScheduleEntry, isActive: Bool)
        case agenda(placement: ScheduleAgendaPlacement)
    }

    private struct PositionedTimetableItem: Identifiable {
        let id: String
        let kind: TimetableCardKind
        let startPeriod: Int
        let endPeriod: Int
        var lane: Int = 0
        var laneCount: Int = 1
    }

    private func computePositionedItems(
        entries: [ScheduleEntry],
        agendas: [ScheduleAgendaPlacement]
    ) -> [PositionedTimetableItem] {
        var combined: [PositionedTimetableItem] = []

        for entry in entries {
            let sP: Int
            let eP: Int
            if isBigMode {
                sP = ((max(1, entry.startPeriod) - 1) / 2) * 2 + 1
                eP = ((max(entry.startPeriod, entry.endPeriod) - 1) / 2) * 2 + 2
            } else {
                sP = entry.startPeriod
                eP = entry.endPeriod
            }
            combined.append(
                PositionedTimetableItem(
                    id: "c-\(entry.id.uuidString)",
                    kind: .course(entry: entry, isActive: entry.isActive(inWeek: displayWeek)),
                    startPeriod: sP,
                    endPeriod: eP
                )
            )
        }

        for placement in agendas {
            combined.append(
                PositionedTimetableItem(
                    id: "a-\(placement.id.uuidString)",
                    kind: .agenda(placement: placement),
                    startPeriod: placement.effectiveStartPeriod(isBigMode: isBigMode),
                    endPeriod: placement.effectiveEndPeriod(isBigMode: isBigMode)
                )
            )
        }

        // Only side-by-side split items that actually overlap in period slots; non-overlapping keep full width
        for i in combined.indices {
            let overlapIndices = combined.indices.filter { j in
                combined[i].startPeriod <= combined[j].endPeriod && combined[j].startPeriod <= combined[i].endPeriod
            }
            if overlapIndices.count > 1, let pos = overlapIndices.firstIndex(of: i) {
                combined[i].lane = pos
                combined[i].laneCount = overlapIndices.count
            }
        }
        return combined
    }

    private func weekdayColumn(day: Weekday, smallSlots: [PeriodSlot], bigSlots: [BigPeriodSlot]) -> some View {
        let dayDate = ScheduleCalculator.date(
            for: day,
            inWeek: displayWeek,
            settings: store.scheduleSettings
        )
        let entriesForDay = store.scheduleEntries
            .filter { entry in
                guard entry.weekday == day else { return false }
                return store.scheduleSettings.showInactiveCourses || entry.isActive(inWeek: displayWeek)
            }
            .sorted { lhs, rhs in
                let la = lhs.isActive(inWeek: displayWeek)
                let ra = rhs.isActive(inWeek: displayWeek)
                if la != ra { return !la && ra } // Draw inactive behind active
                return lhs.startPeriod < rhs.startPeriod
            }
        let agendasForDay = ScheduleCalculator.agendaPlacements(
            for: dayDate,
            items: store.items,
            settings: store.scheduleSettings
        )
        let positionedItems = computePositionedItems(entries: entriesForDay, agendas: agendasForDay)

        let unitHeight: CGFloat = isBigMode ? (bigRowHeight / 2.0) : smallRowHeight
        let totalHeight: CGFloat = isBigMode
            ? CGFloat(bigSlots.count) * bigRowHeight
            : CGFloat(smallSlots.count) * smallRowHeight

        return ZStack(alignment: .topLeading) {
            // Clickable empty cells
            if isBigMode {
                VStack(spacing: 0) {
                    ForEach(bigSlots) { bigSlot in
                        EmptyPeriodSlotCell {
                            editorDraft = EditorDraft(
                                existingEntry: nil,
                                weekday: day,
                                startPeriod: bigSlot.startPeriod,
                                endPeriod: bigSlot.endPeriod
                            )
                        }
                        .frame(height: bigRowHeight)
                        .overlay(alignment: .bottom) {
                            if bigSlot.index == 2 || bigSlot.index == 4 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.18))
                                    .frame(height: 1)
                            } else {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(height: 0.5)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(smallSlots) { slot in
                        EmptyPeriodSlotCell {
                            editorDraft = EditorDraft(
                                existingEntry: nil,
                                weekday: day,
                                startPeriod: slot.period,
                                endPeriod: min(slot.period + 1, 12)
                            )
                        }
                        .frame(height: smallRowHeight)
                        .overlay(alignment: .bottom) {
                            if slot.period == 4 || slot.period == 8 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.18))
                                    .frame(height: 1)
                            } else {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(height: 0.5)
                            }
                        }
                    }
                }
            }

            // Course & Agenda cards (automatically scaled to either 6-big-period or 12-small-period grid)
            GeometryReader { geo in
                ForEach(positionedItems) { posItem in
                    let laneWidth = geo.size.width / CGFloat(max(1, posItem.laneCount))
                    let xOffset = CGFloat(posItem.lane) * laneWidth
                    let cardSpan = max(1, posItem.endPeriod - posItem.startPeriod + 1)
                    let cardHeight = CGFloat(cardSpan) * unitHeight - 4
                    let yOffset = CGFloat(posItem.startPeriod - 1) * unitHeight + 2

                    switch posItem.kind {
                    case let .course(entry, isActive):
                        ScheduleCourseCard(
                            entry: entry,
                            isActiveInDisplayWeek: isActive,
                            cardHeight: cardHeight,
                            onTap: {
                                editorDraft = EditorDraft(
                                    existingEntry: entry,
                                    weekday: entry.weekday,
                                    startPeriod: entry.startPeriod,
                                    endPeriod: entry.endPeriod
                                )
                            },
                            onCreateHomework: {
                                onCreateHomeworkForEntry(entry)
                            },
                            onDelete: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    store.deleteScheduleEntry(id: entry.id)
                                }
                            }
                        )
                        .padding(.horizontal, 2)
                        .frame(width: laneWidth)
                        .offset(x: xOffset, y: yOffset)
                        .zIndex(isActive ? 2 : 1)

                    case let .agenda(placement):
                        let courseColor = store.course(for: placement.item.courseId).map { Color(hex: $0.colorHex) }
                            ?? Color(hex: "#38BDF8")
                        ScheduleAgendaCard(
                            placement: placement,
                            accentColor: courseColor,
                            isDetailedSmallMode: !isBigMode,
                            cardHeight: cardHeight,
                            onTap: {
                                selectedAgendaItemId = placement.item.id
                            },
                            onToggleComplete: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    store.toggleCompletion(id: placement.item.id)
                                }
                            },
                            onLocateInMain: {
                                store.showCompletedArchive = false
                                store.selectedItemId = placement.item.id
                            },
                            onDelete: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    store.deleteHomework(id: placement.item.id)
                                }
                            }
                        )
                        .padding(.horizontal, 2)
                        .frame(width: laneWidth)
                        .offset(x: xOffset, y: yOffset)
                        .zIndex(3)
                    }
                }
            }
            .frame(height: totalHeight)
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 28))
                .foregroundStyle(Color(hex: "#60A5FA"))
            Text("你的液态玻璃课表还是空的")
                .font(.system(size: 13.5, weight: .bold))
            Text("点击任意格子快速加课，直连湖南农大教务系统同步，或导入 .ics 课表文件")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 310)

            HStack(spacing: 10) {
                Button {
                    showEduSyncSheet = true
                } label: {
                    Label("教务同步课表", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.glassProminent)

                Button("+ 添加课程") {
                    editorDraft = EditorDraft(
                        existingEntry: nil,
                        weekday: Weekday.from(date: Date()),
                        startPeriod: 1,
                        endPeriod: 2
                    )
                }
                .buttonStyle(.glass)

                Button("导入 .ics") {
                    importICSFile()
                }
                .buttonStyle(.glass)
            }
        }
        .padding(18)
        .glassContentCard(cornerRadius: 16)
    }

    // MARK: - Helpers & ICS Import

    private func formatDurationMinutes(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) 分钟" }
        let h = minutes / 60
        let m = minutes % 60
        return m > 0 ? "\(h) 小时 \(m) 分" : "\(h) 小时"
    }

    private func importICSFile() {
        let panel = NSOpenPanel()
        var types: [UTType] = [.plainText]
        if let icsType = UTType(filenameExtension: "ics") {
            types.insert(icsType, at: 0)
        }
        panel.allowedContentTypes = types
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "选择课表 .ics 文件"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let result = ICSParser.parse(icsString: content, settings: store.scheduleSettings)
            guard !result.entries.isEmpty else {
                importFeedback = "未在该文件中识别到有效课程事件，请确认是否为标准 .ics 课表。"
                return
            }

            let conflicts = result.entries.flatMap {
                ScheduleCalculator.conflictsForScheduleEntry(
                    $0,
                    items: store.items,
                    settings: store.scheduleSettings
                )
            }

            if store.scheduleEntries.isEmpty && conflicts.isEmpty {
                store.importScheduleEntries(result.entries, replaceExisting: true)
                importFeedback = "成功导入 \(result.entries.count) 门课程安排"
            } else {
                let alert = NSAlert()
                if !conflicts.isEmpty {
                    alert.alertStyle = .warning
                    alert.messageText = "导入课程与现有日程存在 \(conflicts.count) 处时间冲突"
                    let previewLines = conflicts.prefix(4).map { "• \($0.summaryDescription)" }.joined(separator: "\n")
                    let suffix = conflicts.count > 4 ? "\n…等共 \(conflicts.count) 处冲突" : ""
                    let countInfo = store.scheduleEntries.isEmpty ? "" : "\n\n当前课表已有 \(store.scheduleEntries.count) 条课程记录。"
                    alert.informativeText = "\(previewLines)\(suffix)\(countInfo)"
                } else {
                    alert.messageText = "导入 \(result.entries.count) 条课程安排"
                    alert.informativeText = "当前课表已有 \(store.scheduleEntries.count) 条记录，你希望覆盖原有课表还是合并追加？"
                }

                if store.scheduleEntries.isEmpty {
                    alert.addButton(withTitle: "取消导入")
                    alert.addButton(withTitle: "仍要导入")
                    let response = alert.runModal()
                    if response == .alertSecondButtonReturn {
                        store.importScheduleEntries(result.entries, replaceExisting: true)
                        importFeedback = "成功导入 \(result.entries.count) 门课程安排"
                    }
                } else {
                    alert.addButton(withTitle: "合并追加")
                    alert.addButton(withTitle: "替换现有课表")
                    alert.addButton(withTitle: "取消")
                    let response = alert.runModal()
                    if response == .alertFirstButtonReturn {
                        store.importScheduleEntries(result.entries, replaceExisting: false)
                        importFeedback = "已合并导入 \(result.entries.count) 条课程"
                    } else if response == .alertSecondButtonReturn {
                        store.importScheduleEntries(result.entries, replaceExisting: true)
                        importFeedback = "已替换导入 \(result.entries.count) 条课程"
                    }
                }
            }
        } catch {
            importFeedback = "读取文件失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - Subviews

private struct EmptyPeriodSlotCell: View {
    let onTap: () -> Void
    @State private var isHovering = false

    var body: some View {
        Rectangle()
            .fill(isHovering ? Color.accentColor.opacity(0.11) : Color.clear)
            .overlay {
                if isHovering {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor.opacity(0.85))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovering = hovering
                }
            }
    }
}

private struct ScheduleAgendaCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let placement: ScheduleAgendaPlacement
    let accentColor: Color
    let isDetailedSmallMode: Bool
    let cardHeight: CGFloat
    let onTap: () -> Void
    let onToggleComplete: () -> Void
    let onLocateInMain: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    private var item: HomeworkItem { placement.item }

    var body: some View {
        let isDark = colorScheme == .dark
        let fillOpacity = isHovering ? (isDark ? 0.25 : 0.30) : (isDark ? 0.16 : 0.22)

        VStack(alignment: .leading, spacing: 2.5) {
            Text(item.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(isDetailedSmallMode ? 1 : (cardHeight >= 52 ? 2 : 1))

            if isDetailedSmallMode {
                HStack(spacing: 3) {
                    Image(systemName: "clock")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text(placement.timeText)
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)

                if !item.location.isEmpty {
                    HStack(spacing: 3) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text(item.location)
                            .font(.system(size: 9.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                } else if !item.notes.isEmpty && cardHeight >= 60 {
                    Text(item.notes)
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: max(22, cardHeight), alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accentColor.opacity(fillOpacity))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            accentColor.opacity(isHovering ? 0.85 : 0.62),
                            style: StrokeStyle(lineWidth: 1.15, dash: [4, 3])
                        )
                }
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture(perform: onTap)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            Button("查看 / 编辑详情", action: onTap)
            Button("标记为已完成", action: onToggleComplete)
            Button("在主列表中选中", action: onLocateInMain)
            Divider()
            Button("删除日程", role: .destructive, action: onDelete)
        }
    }
}

private struct ScheduleAgendaDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: HomeworkStore
    let homeworkId: UUID

    @State private var title: String = ""
    @State private var location: String = ""
    @State private var hasStartDate: Bool = false
    @State private var startDate: Date = Date()
    @State private var hasDueDate: Bool = false
    @State private var dueDate: Date = Date()
    @State private var notes: String = ""
    @State private var pendingConflictItem: HomeworkItem? = nil
    @State private var conflictAlertMessage: String = ""
    @State private var showConflictAlert: Bool = false

    private var currentItem: HomeworkItem? {
        store.item(for: homeworkId)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("日程详情")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.bordered)
                Button("保存") { saveChanges() }
                    .buttonStyle(.borderedProminent)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider().opacity(0.25)

            VStack(alignment: .leading, spacing: 10) {
                TextField("日程标题", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13.5, weight: .medium))

                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("地点 / 位置（选填，如：金岸食堂）", text: $location)
                        .textFieldStyle(.roundedBorder)
                }

                HStack(spacing: 8) {
                    Text("开始时间：")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    if hasStartDate {
                        DatePicker("", selection: $startDate, displayedComponents: [.date, .hourAndMinute])
                            .labelsHidden()
                        Button("清除") { hasStartDate = false }
                            .font(.system(size: 11))
                            .buttonStyle(.bordered)
                    } else {
                        Text("未设置")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                        Button("设置") {
                            startDate = dueDate.addingTimeInterval(-3600 * 2)
                            hasStartDate = true
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.bordered)
                    }
                }

                HStack(spacing: 8) {
                    Text("截止时间：")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    if hasDueDate {
                        DatePicker("", selection: $dueDate, displayedComponents: [.date, .hourAndMinute])
                            .labelsHidden()
                        Button("清除") { hasDueDate = false }
                            .font(.system(size: 11))
                            .buttonStyle(.bordered)
                    } else {
                        Text("未设置")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                        Button("设置") {
                            dueDate = hasStartDate ? startDate.addingTimeInterval(3600 * 2) : QuickDateOption.tomorrow.resolveDate()
                            hasDueDate = true
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.bordered)
                    }
                }

                TextField("备注（选填）", text: $notes, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
            }

            Divider().opacity(0.2)

            HStack {
                if let item = currentItem {
                    Button {
                        store.toggleCompletion(id: item.id)
                        dismiss()
                    } label: {
                        Label(item.isCompleted ? "撤销完成" : "标记已完成", systemImage: "checkmark.circle")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)

                    Button("在主列表定位") {
                        store.showCompletedArchive = false
                        store.selectedItemId = item.id
                        dismiss()
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button("删除", role: .destructive) {
                        store.deleteHomework(id: item.id)
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(16)
        .frame(width: 420)
        .onAppear {
            if let item = currentItem {
                title = item.title
                location = item.location
                hasStartDate = item.startDate != nil
                startDate = item.startDate ?? Date()
                hasDueDate = item.dueDate != nil
                dueDate = item.dueDate ?? QuickDateOption.tomorrow.resolveDate()
                notes = item.notes
            }
        }
        .alert("日程与课程时间冲突", isPresented: $showConflictAlert) {
            Button("返回修改", role: .cancel) {
                pendingConflictItem = nil
            }
            Button("仍要保存") {
                if let pending = pendingConflictItem {
                    store.updateHomework(pending)
                    pendingConflictItem = nil
                    dismiss()
                }
            }
        } message: {
            Text(conflictAlertMessage)
        }
    }

    private func saveChanges() {
        guard var updated = currentItem else {
            dismiss()
            return
        }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        updated.title = cleanTitle
        updated.location = location.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.startDate = hasStartDate ? startDate : nil
        updated.dueDate = hasDueDate ? dueDate : nil
        updated.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        let conflicts = ScheduleCalculator.conflictsForHomework(
            updated,
            scheduleEntries: store.scheduleEntries,
            settings: store.scheduleSettings
        )
        if !conflicts.isEmpty {
            pendingConflictItem = updated
            conflictAlertMessage = conflicts.prefix(3).map { "• \($0.summaryDescription)" }.joined(separator: "\n")
            showConflictAlert = true
            return
        }

        store.updateHomework(updated)
        dismiss()
    }
}

private struct ScheduleCourseCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: ScheduleEntry
    let isActiveInDisplayWeek: Bool
    let cardHeight: CGFloat
    let onTap: () -> Void
    let onCreateHomework: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    private var accentColor: Color {
        Color(hex: entry.colorHex)
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let bgOpacity = isActiveInDisplayWeek
            ? (isHovering ? (isDark ? 0.34 : 0.42) : (isDark ? 0.24 : 0.30))
            : (isDark ? 0.08 : 0.14)

        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 3) {
                Text(entry.courseName)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(isActiveInDisplayWeek ? .primary : .secondary)
                    .lineLimit(entry.periodSpan >= 2 ? 2 : 1)
                Spacer(minLength: 0)
            }

            if !entry.location.isEmpty {
                Text("@\(entry.location)")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(isActiveInDisplayWeek ? .secondary : .tertiary)
                    .lineLimit(1)
            }

            if entry.periodSpan >= 2, !entry.teacher.isEmpty {
                Text(entry.teacher)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if !isActiveInDisplayWeek {
                Text("非本周")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else if entry.weekParity != .all {
                Text(entry.weekParity.label)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(accentColor)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: max(22, cardHeight), alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accentColor.opacity(bgOpacity))
                .overlay(alignment: .leading) {
                    if isActiveInDisplayWeek {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(accentColor)
                            .frame(width: 3)
                            .padding(.vertical, 4)
                            .padding(.leading, 2)
                    }
                }
                .overlay {
                    if isActiveInDisplayWeek {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(accentColor.opacity(isHovering ? 0.78 : 0.45), lineWidth: 0.9)
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                accentColor.opacity(0.35),
                                style: StrokeStyle(lineWidth: 0.8, dash: [3, 3])
                            )
                    }
                }
        }
        .opacity(isActiveInDisplayWeek ? 1.0 : 0.45)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture(perform: onTap)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            Button("为这门课记一条作业", action: onCreateHomework)
            Button("编辑课程", action: onTap)
            Divider()
            Button("删除课程", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Course Editor Sheet

private struct ScheduleEntryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: HomeworkStore
    let draft: EditorDraft
    let onCreateHomework: (ScheduleEntry) -> Void

    @State private var courseName: String = ""
    @State private var location: String = ""
    @State private var teacher: String = ""
    @State private var weekday: Weekday = .monday
    @State private var startPeriod: Int = 1
    @State private var endPeriod: Int = 2
    @State private var startWeek: Int = 1
    @State private var endWeek: Int = 16
    @State private var weekParity: WeekParity = .all
    @State private var colorHex: String = Course.paletteHexes[0]
    @State private var linkedCourseId: UUID? = nil
    @State private var notes: String = ""
    @State private var pendingConflictEntry: ScheduleEntry? = nil
    @State private var conflictAlertMessage: String = ""
    @State private var showConflictAlert: Bool = false

    private var isEditing: Bool { draft.existingEntry != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(isEditing ? "编辑课程" : "添加课程")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.bordered)
                Button(isEditing ? "保存" : "添加") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .disabled(courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider().opacity(0.25)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("课程名称（如：高等数学、数据结构）", text: $courseName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13.5, weight: .medium))

                        HStack(spacing: 10) {
                            TextField("教室 / 地点（如：十教北 201）", text: $location)
                                .textFieldStyle(.roundedBorder)
                            TextField("任课教师（选填）", text: $teacher)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    // Time slots (adapts cleanly to Big / Small mode)
                    VStack(alignment: .leading, spacing: 6) {
                        let mode = store.scheduleSettings.periodDisplayMode
                        let previewLabel = ScheduleEntry(
                            courseName: "",
                            weekday: weekday,
                            startPeriod: startPeriod,
                            endPeriod: endPeriod
                        ).periodLabel(mode: mode)
                        Text("上课时间：\(weekday.shortLabel) · \(previewLabel) · \(store.scheduleSettings.timeRangeText(startPeriod: startPeriod, endPeriod: endPeriod))")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            Picker("星期", selection: $weekday) {
                                ForEach(Weekday.allCases) { d in
                                    Text(d.shortLabel).tag(d)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 78)

                            if mode == .big {
                                let bigSlots = store.scheduleSettings.bigPeriodSlots()
                                let startBig = max(1, min(6, (startPeriod + 1) / 2))
                                let endBig = max(startBig, min(6, (endPeriod + 1) / 2))

                                Picker("开始大节", selection: Binding(
                                    get: { startBig },
                                    set: { newBig in
                                        let wasSingle = (endBig == startBig)
                                        startPeriod = (newBig - 1) * 2 + 1
                                        if wasSingle || endPeriod < newBig * 2 {
                                            endPeriod = newBig * 2
                                        }
                                    }
                                )) {
                                    ForEach(bigSlots) { slot in
                                        Text("\(slot.titleText)（\(slot.startTimeText)）").tag(slot.index)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 148)

                                Text("至")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)

                                Picker("结束大节", selection: Binding(
                                    get: { endBig },
                                    set: { newEndBig in
                                        endPeriod = max(startBig, newEndBig) * 2
                                    }
                                )) {
                                    ForEach(bigSlots.filter { $0.index >= startBig }) { slot in
                                        Text("\(slot.titleText)（\(slot.endTimeText)）").tag(slot.index)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 148)
                            } else {
                                Picker("开始节次", selection: $startPeriod) {
                                    ForEach(1...12, id: \.self) { p in
                                        Text("第 \(p) 节").tag(p)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 88)
                                .onChange(of: startPeriod) { _, newStart in
                                    if endPeriod < newStart { endPeriod = newStart }
                                }

                                Text("至")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)

                                Picker("结束节次", selection: $endPeriod) {
                                    ForEach(startPeriod...12, id: \.self) { p in
                                        Text("第 \(p) 节").tag(p)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 88)
                            }
                        }
                    }

                    // Weeks & Parity
                    VStack(alignment: .leading, spacing: 6) {
                        Text("授课周次：第 \(startWeek)–\(endWeek) 周（\(weekParity.label)）")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 12) {
                            Stepper("起：\(startWeek)周", value: $startWeek, in: 1...store.scheduleSettings.totalWeeks)
                                .onChange(of: startWeek) { _, newStart in
                                    if endWeek < newStart { endWeek = newStart }
                                }
                            Stepper("止：\(endWeek)周", value: $endWeek, in: startWeek...store.scheduleSettings.totalWeeks)
                        }
                        .font(.system(size: 12))

                        Picker("", selection: $weekParity) {
                            ForEach(WeekParity.allCases, id: \.self) { p in
                                Text(p.label).tag(p)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    // Color + Homework Tag Link
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("卡片配色")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                ForEach(Course.paletteHexes, id: \.self) { hex in
                                    Button {
                                        colorHex = hex
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 18, height: 18)
                                            .overlay {
                                                if colorHex == hex {
                                                    Circle().strokeBorder(.primary, lineWidth: 2)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("关联作业科目")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Picker("", selection: $linkedCourseId) {
                                Text("自动匹配/新建").tag(UUID?.none)
                                ForEach(store.courses) { c in
                                    Text(c.name).tag(Optional(c.id))
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 150)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("课程备注（选填）")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextField("如：实验需带实验报告册、考勤要求...", text: $notes)
                            .textFieldStyle(.roundedBorder)
                    }

                    if let existing = draft.existingEntry {
                        Divider().opacity(0.2)
                        HStack {
                            Button {
                                let latest = makeEntry(preservingId: existing.id)
                                store.updateScheduleEntry(latest)
                                dismiss()
                                onCreateHomework(latest)
                            } label: {
                                Label("为这门课记一条作业", systemImage: "plus.circle.fill")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)

                            Spacer()

                            Button("删除课程", role: .destructive) {
                                store.deleteScheduleEntry(id: existing.id)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(16)
        .frame(width: 456, height: 470)
        .onAppear {
            if let e = draft.existingEntry {
                courseName = e.courseName
                location = e.location
                teacher = e.teacher
                weekday = e.weekday
                startPeriod = e.startPeriod
                endPeriod = e.endPeriod
                startWeek = e.startWeek
                endWeek = e.endWeek
                weekParity = e.weekParity
                colorHex = e.colorHex
                linkedCourseId = e.courseId
                notes = e.notes
            } else {
                weekday = draft.weekday
                startPeriod = draft.startPeriod
                endPeriod = draft.endPeriod
                endWeek = min(16, store.scheduleSettings.totalWeeks)
                let idx = (store.scheduleEntries.count) % Course.paletteHexes.count
                colorHex = Course.paletteHexes[idx]
            }
        }
        .alert("课程与已有日程冲突", isPresented: $showConflictAlert) {
            Button("返回调整", role: .cancel) {
                pendingConflictEntry = nil
            }
            Button("仍要保存课程") {
                if let pending = pendingConflictEntry {
                    commitSave(pending)
                    pendingConflictEntry = nil
                }
            }
        } message: {
            Text(conflictAlertMessage)
        }
    }

    private func makeEntry(preservingId: UUID?) -> ScheduleEntry {
        ScheduleEntry(
            id: preservingId ?? UUID(),
            courseName: courseName.trimmingCharacters(in: .whitespacesAndNewlines),
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            teacher: teacher.trimmingCharacters(in: .whitespacesAndNewlines),
            weekday: weekday,
            startPeriod: startPeriod,
            endPeriod: endPeriod,
            startWeek: startWeek,
            endWeek: endWeek,
            weekParity: weekParity,
            colorHex: colorHex,
            courseId: linkedCourseId,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func save() {
        let trimmed = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let candidate = makeEntry(preservingId: draft.existingEntry?.id)
        let conflicts = ScheduleCalculator.conflictsForScheduleEntry(
            candidate,
            items: store.items,
            settings: store.scheduleSettings
        )
        if !conflicts.isEmpty {
            pendingConflictEntry = candidate
            let listText = conflicts.prefix(4).map { "• \($0.summaryDescription)" }.joined(separator: "\n")
            let moreText = conflicts.count > 4 ? "\n…等共 \(conflicts.count) 处冲突" : ""
            conflictAlertMessage = "该课程与以下已有日程时间冲突：\n\(listText)\(moreText)"
            showConflictAlert = true
            return
        }
        commitSave(candidate)
    }

    private func commitSave(_ entry: ScheduleEntry) {
        if draft.existingEntry != nil {
            store.updateScheduleEntry(entry)
        } else {
            store.addScheduleEntry(entry)
        }
        dismiss()
    }
}

// MARK: - Schedule Settings Popover

private struct ScheduleSettingsPopoverView: View {
    @Bindable var store: HomeworkStore
    @Binding var currentDisplayWeek: Int

    @State private var confirmClear = false

    var body: some View {
        let rawWeek = ScheduleCalculator.rawWeekNumber(for: Date(), settings: store.scheduleSettings)

        VStack(alignment: .leading, spacing: 12) {
            Text("课表设置")
                .font(.system(size: 14, weight: .bold))

            Divider().opacity(0.2)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Display mode & weekend preference
                    VStack(alignment: .leading, spacing: 8) {
                        Text("课表视图")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Picker(
                            "",
                            selection: Binding(
                                get: { store.scheduleSettings.periodDisplayMode },
                                set: { mode in
                                    store.updateScheduleSettings { $0.periodDisplayMode = mode }
                                }
                            )
                        ) {
                            ForEach(SchedulePeriodDisplayMode.allCases, id: \.self) { mode in
                                Text(mode.detailLabel).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Toggle(
                            "显示周六、周日（7 天课表）",
                            isOn: Binding(
                                get: { store.scheduleSettings.showWeekend },
                                set: { val in store.updateScheduleSettings { $0.showWeekend = val } }
                            )
                        )
                        .font(.system(size: 12))
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

                    // Semester configuration
                    VStack(alignment: .leading, spacing: 8) {
                        Text("学期周次")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        HStack {
                            Text("第 1 周周一")
                                .font(.system(size: 12))
                            Spacer()
                            DatePicker(
                                "",
                                selection: Binding(
                                    get: { store.scheduleSettings.semesterStartDate },
                                    set: { newDate in
                                        let monday = ScheduleSettings.mondayOfWeek(containing: newDate)
                                        store.updateScheduleSettings { $0.semesterStartDate = monday }
                                        currentDisplayWeek = ScheduleCalculator.clampedWeekNumber(
                                            for: Date(),
                                            settings: store.scheduleSettings
                                        )
                                    }
                                ),
                                displayedComponents: .date
                            )
                            .labelsHidden()
                        }

                        HStack {
                            Text("学期总周数：\(store.scheduleSettings.totalWeeks) 周")
                                .font(.system(size: 12))
                            Spacer()
                            Stepper(
                                "",
                                value: Binding(
                                    get: { store.scheduleSettings.totalWeeks },
                                    set: { val in store.updateScheduleSettings { $0.totalWeeks = val } }
                                ),
                                in: 1...30
                            )
                            .labelsHidden()
                        }

                        Text("当前日期对应：第 \(rawWeek) 周")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: "#4DA3FF"))
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

                    // Optional pre-class notification
                    VStack(alignment: .leading, spacing: 8) {
                        Text("课前提醒（可选）")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Toggle(
                            "开启上课前系统通知（附带教室）",
                            isOn: Binding(
                                get: { store.scheduleSettings.preClassReminderEnabled },
                                set: { val in store.updateScheduleSettings { $0.preClassReminderEnabled = val } }
                            )
                        )
                        .font(.system(size: 12))

                        if store.scheduleSettings.preClassReminderEnabled {
                            HStack {
                                Text("提前提醒")
                                    .font(.system(size: 12))
                                Spacer()
                                Picker(
                                    "",
                                    selection: Binding(
                                        get: { store.scheduleSettings.preClassReminderMinutes },
                                        set: { mins in store.updateScheduleSettings { $0.preClassReminderMinutes = mins } }
                                    )
                                ) {
                                    Text("5 分钟").tag(5)
                                    Text("10 分钟").tag(10)
                                    Text("15 分钟").tag(15)
                                    Text("30 分钟").tag(30)
                                }
                                .labelsHidden()
                                .frame(width: 100)
                            }
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

                    // Bell schedule slots
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("每节作息时间（已预置湖南农大默认）")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("恢复默认") {
                                store.updateScheduleSettings {
                                    $0.periodSlots = PeriodSlot.hunauDefaultSlots()
                                }
                            }
                            .font(.system(size: 10.5))
                            .buttonStyle(.bordered)
                        }

                        ForEach(store.scheduleSettings.bigPeriodSlots()) { bigSlot in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(bigSlot.titleText)（\(bigSlot.timeRangeText)）")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color(hex: "#4DA3FF"))
                                    Spacer()
                                    Text(bigSlot.periodRangeText)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                }

                                ForEach([bigSlot.startPeriod, bigSlot.endPeriod], id: \.self) { periodNum in
                                    HStack(spacing: 8) {
                                        Text("第 \(periodNum) 节")
                                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                            .frame(width: 48, alignment: .leading)

                                        DatePicker(
                                            "",
                                            selection: slotTimeBinding(period: periodNum, isStart: true),
                                            displayedComponents: .hourAndMinute
                                        )
                                        .labelsHidden()

                                        Text("–")
                                            .foregroundStyle(.secondary)

                                        DatePicker(
                                            "",
                                            selection: slotTimeBinding(period: periodNum, isStart: false),
                                            displayedComponents: .hourAndMinute
                                        )
                                        .labelsHidden()
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

                    if !store.scheduleEntries.isEmpty {
                        HStack {
                            Spacer()
                            if confirmClear {
                                Button("取消") { confirmClear = false }
                                    .buttonStyle(.bordered)
                                Button("确认清空全部课程", role: .destructive) {
                                    store.clearScheduleEntries()
                                    confirmClear = false
                                }
                                .buttonStyle(.borderedProminent)
                            } else {
                                Button("清空全部课程", role: .destructive) {
                                    confirmClear = true
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .font(.system(size: 11.5))
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(14)
        .frame(width: 345, height: 420)
    }

    private func slotTimeBinding(period: Int, isStart: Bool) -> Binding<Date> {
        Binding<Date>(
            get: {
                let mins = store.scheduleSettings.slot(for: period).map {
                    isStart ? $0.startMinutes : $0.endMinutes
                } ?? (8 * 60)
                let startOfToday = Calendar.current.startOfDay(for: Date())
                return startOfToday.addingTimeInterval(Double(mins) * 60)
            },
            set: { newDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                let mins = (comps.hour ?? 8) * 60 + (comps.minute ?? 0)
                store.updateScheduleSettings { settings in
                    if let idx = settings.periodSlots.firstIndex(where: { $0.period == period }) {
                        if isStart {
                            settings.periodSlots[idx].startMinutes = mins
                            if settings.periodSlots[idx].endMinutes <= mins {
                                settings.periodSlots[idx].endMinutes = min(23 * 60 + 59, mins + 45)
                            }
                        } else {
                            settings.periodSlots[idx].endMinutes = max(settings.periodSlots[idx].startMinutes + 10, mins)
                        }
                    }
                }
            }
        )
    }
}
