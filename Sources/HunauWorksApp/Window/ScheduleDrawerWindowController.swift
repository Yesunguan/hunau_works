import AppKit
import HunauWorksCore
import SwiftUI

final class ScheduleDrawerWindow: NSWindow {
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
        self.minSize = NSSize(width: 460, height: 440)
        self.maxSize = NSSize(width: 1200, height: 1000)
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
    }
}

@MainActor
final class ScheduleDrawerWindowController: NSObject, NSWindowDelegate {
    let window: ScheduleDrawerWindow
    private let glassEffectView: NSGlassEffectView
    private let store: HomeworkStore
    private var saveFrameTask: Task<Void, Never>?
    private var isProgrammaticFrameUpdate = false

    var onVisibilityChanged: (@MainActor (Bool) -> Void)?

    var isVisible: Bool { window.isVisible }

    init(
        store: HomeworkStore,
        aiCoordinator: AIPlanCoordinator,
        autoOpenEduSync: Bool = false,
        onCreateHomeworkForEntry: @escaping @MainActor (ScheduleEntry) -> Void
    ) {
        self.store = store
        let initialRect = Self.savedValidFrame(from: store.scheduleSettings.drawerFrame)
            ?? NSRect(x: 0, y: 0, width: store.scheduleSettings.drawerWidth, height: 580)
        self.window = ScheduleDrawerWindow(contentRect: initialRect)

        let glassView = NSGlassEffectView(frame: NSRect(origin: .zero, size: initialRect.size))
        glassView.autoresizingMask = [.width, .height]
        glassView.cornerRadius = CGFloat(store.settings.cornerRadius)
        self.glassEffectView = glassView

        super.init()

        let drawerView = ScheduleDrawerView(
            store: store,
            aiCoordinator: aiCoordinator,
            autoOpenEduSync: autoOpenEduSync,
            onClose: { [weak self] in
                self?.close(animated: true)
            },
            onCreateHomeworkForEntry: onCreateHomeworkForEntry
        )
        let hostingView = NSHostingView(rootView: drawerView)
        hostingView.sizingOptions = []
        hostingView.frame = NSRect(origin: .zero, size: initialRect.size)
        hostingView.autoresizingMask = [.width, .height]

        let containerView = NSView(frame: NSRect(origin: .zero, size: initialRect.size))
        containerView.autoresizingMask = [.width, .height]
        containerView.addSubview(hostingView)
        glassView.contentView = containerView

        window.contentView = glassView
        window.delegate = self
        applySettings(store.settings)
    }

    func toggle(fallbackMainFrame: NSRect? = nil) {
        if window.isVisible {
            close(animated: true)
        } else {
            open(fallbackMainFrame: fallbackMainFrame, animated: true)
        }
    }

    func open(fallbackMainFrame: NSRect? = nil, animated: Bool = true) {
        applySettings(store.settings)

        let targetFrame: NSRect
        if let saved = Self.savedValidFrame(from: store.scheduleSettings.drawerFrame) {
            targetFrame = saved
        } else {
            let computed = initialPlacementFrame(near: fallbackMainFrame)
            targetFrame = computed
            persistFrameImmediately(computed)
        }

        store.isScheduleDrawerOpen = true
        onVisibilityChanged?(true)

        if animated {
            isProgrammaticFrameUpdate = true
            window.alphaValue = 0.0
            window.setFrame(targetFrame, display: true)
            window.orderFrontRegardless()
            window.makeKey()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().alphaValue = 1.0
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.isProgrammaticFrameUpdate = false
                }
            }
        } else {
            isProgrammaticFrameUpdate = true
            window.alphaValue = 1.0
            window.setFrame(targetFrame, display: true)
            window.orderFrontRegardless()
            window.makeKey()
            isProgrammaticFrameUpdate = false
        }
    }

    func close(animated: Bool = true) {
        if window.isVisible {
            saveFrameTask?.cancel()
            persistFrameImmediately(window.frame)
        }
        store.isScheduleDrawerOpen = false
        onVisibilityChanged?(false)
        guard window.isVisible else { return }

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                window.animator().alphaValue = 0.0
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if !self.store.isScheduleDrawerOpen {
                        self.window.orderOut(nil)
                        self.window.alphaValue = 1.0
                    }
                }
            }
        } else {
            window.orderOut(nil)
            window.alphaValue = 1.0
        }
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

        switch settings.pinMode {
        case .desktopSticker:
            let desktopIconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
            window.level = NSWindow.Level(rawValue: desktopIconLevel + 1)
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        case .floating:
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidResize(_ notification: Notification) {
        guard !isProgrammaticFrameUpdate else { return }
        schedulePersistFrame()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticFrameUpdate else { return }
        schedulePersistFrame()
    }

    private func schedulePersistFrame() {
        saveFrameTask?.cancel()
        let frame = window.frame
        saveFrameTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            self.persistFrameImmediately(frame)
        }
    }

    private func persistFrameImmediately(_ frame: NSRect) {
        store.scheduleSettings.drawerWidth = max(460, min(1200, Double(frame.size.width)))
        store.scheduleSettings.drawerFrame = WindowFrameRect(
            x: Double(frame.origin.x),
            y: Double(frame.origin.y),
            width: Double(frame.size.width),
            height: Double(frame.size.height)
        )
        store.saveSilently()
    }

    // MARK: - Independent Frame Placement

    private static func savedValidFrame(from saved: WindowFrameRect?) -> NSRect? {
        guard let saved, saved.width >= 460, saved.height >= 440 else { return nil }
        let rect = NSRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height)
        let onSomeScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(rect) }
        return onSomeScreen ? rect : nil
    }

    /// Used only on first-time open (when no saved detached frame exists yet).
    private func initialPlacementFrame(near mainFrame: NSRect?) -> NSRect {
        let screen: NSScreen?
        if let mainFrame {
            screen = NSScreen.screens.first(where: { $0.frame.intersects(mainFrame) }) ?? NSScreen.main
        } else {
            screen = NSScreen.main
        }
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let desiredWidth = min(CGFloat(store.scheduleSettings.drawerWidth), visible.width - 48)

        guard let mainFrame else {
            let desiredHeight = min(600, visible.height - 48)
            let x = visible.midX - desiredWidth / 2
            let y = visible.midY - desiredHeight / 2
            return NSRect(x: x, y: y, width: desiredWidth, height: desiredHeight)
        }

        let gap: CGFloat = 16
        let desiredHeight = min(max(540, mainFrame.height), visible.height - 24)
        let leftX = mainFrame.minX - desiredWidth - gap
        let rightX = mainFrame.maxX + gap

        let chosenX: CGFloat
        if leftX >= visible.minX + 12 {
            chosenX = leftX
        } else if rightX + desiredWidth <= visible.maxX - 12 {
            chosenX = rightX
        } else {
            chosenX = max(visible.minX + 12, visible.midX - desiredWidth / 2)
        }

        var originY = mainFrame.maxY - desiredHeight
        if originY < visible.minY + 12 {
            originY = visible.minY + 12
        }
        if originY + desiredHeight > visible.maxY - 12 {
            originY = visible.maxY - desiredHeight - 12
        }

        return NSRect(x: chosenX, y: originY, width: desiredWidth, height: desiredHeight)
    }
}
