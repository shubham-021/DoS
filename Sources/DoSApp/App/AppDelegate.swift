import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let coordinator = DoSCoordinator()
    private var statusItem: NSStatusItem?
    private var toggleWindowItem: NSMenuItem?
    private var toggleLockDrawItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBarMenu()
        coordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.shutdown()
    }

    private func setupStatusBarMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "pencil.and.scribble", accessibilityDescription: "DoS")
            button.toolTip = "DoS (Draw on Screen)"
        }

        let menu = NSMenu()
        menu.delegate = self

        let toggleItem = NSMenuItem(
            title: "Open Draw & Toolbar (\(coordinator.toggleDrawHotKey.displayString))",
            action: #selector(toggleDrawWindow),
            keyEquivalent: ""
        )
        toggleWindowItem = toggleItem
        menu.addItem(toggleItem)

        let lockItem = NSMenuItem(
            title: "Lock Draw (\(coordinator.lockDrawHotKey.displayString))",
            action: #selector(toggleLockDraw),
            keyEquivalent: ""
        )
        toggleLockDrawItem = lockItem
        menu.addItem(lockItem)

        menu.addItem(withTitle: "Toggle Whiteboard (⌃⌥W)", action: #selector(toggleWhiteboard), keyEquivalent: "")
        menu.addItem(withTitle: "Toggle Presentation Lock (⌃⌥P)", action: #selector(togglePresentationLock), keyEquivalent: "")
        menu.addItem(withTitle: "Toggle Private Mode (⌃⌥H)", action: #selector(togglePrivateMode), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Rotate Toolbar (Horizontal / Vertical)", action: #selector(rotateToolbar), keyEquivalent: "")
        menu.addItem(withTitle: "Toggle Diagnostics Drawer", action: #selector(toggleDiagnostics), keyEquivalent: "")
        menu.addItem(withTitle: "Shortcuts & Behavior Settings...", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "New Board...", action: #selector(createNewBoard), keyEquivalent: "")
        menu.addItem(withTitle: "Import Board (.dos)...", action: #selector(importBoardFile), keyEquivalent: "")
        menu.addItem(withTitle: "Export Board (.dos)...", action: #selector(exportBoardFile), keyEquivalent: "")
        menu.addItem(withTitle: "Clear Canvas", action: #selector(clearCanvas), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit DoS", action: #selector(quitApp), keyEquivalent: "q")

        for menuItem in menu.items where menuItem.action != nil {
            menuItem.target = self
        }
        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        let stateLabel = coordinator.isDrawWindowVisible ? "Hide Draw & Toolbar" : "Open Draw & Toolbar"
        toggleWindowItem?.title = "\(stateLabel) (\(coordinator.toggleDrawHotKey.displayString))"
        let lockLabel = coordinator.isLockedMode ? "Unlock Draw" : "Lock Draw"
        toggleLockDrawItem?.title = "\(lockLabel) (\(coordinator.lockDrawHotKey.displayString))"
    }

    @objc private func toggleDrawWindow() {
        coordinator.toggleDrawWindow()
    }

    @objc private func toggleLockDraw() {
        coordinator.toggleLockDraw()
    }

    @objc private func toggleWhiteboard() {
        if !coordinator.isDrawWindowVisible { coordinator.setDrawWindowVisible(true) }
        coordinator.canvasMode = (coordinator.canvasMode == .whiteboard) ? .liveGlass : .whiteboard
    }

    @objc private func togglePresentationLock() {
        coordinator.isPresentationLocked.toggle()
    }

    @objc private func togglePrivateMode() {
        coordinator.isPrivateFromScreenShare.toggle()
    }

    @objc private func rotateToolbar() {
        coordinator.rotateToolbar()
    }

    @objc private func toggleDiagnostics() {
        if !coordinator.isDrawWindowVisible { coordinator.setDrawWindowVisible(true) }
        coordinator.showDiagnostics.toggle()
    }

    @objc private func openSettings() {
        coordinator.openSettingsWindow()
    }

    @objc private func createNewBoard() {
        coordinator.createBoardPrompt()
    }

    @objc private func importBoardFile() {
        coordinator.importDoSBoardFile()
    }

    @objc private func exportBoardFile() {
        coordinator.exportDoSBoardFile()
    }

    @objc private func clearCanvas() {
        coordinator.clearCanvas()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
