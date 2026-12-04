import HunauWorksCore
import SwiftUI

struct QuickAddBarView: View {
    @Bindable var store: HomeworkStore
    var isCompact: Bool = false

    @State private var title: String = ""
    @State private var selectedCourseId: UUID? = nil
    @State private var selectedQuickDate: QuickDateOption = .tomorrow
    @State private var useCustomDate: Bool = false
    @State private var customDate: Date = QuickDateOption.tomorrow.resolveDate()
    @State private var hasStartDate: Bool = false
    @State private var customStartDate: Date = Date()
    @State private var hasDueDate: Bool = true
    @State private var customLocation: String = ""
    @State private var priority: HomeworkPriority = .medium
    @State private var showDatePopover: Bool = false
    @State private var showConflictAlert: Bool = false
    @State private var conflictAlertMessage: String = ""
    @State private var pendingConflictSubmission: PendingSubmission? = nil

    private struct PendingSubmission {
        let title: String
        let courseId: UUID?
        let startDate: Date?
        let dueDate: Date?
        let location: String
        let priority: HomeworkPriority
    }

    private var effectiveCourseId: UUID? {
        selectedCourseId ?? store.selectedCourseId ?? store.courses.first?.id
    }

    private var effectiveStartDate: Date? {
        hasStartDate ? customStartDate : nil
    }

    private var effectiveDueDate: Date? {
        guard hasDueDate else { return nil }
        return useCustomDate ? customDate : selectedQuickDate.resolveDate()
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)

                TextField("添加新作业，回车立即记录...", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit(submit)

                if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(action: submit) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glassProminent)
                    .clipShape(Circle())
                    .help("保存作业 (Return)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassContentCard(cornerRadius: 13)

            // Quick metadata strip: course picker + quick date capsules + priority
            HStack(spacing: 6) {
                // Course selector menu
                Menu {
                    Button("不指定科目") { selectedCourseId = nil }
                    Divider()
                    ForEach(store.courses) { course in
                        Button {
                            selectedCourseId = course.id
                        } label: {
                            Label(course.name, systemImage: course.iconName)
                        }
                    }
                } label: {
                    let currentCourse = store.course(for: effectiveCourseId)
                    HStack(spacing: 4) {
                        Circle()
                            .fill(currentCourse.map { Color(hex: $0.colorHex) } ?? .secondary)
                            .frame(width: 6, height: 6)
                        Text(currentCourse?.name ?? "科目")
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Quick date chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach([QuickDateOption.tonight, .tomorrow, .inTwoDays, .thisFriday]) { opt in
                            let active = !useCustomDate && selectedQuickDate == opt
                            Button {
                                useCustomDate = false
                                selectedQuickDate = opt
                            } label: {
                                Text(opt.label)
                                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .glassEffect(
                                        active ? .regular.tint(.accentColor.opacity(0.45)).interactive() : .regular.interactive(),
                                        in: .capsule
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            showDatePopover.toggle()
                        } label: {
                            let hasBadgeInfo = hasStartDate || !hasDueDate || useCustomDate || !customLocation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            HStack(spacing: 3) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 10))
                                if hasBadgeInfo {
                                    Text(customDateBadgeLabel)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .glassEffect(
                                hasBadgeInfo ? .regular.tint(.accentColor.opacity(0.45)).interactive() : .regular.interactive(),
                                in: .capsule
                            )
                        }
                        .buttonStyle(.plain)
                        .onChange(of: selectedQuickDate) { _, _ in
                            hasDueDate = true
                        }
                        .popover(isPresented: $showDatePopover, arrowEdge: .top) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 6) {
                                    Image(systemName: "mappin.and.ellipse")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    TextField("地点（选填，如：金岸食堂）", text: $customLocation)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 12))
                                }

                                Divider()

                                HStack {
                                    Text("开始时间")
                                        .font(.headline)
                                    Spacer()
                                    if hasStartDate {
                                        Button("清除") {
                                            hasStartDate = false
                                        }
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .buttonStyle(.plain)
                                    } else {
                                        Button("设置开始") {
                                            customStartDate = Date()
                                            hasStartDate = true
                                        }
                                        .font(.system(size: 11.5, weight: .medium))
                                        .buttonStyle(.bordered)
                                    }
                                }
                                if hasStartDate {
                                    DatePicker(
                                        "",
                                        selection: $customStartDate,
                                        displayedComponents: [.date, .hourAndMinute]
                                    )
                                    .labelsHidden()
                                } else {
                                    Text("开始时间：未设置")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }

                                Divider()

                                HStack {
                                    Text("截止时间")
                                        .font(.headline)
                                    Spacer()
                                    if hasDueDate {
                                        Button("无截止") {
                                            hasDueDate = false
                                            useCustomDate = false
                                        }
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .buttonStyle(.plain)
                                    } else {
                                        Button("设置截止") {
                                            hasDueDate = true
                                        }
                                        .font(.system(size: 11.5, weight: .medium))
                                        .buttonStyle(.bordered)
                                    }
                                }
                                if hasDueDate {
                                    DatePicker(
                                        "",
                                        selection: $customDate,
                                        displayedComponents: [.date, .hourAndMinute]
                                    )
                                    .labelsHidden()
                                    .datePickerStyle(.graphical)
                                    .onChange(of: customDate) { _, _ in
                                        hasDueDate = true
                                        useCustomDate = true
                                    }
                                } else {
                                    Text("截止时间：未设置")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }

                                HStack {
                                    Spacer()
                                    Button("确定") {
                                        showDatePopover = false
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                            }
                            .padding(14)
                            .frame(width: 280)
                        }
                    }
                }
                .scrollIndicators(.never)

                // Priority cycle pill
                Button {
                    let all = HomeworkPriority.allCases
                    let nextIdx = (all.firstIndex(of: priority)! + 1) % all.count
                    priority = all[nextIdx]
                } label: {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(GlassPalette.priorityColor(priority))
                            .frame(width: 6, height: 6)
                        Text(priority.label)
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .help("点击切换优先级（低 / 中 / 高）")
            }
        }
        .alert("日程与课程时间冲突", isPresented: $showConflictAlert) {
            Button("返回修改", role: .cancel) {
                pendingConflictSubmission = nil
            }
            Button("仍要添加") {
                if let pending = pendingConflictSubmission {
                    commitSubmission(pending)
                    pendingConflictSubmission = nil
                }
            }
        } message: {
            Text(conflictAlertMessage)
        }
    }

    private var customDateBadgeLabel: String {
        let loc = customLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        var base: String = ""
        if !hasDueDate && hasStartDate {
            base = "起 \(UrgencyCalculator.dueDateFormatted(customStartDate))"
        } else if !hasDueDate {
            base = "无截止"
        } else if hasStartDate {
            base = useCustomDate ? "起·\(UrgencyCalculator.dueDateFormatted(customDate))" : "有开始"
        } else if useCustomDate {
            base = UrgencyCalculator.dueDateFormatted(customDate)
        }
        if !loc.isEmpty {
            return base.isEmpty ? loc : "\(base) · \(loc)"
        }
        return base.isEmpty ? "自定义" : base
    }

    private func submit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let trimmedLoc = customLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        let pending = PendingSubmission(
            title: trimmed,
            courseId: effectiveCourseId,
            startDate: effectiveStartDate,
            dueDate: effectiveDueDate,
            location: trimmedLoc,
            priority: priority
        )
        let probe = HomeworkItem(
            title: pending.title,
            courseId: pending.courseId,
            startDate: pending.startDate,
            dueDate: pending.dueDate,
            location: pending.location,
            priority: pending.priority
        )
        let conflicts = ScheduleCalculator.conflictsForHomework(
            probe,
            scheduleEntries: store.scheduleEntries,
            settings: store.scheduleSettings
        )
        if !conflicts.isEmpty {
            pendingConflictSubmission = pending
            let lines = conflicts.prefix(3).map { "• \($0.summaryDescription)" }.joined(separator: "\n")
            conflictAlertMessage = "该安排与以下课程时间冲突：\n\(lines)"
            showConflictAlert = true
            return
        }
        commitSubmission(pending)
    }

    private func commitSubmission(_ pending: PendingSubmission) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            store.addHomework(
                title: pending.title,
                courseId: pending.courseId,
                startDate: pending.startDate,
                dueDate: pending.dueDate,
                location: pending.location,
                priority: pending.priority
            )
            store.showCompletedArchive = false
        }
        title = ""
        useCustomDate = false
        hasStartDate = false
        hasDueDate = true
        customLocation = ""
    }
}

struct QuickCaptureHUDView: View {
    @Bindable var store: HomeworkStore
    let onDismiss: () -> Void

    @State private var title: String = ""
    @State private var selectedCourseId: UUID? = nil
    @State private var selectedOption: QuickDateOption = .tomorrow
    @State private var priority: HomeworkPriority = .medium
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(hex: "#4DA3FF"))

                TextField("快速记录一条作业（回车保存，Esc 取消）...", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .medium))
                    .focused($isTitleFocused)
                    .onSubmit(submit)

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .keyboardShortcut(.escape, modifiers: [])
            }

            // Course selection row
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.courses) { course in
                        let selected = (selectedCourseId ?? store.courses.first?.id) == course.id
                        Button {
                            selectedCourseId = course.id
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(Color(hex: course.colorHex))
                                    .frame(width: 7, height: 7)
                                Text(course.name)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .glassEffect(
                                selected ? .regular.tint(Color(hex: course.colorHex).opacity(0.42)).interactive() : .regular.interactive(),
                                in: .capsule
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Quick date + priority + submit
            HStack(spacing: 6) {
                ForEach(QuickDateOption.allCases) { opt in
                    let active = selectedOption == opt
                    Button {
                        selectedOption = opt
                    } label: {
                        Text(opt.label)
                            .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .glassEffect(
                                active ? .regular.tint(.accentColor.opacity(0.45)).interactive() : .regular.interactive(),
                                in: .capsule
                            )
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Picker("", selection: $priority) {
                    ForEach(HomeworkPriority.allCases, id: \.self) { p in
                        Text(p.label).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 98)
                .padding(.trailing, 4)

                Button("保存", action: submit)
                    .buttonStyle(.glassProminent)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            applyQuickCapturePrefill()
        }
        .onChange(of: store.quickCaptureToken) { _, _ in
            applyQuickCapturePrefill()
        }
    }

    private func applyQuickCapturePrefill() {
        if let prefillId = store.quickCapturePrefillCourseId {
            selectedCourseId = prefillId
        } else {
            selectedCourseId = store.courses.first?.id
        }
        title = store.quickCapturePrefillTitle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            isTitleFocused = true
        }
    }

    private func submit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addHomework(
            title: trimmed,
            courseId: selectedCourseId ?? store.courses.first?.id,
            dueDate: selectedOption.resolveDate(),
            priority: priority
        )
        title = ""
        onDismiss()
    }
}
