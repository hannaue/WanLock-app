import DeviceActivity
import Foundation
import ManagedSettings
import UserNotifications
import os
final class Monitor: DeviceActivityMonitor {
    private func reconcile(_ activity: DeviceActivityName, focusEnded: Bool = false, ended: Bool = false) {
        do {
            var next: StudySession?
            var restMinutes = 5
            var sound = true
            var vibration = true
            try StudyDisk.update(refreshWidgets: !activity.rawValue.hasPrefix("block.")) {
                if activity.rawValue.hasPrefix("unblock.") {
                    // 一時的な解除の時間が来たら、ブロックを戻す(見張りが始まったときは何もしない)
                    guard focusEnded || ended else { return }
                    let soon = Date().addingTimeInterval(60)
                    $0.tempUnblocks = $0.tempUnblocks?.filter { $0.until > soon }
                    return
                }
                if activity.rawValue.hasPrefix("block.") { $0.settle(at: Date()); return }
                guard let session = $0.session, session.id.uuidString == activity.rawValue else { return }
                // OSのお知らせが早く来ても、本当に集中の終わりの近くでなければ「終わった」にしない(時間がずれないように)
                if focusEnded, session.pausedAt == nil, Date() >= session.focusEnd.addingTimeInterval(-90) { $0.session?.focusFinished = true }
                if ended {
                    // アプリが見張りを止めたとき(途中でやめた・一時停止)にも、ここに来る。
                    // 本当の終わりの近くでなければ何もしない(途中でやめたのに、最後までの時間が記録されないように)
                    guard session.pausedAt == nil, Date() >= session.restEnd.addingTimeInterval(-90) else { return }
                    // 自動くり返しがオンなら、次の集中を始める
                    if let started = StudyDisk.continueCycle(&$0, at: max(Date(), session.restEnd)) {
                        next = started
                        restMinutes = $0.restLength(cycle: started.cycle ?? 1)
                        sound = $0.sound != false
                        vibration = $0.vibration != false
                        return
                    }
                }
                let now = ended ? max(Date(), session.restEnd) : Date()
                $0.settle(at: now)
            }
            if let next {
                try? StudyDisk.monitor(next, restMinutes: restMinutes)
                // 2周目以降も、次の休憩の始まり・終わりを知らせる。
                let notifications = UNUserNotificationCenter.current()
                notifications.removePendingNotificationRequests(withIdentifiers: TimerNotifications.identifiers)
                for request in TimerNotifications.requests(for: next, sound: sound, vibration: vibration, autoRun: true) {
                    notifications.add(request)
                }
                let content = UNMutableNotificationContent()
                content.title = "次の集中を始めました"
                content.body = "休憩が終わりました。もう一度がんばろう。"
                if sound || vibration { content.sound = .default }
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "auto-" + next.id.uuidString, content: content, trigger: nil))
            }
        } catch {
            // 一時的なファイルエラーで、すでに適用した制限まで解除しない。
            Logger(subsystem: "com.wanlock.app", category: "Monitor").error("ブロックの更新に失敗: \(error.localizedDescription, privacy: .public)")
        }
    }
    override func intervalDidStart(for activity: DeviceActivityName) { reconcile(activity) }
    /// 使いすぎブロック: 1日に使える時間をこえたら、その日はブロック
    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        guard activity.rawValue.hasPrefix("limit.") else { return }
        let id = activity.rawValue.split(separator: ".").dropFirst().first.map(String.init) ?? ""
        if event.rawValue == "warn" {
            let name = (try? StudyDisk.update())?.limits?.first { $0.id.uuidString == id }?.name ?? "使いすぎブロック"
            let content = UNMutableNotificationContent()
            content.title = "あと5分でブロックされます"
            content.body = "「\(name)」のアプリは、あと5分で今日の上限です。"
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "warn-" + id, content: content, trigger: nil))
            return
        }
        _ = try? StudyDisk.update {
            var hits = $0.limitHits ?? [:]
            hits[id] = StudyState.dayKey(Date())
            $0.limitHits = hits
        }
    }
    override func intervalWillEndWarning(for activity: DeviceActivityName) { reconcile(activity, focusEnded: true) }
    override func intervalDidEnd(for activity: DeviceActivityName) { reconcile(activity, ended: true) }
}
