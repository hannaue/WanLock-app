import SwiftUI
import FamilyControls

/// 24時間の時計。▶(はじめ)と■(おわり)を指で動かして時間帯を選ぶ
struct TimeDial: View {
    @Binding var start: Int
    @Binding var end: Int
    var tint: Color
    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let ring = size * 0.14
            let r = size / 2 - ring / 2
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                Circle().stroke(Color(UIColor.systemGray5), lineWidth: ring).frame(width: r * 2, height: r * 2).position(c)
                Path { p in p.addArc(center: c, radius: r, startAngle: angle(start), endAngle: angle(end), clockwise: false) }
                    .stroke(tint, style: StrokeStyle(lineWidth: ring - 10, lineCap: .round))
                ForEach(0..<48, id: \.self) { i in
                    let m = i * 30
                    let inner = r - ring / 2 - (i % 2 == 0 ? 16 : 10)
                    Path { p in p.move(to: point(m, c, inner)); p.addLine(to: point(m, c, r - ring / 2 - 4)) }
                        .stroke(Color.wanText.opacity(i % 6 == 0 ? 0.8 : 0.35), lineWidth: i % 6 == 0 ? 2 : 1)
                }
                ForEach(0..<12, id: \.self) { i in
                    Text("\(i * 2)").font(.system(size: size * 0.05, weight: i % 3 == 0 ? .semibold : .regular))
                        .foregroundStyle(i % 3 == 0 ? Color.wanText : Color.wanMuted)
                        .position(point(i * 120, c, r - ring / 2 - size * 0.1))
                }
                Image(systemName: "moon").foregroundStyle(Color.wanMuted).position(x: c.x, y: c.y - r * 0.45)
                Image(systemName: "sun.max").foregroundStyle(Color.wanMuted).position(x: c.x, y: c.y + r * 0.45)
                Text(durationText).font(.title3).foregroundStyle(Color.wanMuted).position(c)
                handle("play", start, c, r, ring) { start = $0 }
                handle("stop", end, c, r, ring) { end = $0 }
            }
        }.aspectRatio(1, contentMode: .fit)
    }
    var durationText: String {
        let m = (end - start + 1440) % 1440
        return timeLabel(Double(m * 60))
    }
    func angle(_ minute: Int) -> Angle { .degrees(Double(minute) / 1440 * 360 - 90) }
    func point(_ minute: Int, _ c: CGPoint, _ radius: CGFloat) -> CGPoint {
        let a = angle(minute).radians
        return CGPoint(x: c.x + radius * CGFloat(Foundation.cos(a)), y: c.y + radius * CGFloat(Foundation.sin(a)))
    }
    func minute(at p: CGPoint, _ c: CGPoint) -> Int {
        var deg = atan2(p.y - c.y, p.x - c.x) * 180 / .pi + 90
        if deg < 0 { deg += 360 }
        return (Int((deg / 360 * 1440).rounded()) / 5 * 5) % 1440
    }
    func handle(_ symbol: String, _ value: Int, _ c: CGPoint, _ r: CGFloat, _ ring: CGFloat, set: @escaping (Int) -> Void) -> some View {
        Image(systemName: symbol).font(.system(size: ring * 0.32, weight: .bold)).foregroundStyle(.white)
            .frame(width: ring * 0.86, height: ring * 0.86)
            .background(tint, in: Circle()).overlay(Circle().stroke(.white, lineWidth: 3).padding(4))
            .position(point(value, c, r))
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let new = minute(at: g.location, c)
                if new != value { set(new); UISelectionFeedbackGenerator().selectionChanged() }
            })
    }
}

/// 曜日を選ぶ丸(月〜日の順)
struct WeekdayPicker: View {
    @Binding var days: Set<Int>
    var tint: Color
    /// ホームの丸いボタンと同じ大きさ(入らない画面では、7つが入る大きさに)
    static let size: CGFloat = 50
    var body: some View {
        GeometryReader { geo in
            let size = min(Self.size, (geo.size.width - 6 * 4) / 7)
            HStack(spacing: 0) {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
                    let on = days.contains(d)
                    Button {
                        if on { days.remove(d) } else { days.insert(d) }
                    } label: {
                        Text(["日", "月", "火", "水", "木", "金", "土"][d - 1]).font(.title3.bold())
                            .foregroundStyle(on ? .white : Color.wanMuted)
                            .frame(width: size, height: size)
                            .background(on ? tint : .clear, in: Circle())
                            .overlay(Circle().stroke(Color(UIColor.systemGray4), lineWidth: on ? 0 : 1.5))
                            .contentShape(Circle())
                    }.buttonStyle(.plain).frame(maxWidth: .infinity)
                }
            }
        }.frame(height: Self.size)
    }
}

/// ブロックを足す(1: 種類 → 2: 時間 → 3: アプリ → 4: 名前)
struct AddBlockFlow: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    @State private var step = 1
    @State private var kind = "time"
    @State private var rule = BlockingSchedule(startMinute: 6 * 60, endMinute: 9 * 60, weekdays: Set(2...6))
    @State private var limit = LimitRule()
    @State private var picker = false
    /// 時間帯ブロックの「開始」「終了」を押したとき、くるくるを出す("start" / "end")
    @State private var timeWheel: String?
    /// 今あるブロックを直すとき(種類は変えずに、時間から始める)
    private let editing: Bool
    init(rule: BlockingSchedule? = nil, limit: LimitRule? = nil) {
        editing = rule != nil || limit != nil
        if let rule { _rule = State(initialValue: rule); _kind = State(initialValue: "time"); _step = State(initialValue: 2) }
        if let limit { _limit = State(initialValue: limit); _kind = State(initialValue: "limit"); _step = State(initialValue: 2) }
    }
    @State private var saving = false
    var selection: Binding<FamilyActivitySelection> { kind == "time" ? $rule.selection : $limit.selection }
    var body: some View {
        VStack(spacing: 18) {
            StepDots(step: step, tint: model.timerTint).padding(.top, 26)
            Group {
                switch step {
                case 1: chooseKind
                case 2: kind == "time" ? AnyView(timeStep) : AnyView(limitStep)
                case 3: appsStep
                default: nameStep
                }
            }.frame(maxHeight: .infinity, alignment: .top)
            if step == 1 {
                Button { dismiss() } label: {
                    Text("あとで").font(.headline).foregroundStyle(Color.wanMuted).frame(maxWidth: .infinity, minHeight: 58)
                        .background(Color(UIColor.systemGray6), in: Capsule())
                }
            } else {
                HStack(spacing: 14) {
                    Button { if editing && step == 2 { dismiss() } else { withAnimation { step -= 1 } } } label: {
                        Text(editing && step == 2 ? "やめる" : "戻る").font(.headline).foregroundStyle(Color.wanText).frame(maxWidth: .infinity, minHeight: 58)
                            .background(Color(UIColor.systemGray6), in: Capsule())
                    }
                    Button { next() } label: {
                        Text(step == 4 ? "保存" : "次へ").font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 58)
                            .background(model.timerTint.opacity(canGoNext ? 1 : 0.4), in: Capsule())
                    }.disabled(!canGoNext || saving)
                }
            }
        }
        .padding(.horizontal, 22).padding(.bottom, 16)
        .foregroundStyle(Color.wanText)
        .background(Color.themeCard)
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        .sheet(isPresented: $picker) {
            NavigationStack {
                FamilyActivityPicker(selection: selection)
                    .greenNavigationTitle("ブロックするアプリ").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完了") { picker = false } }
            }
        }
    }
    var canGoNext: Bool {
        switch step {
        case 2: return kind == "time" ? (rule.durationMinutes >= 15 && !rule.weekdays.isEmpty) : (limit.minutes > 0 && !limit.weekdays.isEmpty)
        case 3: let s = selection.wrappedValue; return !s.applicationTokens.isEmpty || !s.categoryTokens.isEmpty || !s.webDomainTokens.isEmpty
        default: return true
        }
    }
    func next() {
        if step < 4 { withAnimation { step += 1 }; return }
        saving = true
        Task {
            if !model.authorized { await model.authorize() }
            let ok: Bool
            if kind == "time" {
                rule.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "時間帯ブロック" : String(rule.name.prefix(40))
                ok = model.saveBlockingSchedule(rule)
            } else {
                limit.name = limit.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "使いすぎブロック" : String(limit.name.prefix(40))
                ok = model.saveLimit(limit)
            }
            saving = false
            if ok { dismiss() }
        }
    }
    func header(_ title: String, _ sub: String) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.title2.bold())
            Text(sub).font(.subheadline).foregroundStyle(Color.wanMuted).multilineTextAlignment(.center)
        }
    }
    var chooseKind: some View {
        VStack(spacing: 18) {
            header("ブロックのしかたを選ぶ", "あなたに合ったブロックを選ぼう")
            kindCard("time", title: "時間帯ブロック", sub: "決めた時間にブロック(例: 寝る前)") { ClockIcon(tint: model.timerTint, wedge: true) }
            kindCard("limit", title: "使いすぎブロック", sub: "1日に使える時間をこえたらブロック") { ClockIcon(tint: model.timerTint, wedge: false) }
        }
    }
    func kindCard(_ value: String, title: String, sub: String, @ViewBuilder icon: () -> some View) -> some View {
        Button {
            kind = value
            withAnimation { step = 2 }
        } label: {
            HStack(spacing: 18) {
                icon().frame(width: 80, height: 80)
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.title3.bold()).foregroundStyle(Color.wanText)
                    Text(sub).font(.subheadline).foregroundStyle(Color.wanMuted).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.title3.bold()).foregroundStyle(model.timerTint)
            }.padding(20).background(Color.themeCard, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color(UIColor.systemGray4)))
        }.buttonStyle(.plain)
    }
    /// 押すと、その時刻をくるくるで変えられる(もう一度押すと時計にもどる)
    func timeBox(_ id: String, _ label: String, _ minute: Int) -> some View {
        let open = timeWheel == id
        return Button { withAnimation(.snappy) { timeWheel = open ? nil : id } } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.subheadline).foregroundStyle(Color.wanMuted)
                Text(String(format: "%d:%02d", minute / 60, minute % 60)).font(.title3.bold().monospacedDigit())
                    .foregroundStyle(open ? model.timerTint : Color.wanText)
                    .frame(maxWidth: .infinity, minHeight: 50).background(Color(UIColor.systemGray6), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(model.timerTint, lineWidth: open ? 2 : 0))
            }
        }.buttonStyle(.plain)
    }
    func minuteDate(_ start: Bool) -> Binding<Date> {
        Binding(get: {
            let m = start ? rule.startMinute : rule.endMinute
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            if start { rule.startMinute = m } else { rule.endMinute = m }
        })
    }
    var timeStep: some View {
        VStack(spacing: 16) {
            header("ブロックする時間", "24時間の時計の ▶ と ■ を動かして選びます")
            HStack(spacing: 16) { timeBox("start", "開始", rule.startMinute); timeBox("end", "終了", rule.endMinute) }
            if let timeWheel {
                DatePicker(timeWheel == "start" ? "開始" : "終了", selection: minuteDate(timeWheel == "start"), displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity, maxHeight: 320)
                    .environment(\.locale, Locale(identifier: "ja_JP"))
            } else {
                TimeDial(start: $rule.startMinute, end: $rule.endMinute, tint: model.timerTint).frame(maxHeight: 320)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("ブロックする曜日").font(.subheadline).foregroundStyle(Color.wanMuted)
                WeekdayPicker(days: $rule.weekdays, tint: model.timerTint)
            }
            if rule.durationMinutes < 15 { Text("15分以上にしてください").font(.caption).foregroundStyle(.red) }
        }
    }
    var limitStep: some View {
        VStack(spacing: 16) {
            header("1日に使える時間", "この時間をこえると、その日はブロックします")
            ClockIcon(tint: model.timerTint, wedge: false, minutes: limit.minutes).frame(maxHeight: 320)
            RulerPicker(values: Array(stride(from: 5, through: 480, by: 5)), value: $limit.minutes, label: { "\($0)" }, major: { $0 % 15 == 0 }, tint: model.timerTint)
            VStack(alignment: .leading, spacing: 10) {
                Text("ブロックする曜日").font(.subheadline).foregroundStyle(Color.wanMuted)
                WeekdayPicker(days: $limit.weekdays, tint: model.timerTint)
            }
        }
    }
    var appsStep: some View {
        let s = selection.wrappedValue
        return VStack(spacing: 20) {
            header("ブロックするアプリ", "ブロックしたいアプリやサイトを選びます")
            Button {
                Task {
                    if !model.authorized { await model.authorize() }
                    if model.authorized { picker = true }
                }
            } label: {
                VStack(spacing: 14) {
                    Image(systemName: "apps.iphone.badge.plus").font(.system(size: 44)).foregroundStyle(model.timerTint)
                    Text(s.applicationTokens.isEmpty && s.categoryTokens.isEmpty ? "アプリを選ぶ" : "選び直す").font(.headline).foregroundStyle(model.timerTint)
                }.frame(maxWidth: .infinity).padding(.vertical, 30).background(Color.themeTint, in: RoundedRectangle(cornerRadius: 24))
            }.buttonStyle(.plain)
            ScheduleAppIcons(selection: s)
        }
    }
    var nameStep: some View {
        VStack(spacing: 20) {
            header("名前をつける", "あとで見分けやすい名前にしましょう")
            TextField(kind == "time" ? "時間帯ブロック" : "使いすぎブロック", text: kind == "time" ? $rule.name : $limit.name)
                .font(.title3).padding(16).background(Color(UIColor.systemGray6), in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 12) {
                if kind == "time" {
                    Label(String(format: "%d:%02d – %d:%02d", rule.startMinute / 60, rule.startMinute % 60, rule.endMinute / 60, rule.endMinute % 60), systemImage: "clock")
                    Label(rule.weekdayText, systemImage: "calendar")
                } else {
                    Label("1日 \(timeLabel(Double(limit.minutes * 60))) まで", systemImage: "hourglass")
                    Label(BlockingSchedule(weekdays: limit.weekdays).weekdayText, systemImage: "calendar")
                }
                ScheduleAppIcons(selection: selection.wrappedValue)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(Color(UIColor.systemGray6), in: RoundedRectangle(cornerRadius: 18))
        }
        .onAppear { if kind == "time" && rule.name == "時間帯ブロック" { rule.name = "" }; if kind == "limit" && limit.name == "使いすぎブロック" { limit.name = "" } }
    }
}

/// ① — ② — ③ — ④
struct StepDots: View {
    var step: Int
    var tint: Color
    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...4, id: \.self) { i in
                Text("\(i)").font(.subheadline.bold()).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(i <= step ? tint : Color(UIColor.systemGray4), in: Circle())
                if i < 4 { Rectangle().fill(Color(UIColor.systemGray4)).frame(width: 30, height: 2) }
            }
        }
    }
}

/// 時計の絵(時間帯ブロック: オレンジのおうぎ形 / 使いすぎブロック: 60m)
struct ClockIcon: View {
    var tint: Color
    var wedge: Bool
    var minutes: Int = 60
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().stroke(Color.wanText, lineWidth: s * 0.05).padding(s * 0.03)
                ForEach(0..<12, id: \.self) { i in
                    Rectangle().fill(Color.wanText).frame(width: s * 0.025, height: s * 0.07)
                        .offset(y: -s * 0.36).rotationEffect(.degrees(Double(i) * 30))
                }
                if wedge {
                    Path { p in
                        let c = CGPoint(x: s / 2, y: s / 2)
                        p.move(to: c); p.addArc(center: c, radius: s * 0.38, startAngle: .degrees(-125), endAngle: .degrees(-55), clockwise: false); p.closeSubpath()
                    }.fill(tint)
                    Rectangle().fill(Color.wanText).frame(width: s * 0.25, height: s * 0.035).offset(x: s * 0.12)
                    Circle().fill(tint).frame(width: s * 0.1)
                } else {
                    Text(timeLabel(Double(minutes * 60))).font(.system(size: s * 0.24, weight: .bold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.2).padding(.horizontal, s * 0.2)
                }
            }.frame(width: s, height: s)
        }.aspectRatio(1, contentMode: .fit)
    }
}
