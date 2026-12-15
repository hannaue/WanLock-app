import ManagedSettings

/// ブロック画面から、一時解除の画面や通知を開かない。
final class ShieldActionExtension: ShieldActionDelegate {
    private func respond(_ action: ShieldAction, token: ApplicationToken?, _ completion: @escaping (ShieldActionResponse) -> Void) {
        completion(.close)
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
