import AppKit
import HunauWorksCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsPopoverView: View {
    @Bindable var store: HomeworkStore
    @Bindable var aiCoordinator: AIPlanCoordinator
    let actions: AppActions
    @Binding var activeTab: Tab

    enum Tab: String, CaseIterable {
        case appearance = "外观"
        case reminders = "提醒"
        case ai = "DeepSeek AI"
        case manage = "科目备份"
    }

    @State private var feedbackMessage: String? = nil
    @State private var feedbackIsError: Bool = false
    @State private var newCourseName: String = ""
    @State private var newCourseHex: String = Course.paletteHexes[0]

    @State private var apiKeyInput: String = ""
    @State private var revealAPIKey: Bool = false
    @State private var isTestingAPI: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("湘农作业设置")
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Picker("", selection: $activeTab) {
                    ForEach(Tab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 266)
            }

            Divider().opacity(0.25)

            ScrollView {
                switch activeTab {
                case .appearance:
                    appearanceTab
                case .reminders:
                    remindersTab
                case .ai:
                    aiTab
                case .manage:
                    manageTab
                }
            }
            .scrollIndicators(.never)

            if let feedbackMessage {
                let tint = feedbackIsError ? Color(hex: "#FF5E6C") : Color(hex: "#34D399")
                Text(feedbackMessage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(tint.opacity(0.12))
                    )
            }
        }
        .padding(14)
        .frame(width: 405, height: 455)
    }

    // MARK: - Appearance Tab

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionBlock("窗口驻留层级") {
                Picker(
                    "",
                    selection: Binding(
                        get: { store.settings.pinMode },
                        set: { mode in store.updateSettings { $0.pinMode = mode } }
                    )
                ) {
                    ForEach(WindowPinMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(store.settings.pinMode.description)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            sectionBlock("液态玻璃通透风格") {
                Picker(
                    "",
                    selection: Binding(
                        get: { store.settings.glassStyle },
                        set: { style in store.updateSettings { $0.glassStyle = style } }
                    )
                ) {
                    ForEach(GlassStylePreference.allCases, id: \.self) { style in
                        Text(style.label).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Text(store.settings.glassStyle.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            sectionBlock("色相微染") {
                HStack(spacing: 10) {
                    ForEach(GlassTintPreset.allCases, id: \.self) { preset in
                        let selected = store.settings.tintPreset == preset
                        Button {
                            store.updateSettings { $0.tintPreset = preset }
                        } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: preset.previewHex).opacity(preset == .none ? 0.35 : 0.85))
                                        .frame(width: 24, height: 24)
                                    if preset == .none {
                                        Image(systemName: "slash.circle")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                                    if selected {
                                        Circle()
                                            .strokeBorder(.primary, lineWidth: 2)
                                            .frame(width: 30, height: 30)
                                    }
                                }
                                Text(preset.label)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(selected ? .primary : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            sectionBlock("色彩外观与圆角") {
                Picker(
                    "",
                    selection: Binding(
                        get: { store.settings.appearanceMode },
                        set: { mode in store.updateSettings { $0.appearanceMode = mode } }
                    )
                ) {
                    ForEach(AppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("窗口圆角：\(Int(store.settings.cornerRadius)) pt")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { store.settings.cornerRadius },
                            set: { radius in store.updateSettings { $0.cornerRadius = radius } }
                        ),
                        in: 14...34,
                        step: 2
                    )
                }
            }

            sectionBlock("一键切换预设尺寸（也可直接拖动窗口四角）") {
                HStack(spacing: 8) {
                    ForEach(WindowSizePreset.allCases, id: \.self) { preset in
                        Button("\(preset.label) (\(Int(preset.width))×\(Int(preset.height)))") {
                            actions.applySizePreset(preset)
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    // MARK: - Reminders Tab

    private var remindersTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionBlock("系统通知提醒") {
                Toggle(
                    "启用 macOS 截止前系统通知",
                    isOn: Binding(
                        get: { store.settings.notificationsEnabled },
                        set: { val in store.updateSettings { $0.notificationsEnabled = val } }
                    )
                )
                .font(.system(size: 12.5))

                Toggle(
                    "暂时静音全部提醒（免打扰）",
                    isOn: Binding(
                        get: { store.settings.notificationsMuted },
                        set: { val in store.updateSettings { $0.notificationsMuted = val } }
                    )
                )
                .font(.system(size: 12.5))
                .disabled(!store.settings.notificationsEnabled)

                HStack {
                    Text("系统权限状态：\(actions.notificationStatusText())")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("发送测试通知") {
                        actions.sendTestNotification { msg in
                            feedbackIsError = false
                            feedbackMessage = msg
                        }
                    }
                    .font(.system(size: 11.5))
                    .buttonStyle(.bordered)
                }
            }

            sectionBlock("默认提前提醒节点（可多选）") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 102), spacing: 6)], spacing: 6) {
                    ForEach(AppSettings.availableReminderOptions, id: \.minutes) { option in
                        let active = store.settings.defaultReminderMinutes.contains(option.minutes)
                        Button {
                            store.updateSettings { s in
                                if let idx = s.defaultReminderMinutes.firstIndex(of: option.minutes) {
                                    s.defaultReminderMinutes.remove(at: idx)
                                } else {
                                    s.defaultReminderMinutes.append(option.minutes)
                                    s.defaultReminderMinutes.sort(by: >)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 11))
                                Text(option.label)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(active ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            sectionBlock("快捷键与开机启动") {
                Toggle(
                    "全局快记快捷键（⌥ + Shift + H）",
                    isOn: Binding(
                        get: { store.settings.globalHotKeyEnabled },
                        set: { val in store.updateSettings { $0.globalHotKeyEnabled = val } }
                    )
                )
                .font(.system(size: 12.5))

                Toggle(
                    "开机自动启动湘农作业",
                    isOn: Binding(
                        get: { store.settings.launchAtLoginEnabled },
                        set: { enabled in actions.toggleLaunchAtLogin(enabled) }
                    )
                )
                .font(.system(size: 12.5))
            }
        }
    }

    // MARK: - DeepSeek AI Tab

    private var aiTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionBlock("DeepSeek API Key（钥匙串安全存储）") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.hasConfiguredAIKey ? Color(hex: "#34D399") : Color(hex: "#FF9438"))
                        .frame(width: 7.5, height: 7.5)
                    Text(store.hasConfiguredAIKey ? "已保存在 macOS 钥匙串，AI 输入框已激活" : "未配置（填入有效 Key 后，主界面将显示 AI 输入框）")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(store.hasConfiguredAIKey ? Color(hex: "#34D399") : Color(hex: "#FF9438"))
                }

                HStack(spacing: 6) {
                    Group {
                        if revealAPIKey {
                            TextField(
                                store.hasConfiguredAIKey ? "输入新 Key 以覆盖原有配置..." : "粘贴 DeepSeek API Key (sk-...)",
                                text: $apiKeyInput
                            )
                        } else {
                            SecureField(
                                store.hasConfiguredAIKey ? "••••••••••••（输入新 Key 可覆盖）" : "粘贴 DeepSeek API Key (sk-...)",
                                text: $apiKeyInput
                            )
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))

                    Button {
                        revealAPIKey.toggle()
                    } label: {
                        Image(systemName: revealAPIKey ? "eye.slash" : "eye")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(revealAPIKey ? "隐藏 API Key" : "显示输入内容")
                }

                HStack(spacing: 8) {
                    Button {
                        let candidate = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        isTestingAPI = true
                        Task { @MainActor in
                            let result: (success: Bool, message: String)
                            if candidate.isEmpty && store.hasConfiguredAIKey {
                                result = await aiCoordinator.testSavedAPIKey()
                            } else {
                                result = await aiCoordinator.saveAndTestAPIKey(candidate)
                                if result.success {
                                    apiKeyInput = ""
                                }
                            }
                            isTestingAPI = false
                            feedbackIsError = !result.success
                            feedbackMessage = result.message
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isTestingAPI {
                                ProgressView().controlSize(.mini)
                            }
                            Text(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && store.hasConfiguredAIKey ? "测试已保存 Key" : "保存并测试")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(isTestingAPI || (apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.hasConfiguredAIKey))

                    if store.hasConfiguredAIKey {
                        Button("删除 Key", role: .destructive) {
                            let res = aiCoordinator.deleteAPIKey()
                            apiKeyInput = ""
                            feedbackIsError = !res.success
                            feedbackMessage = res.message
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Spacer()
                }
            }

            sectionBlock("模型与解析行为") {
                HStack {
                    Text("DeepSeek 模型")
                        .font(.system(size: 12))
                    Spacer()
                    Picker(
                        "",
                        selection: Binding(
                            get: { store.settings.aiAssistant.model },
                            set: { m in store.updateSettings { $0.aiAssistant.model = m } }
                        )
                    ) {
                        ForEach(DeepSeekModelOption.allCases, id: \.self) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 215)
                }

                Toggle(
                    "启用主面板与课表 AI 输入框",
                    isOn: Binding(
                        get: { store.settings.aiAssistant.enabled },
                        set: { val in store.updateSettings { $0.aiAssistant.enabled = val } }
                    )
                )
                .font(.system(size: 12.5))

                Toggle(
                    "无 ⚠ 提醒时直接添加到作业 / 课表（跳过预览窗）",
                    isOn: Binding(
                        get: { store.settings.aiAssistant.autoApplyWhenNoWarnings },
                        set: { val in store.updateSettings { $0.aiAssistant.autoApplyWhenNoWarnings = val } }
                    )
                )
                .font(.system(size: 12.5))

                Toggle(
                    "默认开启深度思考（更稳但需 5–15 秒）",
                    isOn: Binding(
                        get: { store.settings.aiAssistant.enableThinking },
                        set: { val in store.updateSettings { $0.aiAssistant.enableThinking = val } }
                    )
                )
                .font(.system(size: 12.5))
            }

            sectionBlock("隐私与成本提示") {
                Text("• 点击发送后，你输入的文本与当前科目名称、课表大节时间会提交至 DeepSeek 官方接口（api.deepseek.com）解析；若存在逾期、重复或时间冲突等 ⚠ 提醒，会弹出确认面板。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Text("• API Key 仅存储在 macOS 系统钥匙串中，绝不写入 store.json 或 JSON 备份。默认 deepseek-flash 单次解析成本约 1 分钱人民币。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Manage Tab

    private var manageTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionBlock("自定义课程 / 科目标签") {
                VStack(spacing: 6) {
                    ForEach(store.courses) { course in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(hex: course.colorHex))
                                .frame(width: 10, height: 10)
                            Text(course.name)
                                .font(.system(size: 12.5))
                            Spacer()
                            Button {
                                store.deleteCourse(id: course.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(store.courses.count <= 1)
                        }
                    }
                }

                Divider().opacity(0.2)

                HStack(spacing: 6) {
                    TextField("新科目名称...", text: $newCourseName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                    Button("添加") {
                        let name = newCourseName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        store.addCourse(name: name, colorHex: newCourseHex)
                        newCourseName = ""
                        feedbackIsError = false
                        feedbackMessage = "已添加科目「\(name)」"
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    ForEach(Course.paletteHexes, id: \.self) { hex in
                        Button {
                            newCourseHex = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 18, height: 18)
                                .overlay {
                                    if newCourseHex == hex {
                                        Circle().strokeBorder(.primary, lineWidth: 1.8)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            sectionBlock("数据备份与清理") {
                HStack(spacing: 8) {
                    Button("导出 JSON 备份") { exportBackup() }
                        .buttonStyle(.bordered)
                    Button("导入 JSON 恢复") { importBackup() }
                        .buttonStyle(.bordered)
                }
                .font(.system(size: 12))

                HStack(spacing: 8) {
                    if store.hasSampleItems {
                        Button("清空示例作业") {
                            store.clearSampleItems()
                            feedbackIsError = false
                            feedbackMessage = "已清空示例作业"
                        }
                        .buttonStyle(.bordered)
                    }
                    if store.completedCount > 0 {
                        Button("清空已完成归档", role: .destructive) {
                            store.clearCompletedItems()
                            feedbackIsError = false
                            feedbackMessage = "已清空已完成归档"
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .font(.system(size: 12))

                Text("数据路径：~/Library/Application Support/hunau_works/store.json")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
            }
        }
    }

    private func sectionBlock<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "湘农作业-备份.json"
        panel.prompt = "导出备份"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.exportBackup(to: url)
                feedbackIsError = false
                feedbackMessage = "备份已导出至 \(url.lastPathComponent)"
            } catch {
                feedbackIsError = true
                feedbackMessage = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.prompt = "导入恢复"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.importBackup(from: url)
                feedbackIsError = false
                feedbackMessage = "已成功从 \(url.lastPathComponent) 恢复数据"
            } catch {
                feedbackIsError = true
                feedbackMessage = "导入失败：\(error.localizedDescription)"
            }
        }
    }
}
