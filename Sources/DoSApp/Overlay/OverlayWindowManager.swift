import AppKit
import CoreGraphics

@MainActor
final class OverlayWindowManager {
    private unowned let coordinator: DoSCoordinator
    private(set) var panels: [CGDirectDisplayID: OverlayPanel] = [:]

    init(coordinator: DoSCoordinator) {
        self.coordinator = coordinator
        rebuildScreens()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    @objc private func handleScreensChanged(_ notification: Notification) {
        rebuildScreens()
    }

    static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    func rebuildScreens() {
        let screens = NSScreen.screens
        var nextPanels: [CGDirectDisplayID: OverlayPanel] = [:]

        for screen in screens {
            let id = Self.displayID(for: screen)
            if let existing = panels[id] {
                existing.updateGeometry(for: screen)
                nextPanels[id] = existing
            } else {
                let panel = OverlayPanel(screen: screen, screenID: id, coordinator: coordinator)
                nextPanels[id] = panel
            }
        }

        for (id, oldPanel) in panels where nextPanels[id] == nil {
            oldPanel.orderOut(nil)
            oldPanel.close()
        }

        panels = nextPanels
        applyWindowSettings()
    }

    func applyWindowSettings() {
        let shouldIgnoreMouse = coordinator.shouldOverlaysIgnoreMouseEvents
        let shouldBeVisible = coordinator.shouldOverlaysBeVisible
        let sharingType: NSWindow.SharingType = coordinator.isPrivateFromScreenShare ? .none : .readOnly

        for (id, panel) in panels {
            if panel.ignoresMouseEvents != shouldIgnoreMouse {
                panel.ignoresMouseEvents = shouldIgnoreMouse
            }
            if panel.sharingType != sharingType {
                panel.sharingType = sharingType
            }
            panel.allowKeyFocus = (coordinator.editingScreenID == id)
            if shouldBeVisible {
                if !panel.isVisible {
                    panel.orderFrontRegardless()
                }
            } else {
                if panel.isVisible {
                    panel.orderOut(nil)
                }
            }
        }
    }

    func redrawAll() {
        for panel in panels.values {
            panel.canvasView.needsDisplay = true
        }
    }

    func commitAllTextEditors() {
        for panel in panels.values {
            panel.canvasView.commitTextEditor()
        }
    }

    func setVisible(_ visible: Bool) {
        for panel in panels.values {
            if visible {
                panel.orderFrontRegardless()
            } else {
                panel.orderOut(nil)
            }
        }
    }

    var allWindowNumbers: [Int] {
        panels.values.map { $0.windowNumber }
    }
}
