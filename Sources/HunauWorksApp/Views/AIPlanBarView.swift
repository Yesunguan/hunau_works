import HunauWorksCore
import SwiftUI

struct AIPlanBarView: View {
    @Bindable var store: HomeworkStore
    @Bindable var coordinator: AIPlanCoordinator
    var focusHint: AIPlanFocusHint = .balanced
    var autoFocusOnAppear: Bool = false
    var onSubmitCompleted: (@MainActor @Sendable () -> Void)? = nil

    @FocusState private var isInputFocused: Bool

    private var hasText: Bool {
        !coordinator.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var placeholderText: String {
        switch focusHint {
        case .balanced:
            return "告诉 AI 你的安排（支持新增、修改、完成或删除作业与课表）..."
        case .scheduleFirst:
            return "输入新增或调整课表/作业的指令，例如：周六创业课换到十教201..."
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            // Main frosted input card (mirrors QuickAddBarView geometry & style)
            HStack(spacing: 8) {
                if coordinator.isAnalyzing {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 17, height: 17)
                } else {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "#A78BFA"), Color(hex: "#60A5FA")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 17, height: 17)
                        Image(systemName: "sparkles")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

                TextField(placeholderText, text: $coordinator.inputText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(1...4)
                    .focused($isInputFocused)
                    .disabled(coordinator.isAnalyzing)
                    .onSubmit {
                        submit()
                    }

                if coordinator.isAnalyzing {
                    Button {
                        coordinator.cancelAnalysis()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .clipShape(Circle())
                    .help("取消解析")
                } else if hasText {
                    Button(action: submit) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color(hex: "#8B5CF6"))
                    .clipShape(Circle())
                    .help("让 DeepSeek 解析安排 (Return)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassContentCard(cornerRadius: 13, isSelected: isInputFocused, accent: Color(hex: "#A78BFA"))

            // Contextual status / error / undo banner
            if coordinator.isAnalyzing {
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(hex: "#A78BFA"))
                    Text("DeepSeek (\(store.settings.aiAssistant.model.shortLabel)\(store.settings.aiAssistant.enableThinking ? " · 深度思考" : "")) 正在理解你的安排…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .glassContentCard(cornerRadius: 10, accent: Color(hex: "#A78BFA"))
            } else if let err = coordinator.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: "#FF5E6C"))
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if !coordinator.lastSubmittedInput.isEmpty {
                        Button("重试") {
                            coordinator.retryLastSubmit()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .buttonStyle(.glass)
                    }
                    if coordinator.errorNeedsSettings {
                        Button("设置") {
                            coordinator.requestOpenAISettings()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .buttonStyle(.glassProminent)
                    }
                    Button {
                        coordinator.dismissFeedback()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .glassContentCard(cornerRadius: 10, isSelected: true, accent: Color(hex: "#FF5E6C"))
            } else if let receipt = coordinator.lastReceipt {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: "#34D399"))
                    Text(receipt.summaryText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if receipt.hasScheduleChanges {
                        Button("看课表") {
                            coordinator.onOpenScheduleWindow?()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .buttonStyle(.glass)
                    }
                    Button("撤销") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            coordinator.undoLastAutoApply()
                        }
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .buttonStyle(.glass)
                    Button {
                        coordinator.dismissFeedback()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .glassContentCard(cornerRadius: 10, isSelected: true, accent: Color(hex: "#34D399"))
            }
        }
        .onAppear {
            if autoFocusOnAppear {
                isInputFocused = true
            }
        }
        .onChange(of: coordinator.focusRequestToken) { _, _ in
            isInputFocused = true
        }
    }

    private func submit() {
        coordinator.submit(
            focusHint: focusHint,
            onAutoAppliedOrReviewStarted: onSubmitCompleted
        )
    }
}
