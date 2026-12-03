import ManagedSettings
import UserNotifications

/// ブロック画面のボタン。「ちょっとだけ使う」を押したら、WanLock の解除画面へ案内する
final class ShieldActionExtension: ShieldActionDelegate {
    private func respond(_ action: ShieldAction, token: ApplicationToken?, _ completion: @escaping (ShieldActionResponse) -> Void) {
        switch action {
        case .secondaryButtonPressed:
            _ = try? StudyDisk.update { $0.pendingUnblock = PendingUnblock(token: token, date: Date()) }
            let content = UNMutableNotificationContent()
            content.title = "WanLock を開いて解除"
            content.body = "ここをタップすると、解除の画面が開きます。"
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "unblock-request", content: content, trigger: nil)) { _ in
                completion(.close)
            }
        default:
            completion(.close)
        }
    }
    override func handle(action: ShieldAction, for application: ApplicationToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(action, token: application, completionHandler)
    }
    override func handle(action: ShieldAction, for webDomain: WebDomainToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(action, token: nil, completionHandler)
    }
    override func handle(action: ShieldAction, for category: ActivityCategoryToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(action, token: nil, completionHandler)
    }
}
