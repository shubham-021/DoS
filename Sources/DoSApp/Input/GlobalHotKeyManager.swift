import Carbon
import Foundation

@MainActor
final class GlobalHotKeyManager {
    enum Action: UInt32, CaseIterable {
        case toggleDrawWindow = 1
        case toggleLockDraw = 2
        case toggleWhiteboard = 3
        case togglePresentationLock = 4
        case togglePrivateMode = 5
        case escapeHide = 6

        var defaultKeyCode: UInt32 {
            switch self {
            case .toggleDrawWindow: return UInt32(kVK_ANSI_D)
            case .toggleLockDraw: return UInt32(kVK_ANSI_L)
            case .toggleWhiteboard: return UInt32(kVK_ANSI_W)
            case .togglePresentationLock: return UInt32(kVK_ANSI_P)
            case .togglePrivateMode: return UInt32(kVK_ANSI_H)
            case .escapeHide: return UInt32(kVK_Escape)
            }
        }

        var defaultModifiers: UInt32 {
            switch self {
            case .escapeHide: return 0
            default: return UInt32(controlKey | optionKey)
            }
        }
    }

    nonisolated(unsafe) private var eventHandlerRef: EventHandlerRef?
    nonisolated(unsafe) private var hotKeyRefs: [Action: EventHotKeyRef] = [:]
    var onAction: ((Action) -> Void)?

    private static let signature: OSType = 0x444F_5331 // 'DOS1'

    func registerAll(
        toggleBinding: HotKeyBinding,
        lockDrawBinding: HotKeyBinding,
        enableEscapeHotKey: Bool = false
    ) {
        unregisterAll()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData in
                guard let userData, let eventRef else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr, hotKeyID.signature == GlobalHotKeyManager.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated {
                    if let action = Action(rawValue: hotKeyID.id) {
                        manager.onAction?(action)
                    }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
        guard status == noErr else { return }

        for action in Action.allCases where action != .escapeHide {
            let keyCode: UInt32
            let mods: UInt32
            switch action {
            case .toggleDrawWindow:
                keyCode = toggleBinding.keyCode
                mods = toggleBinding.carbonModifiers
            case .toggleLockDraw:
                keyCode = lockDrawBinding.keyCode
                mods = lockDrawBinding.carbonModifiers
            default:
                keyCode = action.defaultKeyCode
                mods = action.defaultModifiers
            }
            registerSingle(action: action, keyCode: keyCode, modifiers: mods)
        }

        if enableEscapeHotKey {
            registerSingle(action: .escapeHide, keyCode: UInt32(kVK_Escape), modifiers: 0)
        }
    }

    func updateToggleBinding(_ binding: HotKeyBinding) {
        unregisterSingle(action: .toggleDrawWindow)
        registerSingle(action: .toggleDrawWindow, keyCode: binding.keyCode, modifiers: binding.carbonModifiers)
    }

    func updateLockDrawBinding(_ binding: HotKeyBinding) {
        unregisterSingle(action: .toggleLockDraw)
        registerSingle(action: .toggleLockDraw, keyCode: binding.keyCode, modifiers: binding.carbonModifiers)
    }

    func setEscapeHotKeyEnabled(_ enabled: Bool) {
        let isRegistered = hotKeyRefs[.escapeHide] != nil
        if enabled && !isRegistered {
            registerSingle(action: .escapeHide, keyCode: UInt32(kVK_Escape), modifiers: 0)
        } else if !enabled && isRegistered {
            unregisterSingle(action: .escapeHide)
        }
    }

    private func registerSingle(action: Action, keyCode: UInt32, modifiers: UInt32) {
        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        let regStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if regStatus == noErr, let hotKeyRef {
            hotKeyRefs[action] = hotKeyRef
        }
    }

    private func unregisterSingle(action: Action) {
        if let ref = hotKeyRefs.removeValue(forKey: action) {
            UnregisterEventHotKey(ref)
        }
    }

    func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    deinit {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }
}
