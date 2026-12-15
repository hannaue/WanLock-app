import Foundation
import UserNotifications

/// アプリとモニター拡張で、休憩の始まり・終わりの通知を同じように作る。
enum TimerNotifications {
    static let identifiers = ["focus-end", "rest-end"]
    static func requests(for session: StudySession, sound: Bool, vibration: Bool, autoRun: Bool, now: Date = Date()) -> [UNNotificationRequest] {
        session.notificationBoundaries(at: now).map { boundary in
            let rest = boundary.id == "focus-end"
            let content = UNMutableNotificationContent()
            content.title = rest ? "休憩の時間です" : "休憩が終わりました"
            content.body = rest ? "集中おつかれさま。少し体を伸ばして、ひと休みしよう。" : autoRun ? "次の集中が始まります。" : "次の勉強を始められます。"
            content.threadIdentifier = "wanlock-timer"
            // サイレント中の通知の触覚には、通知のサウンド指定が必要。
            // 実際の音・触覚は、iPhone 側の設定に従う。
            if sound || vibration { content.sound = .default }
            return UNNotificationRequest(identifier: boundary.id, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: boundary.date.timeIntervalSince(now), repeats: false))
        }
    }
}
