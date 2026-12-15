import SwiftUI
import UserNotifications

/// はじめての画面: スクリーンタイムの許可(必須)→ 通知の許可 → ブロックの設定
struct OnboardingView: View {
    @EnvironmentObject var model: StudyModel
    @State private var step = 0
    @State private var asking = false
    @State private var denied = false
    @State private var addBlock = false
    var body: some View {
        ZStack {
            switch step {
            case 0: intro
            case 1: screenTime
            case 2: notifications
            case 3: preferences
            default: finished
            }
        }
        .animation(.easeInOut, value: step)
        .sheet(isPresented: $addBlock, onDismiss: { step = 3 }) { AddBlockFlow() }
        .onAppear { if model.state.onboarded == true && !model.authorized { step = 1 } }
    }

    // 1枚目: 問いかけ
    var intro: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.07, blue: 0.14), Color(red: 0.12, green: 0.16, blue: 0.3)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 30) {
                Spacer()
                DogFace(tint: model.timerTint, animated: true, expression: .tearSmall).frame(width: 170, height: 170)
                Text("スマホ、つい\nさわっちゃってない？").font(.largeTitle.bold()).multilineTextAlignment(.center).foregroundStyle(.white)
                Text("WanLock といっしょに、アプリをブロックして集中しよう").font(.headline).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75))
                Spacer()
                bigButton("はじめる") { step = 1 }
            }.padding(28)
        }
    }

    // 2枚目: スクリーンタイム(許可しないと先に進めない)
    var screenTime: some View {
        VStack(spacing: 24) {
            progress(0.45)
            (Text("アプリを") + Text("ブロック").foregroundStyle(model.timerTint) + Text("しよう ") + Text(Image(systemName: "lock")).foregroundStyle(model.timerTint)).font(.title.bold())
            HStack(spacing: 14) {
                Image(systemName: "checkmark.shield").font(.largeTitle).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 6) {
                    Text("まず、スクリーンタイムを許可してください").font(.headline)
                    Text("アプリをブロックするために、スクリーンタイムへの安全なアクセスが必要です。").font(.subheadline).foregroundStyle(Color.wanMuted)
                }
            }.padding(18).background(Color.themeCard, in: RoundedRectangle(cornerRadius: 22)).overlay(RoundedRectangle(cornerRadius: 22).stroke(Color(UIColor.systemGray5), lineWidth: 2))
            Spacer()
            LockedApps(tint: model.timerTint)
            Spacer()
            if denied {
                Text("スクリーンタイムを許可しないと、WanLock は使えません。もう一度ボタンを押して「続ける」を選んでください。").font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            bigButton("「続ける」を選んでください", disabled: asking) {
                asking = true
                Task {
                    await model.authorize()
                    asking = false
                    if model.authorized { denied = false; model.error = nil; step = 2 } else { denied = true; model.error = nil }
                }
            }
        }.padding(24).foregroundStyle(Color.wanText).background(Color.focusBackground.ignoresSafeArea())
    }

    // 3枚目: 通知(使いすぎブロックの5分前などにお知らせ)
    var notifications: some View {
        VStack(spacing: 24) {
            progress(0.75)
            Text("通知をオンにしよう").font(.title.bold())
            Text("ブロックの5分前や、休憩の始まり・終わりをお知らせします").font(.headline).foregroundStyle(Color.wanMuted).multilineTextAlignment(.center)
            HStack(spacing: 14) {
                Image(systemName: "alarm").font(.largeTitle).foregroundStyle(model.timerTint)
                Text("あと5分で Instagram がブロックされます").font(.headline)
            }.padding(20).background(Color.themeCard, in: RoundedRectangle(cornerRadius: 22)).shadow(color: .black.opacity(0.06), radius: 12, y: 5)
            Spacer()
            DogFace(tint: model.timerTint, animated: true, expression: .notice).frame(width: 130, height: 130)
            Spacer()
            bigButton("通知を許可する") {
                Task {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                    step = 2
                    addBlock = true
                }
            }
            Button("あとで") { addBlock = true }.foregroundStyle(Color.wanMuted)
        }.padding(24).foregroundStyle(Color.wanText).background(Color.focusBackground.ignoresSafeArea())
    }

    var preferences: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                progress(0.9)
                DogFace(tint: model.timerTint, animated: true, expression: .lookUp)
                    .frame(width: 110, height: 110).frame(maxWidth: .infinity)
                Text("あなたに合うホームに").font(.largeTitle.bold())
                Text("スマホを使う時間を減らす？ 勉強時間を積み重ねる？\n横にスクロールして、見たい内容を選んでください。")
                    .foregroundStyle(Color.wanMuted)
                HomeSummaryOptions()
                Toggle("友達とのランキングを表示", isOn: Binding(
                    get: { model.state.showsRanking },
                    set: { value in model.save { $0.rankingEnabled = value } }))
                    .tint(model.timerTint)
                Text("ランキングなしでも、友達の記録は見られます。どちらも、あとから設定で変更できます。")
                    .font(.footnote).foregroundStyle(Color.wanMuted)
                bigButton("この内容で続ける") {
                    model.save { $0.homeSummary = $0.selectedHomeSummary; $0.rankingEnabled = $0.showsRanking }
                    step = 4
                }
            }.padding(24)
        }.foregroundStyle(Color.wanText).background(Color.focusBackground.ignoresSafeArea())
    }

    // 最後: 完了
    var finished: some View {
        VStack(spacing: 24) {
            Spacer()
            DogFace(tint: model.timerTint, animated: true, expression: .joy).frame(width: 170, height: 170)
            Text("準備ができました！").font(.largeTitle.bold())
            Text("ブロックはホームの「ブロックを追加」から、いつでも増やせます。").multilineTextAlignment(.center).foregroundStyle(Color.wanMuted)
            Spacer()
            bigButton("WanLock をはじめる") { model.save { $0.onboarded = true } }
        }.padding(28).foregroundStyle(Color.wanText).background(Color.focusBackground.ignoresSafeArea())
    }

    func progress(_ value: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(UIColor.systemGray4))
                Capsule().fill(Color.green).frame(width: geo.size.width * value)
            }
        }.frame(height: 10).padding(.horizontal, 40).padding(.top, 10)
    }
    func bigButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.title3.bold()).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 64)
                .background(model.timerTint.opacity(disabled ? 0.5 : 1), in: Capsule())
        }.disabled(disabled)
    }
}

/// ロックされたアプリの絵(ワンちゃんの鍵つき)
struct LockedApps: View {
    var tint: Color
    @State private var float = false
    let apps: [(String, Color, CGFloat, CGFloat, Double)] = [
        ("message", .green, -90, -70, -12), ("play.rectangle", .red, 0, 10, 8), ("camera", .pink, 95, -10, 14),
        ("music.note", .black, 30, -110, -6), ("bubble.left", .yellow, -80, 70, 10), ("paperplane", .blue, 60, 95, -10),
    ]
    var body: some View {
        ZStack {
            ForEach(apps.indices, id: \.self) { i in
                let app = apps[i]
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: app.0).font(.system(size: 36, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 86, height: 86).background(app.1.gradient, in: RoundedRectangle(cornerRadius: 26))
                    Image(systemName: "lock").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(tint, in: Circle()).offset(x: 8, y: 8)
                }
                .rotationEffect(.degrees(app.4))
                .offset(x: app.2, y: app.3 + (float ? -5 : 5) * (i % 2 == 0 ? 1 : -1))
            }
        }
        .frame(height: 280)
        .onAppear { withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { float = true } }
    }
}
