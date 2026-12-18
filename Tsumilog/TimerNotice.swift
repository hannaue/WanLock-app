import SwiftUI
import UserNotifications

struct TimerNotificationSettings: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.scenePhase) private var scene
    @State private var notificationsAllowed = true
    var body: some View {
        Section {
            Toggle("通知音", isOn: Binding(get: { model.state.sound != false }, set: { value in model.save { $0.sound = value } }))
            Button("通知を試す") { Task { await model.testTimerNotification() } }
            if !notificationsAllowed { Text("通知がオフです。アプリを閉じている間のお知らせを受け取るには、通知を許可してください。").font(.footnote) }
            Button("iPhoneの通知設定を開く") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
            }
        } header: { Text("休憩のお知らせ") } footer: {
            Text("集中と休憩の終わりを、通常の通知でお知らせします。アプリを開いている間は、その画面のままです。通知音・振動はiPhoneの通知設定と消音モードの設定に従います。")
        }
        .task { await checkNotifications() }
        .onChange(of: scene) { _, phase in if phase == .active { Task { await checkNotifications() } } }
    }
    private func checkNotifications() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsAllowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }
}
