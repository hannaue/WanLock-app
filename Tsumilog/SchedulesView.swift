import SwiftUI
import FamilyControls

extension BlockingSchedule {
    var weekdayText: String {
        if weekdays == Set(1...7) { return "毎日" }
        if weekdays == Set(2...6) { return "平日" }
        return weekdays.sorted().map { ["日", "月", "火", "水", "木", "金", "土"][$0 - 1] }.joined(separator: "・")
    }
}
struct ScheduleListView: View {
    @EnvironmentObject var model: StudyModel
    @State private var editing: BlockingSchedule?
    @State private var deleting: BlockingSchedule?
    var rules: [BlockingSchedule] { (model.state.schedules ?? []).sorted { $0.startMinute < $1.startMinute } }
    var body: some View {
        VStack(spacing: 0) {
            FocusHeader(title: "時間帯ブロック")
            ScrollView {
                VStack(spacing: 16) {
                    Button { editing = BlockingSchedule() } label: {
                        Label("時間帯を追加", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent).tint(.focusCard).foregroundStyle(Color.wanText).controlSize(.large).disabled(rules.count >= 12)
                    if rules.isEmpty {
                        DogFace(tint: model.timerTint, animated: true, expression: model.dogExpression).frame(width: 110, height: 110)
                            .lookOnTap { model.tapDog() }.padding(.top, 50)
                        Text("時間とアプリを選んで追加").font(.subheadline).foregroundStyle(Color.wanMuted)
                    }
                    ForEach(rules) { rule in
                        let active = model.authorized && rule.isActive(at: Date())
                        HStack(spacing: 14) {
                            Button { editing = rule } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "clock").font(.title2).foregroundStyle(Color.focusBlue)
                                        .frame(width: 38, height: 44)
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text(rule.timeText).font(.headline).monospacedDigit()
                                        Text(rule.name == "時間帯ブロック" ? rule.weekdayText : "\(rule.name) · \(rule.weekdayText)").font(.caption).foregroundStyle(Color.wanMuted)
                                        ScheduleAppIcons(selection: rule.selection)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Menu {
                                Button("編集") { editing = rule }
                                Button(rule.enabled ? "オフにする" : "オンにする") {
                                    var changed = rule; changed.enabled.toggle()
                                    model.saveBlockingSchedule(changed)
                                }
                                Button("削除", role: .destructive) { deleting = rule }
                            } label: {
                                VStack(spacing: 12) {
                                    Text(!rule.enabled ? "オフ" : !model.authorized ? "許可が必要" : active ? "ブロック中" : "待機中").font(.caption)
                                    Image(systemName: active ? "lock" : "lock.open").font(.system(size: 28, weight: .bold))
                                }.foregroundStyle(active ? Color.wanText : Color.wanMuted).frame(minWidth: 72, minHeight: 80)
                            }.accessibilityLabel("\(rule.timeText)の操作")
                        }.padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
                    }
                    if rules.count >= 12 { Text("時間帯は12件まで設定できます").font(.caption).foregroundStyle(Color.wanMuted) }
                }.padding(20)
            }.contentMargins(.bottom, 100, for: .scrollContent)
        }.sheet(item: $editing) { rule in ScheduleEditorView(rule: rule, isNew: !rules.contains { $0.id == rule.id }) }
            .confirmationDialog("この時間帯を削除しますか？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("削除", role: .destructive) { if let rule = deleting { model.deleteBlockingSchedule(rule) }; deleting = nil }
            }
    }
}
struct ScheduleAppIcons: View {
    let selection: FamilyActivitySelection
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(selection.applicationTokens.prefix(4)), id: \.self) { token in Label(token).labelStyle(.iconOnly).frame(width: 24, height: 24) }
            ForEach(Array(selection.categoryTokens.prefix(2)), id: \.self) { token in Label(token).labelStyle(.iconOnly).frame(width: 24, height: 24) }
            if !selection.webDomainTokens.isEmpty { Image(systemName: "globe").font(.title3) }
            let extra = max(0, selection.applicationTokens.count - 4) + max(0, selection.categoryTokens.count - 2)
            if extra > 0 { Text("+\(extra)").font(.caption).foregroundStyle(Color.wanMuted) }
            if selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty && selection.webDomainTokens.isEmpty { Text("アプリ未選択").font(.caption).foregroundStyle(Color.wanMuted) }
        }.frame(minHeight: 24)
    }
}
struct ScheduleEditorView: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    @State var rule: BlockingSchedule
    let isNew: Bool
    @State private var picker = false
    @State private var saving = false
    /// くるくるで細かく決めている方("start" / "end")
    @State private var wheel: String?
    func timeBinding(start: Bool) -> Binding<Date> {
        Binding(get: {
            let minute = start ? rule.startMinute : rule.endMinute
            return Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date())!
        }, set: { value in
            let minute = Calendar.current.component(.hour, from: value) * 60 + Calendar.current.component(.minute, from: value)
            if start { rule.startMinute = minute } else { rule.endMinute = minute }
        })
    }
    func timeColumn(_ id: String, _ symbol: String, _ title: String, _ minute: Int, nextDay: Bool) -> some View {
        Button { withAnimation(.snappy) { wheel = wheel == id ? nil : id } } label: {
            VStack(spacing: 2) {
                Label(title, systemImage: symbol).font(.subheadline.bold()).foregroundStyle(Color.wanMuted)
                Text(TimeRangeDial.clock(minute)).font(.system(size: 30, weight: .bold)).monospacedDigit()
                    .foregroundStyle(wheel == id ? model.timerTint : Color.wanText).lineLimit(1).minimumScaleFactor(0.6)
                Text(nextDay ? "翌日" : " ").font(.caption).foregroundStyle(Color.wanMuted)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(.plain)
    }
    var body: some View {
        NavigationStack {
            Form {
                // ヘルスケアの睡眠スケジュールと同じ: 上に開始と終了、まんなかに24時間の丸い時計、下に長さ
                Section {
                    VStack(spacing: 18) {
                        HStack(alignment: .top) {
                            timeColumn("start", "lock.fill", "開始", rule.startMinute, nextDay: false)
                            timeColumn("end", "lock.open.fill", "終了", rule.endMinute, nextDay: rule.endMinute <= rule.startMinute)
                        }
                        TimeRangeDial(start: $rule.startMinute, end: $rule.endMinute, tint: model.timerTint)
                            .aspectRatio(1, contentMode: .fit).padding(.horizontal, 4)
                        Text(jaDuration(Double(rule.durationMinutes * 60))).font(.title2.bold())
                    }.padding(.vertical, 10)
                    if let wheel {
                        // 時刻を表すところを押すと、アラームと同じくるくるで細かく決められる
                        DatePicker(wheel == "start" ? "開始" : "終了", selection: timeBinding(start: wheel == "start"), displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                            .environment(\.locale, Locale(identifier: "ja_JP"))
                    }
                } footer: { Text("つまみを回して時間を決めます。上の時刻を押すと、くるくるで細かく決められます。") }
                Section {
                    HStack(spacing: 2) {
                        ForEach(1...7, id: \.self) { day in
                            Button {
                                if rule.weekdays.contains(day) { rule.weekdays.remove(day) } else { rule.weekdays.insert(day) }
                            } label: {
                                Text(["日", "月", "火", "水", "木", "金", "土"][day - 1]).font(.subheadline.bold())
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(rule.weekdays.contains(day) ? Color.focusBlue.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).foregroundStyle(rule.weekdays.contains(day) ? Color.wanText : Color.wanMuted)
                                .accessibilityAddTraits(rule.weekdays.contains(day) ? .isSelected : [])
                        }
                    }
                } header: { Text("繰り返す曜日") }
                Section {
                    Button { picker = true } label: {
                        HStack { Text("ブロックするアプリ"); Spacer(); Image(systemName: "chevron.right") }
                    }
                    ScheduleAppIcons(selection: rule.selection)
                    if !rule.selection.applicationTokens.isEmpty {
                        ForEach(Array(rule.selection.applicationTokens.prefix(8)), id: \.self) { token in Label(token).labelStyle(.titleAndIcon) }
                    }
                }
                Section {
                    TextField("名前（任意）", text: $rule.name)
                    Toggle("有効", isOn: $rule.enabled)
                } footer: { Text("15分以上で設定してください。時間帯が重なる場合は、両方のアプリを制限します。") }
            }.foregroundStyle(Color.wanText).tint(Color.themeAccent).greenNavigationTitle(isNew ? "時間帯を追加" : "時間帯を編集").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            saving = true
                            Task {
                                if rule.enabled && !model.authorized { await model.authorize() }
                                rule.name = String(rule.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
                                if rule.name.isEmpty { rule.name = "時間帯ブロック" }
                                if model.saveBlockingSchedule(rule) { dismiss() }
                                saving = false
                            }
                        }.disabled(saving)
                    }
                }
                .sheet(isPresented: $picker) {
                    NavigationStack {
                        FamilyActivityPicker(selection: $rule.selection)
                            .greenNavigationTitle("ブロックするアプリ").navigationBarTitleDisplayMode(.inline)
                            .toolbar { Button("完了") { picker = false } }
                    }
                }
        }.environment(\.locale, Locale(identifier: "ja_JP"))
    }
}


/// ヘルスケアの睡眠スケジュールと同じ、24時間の丸い時計(上が午前0時、右回り)。
/// 開始と終了のつまみを回して時間帯を決める。あいだの帯を持つと、長さはそのままで全体が動く
struct TimeRangeDial: View {
    @Binding var start: Int
    @Binding var end: Int
    var tint: Color
    /// 動かしているもの(0: 開始、1: 終了、2: 帯ぜんぶ)
    @State private var grab: Int?
    @State private var grabOffset = 0

    /// 「午前1:00」「午後10:30」
    static func clock(_ minute: Int) -> String {
        let h = minute / 60 % 24, m = minute % 60
        return (h < 12 ? "午前" : "午後") + "\(h % 12 == 0 ? 12 : h % 12):" + String(format: "%02d", m)
    }
    static func snap(_ m: Int) -> Int { ((Int((Double(m) / 5).rounded()) * 5) % 1440 + 1440) % 1440 }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let ring = size * 0.15
            let r = size / 2 - ring / 2
            let face = size / 2 - ring - 6
            let point: (Int, CGFloat) -> CGPoint = { minute, radius in
                let a = Double(minute) / 1440 * 2 * .pi
                return CGPoint(x: c.x + radius * sin(a), y: c.y - radius * cos(a))
            }
            let minuteAt: (CGPoint) -> Int = { p in
                var a = atan2(Double(p.x - c.x), Double(c.y - p.y))
                if a < 0 { a += 2 * .pi }
                return Int(a / (2 * .pi) * 1440)
            }
            let s = Double(start) / 1440, e = Double(end) / 1440
            ZStack {
                // 外の黒い輪
                Circle().stroke(Color(UIColor.systemGray5), lineWidth: ring).frame(width: size - ring, height: size - ring)
                // 決めた時間帯の帯(午前0時をまたぐときは2つに分けて描く)
                Group {
                    if e > s {
                        Circle().trim(from: s, to: e).stroke(tint, style: StrokeStyle(lineWidth: ring - 8, lineCap: .butt))
                    } else {
                        Circle().trim(from: s, to: 1).stroke(tint, style: StrokeStyle(lineWidth: ring - 8, lineCap: .butt))
                        Circle().trim(from: 0, to: e).stroke(tint, style: StrokeStyle(lineWidth: ring - 8, lineCap: .butt))
                    }
                }.rotationEffect(.degrees(-90)).frame(width: size - ring, height: size - ring)
                // 時計の文字盤
                Circle().fill(Color(UIColor.secondarySystemGroupedBackground)).frame(width: face * 2, height: face * 2)
                ForEach(0..<96, id: \.self) { i in
                    let big = i % 4 == 0
                    Path { path in
                        path.move(to: point(i * 15, face - 4))
                        path.addLine(to: point(i * 15, face - (big ? 14 : 9)))
                    }.stroke(Color.wanMuted.opacity(big ? 0.8 : 0.4), lineWidth: big ? 1.6 : 1)
                }
                ForEach(Array(stride(from: 0, to: 24, by: 2)), id: \.self) { h in
                    let text = h == 0 ? "午前12時" : h == 6 ? "午前6時" : h == 12 ? "正午" : h == 18 ? "午後6時" : "\(h % 12)"
                    Text(text).font(h % 6 == 0 ? .caption.bold() : .callout.bold())
                        .foregroundStyle(h % 6 == 0 ? Color.wanText : Color.wanMuted)
                        .position(point(h * 60, face - (h % 6 == 0 ? 40 : 30)))
                }
                Image(systemName: "moon.fill").foregroundStyle(.indigo).position(point(0, face - 64))
                Image(systemName: "sun.max.fill").foregroundStyle(.yellow).position(point(720, face - 64))
                // つまみ
                ForEach(0..<2, id: \.self) { i in
                    Image(systemName: i == 0 ? "lock.fill" : "lock.open.fill")
                        .font(.system(size: ring * 0.36, weight: .bold)).foregroundStyle(.white)
                        .frame(width: ring - 8, height: ring - 8)
                        .background(tint, in: Circle())
                        .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 1))
                        .scaleEffect(grab == i ? 1.12 : 1)
                        .position(point(i == 0 ? start : end, r))
                }
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let m = minuteAt(value.location)
                if grab == nil {
                    let p = value.startLocation
                    let near: (CGPoint) -> Bool = { q in hypot(p.x - q.x, p.y - q.y) < ring * 0.9 }
                    if near(point(start, r)) { grab = 0 }
                    else if near(point(end, r)) { grab = 1 }
                    else if hypot(p.x - c.x, p.y - c.y) > face {
                        let sm = minuteAt(p)
                        let inside = (sm - start + 1440) % 1440 < (end - start + 1440) % 1440
                        if inside { grab = 2; grabOffset = (sm - start + 1440) % 1440 } else { return }
                    } else { return }
                }
                let old = (start, end)
                switch grab {
                case 0: start = Self.snap(m)
                case 1: end = Self.snap(m)
                default:
                    let length = (end - start + 1440) % 1440
                    start = Self.snap(m - grabOffset)
                    end = (start + length) % 1440
                }
                if old != (start, end) { UISelectionFeedbackGenerator().selectionChanged() }
            }.onEnded { _ in withAnimation(.snappy) { grab = nil } })
            .animation(.snappy, value: grab)
        }
    }
}
