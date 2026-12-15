import SwiftUI
import AlarmKit

@available(iOS 26.0, *)
private struct StudyAlarmMetadata: AlarmMetadata {}

@MainActor final class TimerAlarms {
    static let shared = TimerAlarms()
    private var revision = 0
    private var wanted: Set<UUID> = []
    var supported: Bool { if #available(iOS 26.0, *) { return true }; return false }
    var statusText: String {
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .authorized: return "アラームは許可済みです。ロック中・消音モード中も音で知らせます。"
            case .denied: return "アラームが許可されていません。iPhoneの設定でWanLockのアラームを許可してください。"
            default: return "集中を始めるときに、アラームの許可を確認します。"
            }
        }
        return "iOS 26未満では通知音を使います。ロック中の通知音はiPhoneの消音・集中モードの設定に従います。"
    }
    func handles(_ identifier: String) -> Bool { TimerNotifications.alarmBackedIdentifiers.contains(identifier) }
    func acknowledge() {
        if #available(iOS 26.0, *) {
            for alarm in (try? AlarmManager.shared.alarms) ?? [] where alarm.state == .alerting { try? AlarmManager.shared.stop(id: alarm.id) }
        }
    }
    func cancel(preserveAlerting: Bool = false) {
        revision += 1
        wanted = []
        TimerNotifications.alarmBackedIdentifiers = []
        if #available(iOS 26.0, *) {
            for alarm in (try? AlarmManager.shared.alarms) ?? [] where !preserveAlerting || alarm.state != .alerting { try? AlarmManager.shared.cancel(id: alarm.id) }
        }
    }
    func schedule(_ boundaries: [TimerNotificationBoundary], enabled: Bool) async -> String? {
        guard enabled, !boundaries.isEmpty else { cancel(); return nil }
        guard #available(iOS 26.0, *) else { return nil }
        revision += 1
        let generation = revision
        wanted = Set(boundaries.map { TimerNotifications.alarmID($0.requestIdentifier) })
        let manager = AlarmManager.shared
        do {
            var authorization = manager.authorizationState
            if authorization == .notDetermined { authorization = try await manager.requestAuthorization() }
            guard generation == revision else { return nil }
            guard authorization == .authorized else {
                TimerNotifications.alarmBackedIdentifiers = []
                return "ロック中・消音中にも音を鳴らすには、iPhoneの設定でWanLockのアラームを許可してください。通常の終了通知は予約します。"
            }
            let existing = try manager.alarms
            let existingIDs = Set(existing.map(\.id))
            let seriesPrefix = TimerNotifications.prefix + (boundaries.first?.seriesID?.uuidString ?? "legacy") + "."
            var backed = Set(TimerNotifications.alarmBackedIdentifiers.filter { $0.hasPrefix(seriesPrefix) && existingIDs.contains(TimerNotifications.alarmID($0)) })
            let preserved = Set(backed.map { TimerNotifications.alarmID($0) })
            for alarm in existing where !wanted.contains(alarm.id) && !preserved.contains(alarm.id) && alarm.state != .alerting { try? manager.cancel(id: alarm.id) }
            TimerNotifications.alarmBackedIdentifiers = backed
            for boundary in boundaries where boundary.date > Date() {
                guard generation == revision else { return nil }
                let id = TimerNotifications.alarmID(boundary.requestIdentifier)
                if !existingIDs.contains(id) {
                    let title: LocalizedStringResource = boundary.id == "focus-end" ? "休憩の時間です" : "休憩が終わりました"
                    let alert = AlarmPresentation.Alert(title: title,
                        stopButton: AlarmButton(text: "確認", textColor: .white, systemImageName: "checkmark"))
                    let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert), metadata: StudyAlarmMetadata(), tintColor: Color.blue)
                    let configuration = AlarmManager.AlarmConfiguration<StudyAlarmMetadata>.alarm(schedule: .fixed(boundary.date), attributes: attributes, sound: .default)
                    _ = try await manager.schedule(id: id, configuration: configuration)
                    if generation != revision {
                        if !wanted.contains(id) { try? manager.cancel(id: id) }
                        return nil
                    }
                }
                backed.insert(boundary.requestIdentifier)
                TimerNotifications.alarmBackedIdentifiers = backed
            }
            return nil
        } catch {
            return "アラームを一部予約できませんでした。通常の終了通知でお知らせします。アラームの許可を確認してください。"
        }
    }
}
