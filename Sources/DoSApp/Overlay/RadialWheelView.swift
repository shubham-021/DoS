import AppKit
import SwiftUI

@MainActor
final class RadialWheelController {
    private var panel: RadialWheelPanel?
    private unowned let coordinator: DoSCoordinator

    private(set) var isOpen: Bool = false
    private(set) var openedByTabHold: Bool = false
    private var hoveredTool: ToolKind?
    private var hoveredColor: RGBAColor?

    init(coordinator: DoSCoordinator) {
        self.coordinator = coordinator
    }

    func show(atGlobalAppKitPoint point: CGPoint, tabHeld: Bool) {
        let wheelSize: CGFloat = 250
        let frame = CGRect(
            x: point.x - wheelSize * 0.5,
            y: point.y - wheelSize * 0.5,
            width: wheelSize,
            height: wheelSize
        )
        if panel == nil {
            panel = RadialWheelPanel(contentRect: frame)
        }
        guard let panel else { return }

        openedByTabHold = tabHeld
        hoveredTool = nil
        hoveredColor = nil
        isOpen = true

        let wheelView = RadialWheelSwiftUIView(
            activeTool: coordinator.activeTool,
            activeColor: coordinator.activeColor,
            onHoverTool: { [weak self] tool in
                self?.hoveredTool = tool
                if tool != nil { self?.hoveredColor = nil }
            },
            onHoverColor: { [weak self] color in
                self?.hoveredColor = color
                if color != nil { self?.hoveredTool = nil }
            },
            onSelectTool: { [weak self] tool in
                self?.coordinator.selectTool(tool)
                self?.dismiss(applyHovered: false)
            },
            onSelectColor: { [weak self] color in
                self?.coordinator.selectColor(color)
                self?.dismiss(applyHovered: false)
            },
            onDismiss: { [weak self] in
                self?.dismiss(applyHovered: false)
            }
        )

        let hosting = NSHostingView(rootView: wheelView)
        hosting.focusRingType = .none
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        panel.contentView = hosting
        panel.setFrame(frame, display: true)
        panel.sharingType = coordinator.isPrivateFromScreenShare ? .none : .readOnly
        panel.orderFrontRegardless()
        panel.makeFirstResponder(nil)
    }

    func dismiss(applyHovered: Bool) {
        guard isOpen else { return }
        if applyHovered {
            if let tool = hoveredTool {
                coordinator.selectTool(tool)
            } else if let color = hoveredColor {
                coordinator.selectColor(color)
            }
        }
        panel?.orderOut(nil)
        isOpen = false
        openedByTabHold = false
        hoveredTool = nil
        hoveredColor = nil
    }
}

private final class RadialWheelPanel: NSPanel {
    init(contentRect: NSRect) {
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
        autorecalculatesKeyViewLoop = false
        initialFirstResponder = nil
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct RadialWheelSwiftUIView: View {
    let activeTool: ToolKind
    let activeColor: RGBAColor
    let onHoverTool: (ToolKind?) -> Void
    let onHoverColor: (RGBAColor?) -> Void
    let onSelectTool: (ToolKind) -> Void
    let onSelectColor: (RGBAColor) -> Void
    let onDismiss: () -> Void

    @State private var localHoveredTool: ToolKind?
    @State private var localHoveredColor: RGBAColor?

    private let tools = ToolKind.wheelTools
    private let colors = Array(RGBAColor.palette.prefix(5))

    var body: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                )
                .frame(width: 236, height: 236)

            ForEach(Array(tools.enumerated()), id: \.element) { idx, tool in
                let angle = (Double(idx) / Double(tools.count)) * 2.0 * .pi - .pi / 2.0
                let radius: CGFloat = 82
                let x = cos(angle) * radius
                let y = sin(angle) * radius
                let isSelected = tool == activeTool
                let isHovered = tool == localHoveredTool

                Button {
                    onSelectTool(tool)
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tool.systemImage)
                            .font(.system(size: 14, weight: .semibold))
                        Text(tool.title)
                            .font(.system(size: 9, weight: .medium))
                    }
                    .frame(width: 46, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(
                                isHovered
                                    ? Color.accentColor.opacity(0.85)
                                    : (isSelected ? Color.white.opacity(0.24) : Color.clear)
                            )
                    )
                    .foregroundStyle(isHovered || isSelected ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    localHoveredTool = hovering ? tool : (localHoveredTool == tool ? nil : localHoveredTool)
                    onHoverTool(localHoveredTool)
                }
                .offset(x: x, y: y)
            }

            Circle()
                .fill(Color.black.opacity(0.25))
                .frame(width: 82, height: 82)

            ForEach(Array(colors.enumerated()), id: \.offset) { idx, entry in
                let angle = (Double(idx) / Double(colors.count)) * 2.0 * .pi - .pi / 2.0
                let r: CGFloat = 26
                let x = cos(angle) * r
                let y = sin(angle) * r
                let isCurrent = entry.color == activeColor
                let isHovered = localHoveredColor == entry.color

                Button {
                    onSelectColor(entry.color)
                } label: {
                    Circle()
                        .fill(entry.color.swiftUIColor)
                        .frame(width: isHovered ? 19 : 15, height: isHovered ? 19 : 15)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white, lineWidth: isCurrent ? 2 : 0.8)
                        )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    localHoveredColor = hovering ? entry.color : (localHoveredColor == entry.color ? nil : localHoveredColor)
                    onHoverColor(localHoveredColor)
                }
                .offset(x: x, y: y)
            }

            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
        }
        .frame(width: 250, height: 250)
        .focusEffectDisabled()
    }
}
