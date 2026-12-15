import Foundation
import UserNotifications
import CryptoKit

extension Notification.Name {
    static let wanlockTimerNotification = Notification.Name("wanlock.timer.delivered")
}

enum TimerNotifications {
    static let identifiers = ["focus-end", "rest-end"] // 旧版の通知の取り消し用
    static let prefix = "wanlock.timer."
    static let alarmKey = "timerAlarmBackedIdentifiers"
    static var alarmBackedIdentifiers: Set<String> {
        get { Set(UserDefaults(suiteName: "group.com.wanlock.app")?.stringArray(forKey: alarmKey) ?? []) }
        set { UserDefaults(suiteName: "group.com.wanlock.app")?.set(Array(newValue), forKey: alarmKey) }
    }
    static func isTimer(_ identifier: String) -> Bool { identifier.hasPrefix(prefix) || identifiers.contains(identifier) }
    static func alarmID(_ identifier: String) -> UUID {
        let b = Array(SHA256.hash(data: Data(identifier.utf8)).prefix(16))
        return UUID(uuid: (b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15]))
    }
    /// 拡張のコールバックが遅れても鳴るよう、将来の周回も OS に予約する。
    static func plan(for session: StudySession, state: StudyState, now: Date = Date(), limit: Int = 40) -> [TimerNotificationBoundary] {
        guard session.pausedAt == nil, session.countUp != true, limit > 0 else { return [] }
        var current = session
        var result: [TimerNotificationBoundary] = []
        for _ in 0..<20 {
            result += current.notificationBoundaries(at: now)
            if result.count >= limit || state.autoRun != true { break }
            let cycle = (current.cycle ?? 1) + 1
            let start = current.restEnd
            let focusEnd = start.addingTimeInterval(Double(max(1, state.focusMinutes) * 60))
            current = StudySession(start: start, focusEnd: focusEnd,
                restEnd: focusEnd.addingTimeInterval(Double(max(0, state.restLength(cycle: cycle)) * 60)),
                subject: current.subject, cycle: cycle, notificationSeriesID: session.notificationSeries)
        }
        return Array(result.prefix(limit))
    }
    static func requests(for session: StudySession, sound: Bool, vibration: Bool, autoRun: Bool,
                         now: Date = Date(), state: StudyState? = nil) -> [UNNotificationRequest] {
        let boundaries = state.map { plan(for: session, state: $0, now: now) } ?? session.notificationBoundaries(at: now)
        let alarms = alarmBackedIdentifiers
        return boundaries.map { boundary in
            let rest = boundary.id == "focus-end"
            let content = UNMutableNotificationContent()
            content.title = rest ? "休憩の時間です" : "休憩が終わりました"
            content.body = rest ? "集中おつかれさま。少し体を伸ばして、ひと休みしよう。" : autoRun ? "次の集中が始まります。" : "次の勉強を始められます。"
            content.threadIdentifier = "wanlock-timer"
            content.userInfo = ["wanlockDeadline": boundary.date.timeIntervalSince1970]
            if (sound || vibration) && !alarms.contains(boundary.requestIdentifier) { content.sound = .default }
            return UNNotificationRequest(identifier: boundary.requestIdentifier, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(0.1, boundary.date.timeIntervalSince(now)), repeats: false))
        }
    }
}
