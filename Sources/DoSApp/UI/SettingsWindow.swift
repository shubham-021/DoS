import AppKit
import Carbon
import SwiftUI

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private unowned let coordinator: DoSCoordinator

    init(coordinator: DoSCoordinator) {
        self.coordinator = coordinator
    }

    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            existing.makeFirstResponder(nil)
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async {
                existing.makeFirstResponder(nil)
            }
            return
        }

        let view = SettingsView(coordinator: coordinator)
        let hosting = NSHostingView(rootView: view)
        hosting.focusRingType = .none
        let fitting = hosting.fittingSize
        let size = NSSize(width: max(fitting.width, 440), height: max(fitting.height, 360))

        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "DoS Shortcuts & Behavior"
        win.isReleasedWhenClosed = false
        win.autorecalculatesKeyViewLoop = false
        win.initialFirstResponder = nil
        win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 3)
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.contentView = hosting
        win.center()
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            win.makeFirstResponder(nil)
        }
        window = win
    }
}

@MainActor
final class StartupToastController {
    private var panel: NSPanel?

    func show(message: String) {
        panel?.orderOut(nil)
        let label = NSHostingView(rootView:
            HStack(spacing: 8) {
                Image(systemName: "pencil.and.scribble")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(message)
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
            )
            .preferredColorScheme(.dark)
        )

        let size = label.fittingSize
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let rect = NSRect(
            x: screenFrame.midX - size.width * 0.5,
            y: screenFrame.maxY - size.height - 20,
            width: size.width,
            height: size.height
        )

        let toastPanel = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        toastPanel.isOpaque = false
        toastPanel.backgroundColor = .clear
        toastPanel.hasShadow = true
        toastPanel.ignoresMouseEvents = true
        toastPanel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 3)
        toastPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        toastPanel.contentView = label
        toastPanel.alphaValue = 0
        toastPanel.orderFrontRegardless()
        panel = toastPanel

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            toastPanel.animator().alphaValue = 1.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            guard let activePanel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                activePanel.animator().alphaValue = 0.0
            }, completionHandler: {
                Task { @MainActor in
                    activePanel.orderOut(nil)
                    if self?.panel === activePanel {
                        self?.panel = nil
                    }
                }
            })
        }
    }
}

private struct SettingsView: View {
    @ObservedObject var coordinator: DoSCoordinator
    @State private var isRecordingToggleDraw = false
    @State private var isRecordingLockDraw = false
    @State private var recorderHint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Keyboard Shortcuts")
                    .font(.headline)

                HStack(spacing: 10) {
                    Text("Toggle Draw & Toolbar:")
                        .frame(width: 155, alignment: .leading)
                        .font(.subheadline)
                    ShortcutRecorderButton(
                        label: "Toggle Draw & Toolbar",
                        binding: $coordinator.toggleDrawHotKey,
                        isRecording: $isRecordingToggleDraw,
                        onStartRecording: { isRecordingLockDraw = false },
                        onValidationMessage: { recorderHint = $0 }
                    )
                    Button("Reset (⌃⌥D)") {
                        isRecordingToggleDraw = false
                        recorderHint = nil
                        coordinator.toggleDrawHotKey = .defaultToggleDraw
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 10) {
                    Text("Lock Draw:")
                        .frame(width: 155, alignment: .leading)
                        .font(.subheadline)
                    ShortcutRecorderButton(
                        label: "Lock Draw",
                        binding: $coordinator.lockDrawHotKey,
                        isRecording: $isRecordingLockDraw,
                        onStartRecording: { isRecordingToggleDraw = false },
                        onValidationMessage: { recorderHint = $0 }
                    )
                    Button("Reset (⌃⌥L)") {
                        isRecordingLockDraw = false
                        recorderHint = nil
                        coordinator.lockDrawHotKey = .defaultLockDraw
                    }
                    .controlSize(.small)
                }

                Text(recorderHint ?? "Toggle Draw & Toolbar opens/closes DoS and its toolbar together (Esc also closes). Lock Draw locks pointer input onto the canvas.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Hold-to-Draw & Toolbar Hint Key")
                    .font(.headline)

                HStack(spacing: 10) {
                    Text("Hold-to-Draw:")
                        .frame(width: 145, alignment: .leading)
                        .font(.subheadline)
                    Picker("Hold Trigger:", selection: $coordinator.holdToDrawTrigger) {
                        ForEach(HoldToDrawTrigger.allCases, id: \.self) { trigger in
                            Text(trigger.title).tag(trigger)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 230)
                }

                HStack(spacing: 10) {
                    Text("Toolbar Hint Badges:")
                        .frame(width: 145, alignment: .leading)
                        .font(.subheadline)
                    Picker("Hint Modifier:", selection: $coordinator.toolbarHintModifier) {
                        ForEach(HintModifierKey.allCases, id: \.self) { key in
                            Text(key.title).tag(key)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 230)
                }

                Text("Hold this key to smoothly fade toolbar controls and slide in 0–9 & key identifiers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Window & Drawing Behavior")
                    .font(.headline)

                Toggle("Start hidden in Menu Bar on launch", isOn: $coordinator.startHiddenInMenuBar)
                Toggle("Enter Draw Mode automatically when toggled open", isOn: $coordinator.autoDrawOnToggleOpen)
                Toggle("Keep drawings visible on screen after pressing Esc", isOn: $coordinator.keepDrawingsVisibleWhenHidden)
            }

            Divider()

            HStack {
                Text("Fixed shortcuts: ⌃⌥W Whiteboard · ⌃⌥P Present · ⌃⌥H Private")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(20)
        .frame(width: 480)
        .focusEffectDisabled()
    }
}

private struct ShortcutRecorderButton: View {
    let label: String
    @Binding var binding: HotKeyBinding
    @Binding var isRecording: Bool
    let onStartRecording: () -> Void
    let onValidationMessage: (String?) -> Void

    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isRecording ? "record.circle" : "keyboard")
                    .foregroundStyle(isRecording ? Color.red : Color.accentColor)
                Text(isRecording ? "Press shortcut..." : binding.displayString)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
            }
            .frame(minWidth: 130)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isRecording ? Color.red.opacity(0.16) : Color.primary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isRecording ? Color.red.opacity(0.6) : Color.primary.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onChange(of: isRecording) { _, newValue in
            if !newValue && monitor != nil {
                stopRecording()
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        onStartRecording()
        isRecording = true
        onValidationMessage("Press any key combination with ⌘, ⌥, or ⌃ (or F1–F12). Press Esc to cancel.")
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            let code = UInt32(event.keyCode)
            if code == UInt32(kVK_Escape) {
                stopRecording()
                return nil
            }

            let mods = HotKeyBinding.carbonModifiers(from: event.modifierFlags)
            let isFunctionKey = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F].contains(Int(code))
            if mods == 0 && !isFunctionKey {
                onValidationMessage("Include at least one modifier (⌘, ⌥, ⌃) or use a function key (F1–F12).")
                return nil
            }

            binding = HotKeyBinding(keyCode: code, carbonModifiers: mods)
            onValidationMessage("Bound \(label) to \(binding.displayString).")
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
    }
}
