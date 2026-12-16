import SwiftUI
import UserNotifications
import CloudKit

/// ホーム画面でアイコンを長押ししたときのメニュー
final class QuickActions: ObservableObject {
    static let shared = QuickActions()
    @Published var pending: String?
}
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in TimerAlarms.cancelLegacyAlarms() }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["unblock-request"])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["unblock-request"])
        return true
    }
    /// アプリを開いている間のタイマー通知は画面を切り替えず、表示中の内容だけ更新する。
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let identifier = notification.request.identifier
        if TimerNotifications.isTimer(identifier) {
            Task { @MainActor in NotificationCenter.default.post(name: .wanlockTimerNotification, object: identifier) }
            completionHandler([])
        } else { completionHandler([.banner, .list, .sound]) }
    }
    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Task { @MainActor in await MemoSharing.shared.accept(cloudKitShareMetadata) }
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { QuickActions.shared.pending = item.type }
        if let metadata = options.cloudKitShareMetadata { Task { @MainActor in await MemoSharing.shared.accept(metadata) } }
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Task { @MainActor in await MemoSharing.shared.accept(cloudKitShareMetadata) }
    }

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
                .environment(\.locale, Locale(identifier: "ja_JP"))
                .tint(Color.themeAccent).foregroundStyle(Color.wanText)
                .onChange(of: scene) { _, phase in
                    if phase == .active { model.refresh(); model.restoreBlockingSchedules(); model.greetDog(); OpenCounter.record("wanlock"); Task { await model.restoreAuthorizationIfNeeded(); await model.restoreTimerNotifications(); await CloudBackup.shared.restoreIfNeeded(into: model) } }
                    // 閉じるときは、すぐ iCloud にとっておく
                    if phase == .background { CloudBackup.shared.save(force: true) }
                }
                .task { await model.restoreAuthorizationIfNeeded(); await model.restoreTimerNotifications(); await CloudBackup.shared.restoreIfNeeded(into: model) }
                .alert("確認してください", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                    Button("閉じる", role: .cancel) { model.error = nil }
                } message: { Text(model.error ?? "") }
        }
    }
}

/// アプリを開いた回数を、自分のまとめページ(site-counter)に数える。
/// 送るのはアプリの名前と「この iPhone で今日はじめて開いたか」だけ。名前や ID は送らない。
enum OpenCounter {
    static func record(_ app: String) {
        #if !DEBUG
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        let c = calendar.dateComponents([.year, .month, .day], from: Date())
        let today = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        let key = "openCounterDay"
        let first = UserDefaults.standard.string(forKey: key) != today
        if first { UserDefaults.standard.set(today, forKey: key) }
        guard let url = URL(string: "https://site-counter.site-counter.workers.dev/app") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["a": app, "n": first ? 1 : 0])
        URLSession.shared.dataTask(with: request).resume()
        #endif
    }
}
