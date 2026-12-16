import Foundation
import AlarmKit

/// 旧版のWanLockが予約したアラームを取り消す。新しい予約や許可要求は行わない。
@MainActor enum TimerAlarms {
    static func cancelLegacyAlarms() {
        UserDefaults(suiteName: "group.com.wanlock.app")?.removeObject(forKey: "timerAlarmBackedIdentifiers")
        if #available(iOS 26.0, *) {
            for alarm in (try? AlarmManager.shared.alarms) ?? [] { try? AlarmManager.shared.cancel(id: alarm.id) }
        }
    }
}
