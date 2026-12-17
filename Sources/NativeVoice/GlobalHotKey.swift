import AppKit
import Carbon.HIToolbox

// Register only the selected combination, not a global keyboard monitor.
enum ShortcutChoice: String, CaseIterable, Identifiable {
    case controlShiftSpace = "⌃⇧Space"
    case optionShiftSpace = "⌥⇧Space"
    case controlOptionSpace = "⌃⌥Space"
    case controlShiftReturn = "⌃⇧Return"
    var id: String { rawValue }
    var keyCode: UInt32 { UInt32(self == .controlShiftReturn ? kVK_Return : kVK_Space) }
    var modifiers: UInt32 {
        switch self {
        case .controlShiftSpace, .controlShiftReturn: return UInt32(controlKey | shiftKey)
        case .optionShiftSpace: return UInt32(optionKey | shiftKey)
        case .controlOptionSpace: return UInt32(controlKey | optionKey)
        }
    }
}

final class GlobalHotKey {
    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var action: (() -> Void)?
    private static let signature: OSType = 0x4E565643 // NVVC

    func register(_ choice: ShortcutChoice, action: @escaping () -> Void) -> OSStatus {
        unregister()
        self.action = action
        // Fire on release to avoid keyboard auto-repeat toggling recording.
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        let callback: EventHandlerUPP = { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard result == noErr, identifier.signature == GlobalHotKey.signature, identifier.id == 1 else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            owner.action?()
            return noErr
        }
        let target = GetApplicationEventTarget()
        let installed = InstallEventHandler(target, callback, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        guard installed == noErr else { unregister(); return installed }
        let result = RegisterEventHotKey(choice.keyCode, choice.modifiers, EventHotKeyID(signature: Self.signature, id: 1), target, 0, &hotKey)
        if result != noErr { unregister() }
        return result
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        hotKey = nil; eventHandler = nil; action = nil
    }
    deinit { unregister() }
}
