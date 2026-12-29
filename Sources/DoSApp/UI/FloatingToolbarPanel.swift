import AppKit
import SwiftUI

@MainActor
final class FloatingToolbarController {
    private let panel: FloatingToolbarPanel
    private let hostingView: NSHostingView<FloatingToolbarView>
    private let flyoutPanel: FloatingToolbarPanel
    private let flyoutHostingView: NSHostingView<VerticalFlyoutView>
    private unowned let coordinator: DoSCoordinator

    init(coordinator: DoSCoordinator) {
        self.coordinator = coordinator

        let rootView = FloatingToolbarView(coordinator: coordinator)
        self.hostingView = NSHostingView(rootView: rootView)
        let fitting = hostingView.fittingSize
        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width = max(fitting.width, 820)
        let height = max(fitting.height, 74)
        let origin = NSPoint(
            x: screenFrame.midX - width * 0.5,
            y: screenFrame.maxY - height - 14
        )
        let rect = NSRect(origin: origin, size: NSSize(width: width, height: height))

        self.panel = FloatingToolbarPanel(contentRect: rect, movable: true)
        hostingView.focusRingType = .none
        hostingView.frame = NSRect(origin: .zero, size: rect.size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        let flyoutView = VerticalFlyoutView(coordinator: coordinator)
        self.flyoutHostingView = NSHostingView(rootView: flyoutView)
        flyoutHostingView.focusRingType = .none
        let flyoutSize = flyoutHostingView.fittingSize
        self.flyoutPanel = FloatingToolbarPanel(
            contentRect: NSRect(origin: .zero, size: NSSize(width: max(flyoutSize.width, 248), height: max(flyoutSize.height, 200))),
            movable: false
        )
        flyoutHostingView.frame = NSRect(origin: .zero, size: flyoutPanel.frame.size)
        flyoutHostingView.autoresizingMask = [.width, .height]
        flyoutPanel.contentView = flyoutHostingView
        flyoutPanel.orderOut(nil)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleToolbarMoved),
            name: NSWindow.didMoveNotification,
            object: panel
        )
    }

    @objc private func handleToolbarMoved(_ notification: Notification) {
        if coordinator.isVerticalFlyoutOpen {
            positionFlyoutPanel()
        }
    }

    func applySharingType(isPrivate: Bool) {
        let type: NSWindow.SharingType = isPrivate ? .none : .readOnly
        panel.sharingType = type
        flyoutPanel.sharingType = type
    }

    func setVisible(_ visible: Bool) {
        if visible {
            panel.orderFrontRegardless()
            panel.makeFirstResponder(nil)
            updateFlyoutVisibility()
        } else {
            panel.orderOut(nil)
            flyoutPanel.orderOut(nil)
        }
    }

    func updateFlyoutVisibility() {
        let shouldShow = coordinator.isDrawWindowVisible
            && coordinator.toolbarOrientation == .vertical
            && coordinator.isVerticalFlyoutOpen
        if shouldShow {
            positionFlyoutPanel()
            flyoutPanel.orderFrontRegardless()
            flyoutPanel.makeFirstResponder(nil)
        } else {
            flyoutPanel.orderOut(nil)
        }
    }

    private func positionFlyoutPanel() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.flyoutHostingView.invalidateIntrinsicContentSize()
            self.flyoutHostingView.layoutSubtreeIfNeeded()
            let target = self.flyoutHostingView.fittingSize
            let minW: CGFloat = self.coordinator.showDiagnostics ? 320 : 246
            let size = NSSize(width: max(target.width, minW), height: max(target.height, 180))

            let railFrame = self.panel.frame
            let screenFrame = (self.panel.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

            let placeOnRight = railFrame.midX <= screenFrame.midX
            let gap: CGFloat = 8
            var x = placeOnRight ? (railFrame.maxX + gap) : (railFrame.minX - size.width - gap)
            var y = railFrame.maxY - size.height

            let margin: CGFloat = 10
            x = min(max(x, screenFrame.minX + margin), screenFrame.maxX - size.width - margin)
            y = min(max(y, screenFrame.minY + margin), screenFrame.maxY - size.height - margin)

            self.flyoutPanel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true, animate: false)
        }
    }

    func resizeToFitContent(orientationChanged: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.hostingView.invalidateIntrinsicContentSize()
            self.hostingView.layoutSubtreeIfNeeded()
            let targetSize = self.hostingView.fittingSize
            let screenFrame = (self.panel.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let margin: CGFloat = 12

            var frame = self.panel.frame
            let oldTopY = frame.maxY
            let oldCenterX = frame.midX

            if self.coordinator.toolbarOrientation == .horizontal {
                frame.size.width = min(max(targetSize.width, 820), screenFrame.width - margin * 2)
                frame.size.height = max(targetSize.height, 74)
                if orientationChanged {
                    frame.origin.x = screenFrame.midX - frame.width * 0.5
                    frame.origin.y = screenFrame.maxY - frame.height - 14
                } else {
                    frame.origin.x = oldCenterX - frame.width * 0.5
                    frame.origin.y = oldTopY - frame.height
                }
            } else {
                frame.size.width = max(targetSize.width, 88)
                frame.size.height = min(max(targetSize.height, 360), screenFrame.height - margin * 2)
                if orientationChanged {
                    let onRight = oldCenterX > screenFrame.midX + 100
                    frame.origin.x = onRight
                        ? (screenFrame.maxX - frame.width - 14)
                        : (screenFrame.minX + 14)
                    frame.origin.y = screenFrame.midY - frame.height * 0.5
                } else {
                    frame.origin.y = oldTopY - frame.height
                }
            }

            frame.origin.x = min(max(frame.origin.x, screenFrame.minX + margin), screenFrame.maxX - frame.width - margin)
            frame.origin.y = min(max(frame.origin.y, screenFrame.minY + margin), screenFrame.maxY - frame.height - margin)

            self.panel.setFrame(frame, display: true, animate: true)
            if self.coordinator.isVerticalFlyoutOpen {
                self.positionFlyoutPanel()
            }
        }
    }
}

private final class FloatingToolbarPanel: NSPanel {
    init(contentRect: NSRect, movable: Bool) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isFloatingPanel = true
        isMovableByWindowBackground = movable
        autorecalculatesKeyViewLoop = false
        initialFirstResponder = nil
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 2)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = .readOnly
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct FloatingToolbarView: View {
    @ObservedObject var coordinator: DoSCoordinator

    private let strokeWidths: [(label: String, value: CGFloat)] = [
        ("S", 2.0),
        ("M", 3.2),
        ("L", 6.0)
    ]

    var body: some View {
        Group {
            if coordinator.toolbarOrientation == .horizontal {
                horizontalBody
                    .frame(minWidth: 800)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            } else {
                verticalRailBody
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
                )
        )
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
    }

    private var horizontalBody: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                boardMenu(compact: false)
                    .frame(maxWidth: 162)

                modeSegment

                Divider().frame(height: 16)

                togglePill(
                    title: "Lock",
                    systemImage: coordinator.isLockedMode ? "lock.open.fill" : "pencil.and.outline",
                    isOn: coordinator.isLockedMode,
                    activeColor: .blue,
                    help: "Lock Draw (\(coordinator.lockDrawHotKey.displayString))",
                    badge: "L"
                ) {
                    coordinator.toggleLockDraw()
                }

                togglePill(
                    title: "Present",
                    systemImage: "hand.raised.fill",
                    isOn: coordinator.isPresentationLocked,
                    activeColor: .orange,
                    help: "Presentation Lock (⌃⌥P)",
                    badge: "P"
                ) {
                    coordinator.isPresentationLocked.toggle()
                }

                togglePill(
                    title: "Private",
                    systemImage: coordinator.isPrivateFromScreenShare ? "eye.slash.fill" : "eye.fill",
                    isOn: coordinator.isPrivateFromScreenShare,
                    activeColor: .purple,
                    help: "Hide from Screen Share (⌃⌥H)",
                    badge: "H"
                ) {
                    coordinator.isPrivateFromScreenShare.toggle()
                }

                Spacer(minLength: 4)

                actionIconRow
            }

            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(ToolKind.allCases, id: \.self) { tool in
                        toolButton(tool)
                    }
                }

                Divider().frame(height: 16)

                HStack(spacing: 4) {
                    ForEach(Array(RGBAColor.palette.enumerated()), id: \.element.name) { idx, item in
                        let badge = idx < DoSCoordinator.colorHintBadges.count ? DoSCoordinator.colorHintBadges[idx] : nil
                        colorDot(item, badge: badge)
                    }
                }

                Divider().frame(height: 16)

                widthButtons

                Picker("", selection: Binding(
                    get: { coordinator.activeStrokeStyle },
                    set: { coordinator.setStrokeStyle($0) }
                )) {
                    ForEach(StrokeStyleKind.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 108)
                .controlSize(.small)

                Picker("", selection: Binding(
                    get: { coordinator.activeFillPattern },
                    set: { coordinator.setFillPattern($0) }
                )) {
                    ForEach(FillPattern.allCases, id: \.self) { pattern in
                        Text(pattern.title).tag(pattern)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 94)
                .controlSize(.small)

                if !coordinator.camera.isAtHomeFrame {
                    Button("1:1") {
                        coordinator.resetCamera()
                    }
                    .controlSize(.small)
                    .help("Reset Pan & Zoom (⌘=)")
                }
            }

            if coordinator.isConnectorContextActive {
                HStack(spacing: 8) {
                    Text("Connector")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Picker("", selection: Binding(
                        get: { coordinator.singleSelectedConnector?.arrowRouting ?? coordinator.activeArrowRouting },
                        set: { coordinator.setArrowRouting($0) }
                    )) {
                        ForEach(ArrowRouting.allCases, id: \.self) { route in
                            Text(route.title).tag(route)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 185)
                    .controlSize(.small)

                    if let connector = coordinator.singleSelectedConnector {
                        Button(connector.hasStartArrowhead ? "◀ Start On" : "Start Off") {
                            coordinator.toggleStartArrowhead()
                        }
                        .controlSize(.small)

                        Button(connector.hasEndArrowhead ? "End On ▶" : "End Off") {
                            coordinator.toggleEndArrowhead()
                        }
                        .controlSize(.small)
                    }

                    Spacer()
                }
            }

            if coordinator.canvasMode == .whiteboard {
                HStack(spacing: 8) {
                    Text("Opacity")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Slider(value: $coordinator.whiteboardOpacity, in: 0.0...1.0)
                        .frame(width: 100)
                        .controlSize(.small)
                    Text("\(Int(round(coordinator.whiteboardOpacity * 100)))%")
                        .font(.system(size: 10, design: .monospaced))
                        .frame(width: 32, alignment: .trailing)

                    Picker("", selection: $coordinator.whiteboardTheme) {
                        ForEach(WhiteboardTheme.allCases, id: \.self) { theme in
                            Text(theme.title).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                    .controlSize(.small)

                    if coordinator.whiteboardTheme == .paper {
                        Text("Dim")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Slider(value: $coordinator.whiteboardDim, in: 0.0...0.75)
                            .frame(width: 88)
                            .controlSize(.small)
                        Text("\(Int(round((coordinator.whiteboardDim / 0.75) * 100)))%")
                            .font(.system(size: 10, design: .monospaced))
                            .frame(width: 32, alignment: .trailing)
                    }

                    Picker("", selection: $coordinator.whiteboardGrid) {
                        ForEach(WhiteboardGrid.allCases, id: \.self) { grid in
                            Text(grid.title).tag(grid)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                    .controlSize(.small)

                    Spacer()
                }
            }

            if coordinator.showDiagnostics {
                DiagnosticsView(coordinator: coordinator, permissions: coordinator.permissions, compact: false)
            }
        }
    }

    private var verticalRailBody: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                boardMenu(compact: true)
                iconButton("minus.circle", help: "Hide Draw & Toolbar (\(coordinator.toggleDrawHotKey.displayString) / Esc)", size: 26, height: 26, badge: "M") {
                    coordinator.setDrawWindowVisible(false)
                }
            }

            HStack(spacing: 3) {
                ForEach(CanvasMode.allCases, id: \.self) { mode in
                    let modeBadge = mode == .liveGlass ? "G" : "W"
                    Button {
                        coordinator.canvasMode = mode
                    } label: {
                        HintSwap(badge: modeBadge, showHint: coordinator.isHintModifierHeld, isEmphasized: coordinator.canvasMode == mode, fontSize: 11.5) {
                            Image(systemName: mode.systemImage)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .frame(width: 34, height: 25)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(coordinator.canvasMode == mode ? Color.accentColor : Color.clear)
                        )
                        .foregroundStyle(coordinator.canvasMode == mode ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .help(mode.title)
                }
            }
            .padding(1.5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.08)))

            HStack(spacing: 4) {
                verticalMiniToggle(
                    systemImage: coordinator.isLockedMode ? "lock.open.fill" : "pencil.and.outline",
                    isOn: coordinator.isLockedMode,
                    activeColor: .blue,
                    help: "Lock Draw (\(coordinator.lockDrawHotKey.displayString))",
                    badge: "L"
                ) {
                    coordinator.toggleLockDraw()
                }

                verticalMiniToggle(
                    systemImage: "hand.raised.fill",
                    isOn: coordinator.isPresentationLocked,
                    activeColor: .orange,
                    help: "Present Lock (⌃⌥P)",
                    badge: "P"
                ) {
                    coordinator.isPresentationLocked.toggle()
                }

                verticalMiniToggle(
                    systemImage: coordinator.isPrivateFromScreenShare ? "eye.slash.fill" : "eye.fill",
                    isOn: coordinator.isPrivateFromScreenShare,
                    activeColor: .purple,
                    help: "Private from Screen Share (⌃⌥H)",
                    badge: "H"
                ) {
                    coordinator.isPrivateFromScreenShare.toggle()
                }
            }

            thinDivider

            LazyVGrid(
                columns: [GridItem(.fixed(34), spacing: 6), GridItem(.fixed(34), spacing: 6)],
                spacing: 5
            ) {
                ForEach(ToolKind.allCases, id: \.self) { tool in
                    toolButton(tool, width: 34, height: 27)
                }

                Button {
                    coordinator.isVerticalFlyoutOpen.toggle()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(coordinator.isVerticalFlyoutOpen ? Color.white.opacity(0.22) : Color.white.opacity(0.08))
                        HintSwap(badge: "Q", showHint: coordinator.isHintModifierHeld, isEmphasized: coordinator.isVerticalFlyoutOpen, fontSize: 11.5) {
                            Circle()
                                .fill(coordinator.activeColor.swiftUIColor)
                                .frame(width: 15, height: 15)
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.4))
                        }
                    }
                    .frame(width: 34, height: 27)
                }
                .buttonStyle(.plain)
                .help("Colors, Stroke & Whiteboard Options")
            }

            thinDivider

            LazyVGrid(
                columns: [GridItem(.fixed(34), spacing: 6), GridItem(.fixed(34), spacing: 6)],
                spacing: 5
            ) {
                iconButton("arrow.uturn.backward", help: "Undo (⌘Z)", disabled: !coordinator.document.canUndo, size: 34, height: 27, badge: "Z") {
                    coordinator.undo()
                }
                iconButton("arrow.uturn.forward", help: "Redo (⌘⇧Z)", disabled: !coordinator.document.canRedo, size: 34, height: 27, badge: "Y") {
                    coordinator.redo()
                }
                iconButton("trash", help: "Clear Canvas", disabled: coordinator.document.elements.isEmpty, size: 34, height: 27, badge: "X") {
                    coordinator.clearCanvas()
                }
                iconButton("rotate.right", help: "Rotate to Horizontal", size: 34, height: 27, badge: "R") {
                    coordinator.rotateToolbar()
                }
                iconButton("gearshape", help: "Shortcuts & Settings (⌘,)", size: 34, height: 27, badge: "K") {
                    coordinator.openSettingsWindow()
                }
                iconButton("waveform.path.ecg", help: "Toggle Diagnostics", active: coordinator.showDiagnostics, size: 34, height: 27, badge: "I") {
                    coordinator.showDiagnostics.toggle()
                }
            }
        }
        .frame(width: 74)
    }

    private var thinDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.14))
            .frame(width: 58, height: 1)
            .padding(.vertical, 1)
    }

    private func verticalMiniToggle(
        systemImage: String,
        isOn: Bool,
        activeColor: Color,
        help: String,
        badge: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HintSwap(badge: badge, showHint: coordinator.isHintModifierHeld, isEmphasized: isOn, fontSize: 11) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
            }
            .frame(width: 22, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? activeColor : Color.white.opacity(0.08))
            )
            .foregroundStyle(isOn ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func boardMenu(compact: Bool) -> some View {
        Menu {
            Section("Boards") {
                ForEach(coordinator.boardSummaries) { board in
                    Button {
                        coordinator.switchBoard(id: board.id)
                    } label: {
                        let prefix = board.id == coordinator.activeBoardID ? "✓ " : ""
                        Text("\(prefix)\(board.name) (\(board.elementCount))")
                    }
                }
            }
            Divider()
            Button("New Board...") { coordinator.createBoardPrompt() }
            Button("Rename Current Board...") { coordinator.renameActiveBoardPrompt() }
            if coordinator.boardSummaries.count > 1 {
                Button("Delete Current Board", role: .destructive) { coordinator.deleteActiveBoard() }
            }
            Divider()
            Button("Import Board (.dos) (⌘O)") { coordinator.importDoSBoardFile() }
            Button("Export Board (.dos) (⌘S)") { coordinator.exportDoSBoardFile() }
            Divider()
            Button("Clear Canvas") { coordinator.clearCanvas() }
            Button("Diagnostics") { coordinator.showDiagnostics.toggle() }
            Button("Shortcuts & Settings... (⌘,)") { coordinator.openSettingsWindow() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 11.5))
                if !compact {
                    Text(coordinator.activeBoardName)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: compact ? 42 : nil, height: compact ? 26 : nil)
            .padding(.horizontal, compact ? 0 : 9)
            .padding(.vertical, compact ? 0 : 4)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.09)))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Board: \(coordinator.activeBoardName)")
    }

    private var modeSegment: some View {
        HStack(spacing: 2) {
            ForEach(CanvasMode.allCases, id: \.self) { mode in
                let modeBadge = mode == .liveGlass ? "G" : "W"
                Button {
                    coordinator.canvasMode = mode
                } label: {
                    HintSwap(badge: modeBadge, showHint: coordinator.isHintModifierHeld, isEmphasized: coordinator.canvasMode == mode, fontSize: 11) {
                        Label(mode.title, systemImage: mode.systemImage)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(coordinator.canvasMode == mode ? Color.accentColor : Color.clear)
                    )
                    .foregroundStyle(coordinator.canvasMode == mode ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
    }

    private var actionIconRow: some View {
        Group {
            iconButton("arrow.uturn.backward", help: "Undo (⌘Z)", disabled: !coordinator.document.canUndo, badge: "Z") {
                coordinator.undo()
            }
            iconButton("arrow.uturn.forward", help: "Redo (⌘⇧Z)", disabled: !coordinator.document.canRedo, badge: "Y") {
                coordinator.redo()
            }
            iconButton("trash", help: "Clear Canvas", disabled: coordinator.document.elements.isEmpty, badge: "X") {
                coordinator.clearCanvas()
            }
            iconButton("rotate.right", help: "Rotate Toolbar (Vertical)", badge: "R") {
                coordinator.rotateToolbar()
            }
            iconButton("gearshape", help: "Shortcuts & Settings", badge: "K") {
                coordinator.openSettingsWindow()
            }
            iconButton("waveform.path.ecg", help: "Toggle Diagnostics", active: coordinator.showDiagnostics, badge: "I") {
                coordinator.showDiagnostics.toggle()
            }
            iconButton("minus.circle", help: "Hide Draw & Toolbar (\(coordinator.toggleDrawHotKey.displayString) / Esc)", badge: "M") {
                coordinator.setDrawWindowVisible(false)
            }
        }
    }

    private func toolButton(_ tool: ToolKind, width: CGFloat = 25, height: CGFloat = 23) -> some View {
        Button {
            coordinator.selectTool(tool)
        } label: {
            HintSwap(badge: tool.hintBadge, showHint: coordinator.isHintModifierHeld, isEmphasized: coordinator.activeTool == tool, fontSize: 11.5) {
                Image(systemName: tool.systemImage)
                    .font(.system(size: 12, weight: .semibold))
            }
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(coordinator.activeTool == tool ? Color.accentColor : Color.clear)
            )
            .foregroundStyle(coordinator.activeTool == tool ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .help("\(tool.title) [\(tool.shortcut)]")
    }

    private func colorDot(_ item: (name: String, color: RGBAColor), badge: String? = nil) -> some View {
        Button {
            coordinator.selectColor(item.color)
        } label: {
            ZStack {
                Circle()
                    .fill(item.color.swiftUIColor)
                    .frame(width: 14, height: 14)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white, lineWidth: coordinator.activeColor == item.color ? 2 : 0.6)
                    )
                    .opacity(coordinator.isHintModifierHeld && badge != nil ? 0.32 : 1.0)

                if let badge {
                    Text(badge)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .shadow(color: .black.opacity(0.75), radius: 1.5, y: 0.5)
                        .opacity(coordinator.isHintModifierHeld ? 1.0 : 0.0)
                        .offset(y: coordinator.isHintModifierHeld ? 0 : 3)
                }
            }
            .frame(width: 15, height: 15)
            .animation(.easeOut(duration: 0.14), value: coordinator.isHintModifierHeld)
        }
        .buttonStyle(.plain)
        .help(item.name)
    }

    private var widthButtons: some View {
        HStack(spacing: 2) {
            ForEach(strokeWidths, id: \.label) { item in
                let isSelected = abs(coordinator.activeStrokeWidth - item.value) < 0.3
                Button {
                    coordinator.setStrokeWidth(item.value)
                } label: {
                    Text(item.label)
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 21, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5).fill(isSelected ? Color.white.opacity(0.22) : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func togglePill(
        title: String,
        systemImage: String,
        isOn: Bool,
        activeColor: Color,
        help: String,
        badge: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HintSwap(badge: badge, showHint: coordinator.isHintModifierHeld, isEmphasized: isOn, fontSize: 11) {
                Label(title, systemImage: systemImage)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? activeColor : Color.white.opacity(0.08))
            )
            .foregroundStyle(isOn ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func iconButton(
        _ systemImage: String,
        help: String,
        disabled: Bool = false,
        active: Bool = false,
        size: CGFloat = 22,
        height: CGFloat = 22,
        badge: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HintSwap(badge: badge, showHint: coordinator.isHintModifierHeld, isEmphasized: active, fontSize: 11) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .frame(width: size, height: height)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(active ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.07))
            )
            .foregroundStyle(disabled ? Color.secondary.opacity(0.45) : Color.primary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
    }
}

private struct HintSwap<Content: View>: View {
    let badge: String?
    let showHint: Bool
    let isEmphasized: Bool
    let fontSize: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            content()
                .opacity(showHint && badge != nil ? 0.14 : 1.0)
                .scaleEffect(showHint && badge != nil ? 0.90 : 1.0)

            if let badge {
                Text(badge)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(isEmphasized ? Color.white.opacity(0.92) : Color.primary.opacity(0.76))
                    .opacity(showHint ? 1.0 : 0.0)
                    .offset(y: showHint ? 0 : 4)
            }
        }
        .animation(.easeOut(duration: 0.14), value: showHint)
    }
}

private struct VerticalFlyoutView: View {
    @ObservedObject var coordinator: DoSCoordinator

    private let strokeWidths: [(label: String, value: CGFloat)] = [
        ("S", 2.0),
        ("M", 3.2),
        ("L", 6.0)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Canvas & Style")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    coordinator.isVerticalFlyoutOpen = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Picker("", selection: $coordinator.canvasMode) {
                ForEach(CanvasMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            if coordinator.canvasMode == .whiteboard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Opacity")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Slider(value: $coordinator.whiteboardOpacity, in: 0.0...1.0)
                            .controlSize(.small)
                        Text("\(Int(round(coordinator.whiteboardOpacity * 100)))%")
                            .font(.system(size: 10, design: .monospaced))
                            .frame(width: 32, alignment: .trailing)
                    }

                    Picker("", selection: $coordinator.whiteboardTheme) {
                        ForEach(WhiteboardTheme.allCases, id: \.self) { theme in
                            Text(theme.title).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)

                    if coordinator.whiteboardTheme == .paper {
                        HStack {
                            Text("Dim")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Slider(value: $coordinator.whiteboardDim, in: 0.0...0.75)
                                .controlSize(.small)
                            Text("\(Int(round((coordinator.whiteboardDim / 0.75) * 100)))%")
                                .font(.system(size: 10, design: .monospaced))
                                .frame(width: 32, alignment: .trailing)
                        }
                    }

                    Picker("", selection: $coordinator.whiteboardGrid) {
                        ForEach(WhiteboardGrid.allCases, id: \.self) { grid in
                            Text(grid.title).tag(grid)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                }
            }

            Divider()

            HStack(spacing: 8) {
                ForEach(Array(RGBAColor.palette.enumerated()), id: \.element.name) { idx, item in
                    let badge = (idx > 0 && idx < DoSCoordinator.colorHintBadges.count) ? DoSCoordinator.colorHintBadges[idx] : nil
                    Button {
                        coordinator.selectColor(item.color)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(item.color.swiftUIColor)
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: coordinator.activeColor == item.color ? 2 : 0.6)
                                )
                                .opacity(coordinator.isHintModifierHeld && badge != nil ? 0.32 : 1.0)

                            if let badge {
                                Text(badge)
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.white.opacity(0.92))
                                    .shadow(color: .black.opacity(0.75), radius: 1.5, y: 0.5)
                                    .opacity(coordinator.isHintModifierHeld ? 1.0 : 0.0)
                                    .offset(y: coordinator.isHintModifierHeld ? 0 : 3)
                            }
                        }
                        .frame(width: 19, height: 19)
                        .animation(.easeOut(duration: 0.14), value: coordinator.isHintModifierHeld)
                    }
                    .buttonStyle(.plain)
                    .help(item.name)
                }
            }

            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(strokeWidths, id: \.label) { item in
                        let isSelected = abs(coordinator.activeStrokeWidth - item.value) < 0.3
                        Button {
                            coordinator.setStrokeWidth(item.value)
                        } label: {
                            Text(item.label)
                                .font(.system(size: 10, weight: .semibold))
                                .frame(width: 22, height: 20)
                                .background(RoundedRectangle(cornerRadius: 5).fill(isSelected ? Color.white.opacity(0.22) : Color.clear))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Picker("", selection: Binding(
                    get: { coordinator.activeStrokeStyle },
                    set: { coordinator.setStrokeStyle($0) }
                )) {
                    ForEach(StrokeStyleKind.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                Picker("Fill:", selection: Binding(
                    get: { coordinator.activeFillPattern },
                    set: { coordinator.setFillPattern($0) }
                )) {
                    ForEach(FillPattern.allCases, id: \.self) { pattern in
                        Text(pattern.title).tag(pattern)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)

                if !coordinator.camera.isAtHomeFrame {
                    Button("Reset 1:1") {
                        coordinator.resetCamera()
                    }
                    .controlSize(.small)
                }
            }

            if coordinator.isConnectorContextActive {
                Divider()
                Picker("", selection: Binding(
                    get: { coordinator.singleSelectedConnector?.arrowRouting ?? coordinator.activeArrowRouting },
                    set: { coordinator.setArrowRouting($0) }
                )) {
                    ForEach(ArrowRouting.allCases, id: \.self) { route in
                        Text(route.title).tag(route)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)

                if let connector = coordinator.singleSelectedConnector {
                    HStack(spacing: 6) {
                        Button(connector.hasStartArrowhead ? "◀ Start On" : "Start Off") {
                            coordinator.toggleStartArrowhead()
                        }
                        .controlSize(.small)
                        Button(connector.hasEndArrowhead ? "End On ▶" : "End Off") {
                            coordinator.toggleEndArrowhead()
                        }
                        .controlSize(.small)
                    }
                }
            }

            if coordinator.showDiagnostics {
                DiagnosticsView(coordinator: coordinator, permissions: coordinator.permissions, compact: true)
            }
        }
        .padding(8)
        .frame(width: coordinator.showDiagnostics ? 320 : 246)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
                )
        )
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
    }
}
