import AppKit
import CoreGraphics

@MainActor
final class OverlayPanel: NSPanel {
    let screenID: CGDirectDisplayID
    let canvasView: CanvasView
    var allowKeyFocus: Bool = false

    init(screen: NSScreen, screenID: CGDirectDisplayID, coordinator: DoSCoordinator) {
        self.screenID = screenID
        self.canvasView = CanvasView(
            screenID: screenID,
            coordinator: coordinator,
            frame: NSRect(origin: .zero, size: screen.frame.size)
        )

        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true

        // Below DoS HUD (+2) and alerts (+3), above Dock and menu bar.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 2)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = .readOnly

        canvasView.autoresizingMask = [.width, .height]
        contentView = canvasView
    }

    override var canBecomeKey: Bool {
        allowKeyFocus
    }

    override var canBecomeMain: Bool {
        false
    }

    func updateGeometry(for screen: NSScreen) {
        setFrame(screen.frame, display: true)
        canvasView.frame = NSRect(origin: .zero, size: screen.frame.size)
        canvasView.needsDisplay = true
    }
}
