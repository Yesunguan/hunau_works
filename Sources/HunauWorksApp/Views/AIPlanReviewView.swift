import AppKit
import HunauWorksCore
import SwiftUI

struct AIPlanReviewView: View {
    @Bindable var store: HomeworkStore
    @Bindable var coordinator: AIPlanCoordinator
    @State private var draft: AIPlanDraft
    let focusHint: AIPlanFocusHint
    let onClose: () -> Void

    init(
        store: HomeworkStore,
        coordinator: AIPlanCoordinator,
        initialDraft: AIPlanDraft,
        focusHint: AIPlanFocusHint,
        onClose: @escaping () -> Void
    ) {
        self.store = store
        self.coordinator = coordinator
        self._draft = State(initialValue: initialDraft)
        self.focusHint = focusHint
        self.onClose = onClose
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                Divider().opacity(0.22)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !draft.droppedNotes.isEmpty {
                            calloutBanner(
                                icon: "exclamationmark.triangle.fill",
                                accent: Color(hex: "#FF9438"),
                                title: "部分片段未能识别",
                                lines: draft.droppedNotes
                            )
                        }

                        if !draft.clarifications.isEmpty {
                            calloutBanner(
                                icon: "sparkles",
                                accent: Color(hex: "#60A5FA"),
                                title: "AI 解析备注",
                                lines: draft.clarifications
                            )
                        }

                        if !draft.homework.isEmpty {
                            sectionTitle("作业待办", count: draft.homework.count, symbol: "checklist")
                            ForEach($draft.homework) { $hw in
                                homeworkReviewCard($hw)
                            }
                        }

                        if !draft.schedule.isEmpty {
                            sectionTitle("课程安排", count: draft.schedule.count, symbol: "calendar.day.timeline.left")
                            ForEach($draft.schedule) { $sc in
                                scheduleReviewCard($sc)
                            }
                        }
                    }
                    .padding(16)
                }
                .scrollIndicators(.never)

                Divider().opacity(0.22)

                footerBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }

            SubtleResizeGrip()
                .padding(6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#A78BFA"), Color(hex: "#60A5FA")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 26, height: 26)
                Image(systemName: "sparkles")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("AI 识别预览与确认")
                        .font(.system(size: 14.5, weight: .bold))
                    if draft.hasAnyWarning {
                        Text("含 \(draft.warningCount) 项提醒")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color(hex: "#FF9438"))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color(hex: "#FF9438").opacity(0.16)))
                    }
                }
                Text("共识别 \(draft.homework.count) 项作业 · \(draft.schedule.count) 门课程，确认无误后导入")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .help("取消本次导入 (Esc)")
        }
    }

    // MARK: - Homework Card

    private func homeworkReviewCard(_ hw: Binding<AIHomeworkDraft>) -> some View {
        let item = hw.wrappedValue
        let hasWarn = !item.warnings.isEmpty

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    hw.wrappedValue.isSelected.toggle()
                } label: {
                    Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17))
                        .foregroundStyle(item.isSelected ? Color(hex: "#34D399") : .secondary)
                }
                .buttonStyle(.plain)

                TextField("作业标题", text: hw.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .semibold))

                // Course selection menu
                Menu {
                    Button("不指定科目") {
                        setHomeworkCourse(hw, resolution: .unassigned)
                    }
                    Divider()
                    ForEach(store.courses) { course in
                        Button {
                            setHomeworkCourse(hw, resolution: .matchedExact(courseId: course.id, courseName: course.name))
                        } label: {
                            Label(course.name, systemImage: course.iconName)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(courseColor(for: item.courseResolution))
                            .frame(width: 6.5, height: 6.5)
                        Text(item.courseResolution.displayLabel)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: 10) {
                DatePicker(
                    "",
                    selection: hw.dueDate,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .onChange(of: hw.wrappedValue.dueDate) { _, newDate in
                    if newDate >= Date() {
                        hw.wrappedValue.warnings.removeAll { $0.message.contains("早于当前时间") }
                    }
                }

                Spacer()

                Picker("", selection: hw.priority) {
                    ForEach(HomeworkPriority.allCases, id: \.self) { p in
                        Text("\(p.label)优先级").tag(p)
                    }
                }
                .labelsHidden()
                .frame(width: 98)
            }

            if !item.subtasks.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("拆分步骤（\(item.subtasks.count)）")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(Array(item.subtasks.enumerated()), id: \.offset) { _, sub in
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                            Text(sub)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !item.notes.isEmpty {
                Text("备注：\(item.notes)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            ForEach(item.warnings) { warn in
                warningBadge(warn.message)
            }
        }
        .padding(11)
        .glassContentCard(
            cornerRadius: 13,
            isSelected: item.isSelected,
            accent: hasWarn ? Color(hex: "#FF9438") : Color(hex: "#4DA3FF")
        )
        .opacity(item.isSelected ? 1.0 : 0.72)
    }

    // MARK: - Schedule Card

    private func scheduleReviewCard(_ sc: Binding<AIScheduleDraft>) -> some View {
        let entry = sc.wrappedValue
        let hasWarn = !entry.warnings.isEmpty
        let bigSlots = store.scheduleSettings.bigPeriodSlots()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    sc.wrappedValue.isSelected.toggle()
                } label: {
                    Image(systemName: entry.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17))
                        .foregroundStyle(entry.isSelected ? Color(hex: "#34D399") : .secondary)
                }
                .buttonStyle(.plain)

                Circle()
                    .fill(Color(hex: entry.colorHex))
                    .frame(width: 8, height: 8)

                TextField("课程名称", text: sc.courseName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .semibold))
                    .onChange(of: sc.wrappedValue.courseName) { _, _ in
                        refreshScheduleWarnings(sc)
                    }

                Text(store.scheduleSettings.timeRangeText(startPeriod: entry.startPeriod, endPeriod: entry.endPeriod))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Picker("星期", selection: sc.weekday) {
                    ForEach(Weekday.allCases) { d in
                        Text(d.shortLabel).tag(d)
                    }
                }
                .labelsHidden()
                .frame(width: 72)
                .onChange(of: sc.wrappedValue.weekday) { _, _ in
                    refreshScheduleWarnings(sc)
                }

                Picker("开始大节", selection: Binding(
                    get: { entry.startBigPeriod },
                    set: { newBig in
                        let wasSingle = (entry.startBigPeriod == entry.endBigPeriod)
                        sc.wrappedValue.startPeriod = (newBig - 1) * 2 + 1
                        if wasSingle || entry.endBigPeriod < newBig {
                            sc.wrappedValue.endPeriod = newBig * 2
                        }
                        refreshScheduleWarnings(sc)
                    }
                )) {
                    ForEach(bigSlots) { slot in
                        Text(slot.titleText).tag(slot.index)
                    }
                }
                .labelsHidden()
                .frame(width: 86)

                Text("至")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Picker("结束大节", selection: Binding(
                    get: { entry.endBigPeriod },
                    set: { newEndBig in
                        sc.wrappedValue.endPeriod = max(entry.startBigPeriod, newEndBig) * 2
                        refreshScheduleWarnings(sc)
                    }
                )) {
                    ForEach(bigSlots.filter { $0.index >= entry.startBigPeriod }) { slot in
                        Text(slot.titleText).tag(slot.index)
                    }
                }
                .labelsHidden()
                .frame(width: 86)

                Spacer()

                Picker("单双周", selection: sc.weekParity) {
                    ForEach(WeekParity.allCases, id: \.self) { p in
                        Text(p.label).tag(p)
                    }
                }
                .labelsHidden()
                .frame(width: 68)
                .onChange(of: sc.wrappedValue.weekParity) { _, _ in
                    refreshScheduleWarnings(sc)
                }
            }

            HStack(spacing: 8) {
                TextField("教室地点（选填）", text: sc.location)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))

                TextField("教师（选填）", text: sc.teacher)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                    .frame(width: 110)

                Stepper("\(entry.startWeek)–\(entry.endWeek)周", onIncrement: {
                    if sc.wrappedValue.endWeek < store.scheduleSettings.totalWeeks {
                        sc.wrappedValue.endWeek += 1
                        refreshScheduleWarnings(sc)
                    }
                }, onDecrement: {
                    if sc.wrappedValue.endWeek > sc.wrappedValue.startWeek {
                        sc.wrappedValue.endWeek -= 1
                        refreshScheduleWarnings(sc)
                    }
                })
                .font(.system(size: 11))
                .fixedSize()
            }

            ForEach(entry.warnings) { warn in
                warningBadge(warn.message)
            }
        }
        .padding(11)
        .glassContentCard(
            cornerRadius: 13,
            isSelected: entry.isSelected,
            accent: hasWarn ? Color(hex: "#FF9438") : Color(hex: entry.colorHex)
        )
        .opacity(entry.isSelected ? 1.0 : 0.72)
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button {
                onClose()
                coordinator.submit(
                    text: draft.originalInput,
                    focusHint: focusHint,
                    forceThinking: true
                )
            } label: {
                Label("开启深度思考重析", systemImage: "brain.head.profile")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.glass)
            .disabled(coordinator.isAnalyzing)

            Spacer()

            Button("取消", action: onClose)
                .buttonStyle(.glass)

            Button {
                coordinator.commitReviewedDraft(draft)
                onClose()
            } label: {
                Text("确认添加（\(draft.selectedCount) 项）")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.glassProminent)
            .disabled(draft.selectedCount == 0 || coordinator.isAnalyzing)
        }
    }

    // MARK: - Helpers

    private func sectionTitle(_ title: String, count: Int, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(hex: "#60A5FA"))
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)
            Text("\(count)")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.tertiary)
        }
    }

    private func calloutBanner(icon: String, accent: Color, title: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            ForEach(lines, id: \.self) { line in
                Text("• \(line)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassContentCard(cornerRadius: 11, isSelected: true, accent: accent)
    }

    private func warningBadge(_ message: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Color(hex: "#FF9438"))
            Text(message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(hex: "#FF9438"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(hex: "#FF9438").opacity(0.14))
        )
    }

    private func courseColor(for resolution: AICourseResolution) -> Color {
        switch resolution {
        case let .matchedExact(id, _), let .fuzzySuggested(id, _, _):
            if let c = store.course(for: id) { return Color(hex: c.colorHex) }
            return .secondary
        case let .createNew(_, hex):
            return Color(hex: hex)
        case .unassigned:
            return .secondary
        }
    }

    private func setHomeworkCourse(_ hw: Binding<AIHomeworkDraft>, resolution: AICourseResolution) {
        hw.wrappedValue.courseResolution = resolution
        hw.wrappedValue.warnings.removeAll {
            $0.message.contains("模糊匹配") || $0.message.contains("自动新建科目标签")
        }
    }

    private func refreshScheduleWarnings(_ sc: Binding<AIScheduleDraft>) {
        let current = sc.wrappedValue
        let candidate = current.toScheduleEntry()
        var rebuiltWarnings: [AIPlanWarning] = []

        if store.scheduleEntries.contains(where: { existing in
            existing.courseName.caseInsensitiveCompare(candidate.courseName) == .orderedSame
                && existing.weekday == candidate.weekday
                && existing.startPeriod == candidate.startPeriod
                && existing.endPeriod == candidate.endPeriod
                && existing.startWeek == candidate.startWeek
                && existing.endWeek == candidate.endWeek
                && existing.weekParity == candidate.weekParity
        }) {
            rebuiltWarnings.append(
                AIPlanWarning(
                    message: "课表中已存在完全相同的「\(candidate.courseName)」安排",
                    isBlockingByDefault: true
                )
            )
        } else if let conflict = AIPlanValidator.findScheduleConflict(
            for: candidate,
            against: store.scheduleEntries,
            totalWeeks: store.scheduleSettings.totalWeeks
        ) {
            rebuiltWarnings.append(
                AIPlanWarning(
                    message: "与已有课程「\(conflict.courseName)」（\(conflict.weekRangeText)）时间冲突",
                    isBlockingByDefault: true
                )
            )
        }

        sc.wrappedValue.warnings = rebuiltWarnings
    }
}
