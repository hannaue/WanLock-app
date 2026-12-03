import SwiftUI
import FamilyControls

/// 1日(0時〜24時)のバー。ブロックする時間帯に色がつく
struct DayBar: View {
    var start: Int
    var end: Int
    var tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.wanMuted.opacity(0.2))
                    ForEach(segments.indices, id: \.self) { i in
                        let seg = segments[i]
                        Capsule().fill(tint.gradient)
                            .frame(width: max(8, w * CGFloat(seg.1 - seg.0) / 1440))
                            .offset(x: w * CGFloat(seg.0) / 1440)
                    }
                }
            }.frame(height: 16)
            HStack(spacing: 0) {
                ForEach([0, 6, 12, 18, 24], id: \.self) { h in
                    Text("\(h)").font(.caption2.monospacedDigit()).foregroundStyle(Color.wanMuted)
                    if h < 24 { Spacer(minLength: 0) }
                }
            }
        }
        .animation(.snappy, value: start).animation(.snappy, value: end)
        .accessibilityElement().accessibilityLabel(durationText)
    }
    /// 夜をまたぐときは2つに分ける
    var segments: [(Int, Int)] {
        start < end ? [(start, end)] : [(start, 1440), (0, end)].filter { $0.1 > $0.0 }
    }
    var durationText: String {
        let m = (end - start + 1440) % 1440
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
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
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Text(["日", "月", "火", "水", "木", "金", "土"][d - 1]).font(.headline)
                            .foregroundStyle(on ? .white : Color.wanText)
                            .frame(width: size, height: size)
                            .background { if on { Circle().fill(tint.gradient) } }
                            .liquidGlass(Circle())
                            .contentShape(Circle())
                    }.buttonStyle(.plain).frame(maxWidth: .infinity)
                    .accessibilityAddTraits(on ? .isSelected : [])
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
    @State private var saving = false
    var selection: Binding<FamilyActivitySelection> { kind == "time" ? $rule.selection : $limit.selection }
    var body: some View {
        VStack(spacing: 20) {
            StepBar(step: step, tint: model.timerTint).padding(.top, 28)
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
                        .liquidGlass(Capsule())
                }.buttonStyle(.plain)
            } else {
                HStack(spacing: 14) {
                    Button { withAnimation { step -= 1 } } label: {
                        Text("戻る").font(.headline).foregroundStyle(Color.wanText).frame(maxWidth: .infinity, minHeight: 58)
                            .liquidGlass(Capsule())
                    }.buttonStyle(.plain)
                    Button { next() } label: {
                        Text(step == 4 ? "保存" : "次へ").font(.headline.bold()).foregroundStyle(Color.themeAccent).frame(maxWidth: .infinity, minHeight: 58)
                            .liquidGlass(Capsule(), tint: Color.themeAccent)
                    }.buttonStyle(.plain).opacity(canGoNext ? 1 : 0.45).disabled(!canGoNext || saving)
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
    /// 左にそろえた大きい見出し(ヘルスケアのような)
    func header(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).font(.body).foregroundStyle(Color.wanMuted)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    /// まとまりの入れもの(ガラスの角丸)
    func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity)
            .liquidGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
    var chooseKind: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                header("ブロックのしかた", "どちらかを選んでください")
                DogFace(tint: model.timerTint, animated: true, expression: .lookUp).frame(width: 76, height: 76)
            }.padding(.bottom, 6)
            kindCard("time", title: "時間帯ブロック", sub: "決めた時間にブロック(例: 寝る前)", symbol: "moon.stars.fill", color: .indigo)
            kindCard("limit", title: "使いすぎブロック", sub: "1日に使える時間をこえたらブロック", symbol: "hourglass", color: .orange)
        }
    }
    func kindCard(_ value: String, title: String, sub: String, symbol: String, color: Color) -> some View {
        Button {
            kind = value
            withAnimation { step = 2 }
        } label: {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.title2.bold()).foregroundStyle(.white)
                    .frame(width: 54, height: 54).background(color.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(Color.wanText)
                    Text(sub).font(.subheadline).foregroundStyle(Color.wanMuted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(Color.wanMuted)
            }.padding(18).frame(maxWidth: .infinity)
                .liquidGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }.buttonStyle(.plain)
    }
    static func date(_ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: minute / 60 % 24, minute: minute % 60, second: 0, of: Date()) ?? Date()
    }
    static func minute(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
    func timeRow(_ title: String, symbol: String, minute: Binding<Int>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(model.timerTint).frame(width: 30)
            Text(title).font(.headline)
            Spacer()
            DatePicker(title, selection: Binding(get: { Self.date(minute.wrappedValue) }, set: { minute.wrappedValue = Self.minute($0) }),
                       displayedComponents: .hourAndMinute)
                .labelsHidden().datePickerStyle(.compact)
        }.frame(minHeight: 56)
    }
    func weekdays(_ days: Binding<Set<Int>>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("くり返す曜日").font(.headline)
            WeekdayPicker(days: days, tint: model.timerTint)
        }
    }
    var timeStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header("ブロックする時間", "始まりと終わりの時刻を選びます")
                card {
                    VStack(spacing: 0) {
                        timeRow("開始", symbol: "sunrise.fill", minute: $rule.startMinute)
                        Divider().padding(.leading, 42)
                        timeRow("終了", symbol: "sunset.fill", minute: $rule.endMinute)
                    }
                }
                card {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("1日のうち").font(.subheadline).foregroundStyle(Color.wanMuted)
                            Spacer()
                            Text(DayBar(start: rule.startMinute, end: rule.endMinute, tint: model.timerTint).durationText)
                                .font(.headline.monospacedDigit()).foregroundStyle(model.timerTint)
                        }
                        DayBar(start: rule.startMinute, end: rule.endMinute, tint: model.timerTint)
                    }.padding(.vertical, 8)
                }
                weekdays($rule.weekdays)
                if rule.durationMinutes < 15 { Text("15分以上にしてください").font(.footnote).foregroundStyle(.red) }
            }.padding(.bottom, 12)
        }.scrollIndicators(.hidden)
    }
    var limitStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header("1日に使える時間", "この時間をこえると、その日はブロックします")
                card {
                    VStack(spacing: 4) {
                        HStack(spacing: 14) {
                            DogFace(tint: model.timerTint, animated: true, expression: limit.minutes <= 60 ? .sparkle : limit.minutes <= 180 ? .normal : .sleepy)
                                .frame(width: 64, height: 64)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("1日").font(.subheadline).foregroundStyle(Color.wanMuted)
                                Text(String(format: "%dh %02dm", limit.minutes / 60, limit.minutes % 60))
                                    .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(model.timerTint)
                                    .contentTransition(.numericText())
                            }
                            Spacer(minLength: 0)
                        }.padding(.top, 10)
                        HStack(spacing: 0) {
                            Picker("時間", selection: Binding(get: { min(8, limit.minutes / 60) },
                                                            set: { limit.minutes = max(5, $0 * 60 + limit.minutes % 60) })) {
                                ForEach(0...8, id: \.self) { Text("\($0) h").tag($0) }
                            }.pickerStyle(.wheel).frame(maxWidth: .infinity)
                            Picker("分", selection: Binding(get: { limit.minutes % 60 / 5 * 5 },
                                                           set: { limit.minutes = max(5, limit.minutes / 60 * 60 + $0) })) {
                                ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text("\($0) m").tag($0) }
                            }.pickerStyle(.wheel).frame(maxWidth: .infinity)
                        }.frame(height: 160).clipped()
                    }
                }
                .animation(.snappy, value: limit.minutes)
                weekdays($limit.weekdays)
            }.padding(.bottom, 12)
        }.scrollIndicators(.hidden)
    }
    var appsStep: some View {
        let s = selection.wrappedValue
        return VStack(alignment: .leading, spacing: 22) {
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
                }.frame(maxWidth: .infinity).padding(.vertical, 30)
                    .liquidGlass(RoundedRectangle(cornerRadius: 24, style: .continuous), tint: model.timerTint)
            }.buttonStyle(.plain)
            ScheduleAppIcons(selection: s)
        }
    }
    var nameStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            header("名前をつける", "あとで見分けやすい名前にしましょう")
            TextField(kind == "time" ? "時間帯ブロック" : "使いすぎブロック", text: kind == "time" ? $rule.name : $limit.name)
                .font(.title3).padding(16).liquidGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
            VStack(alignment: .leading, spacing: 12) {
                if kind == "time" {
                    Label(String(format: "%d:%02d – %d:%02d", rule.startMinute / 60, rule.startMinute % 60, rule.endMinute / 60, rule.endMinute % 60), systemImage: "clock")
                    Label(rule.weekdayText, systemImage: "calendar")
                } else {
                    Label("1日 \(timeLabel(Double(limit.minutes * 60))) まで", systemImage: "hourglass")
                    Label(BlockingSchedule(weekdays: limit.weekdays).weekdayText, systemImage: "calendar")
                }
                ScheduleAppIcons(selection: selection.wrappedValue)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                .liquidGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .onAppear { if kind == "time" && rule.name == "時間帯ブロック" { rule.name = "" }; if kind == "limit" && limit.name == "使いすぎブロック" { limit.name = "" } }
    }
}

/// 上の進み具合(4つに分かれた細いバー)
struct StepBar: View {
    var step: Int
    var tint: Color
    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...4, id: \.self) { i in
                Capsule().fill(i <= step ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.wanMuted.opacity(0.25))).frame(height: 6)
            }
        }
        .frame(maxWidth: 200)
        .animation(.snappy, value: step)
        .accessibilityElement().accessibilityLabel("4つのうち\(step)つめ")
    }
}
