import SwiftUI
import UserNotifications

enum TimerNotice: String, Identifiable {
    case rest, focus, finished
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rest: return "休憩の時間です"
        case .focus: return "次の集中が始まりました"
        case .finished: return "おつかれさまでした！"
        }
    }
    var message: String {
        switch self {
        case .rest: return "よくがんばりました。\n体を伸ばして、ひと休みしよう。"
        case .focus: return "休憩はおしまい。\nまたいっしょに集中しよう。"
        case .finished: return "集中と休憩が終わりました。\n勉強時間を記録しました。"
        }
    }
}

/// 音が聞こえなくても見落とさない、確認するまで残るお知らせ。
struct TimerNoticeView: View {
    @EnvironmentObject var model: StudyModel
    var notice: TimerNotice
    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Image(systemName: notice == .rest ? "cup.and.saucer.fill" : "checkmark.circle.fill")
                    .font(.system(size: 56)).foregroundStyle(model.timerTint)
                DogFace(tint: model.timerTint, animated: true, expression: notice == .rest ? .joy : .sparkle)
                    .frame(width: 150, height: 150)
                Text(notice.title).font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text(notice.message).font(.title3).multilineTextAlignment(.center).foregroundStyle(Color.wanMuted)
                if notice == .rest, let session = model.state.session {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(spacing: 8) {
                            Text("休憩の残り時間").font(.headline)
                            Text(clockText(max(0, session.restEnd.timeIntervalSince(context.date)), hours: false))
                                .font(.system(size: 48, weight: .bold, design: .rounded)).monospacedDigit()
                        }
                    }
                }
                Button { model.acknowledgeTimerNotice() } label: {
                    Text(notice == .rest ? "休憩する" : "確認しました").font(.title3.bold()).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 64).background(model.timerTint, in: Capsule())
                }
                Text("確認しても、タイマーはそのまま進みます。").font(.footnote).foregroundStyle(Color.wanMuted)
            }.padding(28).padding(.vertical, 32).frame(maxWidth: .infinity)
        }
        .foregroundStyle(Color.wanText).background(Color.focusBackground.ignoresSafeArea())
        .interactiveDismissDisabled()
        .accessibilityIdentifier("timer-phase-notice")
    }
}

struct TimerNotificationSettings: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.scenePhase) private var scene
    @State private var notificationsAllowed = true
    @State private var alarmStatus = ""
    var body: some View {
        Section {
            Toggle("切り替わりの音", isOn: Binding(get: { model.state.sound != false }, set: { value in model.save { $0.sound = value } }))
            Toggle("切り替わりのバイブ", isOn: Binding(get: { model.state.vibration != false }, set: { value in model.save { $0.vibration = value } }))
            if TimerAlarms.shared.supported {
                Toggle("ロック中・消音中もアラームで鳴らす", isOn: Binding(get: { model.state.alarmSound != false }, set: { value in model.save { $0.alarmSound = value } }))
                    .disabled(model.state.sound == false)
            }
            Button("音・バイブを試す") { model.timerAlert() }
            if !notificationsAllowed { Text("通知がオフです。アプリを閉じている間のお知らせを受け取るには、通知を許可してください。").font(.footnote) }
            Button("iPhoneの通知設定を開く") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
            }
        } header: { Text("休憩のお知らせ") } footer: {
            Text("集中と休憩の終わりをお知らせします。iOS 26以降では、アラームを許可するとロック中・消音中にも音が鳴ります。\n" + alarmStatus)
        }
        .task { await checkNotifications() }
        .onChange(of: scene) { _, phase in if phase == .active { Task { await checkNotifications() } } }
    }
    private func checkNotifications() async {
        alarmStatus = TimerAlarms.shared.statusText
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsAllowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }
}
