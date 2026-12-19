import Foundation

// Only accessibility metadata is checked; field contents are never read.
enum FieldAttribute<T> {
    case value(T)
    case absent
    case unavailable
}

enum FieldSafety {
    static func refusal(role: FieldAttribute<String>, subrole: FieldAttribute<String>, protected: FieldAttribute<Bool>, secureInput: Bool) -> String? {
        if secureInput { return "系統目前啟用安全輸入" }
        guard case .value(let roleName) = role else { return "無法確認輸入框類型" }
        if roleName == "AXSecureTextField" { return "安全輸入欄位不支援自動貼上" }
        guard roleName == "AXTextArea" || roleName == "AXTextField" else { return "焦點不是支援的文字輸入框" }
        switch subrole {
        case .value(let name):
            if name == "AXSecureTextField" { return "安全輸入欄位不支援自動貼上" }
        case .unavailable: return "無法讀取輸入框的安全資訊"
        case .absent: break
        }
        switch protected {
        case .value(true): return "受保護的輸入欄位不支援自動貼上"
        case .unavailable: return "無法讀取輸入框的保護狀態"
        case .value(false), .absent: break
        }
        return nil
    }
}
