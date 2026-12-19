import AppKit
import Carbon.HIToolbox
import CoreGraphics

// Combination shortcuts use Carbon; the right Option mode uses a listen-only event tap.
enum ShortcutChoice: String, CaseIterable, Identifiable {
    case rightOption = "右 Option"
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
        case .rightOption: return 0
        case .controlOptionSpace: return UInt32(controlKey | optionKey)
        }
    }
}

final class GlobalHotKey {
    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var action: (() -> Void)?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var candidate = false
    private var pressedAt: UInt64 = 0
    private static let signature: OSType = 0x4E565643 // NVVC

    func register(_ choice: ShortcutChoice, action: @escaping () -> Void) -> OSStatus {
        unregister()
        self.action = action
        if choice == .rightOption { return registerRightOption() }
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

    private func registerRightOption() -> OSStatus {
        guard CGPreflightListenEventAccess() else { return -1 }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            owner.handleEvent(type, event: event)
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return -1 }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else { CFMachPortInvalidate(tap); return -1 }
        eventTap = tap; runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return 0
    }

    private func handleEvent(_ type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            candidate = false
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return
        }
        guard type == .flagsChanged else { candidate = false; return }
        guard event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_RightOption) else { candidate = false; return }
        let flags = event.flags
        if flags.contains(.maskAlternate) {
            let excluded: CGEventFlags = [.maskShift, .maskControl, .maskCommand, .maskSecondaryFn]
            candidate = flags.intersection(excluded).isEmpty && !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Option))
            pressedAt = event.timestamp
        } else {
            let elapsed = event.timestamp >= pressedAt ? event.timestamp - pressedAt : UInt64.max
            let shouldFire = candidate && elapsed <= 700_000_000
            candidate = false
            if shouldFire { DispatchQueue.main.async { [weak self] in self?.action?() } }
        }
    }

    func unregister() {
        candidate = false
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let eventTap { CFMachPortInvalidate(eventTap) }
        eventTap = nil; runLoopSource = nil
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        hotKey = nil; eventHandler = nil; action = nil
    }
    deinit { unregister() }
}
