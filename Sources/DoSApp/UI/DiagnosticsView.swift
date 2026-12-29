import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var coordinator: DoSCoordinator
    @ObservedObject var permissions: PermissionsManager
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Diagnostics", systemImage: "waveform.path.ecg")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.2f ms · %d objs · %d%%",
                            coordinator.lastRenderDurationMs,
                            coordinator.document.elements.count,
                            Int(round(coordinator.camera.zoom * 100))))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if compact {
                VStack(alignment: .leading, spacing: 5) {
                    telemetryRow
                    permissionsStack
                }
            } else {
                telemetryRow
                permissionsRow
            }

            HStack(spacing: 8) {
                Picker("Hold:", selection: $coordinator.holdToDrawTrigger) {
                    ForEach(HoldToDrawTrigger.allCases, id: \.self) { trigger in
                        Text(trigger.title).tag(trigger)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(maxWidth: compact ? 150 : 210)

                Spacer()

                Button("Test Share") {
                    coordinator.runPrivateScreenShareTest()
                }
                .controlSize(.small)

                if !compact {
                    Button("Import .dos") {
                        coordinator.importDoSBoardFile()
                    }
                    .controlSize(.small)

                    Button("Export .dos") {
                        coordinator.exportDoSBoardFile()
                    }
                    .controlSize(.small)
                }
            }

            Text(coordinator.statusMessage)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.28))
        )
        .focusEffectDisabled()
    }

    private var telemetryRow: some View {
        HStack(spacing: 6) {
            telemetryPill(
                title: "Input",
                value: coordinator.interactionMode.label,
                tint: coordinator.interactionMode == .passthrough ? .secondary : .green
            )
            telemetryPill(
                title: "Pass",
                value: coordinator.shouldOverlaysIgnoreMouseEvents ? "TRUE" : "FALSE",
                tint: coordinator.shouldOverlaysIgnoreMouseEvents ? .orange : .blue
            )
            if !compact {
                telemetryPill(
                    title: "sharingType",
                    value: coordinator.isPrivateFromScreenShare ? ".none" : ".readOnly",
                    tint: coordinator.isPrivateFromScreenShare ? .purple : .cyan
                )
            }
        }
    }

    private var permissionsRow: some View {
        HStack(spacing: 8) {
            permissionBadge(
                label: "Accessibility (Hold-to-Draw & Shortcuts)",
                granted: permissions.accessibilityGranted,
                onGrant: { permissions.requestAccessibilityPrompt() },
                onOpenSettings: { permissions.openAccessibilitySettings() }
            )
        }
    }

    private var permissionsStack: some View {
        VStack(alignment: .leading, spacing: 4) {
            permissionBadge(
                label: "Accessibility",
                granted: permissions.accessibilityGranted,
                onGrant: { permissions.requestAccessibilityPrompt() },
                onOpenSettings: { permissions.openAccessibilitySettings() }
            )
        }
    }

    private func telemetryPill(title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Text(title + ":")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    private func permissionBadge(
        label: String,
        granted: Bool,
        onGrant: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(granted ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 10))
            if !granted {
                Button("Prompt") { onGrant() }
                    .controlSize(.mini)
                Button("Settings") { onOpenSettings() }
                    .controlSize(.mini)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.white.opacity(0.07)))
    }
}
