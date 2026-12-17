import AppKit
import ApplicationServices
import CoreGraphics
import Carbon.HIToolbox

// Capture the original app and focused accessibility element. Never read field contents.
@MainActor
struct PasteTarget {
    let pid: pid_t
    let appName: String
    let element: AXUIElement?

    static func capture() -> PasteTarget? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return PasteTarget(pid: app.processIdentifier, appName: app.localizedName ?? "原 App", element: AXIsProcessTrusted() ? focusedElement(pid: app.processIdentifier) : nil)
    }

    private static func focusedElement(pid: pid_t) -> AXUIElement? {
        var value: CFTypeRef?
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func isSecure(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &value)
        return (value as? String) == "AXSecureTextField"
    }

    static func requestAccess() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    // On any focus mismatch, leave the text on the clipboard rather than stealing focus.
    func pasteIfUnchanged(clipboardVersion: Int) -> Bool {
        guard AXIsProcessTrusted(), let element,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let current = Self.focusedElement(pid: pid), CFEqual(element, current),
              !Self.isSecure(current), NSPasteboard.general.changeCount == clipboardVersion,
              let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return false }
        down.flags = .maskCommand; up.flags = .maskCommand
        // Post only to the captured app, not to whichever app becomes active next.
        down.postToPid(pid); up.postToPid(pid)
        return true // Events dispatched; delivery/acceptance by target app is not observable.
    }
}
