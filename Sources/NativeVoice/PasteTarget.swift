import AppKit
import ApplicationServices
import CoreGraphics
import Carbon.HIToolbox

// Capture the original app and focused accessibility element. Never read field contents.
@MainActor
struct PasteTarget {
    struct Capture {
        let target: PasteTarget?
        let problem: String?
    }

    let pid: pid_t
    let appName: String
    let element: AXUIElement

    static func capture() -> Capture {
        guard AXIsProcessTrusted() else {
            return Capture(target: nil, problem: "開始錄音時，程式未取得輔助使用權限")
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return Capture(target: nil, problem: "開始錄音時，未找到其他前景 App")
        }
        guard let element = focusedElement(pid: app.processIdentifier) else {
            return Capture(target: nil, problem: "開始錄音時，無法取得輸入焦點；請先點選輸入框")
        }
        return Capture(target: PasteTarget(pid: app.processIdentifier, appName: app.localizedName ?? "原 App", element: element), problem: nil)
    }

    private static func focusedElement(pid: pid_t) -> AXUIElement? {
        var value: CFTypeRef?
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func stringAttribute(_ element: AXUIElement, _ name: CFString) -> FieldAttribute<String> {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, name, &value)
        if result == .noValue || result == .attributeUnsupported { return .absent }
        guard result == .success, let text = value as? String else { return .unavailable }
        return .value(text)
    }

    private static func protectedAttribute(_ element: AXUIElement) -> FieldAttribute<Bool> {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, "AXProtectedContent" as CFString, &value)
        if result == .noValue || result == .attributeUnsupported { return .absent }
        guard result == .success, let flag = value as? Bool else { return .unavailable }
        return .value(flag)
    }

    static func requestAccess() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    // On any focus mismatch, leave the text on the clipboard rather than stealing focus.
    func pasteIfUnchanged(clipboardVersion: Int) -> String? {
        guard AXIsProcessTrusted() else { return "目前未取得輔助使用權限" }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return "處理期間前景 App 已變更" }
        guard let current = Self.focusedElement(pid: pid) else { return "處理完成後無法取得輸入焦點" }
        guard CFEqual(element, current) else { return "輸入焦點已改變" }
        if let problem = FieldSafety.refusal(role: Self.stringAttribute(current, kAXRoleAttribute as CFString),
                                             subrole: Self.stringAttribute(current, kAXSubroleAttribute as CFString),
                                             protected: Self.protectedAttribute(current),
                                             secureInput: IsSecureEventInputEnabled()) { return problem }
        guard NSPasteboard.general.changeCount == clipboardVersion else { return "剪貼簿在處理期間已變更" }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return "無法建立貼上按鍵事件" }
        down.flags = .maskCommand; up.flags = .maskCommand
        // Post only to the captured app, not to whichever app becomes active next.
        down.postToPid(pid); up.postToPid(pid)
        return nil // Events dispatched; delivery/acceptance by target app is not observable.
    }
}
