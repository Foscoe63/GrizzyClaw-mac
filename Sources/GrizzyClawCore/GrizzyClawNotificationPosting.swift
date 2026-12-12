import Foundation

/// Posts `NotificationCenter` events on the main queue so `@MainActor` UI observers never trap.
enum GrizzyClawNotificationPosting {
    static func postOnMain(_ name: Notification.Name, userInfo: [String: String]? = nil) {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: name, object: nil, userInfo: userInfo)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: name, object: nil, userInfo: userInfo)
            }
        }
    }
}
