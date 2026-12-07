import AppKit
import HunauWorksCore
import SwiftUI

struct EduSyncSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: HomeworkStore
    let onImported: (String) -> Void

    private static let defaultPortalURL = EduSyncConfig.defaultPortalURLString

    @State private var client = EduSystemClient()
    @State private var portalURLInput: String = EduSyncSheetView.defaultPortalURL
    @State private var showCustomPortalURL: Bool = false
    @State private var selectedSemesterTerm: String = ""
    @State private var suggestedSemesters: [EduSemesterOption] = []

    @State private var studentId: String = ""
    @State private var password: String = ""
    @State private var revealPassword: Bool = false
    @State private var rememberCredentials: Bool = true
    @State private var hasSavedCredentials: Bool = false
    @State private var didInitialize: Bool = false

    @State private var captchaChallenge: EduCaptchaChallenge? = nil
    @State private var captchaCode: String = ""
    @State private var isRefreshingCaptcha: Bool = false

    @State private var isLoading: Bool = false
    @State private var loadingStatusText: String = "正在登录统一身份认证并获取课表..."
    @State private var activeTask: Task<Void, Never>? = nil

    @State private var errorMessage: String? = nil
    @State private var showICSFallbackHint: Bool = false
    @State private var noticeMessage: String? = nil

    @State private var fetchedResult: EduTimetableResult? = nil
    @State private var selectedPreviewSemester: String = ""
    @State private var showAllConflicts: Bool = false

    private var normalizedPortalURL: String {
        let trimmed = portalURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultPortalURL : trimmed
    }

    private var portalDisplaySummary: String {
        if normalizedPortalURL == Self.defaultPortalURL {
            return "湖南农大教务系统 (jwxt.hunau.edu.cn)"
        }
        if let host = URL(string: normalizedPortalURL)?.host, !host.isEmpty {
            return "自定义地址 (\(host))"
        }
        return "自定义地址"
    }

    private var canSubmitLogin: Bool {
        let hasId = !studentId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasPwd = !password.isEmpty
        let captchaReady = captchaChallenge == nil
            || !captchaCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return !isLoading && !isRefreshingCaptcha && hasId && hasPwd && captchaReady
    }

    private var loginSemesterOptions: [EduSemesterOption] {
        var options = suggestedSemesters
        let saved = selectedSemesterTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        if !saved.isEmpty && !options.contains(where: { $0.id == saved }) {
            options.insert(EduSemesterOption(id: saved, label: saved, isCurrent: false), at: 0)
        }
        return options
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar

            Divider().opacity(0.24)

            if let result = fetchedResult {
                previewPhase(result: result)
            } else {
                loginPhase
            }
        }
        .padding(16)
        .frame(width: 500, height: 520)
        .onAppear {
            initializeIfNeeded()
        }
        .onChange(of: portalURLInput) { _, _ in
            if captchaChallenge != nil || !captchaCode.isEmpty {
                captchaChallenge = nil
                captchaCode = ""
            }
        }
        .onDisappear {
            cancelActiveTask()
            password = ""
            captchaCode = ""
            captchaChallenge = nil
            let sessionClient = client
            Task {
                await sessionClient.resetSession()
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: "#60A5FA").opacity(0.18))
                Image(systemName: fetchedResult == nil ? "arrow.triangle.2.circlepath" : "calendar.badge.checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: "#60A5FA"))
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(fetchedResult == nil ? "湖南农大教务课表同步" : "确认导入教务课表")
                    .font(.system(size: 15, weight: .bold))

                if let result = fetchedResult {
                    HStack(spacing: 6) {
                        Text(result.semesterLabel.isEmpty ? result.semesterTerm : result.semesterLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        if let name = sanitizedDisplayName(result.studentName) {
                            Text("· \(name)")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    }
                } else {
                    Text("直连统一身份认证与教务系统，不经过任何第三方服务器")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            Button("关闭") {
                cancelActiveTask()
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - Phase 1: Login & Config Form

    private var loginPhase: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    portalAndSemesterCard
                    credentialsCard

                    if let challenge = captchaChallenge {
                        captchaCard(challenge: challenge)
                    }

                    if let noticeMessage {
                        HStack(spacing: 7) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(hex: "#34D399"))
                            Text(noticeMessage)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color(hex: "#34D399"))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(hex: "#34D399").opacity(0.12))
                        )
                    }

                    if let errorMessage {
                        errorBanner(message: errorMessage, showICSHint: showICSFallbackHint)
                    }
                }
                .padding(.vertical, 1)
            }
            .scrollIndicators(.never)

            Divider().opacity(0.22)

            loginFooter
        }
    }

    private var portalAndSemesterCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "globe")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(hex: "#60A5FA"))
                Text(portalDisplaySummary)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showCustomPortalURL.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("自定义地址")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: showCustomPortalURL ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if showCustomPortalURL {
                HStack(spacing: 6) {
                    TextField("教务系统地址（如 http://jwxt.hunau.edu.cn/jsxsd/）", text: $portalURLInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                        .disabled(isLoading)

                    if normalizedPortalURL != Self.defaultPortalURL {
                        Button("恢复默认") {
                            portalURLInput = Self.defaultPortalURL
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isLoading)
                    }
                }
            }

            HStack(spacing: 8) {
                Text("目标学期")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Picker("", selection: $selectedSemesterTerm) {
                    Text("自动（当前默认学期）").tag("")
                    ForEach(loginSemesterOptions) { option in
                        Text(option.isCurrent ? "\(option.label)（当前）" : option.label)
                            .tag(option.id)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
                .disabled(isLoading)
            }

            if let lastSyncedAt = store.scheduleSettings.eduSync.lastSyncedAt {
                HStack(spacing: 5) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Text("上次同步：\(formatSyncDate(lastSyncedAt))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassContentCard(cornerRadius: 12)
    }

    private var credentialsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("统一身份认证账号")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if hasSavedCredentials {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(hex: "#34D399"))
                            .frame(width: 6.5, height: 6.5)
                        Text("已从钥匙串载入")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(hex: "#34D399"))
                    }
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "person.text.rectangle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                TextField("请输入学号", text: $studentId)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5, design: .rounded))
                    .disabled(isLoading)
            }

            HStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                Group {
                    if revealPassword {
                        TextField("请输入统一身份认证密码", text: $password)
                    } else {
                        SecureField("请输入统一身份认证密码", text: $password)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
                .disabled(isLoading)
                .onSubmit {
                    if canSubmitLogin {
                        startSync()
                    }
                }

                Button {
                    revealPassword.toggle()
                } label: {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(revealPassword ? "隐藏密码" : "显示密码")
            }

            HStack(spacing: 8) {
                Toggle("记住账号密码到钥匙串", isOn: $rememberCredentials)
                    .font(.system(size: 12))
                    .disabled(isLoading)

                Spacer()

                if hasSavedCredentials {
                    Button("清除已存凭据", role: .destructive) {
                        clearSavedCredentials()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isLoading)
                }
            }

            Text("学号与密码仅加密保存在本地 macOS 钥匙串（独立服务 com.hunau.works.edu），绝不写入 store.json 或日志。")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassContentCard(cornerRadius: 12)
    }

    private func captchaCard(challenge: EduCaptchaChallenge) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("安全验证（需手动输入验证码）", systemImage: "shield.lefthalf.filled")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(hex: "#FF9438"))
                Spacer()
                Button {
                    refreshCaptcha()
                } label: {
                    HStack(spacing: 4) {
                        if isRefreshingCaptcha {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        Text("换一张")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isLoading || isRefreshingCaptcha)
            }

            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.95))
                    if let nsImage = NSImage(data: challenge.imageData) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .padding(3)
                    } else {
                        Text("无法显示")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 126, height: 42)
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.8)
                }

                TextField("请输入图中验证码", text: $captchaCode)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .disabled(isLoading)
                    .onSubmit {
                        if canSubmitLogin {
                            startSync()
                        }
                    }
            }

            if !challenge.prompt.isEmpty {
                Text(challenge.prompt)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassContentCard(cornerRadius: 12, isSelected: true, accent: Color(hex: "#FF9438"))
    }

    private var loginFooter: some View {
        HStack(spacing: 10) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                Text(loadingStatusText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("取消同步") {
                    cancelActiveTask()
                    noticeMessage = "已取消同步请求"
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Text("直接连接教务系统，公网即可访问")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(captchaChallenge == nil ? "登录并获取课表" : "提交验证码并获取") {
                    startSync()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSubmitLogin)
            }
        }
    }

    // MARK: - Phase 2: Fetched Course Preview & Conflict Check

    private func previewPhase(result: EduTimetableResult) -> some View {
        let conflicts = ScheduleCalculator.conflictsForScheduleEntries(
            result.entries,
            items: store.items,
            settings: store.scheduleSettings
        )
        let conflictsByEntryId = Dictionary(grouping: conflicts, by: \.entry.id)
        let sortedEntries = result.entries.sorted { lhs, rhs in
            if lhs.weekday.rawValue != rhs.weekday.rawValue {
                return lhs.weekday.rawValue < rhs.weekday.rawValue
            }
            if lhs.startPeriod != rhs.startPeriod {
                return lhs.startPeriod < rhs.startPeriod
            }
            if lhs.startWeek != rhs.startWeek {
                return lhs.startWeek < rhs.startWeek
            }
            return lhs.courseName < rhs.courseName
        }
        let uniqueCourseCount = Set(result.entries.map(\.courseName)).count
        let semesterOptions = previewSemesterOptions(for: result)

        return VStack(alignment: .leading, spacing: 10) {
            // Summary + Semester Switcher Bar
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "books.vertical.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: "#60A5FA"))
                    Text("共 \(result.entries.count) 条排课（\(uniqueCourseCount) 门课）")
                        .font(.system(size: 12, weight: .semibold))
                }

                Spacer(minLength: 6)

                if !semesterOptions.isEmpty {
                    HStack(spacing: 5) {
                        Text("学期")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $selectedPreviewSemester) {
                            ForEach(semesterOptions) { option in
                                Text(option.isCurrent ? "\(option.label)（当前）" : option.label)
                                    .tag(option.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 170)
                        .disabled(isLoading)
                        .onChange(of: selectedPreviewSemester) { _, newTerm in
                            guard let current = fetchedResult,
                                  !newTerm.isEmpty,
                                  newTerm != current.semesterTerm,
                                  !isLoading else { return }
                            switchSemester(to: newTerm)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassContentCard(cornerRadius: 11)

            // Live Conflict Banner or Clean Check Badge
            if !conflicts.isEmpty {
                conflictWarningBanner(conflicts: conflicts)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: "#34D399"))
                    Text("已对照现有作业与日程检查，未发现时间冲突")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(hex: "#34D399"))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: "#34D399").opacity(0.11))
                )
            }

            if !result.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(result.warnings.prefix(2).enumerated()), id: \.offset) { _, warning in
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color(hex: "#60A5FA"))
                            Text(warning)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color(hex: "#60A5FA").opacity(0.10))
                )
            }

            if let errorMessage {
                errorBanner(message: errorMessage, showICSHint: showICSFallbackHint)
            }

            // Course Preview List
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(sortedEntries) { entry in
                        previewCourseRow(
                            entry: entry,
                            entryConflicts: conflictsByEntryId[entry.id] ?? []
                        )
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.never)

            Divider().opacity(0.22)

            // Preview Footer Actions
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                    Text(loadingStatusText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("取消") {
                        cancelActiveTask()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button("重新登录") {
                        errorMessage = nil
                        showICSFallbackHint = false
                        noticeMessage = nil
                        fetchedResult = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if !store.scheduleEntries.isEmpty {
                        Text("现有 \(store.scheduleEntries.count) 条")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }

                    Spacer()

                    Button("合并追加") {
                        commitImport(result: result, conflicts: conflicts, replaceExisting: false)
                    }
                    .buttonStyle(.bordered)
                    .disabled(result.entries.isEmpty)

                    Button("替换现有课表") {
                        commitImport(result: result, conflicts: conflicts, replaceExisting: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(result.entries.isEmpty)
                }
            }
        }
    }

    private func conflictWarningBanner(conflicts: [AgendaCourseConflict]) -> some View {
        let visibleConflicts = showAllConflicts ? conflicts : Array(conflicts.prefix(2))
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "#FF9438"))
                Text("发现 \(conflicts.count) 处与现有日程的时间冲突")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: "#FF9438"))
                Spacer()
                if conflicts.count > 2 {
                    Button(showAllConflicts ? "收起" : "展开全部") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showAllConflicts.toggle()
                        }
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(hex: "#FF9438"))
                }
            }

            ForEach(visibleConflicts) { conflict in
                Text("• \(conflict.summaryDescription)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(hex: "#FF9438").opacity(0.13))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color(hex: "#FF9438").opacity(0.35), lineWidth: 0.8)
                }
        )
    }

    private func previewCourseRow(entry: ScheduleEntry, entryConflicts: [AgendaCourseConflict]) -> some View {
        let accent = Color(hex: entry.colorHex)
        let hasConflict = !entryConflicts.isEmpty
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(accent)
                    .frame(width: 3.5, height: 28)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.courseName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)

                        if hasConflict {
                            HStack(spacing: 3) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 9))
                                Text("冲突 \(entryConflicts.count)")
                                    .font(.system(size: 9.5, weight: .bold))
                            }
                            .foregroundStyle(Color(hex: "#FF9438"))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(Color(hex: "#FF9438").opacity(0.16))
                            )
                        }
                    }

                    HStack(spacing: 6) {
                        Text("\(entry.weekday.shortLabel) · \(entry.periodLabel(mode: store.scheduleSettings.periodDisplayMode))")
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)

                        Text(entry.weekRangeText)
                            .font(.system(size: 10.5, design: .rounded))
                            .foregroundStyle(.tertiary)

                        if !entry.location.isEmpty {
                            Text("@\(entry.location)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        if !entry.teacher.isEmpty {
                            Text(entry.teacher)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                Text(store.scheduleSettings.timeRangeText(startPeriod: entry.startPeriod, endPeriod: entry.endPeriod))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }

            if let firstConflict = entryConflicts.first {
                Text("⚠ 与日程「\(firstConflict.homework.title)」(\(firstConflict.shortDateLabel) \(firstConflict.agendaTimeText)) 冲突")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(hex: "#FF9438"))
                    .padding(.leading, 11)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassContentCard(
            cornerRadius: 10,
            isSelected: hasConflict,
            accent: hasConflict ? Color(hex: "#FF9438") : accent
        )
    }

    private func errorBanner(message: String, showICSHint: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "#FF5E6C"))
                Text(message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(hex: "#FF5E6C"))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }

            if showICSHint {
                Text("提示：也可在课程表右上角点击「.ics」导入 WakeUp 或教务处导出的日历课表。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 19)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(hex: "#FF5E6C").opacity(0.12))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color(hex: "#FF5E6C").opacity(0.32), lineWidth: 0.8)
                }
        )
    }

    // MARK: - Actions & Async Coordination

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        suggestedSemesters = EduSyncConfig.suggestedSemesterTerms()

        let savedConfig = store.scheduleSettings.eduSync
        let savedURL = savedConfig.portalURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        portalURLInput = savedURL.isEmpty ? Self.defaultPortalURL : savedURL
        showCustomPortalURL = (portalURLInput != Self.defaultPortalURL)
        selectedSemesterTerm = savedConfig.semesterTerm

        // Metadata-only check first so macOS Keychain is never read when no credentials are saved.
        let savedExists = KeychainService.hasEduCredentials()
        hasSavedCredentials = savedExists
        if savedExists, let creds = KeychainService.loadEduCredentials() {
            studentId = creds.studentId
            password = creds.password
            rememberCredentials = true
        }
    }

    private func makeCurrentConfig(semesterOverride: String? = nil) -> EduSyncConfig {
        var config = store.scheduleSettings.eduSync
        config.portalURLString = normalizedPortalURL
        config.semesterTerm = semesterOverride ?? selectedSemesterTerm
        return config
    }

    private func startSync() {
        let cleanStudentId = studentId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanStudentId.isEmpty, !password.isEmpty else {
            errorMessage = EduSyncError.emptyCredentials.errorDescription
            return
        }

        let submittedCaptcha: String? = {
            guard captchaChallenge != nil else { return nil }
            let trimmed = captchaCode.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }()

        let config = makeCurrentConfig()
        let credentials = EduCredentials(studentId: cleanStudentId, password: password)
        let shouldRemember = rememberCredentials
        let hadSaved = hasSavedCredentials
        let sessionClient = client

        cancelActiveTask()
        errorMessage = nil
        showICSFallbackHint = false
        noticeMessage = nil
        isLoading = true
        loadingStatusText = captchaChallenge == nil
            ? "正在登录统一身份认证并获取课表..."
            : "正在验证验证码并获取课表..."

        activeTask = Task { @MainActor in
            do {
                let result = try await sessionClient.syncTimetable(
                    config: config,
                    credentials: credentials,
                    captchaCode: submittedCaptcha
                )
                guard !Task.isCancelled else { return }

                isLoading = false
                captchaChallenge = nil
                captchaCode = ""

                // Persist or remove Keychain credentials based on user toggle (never in store.json)
                if shouldRemember {
                    do {
                        try KeychainService.saveEduCredentials(credentials)
                        hasSavedCredentials = KeychainService.hasEduCredentials()
                    } catch {
                        errorMessage = "课表已获取，但保存凭据到钥匙串失败：\(error.localizedDescription)"
                    }
                } else if hadSaved {
                    try? KeychainService.deleteEduCredentials()
                    hasSavedCredentials = false
                }

                selectedPreviewSemester = result.semesterTerm
                showAllConflicts = false
                fetchedResult = result
            } catch is CancellationError {
                isLoading = false
            } catch let syncError as EduSyncError {
                guard !Task.isCancelled else { return }
                isLoading = false
                handleSyncError(syncError)
            } catch {
                guard !Task.isCancelled else { return }
                isLoading = false
                errorMessage = "同步失败：\(error.localizedDescription)"
            }
        }
    }

    private func refreshCaptcha() {
        let config = makeCurrentConfig()
        let sessionClient = client

        isRefreshingCaptcha = true
        errorMessage = nil

        activeTask?.cancel()
        activeTask = Task { @MainActor in
            do {
                let challenge = try await sessionClient.refreshCaptcha(config: config)
                guard !Task.isCancelled else { return }
                isRefreshingCaptcha = false
                captchaChallenge = challenge
                captchaCode = ""
            } catch is CancellationError {
                isRefreshingCaptcha = false
            } catch let syncError as EduSyncError {
                guard !Task.isCancelled else { return }
                isRefreshingCaptcha = false
                handleSyncError(syncError)
            } catch {
                guard !Task.isCancelled else { return }
                isRefreshingCaptcha = false
                errorMessage = "刷新验证码失败：\(error.localizedDescription)"
            }
        }
    }

    private func switchSemester(to newTerm: String) {
        let previousTerm = fetchedResult?.semesterTerm ?? selectedSemesterTerm
        let config = makeCurrentConfig(semesterOverride: newTerm)
        let sessionClient = client

        cancelActiveTask()
        errorMessage = nil
        showICSFallbackHint = false
        isLoading = true
        loadingStatusText = "正在切换至 \(newTerm) 学期课表..."

        activeTask = Task { @MainActor in
            do {
                let result = try await sessionClient.fetchSemesterTimetable(
                    config: config,
                    semesterTerm: newTerm
                )
                guard !Task.isCancelled else { return }
                isLoading = false
                selectedSemesterTerm = result.semesterTerm
                selectedPreviewSemester = result.semesterTerm
                showAllConflicts = false
                fetchedResult = result
            } catch is CancellationError {
                isLoading = false
                selectedPreviewSemester = previousTerm
            } catch let syncError as EduSyncError {
                guard !Task.isCancelled else { return }
                isLoading = false
                selectedPreviewSemester = previousTerm
                if case .sessionExpired = syncError {
                    fetchedResult = nil
                }
                handleSyncError(syncError)
            } catch {
                guard !Task.isCancelled else { return }
                isLoading = false
                selectedPreviewSemester = previousTerm
                errorMessage = "切换学期失败：\(error.localizedDescription)"
            }
        }
    }

    private func handleSyncError(_ syncError: EduSyncError) {
        switch syncError {
        case let .captchaRequired(challenge):
            captchaChallenge = challenge
            captchaCode = ""
            errorMessage = syncError.errorDescription
            showICSFallbackHint = false
        case .sessionExpired:
            captchaChallenge = nil
            captchaCode = ""
            errorMessage = syncError.errorDescription
            showICSFallbackHint = false
        case .unsupportedAuthChallenge, .campusNetworkRequired:
            errorMessage = syncError.errorDescription
            showICSFallbackHint = true
        default:
            errorMessage = syncError.errorDescription
            showICSFallbackHint = false
        }
    }

    private func clearSavedCredentials() {
        do {
            try KeychainService.deleteEduCredentials()
            hasSavedCredentials = false
            rememberCredentials = false
            studentId = ""
            password = ""
            captchaChallenge = nil
            captchaCode = ""
            errorMessage = nil
            noticeMessage = "已从 macOS 钥匙串清除保存的教务账号与密码"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func commitImport(
        result: EduTimetableResult,
        conflicts: [AgendaCourseConflict],
        replaceExisting: Bool
    ) {
        store.updateScheduleSettings { settings in
            settings.eduSync.portalURLString = normalizedPortalURL
            settings.eduSync.semesterTerm = result.semesterTerm
            settings.eduSync.lastSyncedAt = result.fetchedAt
        }
        store.importScheduleEntries(result.entries, replaceExisting: replaceExisting)

        let modeText = replaceExisting ? "替换" : "合并追加"
        let termText = result.semesterLabel.isEmpty ? result.semesterTerm : result.semesterLabel
        let termSuffix = termText.isEmpty ? "" : "（\(termText)）"
        let conflictSuffix = conflicts.isEmpty ? "" : " · 注意有 \(conflicts.count) 处与日程时间冲突"
        onImported("已从教务系统\(modeText)导入 \(result.entries.count) 条课程\(termSuffix)\(conflictSuffix)")
        dismiss()
    }

    private func cancelActiveTask() {
        activeTask?.cancel()
        activeTask = nil
        isLoading = false
        isRefreshingCaptcha = false
    }

    private func previewSemesterOptions(for result: EduTimetableResult) -> [EduSemesterOption] {
        var options = result.availableSemesters
        if !result.semesterTerm.isEmpty && !options.contains(where: { $0.id == result.semesterTerm }) {
            let label = result.semesterLabel.isEmpty ? result.semesterTerm : result.semesterLabel
            options.insert(EduSemesterOption(id: result.semesterTerm, label: label, isCurrent: false), at: 0)
        }
        return options
    }

    private func sanitizedDisplayName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let stripped = raw
            .replacingOccurrences(of: #"\s*[\(（]\s*\d{5,}\s*[\)）]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? nil : stripped
    }

    private func formatSyncDate(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: date)
        return String(
            format: "%d月%d日 %02d:%02d",
            comps.month ?? 1,
            comps.day ?? 1,
            comps.hour ?? 0,
            comps.minute ?? 0
        )
    }
}
