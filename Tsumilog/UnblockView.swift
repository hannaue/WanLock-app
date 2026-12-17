import SwiftUI
import FamilyControls
import ManagedSettings

/// ブロック中のアプリを「ちょっとだけ使う」ための画面(5秒長押しで解除)
struct UnblockView: View {
    @EnvironmentObject var model: StudyModel
    let request: PendingUnblock
    @State private var minutes = 5
    @State private var holding = false
    @State private var progress = 0.0
    @State private var info = false
    @State private var timer: Timer?
    var body: some View {
        ZStack {
            Color.focusBackground.ignoresSafeArea()
            VStack(spacing: 26) {
                HStack {
                    Button { model.cancelUnblock() } label: { Image(systemName: "xmark").font(.title.bold()).foregroundStyle(model.timerTint).frame(width: 48, height: 48) }.accessibilityLabel("やめる")
                    Spacer()
                    HStack(spacing: 6) {
                        Text("解除する")
                        if let token = request.token { Label(token).labelStyle(.iconOnly).frame(width: 34, height: 34) }
                        Text("?")
                    }.font(.title.bold()).foregroundStyle(Color.wanText)
                    Spacer()
                    Spacer().frame(width: 48)
                }
                if model.lockedOut {
                    Spacer()
                    DogFace(tint: model.timerTint, animated: true, expression: .anger).frame(width: 140, height: 140)
                    Text("ロックアウト中は解除できません").font(.title3.bold()).foregroundStyle(Color.wanText)
                    Text("集中が終わるまで、いっしょにがんばろう").foregroundStyle(Color.wanText)
                    Spacer()
                } else {
                    MonthGrid(month: Date()) { d in
                        let count = (model.state.unblocks ?? []).filter { Calendar.current.isDate($0.date, inSameDayAs: d) }.count
                        if count > 0 { DogFace(tint: model.timerTint, expression: count >= 3 ? .tear : .sulk).frame(width: 34, height: 34) }
                        else { Text("\(Calendar.current.component(.day, from: d))").font(.headline).foregroundStyle(d > Date() ? Color.wanText.opacity(0.4) : Color.wanText).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    }.padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 24))
                    HStack {
                        Label("解除する時間(min)", systemImage: "timer").font(.title3.bold()).foregroundStyle(Color.wanText)
                        Button { info = true } label: { Image(systemName: "questionmark.circle").foregroundStyle(Color.wanText) }.accessibilityLabel("説明")
                        Spacer()
                    }
                    RulerPicker(values: [1, 3, 5, 10, 15, 20, 30, 45, 60], value: $minutes, tint: model.timerTint, step: 78)
                    let quote = Quotes.of(day: Date())
                    Text("「\(quote.0)」").font(.headline).foregroundStyle(Color.wanText).padding(.top, 24)
                    Spacer()
                    holdButton
                }
            }.padding(22)
        }
        .tint(model.timerTint)
        .sheet(isPresented: $info) {
            VStack(spacing: 20) {
                Text("どのくらい解除しますか？").font(.title2.bold()).padding(.top, 30)
                Text("解除したらすぐに時間が数えはじめます。アプリを使っていなくても進みます。").multilineTextAlignment(.center)
                DogFace(tint: model.timerTint, animated: true, expression: .sweat).frame(width: 110, height: 110)
                Text("時間になると、アプリはまたブロックされます。").multilineTextAlignment(.center)
                Button("閉じる") { info = false }.font(.headline).foregroundStyle(model.timerTint)
            }.padding(28).tint(model.timerTint).presentationDetents([.medium])
        }
    }
    var holdButton: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.themeTint)
            GeometryReader { geo in Capsule().fill(model.timerTint.opacity(0.35)).frame(width: geo.size.width * progress) }
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(Color.wanText.opacity(0.25), lineWidth: 4)
                    Circle().trim(from: 0, to: progress).stroke(Color.wanText, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                }.frame(width: 40, height: 40)
                Text(holding ? "そのまま…あと\(max(1, Int(ceil(5 - progress * 5))))秒" : "5秒長押しで解除").font(.title3.bold()).foregroundStyle(Color.wanText)
            }.padding(.leading, 26)
        }
        .frame(height: 76)
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: 5, maximumDistance: 40, perform: {
            finish()
        }, onPressingChanged: { pressing in
            holding = pressing
            timer?.invalidate()
            if pressing {
                let begin = Date()
                timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                    Task { @MainActor in progress = min(1, Date().timeIntervalSince(begin) / 5) }
                }
            } else if progress < 1 { withAnimation { progress = 0 } }
        })
        .accessibilityLabel("5秒長押しで解除")
        .accessibilityAction(named: "解除する") { finish() }
    }
    func finish() {
        timer?.invalidate()
        progress = 1
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        model.react(.sulk, seconds: 4)
        model.unblock(request, minutes: minutes)
    }
}
