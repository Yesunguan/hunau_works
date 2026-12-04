import Foundation
import HunauWorksCore
import Observation

@MainActor
@Observable
public final class AIPlanCoordinator {
    public let store: HomeworkStore
    private let client: DeepSeekClient

    public var inputText: String = ""
    public var isAnalyzing: Bool = false
    public var errorMessage: String? = nil
    public var errorNeedsSettings: Bool = false
    public var lastSubmittedInput: String = ""
    public var lastFocusHint: AIPlanFocusHint = .balanced
    public var lastReceipt: AIPlanApplyReceipt? = nil

    public var focusRequestToken: Int = 0
    public var openSettingsAIToken: Int = 0

    public var onPresentReview: ((AIPlanDraft, AIPlanFocusHint) -> Void)?
    public var onOpenScheduleWindow: (() -> Void)?
    public var onShowMainWindowForSettings: (() -> Void)?

    private var activeTask: Task<Void, Never>?
    private var receiptDismissTask: Task<Void, Never>?

    public init(store: HomeworkStore, client: DeepSeekClient = DeepSeekClient()) {
        self.store = store
        self.client = client
    }

    public func syncKeyStateOnLaunch() {
        store.hasConfiguredAIKey = KeychainService.hasAPIKey()
    }

    public func requestFocusInput() {
        focusRequestToken += 1
    }

    public func requestOpenAISettings() {
        onShowMainWindowForSettings?()
        openSettingsAIToken += 1
    }

    public func cancelAnalysis() {
        activeTask?.cancel()
        activeTask = nil
        isAnalyzing = false
    }

    public func submit(
        text: String? = nil,
        focusHint: AIPlanFocusHint = .balanced,
        forceThinking: Bool? = nil,
        onAutoAppliedOrReviewStarted: (@MainActor @Sendable () -> Void)? = nil
    ) {
        let sourceText = (text ?? inputText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourceText.isEmpty else { return }

        activeTask?.cancel()
        receiptDismissTask?.cancel()
        lastReceipt = nil
        errorMessage = nil
        errorNeedsSettings = false
        lastSubmittedInput = sourceText
        lastFocusHint = focusHint

        guard let apiKey = KeychainService.loadAPIKey(), !apiKey.isEmpty else {
            store.hasConfiguredAIKey = false
            errorMessage = DeepSeekError.missingAPIKey.errorDescription
            errorNeedsSettings = true
            return
        }

        let settingsSnapshot = store.settings.aiAssistant
        let useThinking = forceThinking ?? settingsSnapshot.enableThinking
        let coursesSnapshot = store.courses
        let itemsSnapshot = store.items
        let scheduleSnapshot = store.scheduleEntries
        let scheduleSettingsSnapshot = store.scheduleSettings

        isAnalyzing = true
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let draft = try await self.client.parsePlan(
                    apiKey: apiKey,
                    userInput: sourceText,
                    model: settingsSnapshot.model,
                    enableThinking: useThinking,
                    focusHint: focusHint,
                    courses: coursesSnapshot,
                    existingItems: itemsSnapshot,
                    existingSchedule: scheduleSnapshot,
                    scheduleSettings: scheduleSettingsSnapshot,
                    notificationsMuted: self.store.settings.notificationsMuted
                )
                guard !Task.isCancelled else { return }
                self.isAnalyzing = false
                self.handleParsedDraft(draft, focusHint: focusHint)
                onAutoAppliedOrReviewStarted?()
            } catch is CancellationError {
                self.isAnalyzing = false
            } catch let dsError as DeepSeekError {
                guard !Task.isCancelled else { return }
                self.isAnalyzing = false
                self.errorMessage = dsError.errorDescription
                self.errorNeedsSettings = dsError.shouldOpenSettings
            } catch {
                guard !Task.isCancelled else { return }
                self.isAnalyzing = false
                self.errorMessage = error.localizedDescription
                self.errorNeedsSettings = false
            }
        }
    }

    public func retryLastSubmit(forceThinking: Bool? = nil) {
        guard !lastSubmittedInput.isEmpty else { return }
        submit(text: lastSubmittedInput, focusHint: lastFocusHint, forceThinking: forceThinking)
    }

    public func commitReviewedDraft(_ draft: AIPlanDraft) {
        let receipt = store.applyAIPlanDraft(draft)
        if draft.originalInput == inputText.trimmingCharacters(in: .whitespacesAndNewlines) {
            inputText = ""
        }
        errorMessage = nil
        errorNeedsSettings = false
        showReceiptBanner(receipt)
    }

    public func undoLastAutoApply() {
        guard let receipt = lastReceipt else { return }
        receiptDismissTask?.cancel()
        store.undoAIPlanApply(receipt)
        inputText = receipt.originalInput
        lastReceipt = nil
    }

    public func dismissFeedback() {
        receiptDismissTask?.cancel()
        lastReceipt = nil
        errorMessage = nil
        errorNeedsSettings = false
    }

    // MARK: - API Key Management

    public func saveAndTestAPIKey(_ rawKey: String) async -> (success: Bool, message: String) {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (false, "请先输入 DeepSeek API Key。")
        }
        do {
            try await client.testConnection(apiKey: trimmed, model: store.settings.aiAssistant.model)
            try KeychainService.saveAPIKey(trimmed)
            store.hasConfiguredAIKey = true
            errorMessage = nil
            errorNeedsSettings = false
            store.onSettingsChanged?()
            return (true, "连接成功！已安全保存至 macOS 钥匙串，主界面已开启 AI 输入框。")
        } catch let dsError as DeepSeekError {
            return (false, dsError.errorDescription ?? "连接测试失败。")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public func testSavedAPIKey() async -> (success: Bool, message: String) {
        guard let saved = KeychainService.loadAPIKey(), !saved.isEmpty else {
            store.hasConfiguredAIKey = false
            return (false, "钥匙串中未找到已保存的 API Key。")
        }
        do {
            try await client.testConnection(apiKey: saved, model: store.settings.aiAssistant.model)
            store.hasConfiguredAIKey = true
            return (true, "连接成功！\(store.settings.aiAssistant.model.shortLabel) 可正常调用。")
        } catch let dsError as DeepSeekError {
            return (false, dsError.errorDescription ?? "连接测试失败。")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public func deleteAPIKey() -> (success: Bool, message: String) {
        do {
            cancelAnalysis()
            try KeychainService.deleteAPIKey()
            store.hasConfiguredAIKey = false
            dismissFeedback()
            store.onSettingsChanged?()
            return (true, "已从钥匙串删除 API Key，AI 输入框已隐藏。")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Helpers

    private func handleParsedDraft(_ draft: AIPlanDraft, focusHint: AIPlanFocusHint) {
        if draft.totalItemCount == 0 {
            if let dropped = draft.droppedNotes.first {
                errorMessage = dropped
            } else {
                errorMessage = "没有识别到具体的作业或课程安排，可以换个更明确的说法再试。"
            }
            errorNeedsSettings = false
            return
        }

        if store.settings.aiAssistant.autoApplyWhenNoWarnings && !draft.hasAnyWarning {
            let receipt = store.applyAIPlanDraft(draft)
            if draft.originalInput == inputText.trimmingCharacters(in: .whitespacesAndNewlines) {
                inputText = ""
            }
            showReceiptBanner(receipt)
        } else {
            onPresentReview?(draft, focusHint)
        }
    }

    private func showReceiptBanner(_ receipt: AIPlanApplyReceipt) {
        lastReceipt = receipt
        receiptDismissTask?.cancel()
        receiptDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.lastReceipt = nil
        }
    }
}
