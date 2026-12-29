import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

@MainActor
final class InputMonitor {
    private unowned let coordinator: DoSCoordinator

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalMonitors: [Any] = []
    private var localMonitors: [Any] = []
    private(set) var isEventTapActive: Bool = false

    private let rightOptionDeviceMask: UInt64 = 0x0000_0040 // NX_DEVICERALTKEYMASK

    init(coordinator: DoSCoordinator) {
        self.coordinator = coordinator
    }

    func start() {
        stop()
        installNSEventMonitors()
        refreshEventTap()
    }

    func stop() {
        teardownEventTap()
        for m in globalMonitors { NSEvent.removeMonitor(m) }
        for m in localMonitors { NSEvent.removeMonitor(m) }
        globalMonitors.removeAll()
        localMonitors.removeAll()
    }

    func refreshEventTap() {
        if AXIsProcessTrusted() {
            if eventTap == nil {
                installCGEventTap()
            }
        } else {
            teardownEventTap()
        }
    }

    private func installNSEventMonitors() {
        let globalMove = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.coordinator.handlePointerMoved(atGlobalAppKitPoint: NSEvent.mouseLocation)
            }
        }
        if let globalMove { globalMonitors.append(globalMove) }

        let globalFlags = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            Task { @MainActor in
                guard let self, !self.isEventTapActive else { return }
                self.handleFlagsChangedFallback(modifierFlags: event.modifierFlags, keyCode: event.keyCode)
            }
        }
        if let globalFlags { globalMonitors.append(globalFlags) }

        let localMove = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.coordinator.handlePointerMoved(atGlobalAppKitPoint: NSEvent.mouseLocation)
            return event
        }
        if let localMove { localMonitors.append(localMove) }

        let localFlags = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            if let self, !self.isEventTapActive {
                self.handleFlagsChangedFallback(modifierFlags: event.modifierFlags, keyCode: event.keyCode)
            }
            return event
        }
        if let localFlags { localMonitors.append(localFlags) }

        let localKeyDown = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, !self.isEventTapActive else { return event }
            if self.handleKeyDown(keyCode: Int64(event.keyCode), flags: CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))) {
                return nil
            }
            return event
        }
        if let localKeyDown { localMonitors.append(localKeyDown) }

        let localKeyUp = NSEvent.addLocalMonitorForEvents(matching: [.keyUp]) { [weak self] event in
            guard let self, !self.isEventTapActive else { return event }
            if self.handleKeyUp(keyCode: Int64(event.keyCode)) {
                return nil
            }
            return event
        }
        if let localKeyUp { localMonitors.append(localKeyUp) }
    }

    private func installCGEventTap() {
        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<InputMonitor>.fromOpaque(userInfo).takeUnretainedValue()
                let rawType = type.rawValue
                let rawFlags = event.flags.rawValue
                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
                let shouldConsume = MainActor.assumeIsolated {
                    monitor.handleCGEventPayload(
                        rawType: rawType,
                        rawFlags: rawFlags,
                        keyCode: keyCode,
                        buttonNumber: buttonNumber
                    )
                }
                return shouldConsume ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: selfPtr
        ) else {
            isEventTapActive = false
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        isEventTapActive = true
    }

    private func teardownEventTap() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }
        isEventTapActive = false
    }

    private func handleCGEventPayload(
        rawType: UInt32,
        rawFlags: UInt64,
        keyCode: Int64,
        buttonNumber: Int64
    ) -> Bool {
        guard let type = CGEventType(rawValue: rawType) else { return false }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return false
        }

        let flags = CGEventFlags(rawValue: rawFlags)
        switch type {
        case .flagsChanged:
            handleCGFlagsChanged(flags)
            return false

        case .otherMouseDown:
            if coordinator.holdToDrawTrigger == .mouseButton4, buttonNumber == 3 {
                coordinator.setHoldingToDraw(true)
                return true
            }
            return false

        case .otherMouseUp:
            if coordinator.holdToDrawTrigger == .mouseButton4, buttonNumber == 3 {
                coordinator.setHoldingToDraw(false)
                return true
            }
            return false

        case .keyDown:
            return handleKeyDown(keyCode: keyCode, flags: flags)

        case .keyUp:
            return handleKeyUp(keyCode: keyCode)

        default:
            return false
        }
    }

    private func handleCGFlagsChanged(_ flags: CGEventFlags) {
        let isRightOpt = (flags.rawValue & rightOptionDeviceMask) != 0 && flags.contains(.maskAlternate)
        switch coordinator.holdToDrawTrigger {
        case .rightOption:
            coordinator.setHoldingToDraw(isRightOpt)
        case .controlOption:
            let isCtrlOpt = flags.contains(.maskControl) && flags.contains(.maskAlternate) && !flags.contains(.maskCommand)
            coordinator.setHoldingToDraw(isCtrlOpt)
        case .mouseButton4:
            break
        }

        coordinator.setHintModifierHeld(isExactHintModifier(cgFlags: flags, isRightOption: isRightOpt))
    }

    private func handleFlagsChangedFallback(modifierFlags: NSEvent.ModifierFlags, keyCode: UInt16) {
        let raw = UInt64(modifierFlags.rawValue)
        let isRightOpt = (raw & rightOptionDeviceMask) != 0 && modifierFlags.contains(.option)
        switch coordinator.holdToDrawTrigger {
        case .rightOption:
            if keyCode == UInt16(kVK_RightOption) || !modifierFlags.contains(.option) {
                coordinator.setHoldingToDraw(isRightOpt)
            }
        case .controlOption:
            let isCtrlOpt = modifierFlags.contains(.control) && modifierFlags.contains(.option) && !modifierFlags.contains(.command)
            coordinator.setHoldingToDraw(isCtrlOpt)
        case .mouseButton4:
            break
        }

        coordinator.setHintModifierHeld(isExactHintModifier(nsFlags: modifierFlags, isRightOption: isRightOpt))
    }

    private func isExactHintModifier(cgFlags: CGEventFlags, isRightOption: Bool) -> Bool {
        let cmd = cgFlags.contains(.maskCommand)
        let opt = cgFlags.contains(.maskAlternate)
        let ctrl = cgFlags.contains(.maskControl)
        let shift = cgFlags.contains(.maskShift)

        switch coordinator.toolbarHintModifier {
        case .command: return cmd && !opt && !ctrl && !shift
        case .option:
            if coordinator.holdToDrawTrigger == .rightOption && isRightOption { return false }
            return opt && !cmd && !ctrl && !shift
        case .control: return ctrl && !cmd && !opt && !shift
        case .shift: return shift && !cmd && !opt && !ctrl
        }
    }

    private func isExactHintModifier(nsFlags: NSEvent.ModifierFlags, isRightOption: Bool) -> Bool {
        let cmd = nsFlags.contains(.command)
        let opt = nsFlags.contains(.option)
        let ctrl = nsFlags.contains(.control)
        let shift = nsFlags.contains(.shift)

        switch coordinator.toolbarHintModifier {
        case .command: return cmd && !opt && !ctrl && !shift
        case .option:
            if coordinator.holdToDrawTrigger == .rightOption && isRightOption { return false }
            return opt && !cmd && !ctrl && !shift
        case .control: return ctrl && !cmd && !opt && !shift
        case .shift: return shift && !cmd && !opt && !ctrl
        }
    }

    private func handleKeyDown(keyCode: Int64, flags: CGEventFlags) -> Bool {
        if coordinator.isEditingText {
            return false
        }

        if keyCode == Int64(kVK_Escape) {
            if coordinator.isRadialWheelOpen {
                coordinator.dismissRadialWheel(applyHovered: false)
                return true
            }
            if coordinator.isDrawWindowVisible {
                coordinator.setDrawWindowVisible(false)
                return true
            }
            if coordinator.isLockedMode {
                coordinator.setLockedMode(false)
                return true
            }
            return false
        }

        let hasCmd = flags.contains(.maskCommand)
        let hasShift = flags.contains(.maskShift)
        let hasCtrlOrOpt = flags.contains(.maskControl) || flags.contains(.maskAlternate)

        if coordinator.isHintModifierHeld {
            let isReservedCommandShortcut = coordinator.toolbarHintModifier == .command && (
                keyCode == Int64(kVK_ANSI_A) ||
                keyCode == Int64(kVK_ANSI_C) ||
                keyCode == Int64(kVK_ANSI_D) ||
                keyCode == Int64(kVK_ANSI_O) ||
                keyCode == Int64(kVK_ANSI_S) ||
                keyCode == Int64(kVK_ANSI_V)
            )
            if !isReservedCommandShortcut && coordinator.handleToolbarHintKey(keyCode: Int(keyCode)) {
                return true
            }
        }

        guard coordinator.isLockedMode || coordinator.isHoldingToDraw else {
            return false
        }

        if keyCode == Int64(kVK_Tab) {
            if !coordinator.isRadialWheelOpen {
                coordinator.openRadialWheel(atGlobalAppKitPoint: NSEvent.mouseLocation, tabHeld: true)
            }
            return true
        }

        if keyCode == Int64(kVK_Space), coordinator.isLockedMode, !hasCmd, !hasCtrlOrOpt {
            coordinator.setSpacePanHeld(true)
            return true
        }

        if hasCmd && !hasCtrlOrOpt {
            switch Int(keyCode) {
            case kVK_ANSI_Z:
                if hasShift { coordinator.redo() } else { coordinator.undo() }
                return true
            case kVK_ANSI_Equal:
                coordinator.resetCamera()
                return true
            case kVK_ANSI_A:
                coordinator.selectAll()
                return true
            case kVK_ANSI_C:
                coordinator.copySelection()
                return true
            case kVK_ANSI_V:
                coordinator.pasteSelection()
                return true
            case kVK_ANSI_D:
                coordinator.duplicateSelection()
                return true
            case kVK_ANSI_O:
                coordinator.importDoSBoardFile()
                return true
            case kVK_ANSI_S:
                coordinator.exportDoSBoardFile()
                return true
            default:
                return false
            }
        }

        guard coordinator.isLockedMode, !hasCmd, !hasCtrlOrOpt else {
            return false
        }

        switch Int(keyCode) {
        case kVK_ANSI_V: coordinator.selectTool(.select); return true
        case kVK_ANSI_P: coordinator.selectTool(.pen); return true
        case kVK_ANSI_R: coordinator.selectTool(.rectangle); return true
        case kVK_ANSI_D: coordinator.selectTool(.diamond); return true
        case kVK_ANSI_O: coordinator.selectTool(.ellipse); return true
        case kVK_ANSI_L: coordinator.selectTool(.line); return true
        case kVK_ANSI_A: coordinator.selectTool(.arrow); return true
        case kVK_ANSI_T: coordinator.selectTool(.text); return true
        case kVK_ANSI_N: coordinator.selectTool(.stickyNote); return true
        case kVK_ANSI_F: coordinator.selectTool(.frame); return true
        case kVK_ANSI_E: coordinator.selectTool(.eraser); return true
        case kVK_Delete, kVK_ForwardDelete:
            coordinator.deleteSelectedElements()
            return true
        default:
            return false
        }
    }

    private func handleKeyUp(keyCode: Int64) -> Bool {
        if keyCode == Int64(kVK_Tab), coordinator.isRadialWheelOpen, coordinator.isRadialWheelTabHeld {
            coordinator.dismissRadialWheel(applyHovered: true)
            return true
        }
        if keyCode == Int64(kVK_Space), coordinator.isSpacePanHeld {
            coordinator.setSpacePanHeld(false)
            return true
        }
        return false
    }
}
