import AppKit
import HunauWorksCore
import SwiftUI

final class AIPlanReviewWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.minSize = NSSize(width: 480, height: 420)
        self.maxSize = NSSize(width: 820, height: 880)
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
}

@MainActor
final class AIPlanReviewPanelController: NSObject, NSWindowDelegate {
    private let window: AIPlanReviewWindow
    private let glassEffectView: NSGlassEffectView
    private let containerView: NSView
    private let store: HomeworkStore
    private let coordinator: AIPlanCoordinator
    private var hostingView: NSHostingView<AnyView>?

    init(store: HomeworkStore, coordinator: AIPlanCoordinator) {
        self.store = store
        self.coordinator = coordinator

        let rect = NSRect(x: 0, y: 0, width: 560, height: 590)
        self.window = AIPlanReviewWindow(contentRect: rect)

        let glassView = NSGlassEffectView(frame: NSRect(origin: .zero, size: rect.size))
        glassView.autoresizingMask = [.width, .height]
        glassView.cornerRadius = CGFloat(store.settings.cornerRadius)
        self.glassEffectView = glassView

        let container = NSView(frame: NSRect(origin: .zero, size: rect.size))
        container.autoresizingMask = [.width, .height]
        glassView.contentView = container
        self.containerView = container

        super.init()

        window.contentView = glassView
        window.delegate = self
        applySettings(store.settings)
    }

    func present(draft: AIPlanDraft, focusHint: AIPlanFocusHint = .balanced) {
        let rootView = AIPlanReviewView(
            store: store,
            coordinator: coordinator,
            initialDraft: draft,
            focusHint: focusHint,
            onClose: { [weak self] in
                self?.close()
            }
        )

        hostingView?.removeFromSuperview()
        let hosting = NSHostingView(rootView: AnyView(rootView))
        hosting.sizingOptions = []
        hosting.frame = containerView.bounds
        hosting.autoresizingMask = [.width, .height]
        containerView.addSubview(hosting)
        self.hostingView = hosting

        applySettings(store.settings)

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouseLoc, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let width = min(560, visible.width - 40)
            let height = min(600, visible.height - 60)
            let x = visible.midX - width / 2
            let y = visible.midY - height / 2
            window.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }

        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKey()
    }

    func close() {
        window.orderOut(nil)
    }

    func applySettings(_ settings: AppSettings) {
        glassEffectView.cornerRadius = CGFloat(settings.cornerRadius)
        glassEffectView.style = (settings.glassStyle == .clear) ? .clear : .regular
        glassEffectView.tintColor = DesktopGlassWindowController.nsTintColor(for: settings.tintPreset)

        switch settings.appearanceMode {
        case .system:
            window.appearance = nil
        case .light:
            window.appearance = NSAppearance(named: .aqua)
        case .dark:
            window.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
