import Foundation
import UserNotifications

/// Per-kind presentation, mirroring Android levels:
/// approval = loud, manual/decision = sound, info/test = silent (no sound).
enum Notify {
    static func post(kind: String, message: String, id: String) {
        let level = UserDefaults.standard.string(forKey: "level_\(kind)") ?? defaultLevel(kind)
        if level == "off" { return }
        let content = UNMutableNotificationContent()
        content.title = title(kind)
        content.body = message
        content.threadIdentifier = kind
        switch level {
        case "loud":
            content.sound = .default
            if #available(iOS 15.0, *) { content.interruptionLevel = .timeSensitive }
        case "sound":
            content.sound = .default
        default: // silent: vào khay thông báo, không tiếng, không popup ồn
            content.sound = nil
            if #available(iOS 15.0, *) { content.interruptionLevel = .passive }
        }
        let req = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    static func defaultLevel(_ kind: String) -> String {
        switch kind {
        case "approval": return "loud"
        case "manual", "decision": return "sound"
        default: return "silent"
        }
    }

    static func title(_ kind: String) -> String {
        switch kind {
        case "approval": return "[CẦN ANH DUYỆT] Muse"
        case "manual": return "[CẦN ANH LÀM] Muse"
        case "decision": return "[CẦN ANH CHỌN] Muse"
        case "test": return "[TEST] Muse"
        default: return "[INFO] Muse"
        }
    }
}
