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
        self.maxSize = NSSize(width: 1040, height: 980)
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
    private var saveWidthTask: Task<Void, Never>?
    private var isProgrammaticFrameUpdate = false

    var isVisible: Bool { window.isVisible }

    init(
        store: HomeworkStore,
        onCreateHomeworkForEntry: @escaping @MainActor (ScheduleEntry) -> Void
    ) {
        self.store = store
        let initialRect = NSRect(x: 0, y: 0, width: store.scheduleSettings.drawerWidth, height: 580)
        self.window = ScheduleDrawerWindow(contentRect: initialRect)

        let glassView = NSGlassEffectView(frame: NSRect(origin: .zero, size: initialRect.size))
        glassView.autoresizingMask = [.width, .height]
        glassView.cornerRadius = CGFloat(store.settings.cornerRadius)
        self.glassEffectView = glassView

        super.init()

        let drawerView = ScheduleDrawerView(
            store: store,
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

    func toggle(relativeTo mainFrame: NSRect) {
        if window.isVisible {
            close(animated: true)
        } else {
            open(relativeTo: mainFrame, animated: true)
        }
    }

    func open(relativeTo mainFrame: NSRect, animated: Bool = true) {
        applySettings(store.settings)
        let targetFrame = dockFrame(relativeTo: mainFrame)
        let placedOnLeft = targetFrame.midX < mainFrame.midX

        store.isScheduleDrawerOpen = true

        if animated {
            let startX = placedOnLeft ? (targetFrame.minX + 26) : (targetFrame.minX - 26)
            var startFrame = targetFrame
            startFrame.origin.x = startX
            isProgrammaticFrameUpdate = true
            window.alphaValue = 0.0
            window.setFrame(startFrame, display: true)
            window.orderFrontRegardless()
            window.makeKey()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(targetFrame, display: true)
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
        store.isScheduleDrawerOpen = false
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

    func repositionIfOpen(relativeTo mainFrame: NSRect) {
        guard window.isVisible, store.isScheduleDrawerOpen else { return }
        let targetFrame = dockFrame(relativeTo: mainFrame)
        isProgrammaticFrameUpdate = true
        window.setFrame(targetFrame, display: true, animate: false)
        isProgrammaticFrameUpdate = false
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
        schedulePersistWidth()
    }

    private func schedulePersistWidth() {
        saveWidthTask?.cancel()
        let width = Double(window.frame.size.width)
        saveWidthTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            self.store.updateScheduleSettings {
                $0.drawerWidth = max(460, min(960, width))
            }
        }
    }

    // MARK: - Smart Side Docking

    private func dockFrame(relativeTo mainFrame: NSRect) -> NSRect {
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(mainFrame) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gap: CGFloat = 12
        let desiredWidth = min(CGFloat(store.scheduleSettings.drawerWidth), visible.width - 48)
        let desiredHeight = min(max(540, mainFrame.height), visible.height - 24)

        let leftX = mainFrame.minX - desiredWidth - gap
        let rightX = mainFrame.maxX + gap

        let chosenX: CGFloat
        if leftX >= visible.minX + 12 {
            chosenX = leftX
        } else if rightX + desiredWidth <= visible.maxX - 12 {
            chosenX = rightX
        } else {
            chosenX = max(visible.minX + 12, min(leftX, visible.maxX - desiredWidth - 12))
        }

        // Align top edge with main window and clamp vertically inside visibleFrame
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
