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

                        if !draft.homeworkUpdates.isEmpty {
                            sectionTitle("修改 / 删除已有作业", count: draft.homeworkUpdates.count, symbol: "pencil.and.list.clipboard")
                            ForEach($draft.homeworkUpdates) { $hwUpd in
                                homeworkUpdateReviewCard($hwUpd)
                            }
                        }

                        if !draft.scheduleUpdates.isEmpty {
                            sectionTitle("修改 / 删除已有课程", count: draft.scheduleUpdates.count, symbol: "calendar.badge.clock")
                            ForEach($draft.scheduleUpdates) { $scUpd in
                                scheduleUpdateReviewCard($scUpd)
                            }
                        }

                        if !draft.homework.isEmpty {
                            sectionTitle("新增作业待办", count: draft.homework.count, symbol: "checklist")
                            ForEach($draft.homework) { $hw in
                                homeworkReviewCard($hw)
                            }
                        }

                        if !draft.schedule.isEmpty {
                            sectionTitle("新增课程安排", count: draft.schedule.count, symbol: "calendar.day.timeline.left")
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
                Text(headerSummaryText)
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
            .help("取消本次操作 (Esc)")
        }
    }

    private var headerSummaryText: String {
        var parts: [String] = []
        let addCount = draft.homework.count + draft.schedule.count
        let updCount = draft.homeworkUpdates.filter { $0.action != .delete }.count
            + draft.scheduleUpdates.filter { $0.action != .delete }.count
        let delCount = draft.homeworkUpdates.filter { $0.action == .delete }.count
            + draft.scheduleUpdates.filter { $0.action == .delete }.count
        if addCount > 0 { parts.append("新增 \(addCount) 项") }
        if updCount > 0 { parts.append("更新 \(updCount) 项") }
        if delCount > 0 { parts.append("删除 \(delCount) 项") }
        let prefix = parts.isEmpty ? "共 \(draft.totalItemCount) 项" : parts.joined(separator: " · ")
        return "\(prefix)，确认无误后执行"
    }

    // MARK: - Update / Delete Cards

    private func homeworkUpdateReviewCard(_ hwUpd: Binding<AIHomeworkUpdateDraft>) -> some View {
        let upd = hwUpd.wrappedValue
        let hasWarn = !upd.warnings.isEmpty
        let actionColor: Color = {
            switch upd.action {
            case .delete: return Color(hex: "#FF4D5E")
            case .complete: return Color(hex: "#34D399")
            case .reopen: return Color(hex: "#60A5FA")
            case .update: return Color(hex: "#A78BFA")
            }
        }()
        let diffLines = upd.changeSummaryLines(courses: store.courses)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    hwUpd.wrappedValue.isSelected.toggle()
                } label: {
                    Image(systemName: upd.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17))
                        .foregroundStyle(upd.isSelected ? actionColor : .secondary)
                }
                .buttonStyle(.plain)

                Text(upd.action.label)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(actionColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(actionColor.opacity(0.16)))

                if upd.action == .delete {
                    Text(upd.originalItem.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .strikethrough(upd.isSelected, color: actionColor)
                        .foregroundStyle(upd.isSelected ? .primary : .secondary)
                    Spacer()
                } else {
                    TextField("作业标题", text: hwUpd.updatedTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, weight: .semibold))

                    Menu {
                        Button("不指定科目") {
                            setHomeworkUpdateCourse(hwUpd, resolution: .unassigned)
                        }
                        Divider()
                        ForEach(store.courses) { course in
                            Button {
                                setHomeworkUpdateCourse(hwUpd, resolution: .matchedExact(courseId: course.id, courseName: course.name))
                            } label: {
                                Label(course.name, systemImage: course.iconName)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(courseColor(for: upd.updatedCourseResolution))
                                .frame(width: 6.5, height: 6.5)
                            Text(upd.updatedCourseResolution.displayLabel)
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
            }

            if upd.action != .delete {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        optionalDateControl(
                            label: "开始时间：",
                            date: Binding(
                                get: { hwUpd.wrappedValue.updatedStartDate },
                                set: { newVal in
                                    hwUpd.wrappedValue.updatedStartDate = newVal
                                    refreshHomeworkUpdateDateWarnings(hwUpd)
                                }
                            ),
                            defaultDate: {
                                let base = hwUpd.wrappedValue.updatedDueDate ?? Date()
                                return base.addingTimeInterval(-3600)
                            }
                        )

                        Spacer(minLength: 6)

                        Picker("", selection: hwUpd.updatedPriority) {
                            ForEach(HomeworkPriority.allCases, id: \.self) { p in
                                Text("\(p.label)优先级").tag(p)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 98)
                    }

                    optionalDateControl(
                        label: "截止时间：",
                        date: Binding(
                            get: { hwUpd.wrappedValue.updatedDueDate },
                            set: { newVal in
                                hwUpd.wrappedValue.updatedDueDate = newVal
                                refreshHomeworkUpdateDateWarnings(hwUpd)
                            }
                        ),
                        defaultDate: {
                            if let s = hwUpd.wrappedValue.updatedStartDate {
                                return s.addingTimeInterval(3600 * 2)
                            }
                            return QuickDateOption.tomorrow.resolveDate()
                        }
                    )

                    HStack(spacing: 6) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Text("地点：")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        TextField("地点（选填，如：金岸食堂）", text: hwUpd.updatedLocation)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                }
            }

            if !diffLines.isEmpty {
                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(diffLines, id: \.self) { line in
                        HStack(spacing: 5) {
                            Image(systemName: upd.action == .delete ? "trash" : "arrow.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(actionColor)
                            Text(line)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(actionColor.opacity(0.08))
                )
            }

            if !upd.reason.isEmpty {
                Text("原因：\(upd.reason)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            ForEach(upd.warnings) { warn in
                warningBadge(warn.message)
            }
        }
        .padding(11)
        .glassContentCard(
            cornerRadius: 13,
            isSelected: upd.isSelected,
            accent: upd.action == .delete ? Color(hex: "#FF4D5E") : (hasWarn ? Color(hex: "#FF9438") : actionColor)
        )
        .opacity(upd.isSelected ? 1.0 : 0.72)
    }

    private func scheduleUpdateReviewCard(_ scUpd: Binding<AIScheduleUpdateDraft>) -> some View {
        let upd = scUpd.wrappedValue
        let hasWarn = !upd.warnings.isEmpty
        let actionColor: Color = upd.action == .delete ? Color(hex: "#FF4D5E") : Color(hex: "#A78BFA")
        let bigSlots = store.scheduleSettings.bigPeriodSlots()
        let diffLines = upd.changeSummaryLines()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    scUpd.wrappedValue.isSelected.toggle()
                } label: {
                    Image(systemName: upd.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17))
                        .foregroundStyle(upd.isSelected ? actionColor : .secondary)
                }
                .buttonStyle(.plain)

                Text(upd.action.label)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(actionColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(actionColor.opacity(0.16)))

                Circle()
                    .fill(Color(hex: upd.originalEntry.colorHex))
                    .frame(width: 8, height: 8)

                if upd.action == .delete {
                    Text(upd.originalEntry.courseName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .strikethrough(upd.isSelected, color: actionColor)
                    Spacer()
                } else {
                    TextField("课程名称", text: scUpd.updatedCourseName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, weight: .semibold))

                    Text(store.scheduleSettings.timeRangeText(startPeriod: upd.updatedStartPeriod, endPeriod: upd.updatedEndPeriod))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            if upd.action != .delete {
                HStack(spacing: 8) {
                    Picker("星期", selection: scUpd.updatedWeekday) {
                        ForEach(Weekday.allCases) { d in
                            Text(d.shortLabel).tag(d)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 72)
                    .onChange(of: scUpd.wrappedValue.updatedWeekday) { _, _ in
                        refreshScheduleUpdateWarnings(scUpd)
                    }

                    Picker("开始大节", selection: Binding(
                        get: { upd.startBigPeriod },
                        set: { newBig in
                            let wasSingle = (upd.startBigPeriod == upd.endBigPeriod)
                            scUpd.wrappedValue.updatedStartPeriod = (newBig - 1) * 2 + 1
                            if wasSingle || upd.endBigPeriod < newBig {
                                scUpd.wrappedValue.updatedEndPeriod = newBig * 2
                            }
                            refreshScheduleUpdateWarnings(scUpd)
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
                        get: { upd.endBigPeriod },
                        set: { newEndBig in
                            scUpd.wrappedValue.updatedEndPeriod = max(upd.startBigPeriod, newEndBig) * 2
                            refreshScheduleUpdateWarnings(scUpd)
                        }
                    )) {
                        ForEach(bigSlots.filter { $0.index >= upd.startBigPeriod }) { slot in
                            Text(slot.titleText).tag(slot.index)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 86)

                    Spacer()

                    Picker("单双周", selection: scUpd.updatedWeekParity) {
                        ForEach(WeekParity.allCases, id: \.self) { p in
                            Text(p.label).tag(p)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 68)
                    .onChange(of: scUpd.wrappedValue.updatedWeekParity) { _, _ in
                        refreshScheduleUpdateWarnings(scUpd)
                    }
                }

                HStack(spacing: 8) {
                    TextField("教室地点（选填）", text: scUpd.updatedLocation)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))

                    TextField("教师（选填）", text: scUpd.updatedTeacher)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                        .frame(width: 110)

                    Stepper("\(upd.updatedStartWeek)–\(upd.updatedEndWeek)周", onIncrement: {
                        if scUpd.wrappedValue.updatedEndWeek < store.scheduleSettings.totalWeeks {
                            scUpd.wrappedValue.updatedEndWeek += 1
                            refreshScheduleUpdateWarnings(scUpd)
                        }
                    }, onDecrement: {
                        if scUpd.wrappedValue.updatedEndWeek > scUpd.wrappedValue.updatedStartWeek {
                            scUpd.wrappedValue.updatedEndWeek -= 1
                            refreshScheduleUpdateWarnings(scUpd)
                        }
                    })
                    .font(.system(size: 11))
                    .fixedSize()
                }
            }

            if !diffLines.isEmpty {
                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(diffLines, id: \.self) { line in
                        HStack(spacing: 5) {
                            Image(systemName: upd.action == .delete ? "trash" : "arrow.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(actionColor)
                            Text(line)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(actionColor.opacity(0.08))
                )
            }

            if !upd.reason.isEmpty {
                Text("原因：\(upd.reason)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            ForEach(upd.warnings) { warn in
                warningBadge(warn.message)
            }
        }
        .padding(11)
        .glassContentCard(
            cornerRadius: 13,
            isSelected: upd.isSelected,
            accent: upd.action == .delete ? Color(hex: "#FF4D5E") : (hasWarn ? Color(hex: "#FF9438") : Color(hex: upd.originalEntry.colorHex))
        )
        .opacity(upd.isSelected ? 1.0 : 0.72)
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

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    optionalDateControl(
                        label: "开始时间：",
                        date: Binding(
                            get: { hw.wrappedValue.startDate },
                            set: { newVal in
                                hw.wrappedValue.startDate = newVal
                                refreshHomeworkDateWarnings(hw)
                            }
                        ),
                        defaultDate: {
                            let base = hw.wrappedValue.dueDate ?? Date()
                            return base.addingTimeInterval(-3600)
                        }
                    )

                    Spacer(minLength: 6)

                    Picker("", selection: hw.priority) {
                        ForEach(HomeworkPriority.allCases, id: \.self) { p in
                            Text("\(p.label)优先级").tag(p)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 98)
                }

                optionalDateControl(
                    label: "截止时间：",
                    date: Binding(
                        get: { hw.wrappedValue.dueDate },
                        set: { newVal in
                            hw.wrappedValue.dueDate = newVal
                            refreshHomeworkDateWarnings(hw)
                        }
                    ),
                    defaultDate: {
                        if let s = hw.wrappedValue.startDate {
                            return s.addingTimeInterval(3600 * 2)
                        }
                        return QuickDateOption.tomorrow.resolveDate()
                    }
                )

                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text("地点：")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("地点（选填，如：金岸食堂）", text: hw.location)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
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

            if let reminderText = item.reminderSummaryText {
                HStack(spacing: 5) {
                    Image(systemName: "bell.badge")
                        .font(.system(size: 10))
                        .foregroundStyle(Color(hex: "#60A5FA"))
                    Text(reminderText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(hex: "#60A5FA"))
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

            if let existingMatch = item.similarExistingItem {
                HStack(spacing: 8) {
                    Button {
                        convertNewHomeworkToUpdate(draftId: item.id, existing: existingMatch)
                    } label: {
                        Label("改为更新原待办「\(existingMatch.title)」", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color(hex: "#8B5CF6"))
                }
                .padding(.top, 2)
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
                Text("确认执行（\(draft.selectedCount) 项）")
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

        let agendaConflicts = ScheduleCalculator.conflictsForScheduleEntry(
            candidate,
            items: effectiveAgendaPool(),
            settings: store.scheduleSettings
        )
        var seenAgenda = Set<String>()
        for conflict in agendaConflicts {
            let key = "\(conflict.homework.id.uuidString)-\(conflict.shortDateLabel)"
            guard seenAgenda.insert(key).inserted else { continue }
            rebuiltWarnings.append(
                AIPlanWarning(
                    message: "与日程「\(conflict.homework.title)」（\(conflict.shortDateLabel) \(conflict.agendaTimeText)）时间冲突",
                    isBlockingByDefault: true
                )
            )
        }

        sc.wrappedValue.warnings = rebuiltWarnings
    }

    private func setHomeworkUpdateCourse(_ hwUpd: Binding<AIHomeworkUpdateDraft>, resolution: AICourseResolution) {
        hwUpd.wrappedValue.updatedCourseResolution = resolution
        hwUpd.wrappedValue.warnings.removeAll {
            $0.message.contains("模糊匹配") || $0.message.contains("自动新建科目标签")
        }
    }

    private func refreshScheduleUpdateWarnings(_ scUpd: Binding<AIScheduleUpdateDraft>) {
        let current = scUpd.wrappedValue
        guard current.action == .update else { return }
        let candidate = current.toUpdatedEntry()
        var preserved = current.warnings.filter { !$0.message.contains("时间冲突") }

        let others = store.scheduleEntries.filter { $0.id != current.originalEntry.id }
        if let conflict = AIPlanValidator.findScheduleConflict(
            for: candidate,
            against: others,
            totalWeeks: store.scheduleSettings.totalWeeks
        ) {
            preserved.append(
                AIPlanWarning(
                    message: "调整后与「\(conflict.courseName)」（\(conflict.weekRangeText)）时间冲突",
                    isBlockingByDefault: true
                )
            )
        }

        let agendaConflicts = ScheduleCalculator.conflictsForScheduleEntry(
            candidate,
            items: effectiveAgendaPool(),
            settings: store.scheduleSettings
        )
        var seenAgenda = Set<String>()
        for conflict in agendaConflicts {
            let key = "\(conflict.homework.id.uuidString)-\(conflict.shortDateLabel)"
            guard seenAgenda.insert(key).inserted else { continue }
            preserved.append(
                AIPlanWarning(
                    message: "调整后与日程「\(conflict.homework.title)」（\(conflict.shortDateLabel) \(conflict.agendaTimeText)）时间冲突",
                    isBlockingByDefault: true
                )
            )
        }

        scUpd.wrappedValue.warnings = preserved
    }

    @ViewBuilder
    private func optionalDateControl(
        label: String,
        date: Binding<Date?>,
        defaultDate: @escaping () -> Date
    ) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            if let current = date.wrappedValue {
                DatePicker(
                    "",
                    selection: Binding(
                        get: { current },
                        set: { date.wrappedValue = $0 }
                    ),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                Button("清除") {
                    date.wrappedValue = nil
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            } else {
                Text("未设置")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Button("设置") {
                    date.wrappedValue = defaultDate()
                }
                .font(.system(size: 10.5, weight: .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .glassEffect(.regular.interactive(), in: .capsule)
                .buttonStyle(.plain)
            }
        }
    }

    private func effectiveSchedulePool() -> [ScheduleEntry] {
        let deletedIds = Set(draft.scheduleUpdates.filter { $0.action == .delete }.map(\.originalEntry.id))
        let updatedById = Dictionary(
            uniqueKeysWithValues: draft.scheduleUpdates.filter { $0.action == .update }.map { ($0.originalEntry.id, $0.toUpdatedEntry()) }
        )
        var pool: [ScheduleEntry] = []
        for entry in store.scheduleEntries {
            if deletedIds.contains(entry.id) { continue }
            pool.append(updatedById[entry.id] ?? entry)
        }
        pool.append(contentsOf: draft.schedule.map { $0.toScheduleEntry() })
        return pool
    }

    private func effectiveAgendaPool() -> [HomeworkItem] {
        let mutatedIds = Set(draft.homeworkUpdates.map(\.originalItem.id))
        var pool: [HomeworkItem] = store.items.filter { !$0.isCompleted && !mutatedIds.contains($0.id) }
        for upd in draft.homeworkUpdates where upd.action != .delete && upd.action != .complete {
            pool.append(upd.resultingItem(resolvedCourseId: upd.updatedCourseResolution.existingCourseId))
        }
        pool.append(contentsOf: draft.homework.map { $0.toProbeHomeworkItem() })
        return pool
    }

    private func refreshHomeworkDateWarnings(_ hw: Binding<AIHomeworkDraft>) {
        let draftItem = hw.wrappedValue
        if let target = draftItem.dueDate ?? draftItem.startDate, target >= Date() {
            hw.wrappedValue.warnings.removeAll { $0.message.contains("早于当前时间") }
        }
        if let s = draftItem.startDate, let d = draftItem.dueDate, d >= s {
            hw.wrappedValue.warnings.removeAll { $0.message.contains("早于开始时间") }
        } else if draftItem.startDate == nil || draftItem.dueDate == nil {
            hw.wrappedValue.warnings.removeAll { $0.message.contains("早于开始时间") }
        }
        hw.wrappedValue.warnings.removeAll { $0.message.contains("时间冲突") }
        let conflicts = ScheduleCalculator.conflictsForHomework(
            draftItem.toProbeHomeworkItem(),
            scheduleEntries: effectiveSchedulePool(),
            settings: store.scheduleSettings
        )
        var seen = Set<String>()
        for conflict in conflicts {
            let key = "\(conflict.entry.id.uuidString)-\(conflict.shortDateLabel)"
            guard seen.insert(key).inserted else { continue }
            hw.wrappedValue.warnings.append(
                AIPlanWarning(
                    message: "与课程「\(conflict.entry.courseName)」（\(conflict.weekdayLabel) \(conflict.shortDateLabel) \(conflict.courseTimeText)）时间冲突",
                    isBlockingByDefault: true
                )
            )
        }
    }

    private func refreshHomeworkUpdateDateWarnings(_ hwUpd: Binding<AIHomeworkUpdateDraft>) {
        let draftItem = hwUpd.wrappedValue
        if let target = draftItem.updatedDueDate ?? draftItem.updatedStartDate, target >= Date() {
            hwUpd.wrappedValue.warnings.removeAll { $0.message.contains("早于当前时间") }
        }
        if let s = draftItem.updatedStartDate, let d = draftItem.updatedDueDate, d >= s {
            hwUpd.wrappedValue.warnings.removeAll { $0.message.contains("早于开始时间") }
        } else if draftItem.updatedStartDate == nil || draftItem.updatedDueDate == nil {
            hwUpd.wrappedValue.warnings.removeAll { $0.message.contains("早于开始时间") }
        }
        hwUpd.wrappedValue.warnings.removeAll { $0.message.contains("时间冲突") }
        if draftItem.action != .delete && draftItem.action != .complete {
            let probe = draftItem.resultingItem(resolvedCourseId: draftItem.updatedCourseResolution.existingCourseId)
            let conflicts = ScheduleCalculator.conflictsForHomework(
                probe,
                scheduleEntries: effectiveSchedulePool(),
                settings: store.scheduleSettings
            )
            var seen = Set<String>()
            for conflict in conflicts {
                let key = "\(conflict.entry.id.uuidString)-\(conflict.shortDateLabel)"
                guard seen.insert(key).inserted else { continue }
                hwUpd.wrappedValue.warnings.append(
                    AIPlanWarning(
                        message: "调整后与课程「\(conflict.entry.courseName)」（\(conflict.weekdayLabel) \(conflict.shortDateLabel) \(conflict.courseTimeText)）时间冲突",
                        isBlockingByDefault: true
                    )
                )
            }
        }
    }

    private func convertNewHomeworkToUpdate(draftId: UUID, existing: HomeworkItem) {
        guard let idx = draft.homework.firstIndex(where: { $0.id == draftId }) else { return }
        let removed = draft.homework.remove(at: idx)
        if !draft.homeworkUpdates.contains(where: { $0.originalItem.id == existing.id }) {
            let converted = removed.convertedToUpdate(targeting: existing, courses: store.courses)
            draft.homeworkUpdates.insert(converted, at: 0)
        }
    }
}
