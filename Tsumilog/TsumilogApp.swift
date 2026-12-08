import SwiftUI
import UserNotifications

/// ホーム画面でアイコンを長押ししたときのメニュー
final class QuickActions: ObservableObject {
    static let shared = QuickActions()
    @Published var pending: String?
}
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    /// アプリを開いているときも、タイマーの通知を上に出す(音とバイブはアプリが自分で鳴らす)
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { QuickActions.shared.pending = item.type }
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        QuickActions.shared.pending = shortcutItem.type
        completionHandler(true)
    }
}

@main struct TsumilogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = StudyModel()
    @Environment(\.scenePhase) private var scene
    init() {
        let green = UIColor(Color.wanText)
        UISegmentedControl.appearance().setTitleTextAttributes([.foregroundColor: green], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.foregroundColor: green], for: .selected)
    }
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
                .tint(Color.themeAccent).foregroundStyle(Color.wanText)
                .onChange(of: scene) { _, phase in
                    if phase == .active { model.refresh(); model.greetDog(); Task { await CloudBackup.shared.restoreIfNeeded(into: model) } }
                    // 閉じるときは、すぐ iCloud にとっておく
                    if phase == .background { CloudBackup.shared.save(force: true) }
                }
                .task { await CloudBackup.shared.restoreIfNeeded(into: model) }
                .alert("確認してください", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                    Button("閉じる", role: .cancel) { model.error = nil }
                } message: { Text(model.error ?? "") }
        }
    }
}
