import AppKit
import Carbon
import Combine
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

@MainActor
final class DoSCoordinator: ObservableObject {
    @Published var canvasMode: CanvasMode = .liveGlass {
        didSet { handleCanvasModeTransition(from: oldValue, to: canvasMode) }
    }
    @Published var whiteboardOpacity: CGFloat = 0.92 {
        didSet { redrawAllCanvases() }
    }
    @Published var whiteboardGrid: WhiteboardGrid = .dots {
        didSet { redrawAllCanvases() }
    }
    @Published var whiteboardTheme: WhiteboardTheme = .charcoal {
        didSet {
            redrawAllCanvases()
            toolbarController?.resizeToFitContent()
        }
    }
    @Published var whiteboardDim: CGFloat = 0.25 {
        didSet { redrawAllCanvases() }
    }
    @Published var toolbarOrientation: ToolbarOrientation = .horizontal {
        didSet {
            if toolbarOrientation == .horizontal {
                isVerticalFlyoutOpen = false
            }
            toolbarController?.resizeToFitContent(orientationChanged: oldValue != toolbarOrientation)
        }
    }
    @Published var isVerticalFlyoutOpen: Bool = false {
        didSet { toolbarController?.updateFlyoutVisibility() }
    }

    @Published private(set) var boardSummaries: [BoardSummary] = []
    @Published private(set) var activeBoardID: UUID = UUID()
    @Published private(set) var activeBoardName: String = "Desktop Canvas"

    @Published var isDrawWindowVisible: Bool = false {
        didSet { handleDrawWindowVisibilityChange(from: oldValue, to: isDrawWindowVisible) }
    }
    @Published var toggleDrawHotKey: HotKeyBinding {
        didSet {
            saveHotKey(toggleDrawHotKey, forKey: Keys.toggleDrawHotKey)
            hotKeys.updateToggleBinding(toggleDrawHotKey)
        }
    }
    @Published var lockDrawHotKey: HotKeyBinding {
        didSet {
            saveHotKey(lockDrawHotKey, forKey: Keys.lockDrawHotKey)
            hotKeys.updateLockDrawBinding(lockDrawHotKey)
        }
    }
    @Published var startHiddenInMenuBar: Bool {
        didSet { userDefaults.set(startHiddenInMenuBar, forKey: Keys.startHiddenInMenuBar) }
    }
    @Published var autoDrawOnToggleOpen: Bool {
        didSet { userDefaults.set(autoDrawOnToggleOpen, forKey: Keys.autoDrawOnToggleOpen) }
    }
    @Published var keepDrawingsVisibleWhenHidden: Bool {
        didSet {
            userDefaults.set(keepDrawingsVisibleWhenHidden, forKey: Keys.keepDrawingsVisibleWhenHidden)
            refreshInteractionState()
        }
    }

    @Published var isLockedMode: Bool = false {
        didSet {
            if !isLockedMode {
                isSpacePanHeld = false
                overlayManager?.commitAllTextEditors()
                radialWheel?.dismiss(applyHovered: false)
            }
            refreshInteractionState()
        }
    }
    @Published private(set) var isHoldingToDraw: Bool = false {
        didSet { refreshInteractionState() }
    }
    @Published private(set) var isSpacePanHeld: Bool = false
    @Published var isPresentationLocked: Bool = false {
        didSet {
            if isPresentationLocked {
                isLockedMode = false
                isSpacePanHeld = false
                selectedElementIDs.removeAll()
                overlayManager?.commitAllTextEditors()
                radialWheel?.dismiss(applyHovered: false)
            }
            refreshInteractionState()
        }
    }
    @Published var isPrivateFromScreenShare: Bool = false {
        didSet {
            overlayManager?.applyWindowSettings()
            toolbarController?.applySharingType(isPrivate: isPrivateFromScreenShare)
        }
    }
    @Published var holdToDrawTrigger: HoldToDrawTrigger {
        didSet { userDefaults.set(holdToDrawTrigger.rawValue, forKey: Keys.holdToDrawTrigger) }
    }
    @Published var toolbarHintModifier: HintModifierKey {
        didSet {
            userDefaults.set(toolbarHintModifier.rawValue, forKey: Keys.toolbarHintModifier)
            isHintModifierHeld = false
        }
    }
    @Published private(set) var isHintModifierHeld: Bool = false

    @Published private(set) var isHoveringElement: Bool = false
    @Published private(set) var isPointerDragging: Bool = false
    @Published private(set) var isEditingText: Bool = false
    @Published private(set) var editingScreenID: CGDirectDisplayID?

    @Published var activeTool: ToolKind = .pen {
        didSet { toolbarController?.resizeToFitContent() }
    }
    @Published var activeColor: RGBAColor = .coral
    @Published var activeFillPattern: FillPattern = .none
    @Published var activeStrokeStyle: StrokeStyleKind = .sketchy
    @Published var activeStrokeWidth: CGFloat = 3.2
    @Published var activeArrowRouting: ArrowRouting = .straight

    @Published private(set) var selectedElementIDs: Set<UUID> = [] {
        didSet {
            redrawAllCanvases()
            toolbarController?.resizeToFitContent()
        }
    }
    @Published var camera: Camera = .identity {
        didSet {
            redrawAllCanvases()
            if oldValue.isAtHomeFrame != camera.isAtHomeFrame {
                toolbarController?.resizeToFitContent()
            }
        }
    }

    @Published var showDiagnostics: Bool = false {
        didSet {
            if showDiagnostics && toolbarOrientation == .vertical {
                isVerticalFlyoutOpen = true
            }
            toolbarController?.resizeToFitContent()
            toolbarController?.updateFlyoutVisibility()
        }
    }
    @Published private(set) var lastRenderDurationMs: Double = 0
    @Published private(set) var statusMessage: String = "Ready"
    @Published private(set) var screenShareTestResult: String?

    let document = CanvasDocument()
    let permissions = PermissionsManager()
    private let boardStore: BoardStore
    private let userDefaults: UserDefaults

    private enum Keys {
        static let toggleDrawHotKey = "dos.toggleDrawHotKey"
        static let lockDrawHotKey = "dos.lockDrawHotKey"
        static let holdToDrawTrigger = "dos.holdToDrawTrigger"
        static let toolbarHintModifier = "dos.toolbarHintModifier"
        static let startHiddenInMenuBar = "dos.startHiddenInMenuBar"
        static let autoDrawOnToggleOpen = "dos.autoDrawOnToggleOpen"
        static let keepDrawingsVisibleWhenHidden = "dos.keepDrawingsVisibleWhenHidden"
    }

    var draftElement: CanvasElement?
    var highlightedBindTargetID: UUID?
    private var clipboardElements: [CanvasElement] = []

    private var overlayManager: OverlayWindowManager?
    private var toolbarController: FloatingToolbarController?
    private var radialWheel: RadialWheelController?
    private var inputMonitor: InputMonitor?
    private var settingsController: SettingsWindowController?
    private let startupToast = StartupToastController()
    private let hotKeys = GlobalHotKeyManager()

    init(boardStore: BoardStore? = nil, userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.boardStore = boardStore ?? BoardStore(userDefaults: userDefaults)

        if let data = userDefaults.data(forKey: Keys.toggleDrawHotKey),
           let decoded = try? JSONDecoder().decode(HotKeyBinding.self, from: data) {
            self.toggleDrawHotKey = decoded
        } else {
            self.toggleDrawHotKey = .defaultToggleDraw
        }

        if let data = userDefaults.data(forKey: Keys.lockDrawHotKey),
           let decoded = try? JSONDecoder().decode(HotKeyBinding.self, from: data) {
            self.lockDrawHotKey = decoded
        } else {
            self.lockDrawHotKey = .defaultLockDraw
        }

        if let rawTrigger = userDefaults.string(forKey: Keys.holdToDrawTrigger),
           let parsed = HoldToDrawTrigger(rawValue: rawTrigger) {
            self.holdToDrawTrigger = parsed
        } else {
            self.holdToDrawTrigger = .rightOption
        }

        if let rawHint = userDefaults.string(forKey: Keys.toolbarHintModifier),
           let parsedHint = HintModifierKey(rawValue: rawHint) {
            self.toolbarHintModifier = parsedHint
        } else {
            self.toolbarHintModifier = .command
        }

        self.startHiddenInMenuBar = userDefaults.object(forKey: Keys.startHiddenInMenuBar) as? Bool ?? true
        self.autoDrawOnToggleOpen = userDefaults.object(forKey: Keys.autoDrawOnToggleOpen) as? Bool ?? true
        self.keepDrawingsVisibleWhenHidden = userDefaults.object(forKey: Keys.keepDrawingsVisibleWhenHidden) as? Bool ?? false
    }

    private func saveHotKey(_ binding: HotKeyBinding, forKey key: String) {
        if let data = try? JSONEncoder().encode(binding) {
            userDefaults.set(data, forKey: key)
        }
    }

    var interactionMode: InteractionMode {
        if isPresentationLocked { return .presentationLocked }
        if isHoldingToDraw { return .holdToDraw }
        if isLockedMode { return .locked }
        if isHoveringElement { return .hoveringElement }
        return .passthrough
    }

    var shouldOverlaysIgnoreMouseEvents: Bool {
        if isPresentationLocked { return true }
        if isHoldingToDraw || isLockedMode || isPointerDragging || isEditingText { return false }
        if canvasMode == .whiteboard && whiteboardOpacity > 0.15 { return false }
        return !isHoveringElement
    }

    var shouldOverlaysBeVisible: Bool {
        isDrawWindowVisible || isHoldingToDraw || keepDrawingsVisibleWhenHidden
    }

    var isRadialWheelOpen: Bool {
        radialWheel?.isOpen ?? false
    }

    var isRadialWheelTabHeld: Bool {
        radialWheel?.openedByTabHold ?? false
    }

    var isConnectorContextActive: Bool {
        if activeTool == .arrow || activeTool == .line { return true }
        return selectedElementIDs.contains { document.element(id: $0)?.isTwoPointShape == true }
    }

    var singleSelectedConnector: CanvasElement? {
        guard selectedElementIDs.count == 1, let id = selectedElementIDs.first else { return nil }
        guard let elem = document.element(id: id), elem.isTwoPointShape else { return nil }
        return elem
    }

    func start() {
        loadBoardIntoDocument(boardStore.activeBoard)
        document.onDocumentDidChange = { [weak self] in
            guard let self else { return }
            self.boardStore.scheduleSave(elements: self.document.elements)
            self.boardSummaries = self.boardStore.boards
        }

        overlayManager = OverlayWindowManager(coordinator: self)
        radialWheel = RadialWheelController(coordinator: self)
        toolbarController = FloatingToolbarController(coordinator: self)
        settingsController = SettingsWindowController(coordinator: self)
        inputMonitor = InputMonitor(coordinator: self)

        hotKeys.onAction = { [weak self] action in
            self?.handleHotKey(action)
        }
        hotKeys.registerAll(
            toggleBinding: toggleDrawHotKey,
            lockDrawBinding: lockDrawHotKey,
            enableEscapeHotKey: false
        )
        inputMonitor?.start()
        permissions.startPolling()

        if startHiddenInMenuBar {
            isDrawWindowVisible = false
            toolbarController?.setVisible(false)
            startupToast.show(message: "DoS ready in Menu Bar · Press \(toggleDrawHotKey.displayString) to draw")
        } else {
            setDrawWindowVisible(true)
        }
        refreshInteractionState()
    }

    func openSettingsWindow() {
        settingsController?.show()
    }

    func shutdown() {
        boardStore.flushPendingSave(elements: document.elements)
        hotKeys.unregisterAll()
        inputMonitor?.stop()
        permissions.stopPolling()
    }

    private func loadBoardIntoDocument(_ board: BoardRecord) {
        activeBoardID = board.id
        activeBoardName = board.name
        boardSummaries = boardStore.boards
        selectedElementIDs.removeAll()
        document.loadElements(board.elements, clearHistory: true)
        redrawAllCanvases()
    }

    func switchBoard(id: UUID) {
        guard let loaded = boardStore.switchToBoard(id: id) else { return }
        loadBoardIntoDocument(loaded)
        statusMessage = "Switched to board \"\(loaded.name)\""
    }

    func createBoardPrompt() {
        let alert = NSAlert()
        alert.messageText = "New DoS Board"
        alert.informativeText = "Enter a name for the new local canvas board:"
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = "Board \(boardSummaries.count + 1)"
        alert.accessoryView = field
        alert.window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 3)

        if alert.runModal() == .alertFirstButtonReturn {
            let record = boardStore.createBoard(name: field.stringValue)
            loadBoardIntoDocument(record)
            statusMessage = "Created board \"\(record.name)\""
        }
    }

    func renameActiveBoardPrompt() {
        let alert = NSAlert()
        alert.messageText = "Rename Board"
        alert.informativeText = "Update board name:"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = activeBoardName
        alert.accessoryView = field
        alert.window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 3)

        if alert.runModal() == .alertFirstButtonReturn {
            boardStore.renameActiveBoard(to: field.stringValue)
            activeBoardName = boardStore.activeBoard.name
            boardSummaries = boardStore.boards
        }
    }

    func deleteActiveBoard() {
        let next = boardStore.deleteBoard(id: activeBoardID)
        loadBoardIntoDocument(next)
        statusMessage = "Switched to \"\(next.name)\""
    }

    func primaryScreenHeight() -> CGFloat {
        let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.screens.first
        return primary?.frame.height ?? 900
    }

    func topLeftInDesktop(forScreenID screenID: CGDirectDisplayID) -> CGPoint {
        guard let screen = NSScreen.screens.first(where: { OverlayWindowManager.displayID(for: $0) == screenID }) else {
            return .zero
        }
        let primaryH = primaryScreenHeight()
        return CGPoint(x: screen.frame.minX, y: primaryH - screen.frame.maxY)
    }

    func desktopPoint(fromGlobalAppKit point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenHeight() - point.y)
    }

    func setDrawWindowVisible(_ visible: Bool) {
        guard isDrawWindowVisible != visible else { return }
        isDrawWindowVisible = visible
    }

    func toggleDrawWindow() {
        setDrawWindowVisible(!isDrawWindowVisible)
    }

    private func handleDrawWindowVisibilityChange(from oldValue: Bool, to visible: Bool) {
        guard oldValue != visible else { return }
        if visible {
            toolbarController?.setVisible(true)
            if autoDrawOnToggleOpen && !isPresentationLocked {
                isLockedMode = true
                if activeTool == .select {
                    activeTool = .pen
                }
            }
            statusMessage = "Draw Mode active — Press Esc or \(toggleDrawHotKey.displayString) to hide"
        } else {
            isLockedMode = false
            isSpacePanHeld = false
            isVerticalFlyoutOpen = false
            isHintModifierHeld = false
            selectedElementIDs.removeAll()
            overlayManager?.commitAllTextEditors()
            radialWheel?.dismiss(applyHovered: false)
            toolbarController?.setVisible(false)
            if canvasMode == .whiteboard {
                canvasMode = .liveGlass
            }
            statusMessage = "Hidden — Press \(toggleDrawHotKey.displayString) to draw"
        }
        refreshInteractionState()
    }

    func setHoldingToDraw(_ holding: Bool) {
        guard isHoldingToDraw != holding else { return }
        if holding && isPresentationLocked { return }
        isHoldingToDraw = holding
        if holding && activeTool == .select {
            activeTool = .pen
        }
        if !holding {
            radialWheel?.dismiss(applyHovered: false)
        }
    }

    func setLockedMode(_ locked: Bool) {
        if locked && isPresentationLocked {
            isPresentationLocked = false
        }
        isLockedMode = locked
    }

    func toggleLockDraw() {
        if !isDrawWindowVisible {
            setDrawWindowVisible(true)
            setLockedMode(true)
            if activeTool == .select {
                activeTool = .pen
            }
        } else {
            setLockedMode(!isLockedMode)
        }
        if isDrawWindowVisible {
            statusMessage = isLockedMode
                ? "Draw Locked (\(lockDrawHotKey.displayString)) — clicks draw on canvas"
                : "Draw Unlocked (\(lockDrawHotKey.displayString)) — click through to apps"
        }
    }

    func setSpacePanHeld(_ held: Bool) {
        isSpacePanHeld = held
    }

    func setPointerDragging(_ dragging: Bool) {
        isPointerDragging = dragging
        refreshInteractionState()
    }

    func setEditingText(_ editing: Bool, onScreenID: CGDirectDisplayID?) {
        isEditingText = editing
        editingScreenID = editing ? onScreenID : nil
        if editing { isHintModifierHeld = false }
        overlayManager?.applyWindowSettings()
    }

    func setHintModifierHeld(_ held: Bool) {
        let allowed = held && isDrawWindowVisible && !isEditingText
        if isHintModifierHeld != allowed {
            isHintModifierHeld = allowed
        }
    }

    static let colorHintBadges = ["Q", "B", "F", "J", "N", "T", "U"]

    func handleToolbarHintKey(keyCode: Int) -> Bool {
        guard isDrawWindowVisible && !isEditingText else { return false }

        switch keyCode {
        case kVK_ANSI_1: selectTool(.select); return true
        case kVK_ANSI_2: selectTool(.pen); return true
        case kVK_ANSI_3: selectTool(.rectangle); return true
        case kVK_ANSI_4: selectTool(.diamond); return true
        case kVK_ANSI_5: selectTool(.ellipse); return true
        case kVK_ANSI_6: selectTool(.line); return true
        case kVK_ANSI_7: selectTool(.arrow); return true
        case kVK_ANSI_8: selectTool(.text); return true
        case kVK_ANSI_9: selectTool(.stickyNote); return true
        case kVK_ANSI_0: selectTool(.frame); return true
        case kVK_ANSI_E: selectTool(.eraser); return true

        case kVK_ANSI_G: canvasMode = .liveGlass; return true
        case kVK_ANSI_W: canvasMode = .whiteboard; return true
        case kVK_ANSI_L: toggleLockDraw(); return true
        case kVK_ANSI_P: isPresentationLocked.toggle(); return true
        case kVK_ANSI_H: isPrivateFromScreenShare.toggle(); return true

        case kVK_ANSI_Z: undo(); return true
        case kVK_ANSI_Y: redo(); return true
        case kVK_ANSI_X: clearCanvas(); return true
        case kVK_ANSI_R: rotateToolbar(); return true
        case kVK_ANSI_K: openSettingsWindow(); return true
        case kVK_ANSI_I: showDiagnostics.toggle(); return true
        case kVK_ANSI_M: setDrawWindowVisible(false); return true

        case kVK_ANSI_Q:
            if toolbarOrientation == .vertical && !isVerticalFlyoutOpen {
                isVerticalFlyoutOpen = true
            } else if toolbarOrientation == .vertical && isVerticalFlyoutOpen {
                isVerticalFlyoutOpen = false
            } else if let first = RGBAColor.palette.first?.color {
                selectColor(first)
            }
            return true
        case kVK_ANSI_B: if RGBAColor.palette.count > 1 { selectColor(RGBAColor.palette[1].color) }; return true
        case kVK_ANSI_F: if RGBAColor.palette.count > 2 { selectColor(RGBAColor.palette[2].color) }; return true
        case kVK_ANSI_J: if RGBAColor.palette.count > 3 { selectColor(RGBAColor.palette[3].color) }; return true
        case kVK_ANSI_N: if RGBAColor.palette.count > 4 { selectColor(RGBAColor.palette[4].color) }; return true
        case kVK_ANSI_T: if RGBAColor.palette.count > 5 { selectColor(RGBAColor.palette[5].color) }; return true
        case kVK_ANSI_U: if RGBAColor.palette.count > 6 { selectColor(RGBAColor.palette[6].color) }; return true
        default:
            return false
        }
    }

    func handlePointerMoved(atGlobalAppKitPoint globalPoint: CGPoint) {
        guard !isPresentationLocked, !isHoldingToDraw, !isLockedMode, !isPointerDragging else {
            if isHoveringElement {
                isHoveringElement = false
                refreshInteractionState()
            }
            return
        }
        let desktopPt = desktopPoint(fromGlobalAppKit: globalPoint)
        let worldPt = camera.desktopToWorld(desktopPt)
        let tol = 8.0 / camera.zoom
        let hit = document.hitTest(at: worldPt, tolerance: tol) != nil
        if hit != isHoveringElement {
            isHoveringElement = hit
            refreshInteractionState()
        }
    }

    private func refreshInteractionState() {
        overlayManager?.applyWindowSettings()
        if inputMonitor?.isEventTapActive == false && permissions.accessibilityGranted {
            inputMonitor?.refreshEventTap()
        }
        let tapActive = inputMonitor?.isEventTapActive ?? false
        let needFallbackEsc = isDrawWindowVisible && !isEditingText && !isRadialWheelOpen && !tapActive
        hotKeys.setEscapeHotKeyEnabled(needFallbackEsc)
    }

    private func handleHotKey(_ action: GlobalHotKeyManager.Action) {
        switch action {
        case .toggleDrawWindow:
            toggleDrawWindow()
        case .toggleLockDraw:
            toggleLockDraw()
        case .escapeHide:
            if isRadialWheelOpen {
                dismissRadialWheel(applyHovered: false)
            } else if isDrawWindowVisible {
                setDrawWindowVisible(false)
            }
        case .toggleWhiteboard:
            if !isDrawWindowVisible { setDrawWindowVisible(true) }
            canvasMode = (canvasMode == .whiteboard) ? .liveGlass : .whiteboard
        case .togglePresentationLock:
            isPresentationLocked.toggle()
        case .togglePrivateMode:
            isPrivateFromScreenShare.toggle()
        }
    }

    private func handleCanvasModeTransition(from oldMode: CanvasMode, to newMode: CanvasMode) {
        if newMode == .whiteboard && !isLockedMode {
            isLockedMode = true
        }
        if newMode == .whiteboard && toolbarOrientation == .vertical {
            isVerticalFlyoutOpen = true
        }
        refreshInteractionState()
        redrawAllCanvases()
        toolbarController?.resizeToFitContent()
        toolbarController?.updateFlyoutVisibility()
    }

    func runPrivateScreenShareTest() {
        let numbers = overlayManager?.allWindowNumbers ?? []
        let isPrivate = isPrivateFromScreenShare
        statusMessage = "Running screen-share visibility check..."
        Task {
            do {
                let result = try await ScreenShareDiagnostic.verifyScreenShareVisibility(
                    isPrivateRequested: isPrivate,
                    overlayWindowNumbers: numbers
                )
                self.screenShareTestResult = result.summary
                self.statusMessage = result.summary
            } catch {
                let msg = "Visibility check failed: \(error.localizedDescription)"
                self.screenShareTestResult = msg
                self.statusMessage = msg
            }
        }
    }

    func makeElement(kind: ElementKind, frame: CGRect, start: CGPoint, end: CGPoint) -> CanvasElement {
        CanvasElement(
            kind: kind,
            frame: frame,
            startPoint: start,
            endPoint: end,
            strokeColor: activeColor,
            fillColor: (activeFillPattern == .none && kind != .stickyNote) ? .clear : activeColor,
            fillPattern: kind == .stickyNote ? .solid : activeFillPattern,
            strokeWidth: activeStrokeWidth,
            strokeStyle: activeStrokeStyle,
            arrowRouting: (kind == .arrow || kind == .line) ? activeArrowRouting : .straight
        )
    }

    func selectTool(_ tool: ToolKind) {
        activeTool = tool
        if tool != .select {
            selectedElementIDs.removeAll()
        }
    }

    func setSelectedElementIDs(_ ids: Set<UUID>) {
        selectedElementIDs = ids
    }

    func selectAll() {
        selectedElementIDs = Set(document.elements.map(\.id))
    }

    func deleteSelectedElements() {
        guard !selectedElementIDs.isEmpty else { return }
        document.removeElements(ids: selectedElementIDs, recordUndo: true)
        selectedElementIDs.removeAll()
        redrawAllCanvases()
    }

    func copySelection() {
        guard !selectedElementIDs.isEmpty else { return }
        clipboardElements = document.cloneElementsForCopy(ids: selectedElementIDs)
        statusMessage = "Copied \(clipboardElements.count) element(s)"
    }

    func pasteSelection() {
        guard !clipboardElements.isEmpty else { return }
        let pasted = document.pasteElements(clipboardElements)
        selectedElementIDs = Set(pasted.map(\.id))
        clipboardElements = pasted
        redrawAllCanvases()
    }

    func duplicateSelection() {
        guard !selectedElementIDs.isEmpty else { return }
        let clones = document.duplicateElements(ids: selectedElementIDs)
        selectedElementIDs = Set(clones.map(\.id))
        redrawAllCanvases()
    }

    func selectColor(_ color: RGBAColor) {
        activeColor = color
        mutateSelectedElements { elem in
            elem.strokeColor = color
            if elem.fillPattern != .none || elem.kind == .stickyNote {
                elem.fillColor = color
            }
        }
    }

    func setStrokeWidth(_ width: CGFloat) {
        activeStrokeWidth = width
        mutateSelectedElements { elem in
            elem.strokeWidth = width
        }
    }

    func setStrokeStyle(_ style: StrokeStyleKind) {
        activeStrokeStyle = style
        mutateSelectedElements { elem in
            elem.strokeStyle = style
        }
    }

    func setFillPattern(_ pattern: FillPattern) {
        activeFillPattern = pattern
        mutateSelectedElements { elem in
            guard elem.kind != .stickyNote && elem.kind != .frame else { return }
            elem.fillPattern = pattern
            elem.fillColor = pattern == .none ? .clear : elem.strokeColor
        }
    }

    func setArrowRouting(_ routing: ArrowRouting) {
        activeArrowRouting = routing
        mutateSelectedElements { elem in
            guard elem.isTwoPointShape else { return }
            elem.arrowRouting = routing
            if routing != .curved {
                elem.controlOffset = .zero
            }
        }
        toolbarController?.resizeToFitContent()
    }

    func toggleStartArrowhead() {
        mutateSelectedElements { elem in
            guard elem.isTwoPointShape else { return }
            elem.hasStartArrowhead.toggle()
        }
    }

    func toggleEndArrowhead() {
        mutateSelectedElements { elem in
            guard elem.isTwoPointShape else { return }
            elem.hasEndArrowhead.toggle()
        }
    }

    private func mutateSelectedElements(_ transform: (inout CanvasElement) -> Void) {
        guard !selectedElementIDs.isEmpty else { return }
        document.recordUndoCheckpoint()
        for id in selectedElementIDs {
            guard var elem = document.element(id: id) else { continue }
            transform(&elem)
            document.updateElement(elem, notifyPersistence: false)
        }
        document.notifyChanged()
        redrawAllCanvases()
    }

    func undo() {
        if document.undo() {
            selectedElementIDs.removeAll()
            redrawAllCanvases()
        }
    }

    func redo() {
        if document.redo() {
            selectedElementIDs.removeAll()
            redrawAllCanvases()
        }
    }

    func clearCanvas() {
        document.clear(recordUndo: true)
        selectedElementIDs.removeAll()
        redrawAllCanvases()
    }

    func rotateToolbar() {
        toolbarOrientation.toggle()
    }

    func panCamera(by delta: CGSize) {
        camera.offset = CGPoint(x: camera.offset.x + delta.width, y: camera.offset.y + delta.height)
    }

    func zoomCamera(by factor: CGFloat, aroundDesktopPoint anchor: CGPoint) {
        camera.zoom(by: factor, aroundDesktopPoint: anchor)
    }

    func resetCamera() {
        camera = .identity
    }

    func redrawAllCanvases() {
        overlayManager?.redrawAll()
    }

    func recordRenderDuration(ms: Double) {
        lastRenderDurationMs = lastRenderDurationMs == 0 ? ms : (lastRenderDurationMs * 0.8 + ms * 0.2)
    }

    func openRadialWheel(atGlobalAppKitPoint point: CGPoint, tabHeld: Bool) {
        radialWheel?.show(atGlobalAppKitPoint: point, tabHeld: tabHeld)
    }

    func toggleRadialWheel(atGlobalAppKitPoint point: CGPoint) {
        if radialWheel?.isOpen == true {
            radialWheel?.dismiss(applyHovered: false)
        } else {
            radialWheel?.show(atGlobalAppKitPoint: point, tabHeld: false)
        }
    }

    func dismissRadialWheel(applyHovered: Bool) {
        radialWheel?.dismiss(applyHovered: applyHovered)
    }

    func exportDoSBoardFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "dos") ?? UTType.json, UTType.json]
        let safeName = activeBoardName.replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(safeName).dos"
        panel.canCreateDirectories = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 3)

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let bg = canvasMode == .whiteboard
                    ? whiteboardTheme.backgroundColor(dimAmount: whiteboardDim).hexStringIfAvailable
                    : "#ffffff"
                let data = try DoSBoardCodec.encode(
                    elements: document.elements,
                    boardName: activeBoardName,
                    backgroundHex: bg
                )
                try data.write(to: url)
                statusMessage = "Exported \(document.elements.count) element(s) to \(url.lastPathComponent)"
            } catch {
                statusMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    func importDoSBoardFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "dos") ?? UTType.json, UTType.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 3)

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                let imported = try DoSBoardCodec.decode(data)
                guard !imported.isEmpty else {
                    statusMessage = "No elements found in \(url.lastPathComponent)"
                    return
                }
                var idMap: [UUID: UUID] = [:]
                for item in imported { idMap[item.id] = UUID() }
                let remapped = imported.map { orig -> CanvasElement in
                    var copy = orig
                    copy.id = idMap[orig.id] ?? UUID()
                    if var sb = copy.startBinding, let mapped = idMap[sb.elementID] {
                        sb.elementID = mapped
                        copy.startBinding = sb
                    }
                    if var eb = copy.endBinding, let mapped = idMap[eb.elementID] {
                        eb.elementID = mapped
                        copy.endBinding = eb
                    }
                    return copy
                }
                document.appendContents(of: remapped, recordUndo: true)
                selectedElementIDs = Set(remapped.map(\.id))
                activeTool = .select
                isLockedMode = true
                redrawAllCanvases()
                statusMessage = "Imported \(remapped.count) element(s) from \(url.lastPathComponent)"
            } catch {
                statusMessage = "Import failed: \(error.localizedDescription)"
            }
        }
    }
}

private extension NSColor {
    var hexStringIfAvailable: String {
        guard let srgb = usingColorSpace(.sRGB) else { return "#ffffff" }
        let r = Int(round(srgb.redComponent * 255))
        let g = Int(round(srgb.greenComponent * 255))
        let b = Int(round(srgb.blueComponent * 255))
        return String(format: "#%02x%02x%02x", r, g, b)
    }
}
