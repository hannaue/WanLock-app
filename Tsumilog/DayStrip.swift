import SwiftUI

/// 横にすべらせて日を選ぶ(左が過去、右が未来)
struct DayScroller: View {
    @EnvironmentObject var model: StudyModel
    @Binding var selected: Date
    @State private var position: Int?
    @State private var swipeLook: DogLook?
    let offsets = Array(-120...60)
    let pillWidth: CGFloat = 54
    var calendar: Calendar { .current }
    var today: Date { calendar.startOfDay(for: Date()) }
    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
    var body: some View {
        VStack(spacing: 8) {
            // 左に月、まんなかに日付(同じ高さ)
            ZStack {
                Text(title(position ?? 0)).font(.title2.bold()).foregroundStyle(Color.wanText).contentTransition(.numericText())
                HStack {
                    Text(day(position ?? 0).formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "ja_JP")))).font(.title2.bold()).foregroundStyle(Color.wanText)
                    Spacer()
                }.padding(.horizontal, 22)
            }
            Image(systemName: "arrowtriangle.down.fill").font(.caption).foregroundStyle(Color.wanText)
            GeometryReader { geo in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(offsets, id: \.self) { offset in
                            cell(offset).frame(width: pillWidth).id(offset)
                                .onTapGesture { withAnimation(.snappy) { position = offset } }
                        }
                    }.scrollTargetLayout()
                .environment(\.dogLook, swipeLook)
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $position, anchor: .center)
                .contentMargins(.horizontal, (geo.size.width - pillWidth) / 2, for: .scrollContent)
            }.frame(height: 150)
        }
        .onAppear { if position == nil { position = 0 } }
        .onChange(of: position) { old, new in
            // 動かした向きに、ワンちゃんが顔を向ける
            if let old, let new, old != new { swipeLook = DogLook(x: new > old ? 0.8 : -0.8, y: -0.1, at: Date()) }
            selected = day(new ?? 0)
            UISelectionFeedbackGenerator().selectionChanged()
        }
        // 外から日付が変わったとき(「WanLock」を押して今日に戻すなど)
        .onChange(of: selected) { _, new in
            let offset = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: new)).day ?? 0
            if offset != position { withAnimation(.snappy) { position = offset } }
        }
    }
    static func short(_ date: Date) -> String {
        let en = Locale(identifier: "ja_JP")
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)月\(c.day ?? 0)日（" + date.formatted(.dateTime.weekday(.narrow).locale(en)) + "）"
    }
    func title(_ offset: Int) -> String {
        let text = DayScroller.short(day(offset))
        switch offset {
        case 0: return "今日・" + text
        case -1: return "昨日・" + text
        case 1: return "明日・" + text
        default: return text
        }
    }
    @ViewBuilder func cell(_ offset: Int) -> some View {
        let date = day(offset)
        let selectedCell = offset == (position ?? 0)
        let hours = model.state.liveSeconds(on: date) / 3600
        let key = StudyState.dayKey(date)
        let planned = offset >= 0 && (model.state.dayGoals?[key] != nil || !(model.state.plans?[key] ?? "").isEmpty)
        VStack(spacing: 8) {
            Text(date.formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: "ja_JP")))).font(.subheadline.bold())
                .foregroundStyle(selectedCell ? Color.themeCard : offset > 0 ? Color.wanMuted : Color.wanText)
                .frame(width: 32, height: 32)
                .background(selectedCell ? Color.wanText : .clear, in: Circle())
                .overlay(Circle().stroke(Color.wanText.opacity(offset == 0 && !selectedCell ? 0.6 : 0), lineWidth: 1.5))
                .animation(.snappy, value: selectedCell)
            ZStack {
                if hours > 0 { HeatDog(color: StudyHeat.color(hours: hours) ?? model.timerTint, hours: hours).frame(width: selectedCell ? 88 : 58, height: selectedCell ? 88 : 58) }
                else if planned { StripedCircle(color: model.timerTint).frame(width: 40, height: 40) }
                else { Circle().fill(Color.wanMuted.opacity(0.18)).frame(width: 8, height: 8) }
            }.frame(height: 94, alignment: .center)
            .animation(.snappy, value: selectedCell)
        }
    }
}

/// 予定がある日のしるし(ななめのしま模様の丸)
struct StripedCircle: View {
    var color: Color
    var body: some View {
        Canvas { ctx, size in
            ctx.clip(to: Path(ellipseIn: CGRect(origin: .zero, size: size)))
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color.opacity(0.25)))
            var x: CGFloat = -size.height
            while x < size.width {
                var line = Path()
                line.move(to: CGPoint(x: x, y: size.height)); line.addLine(to: CGPoint(x: x + size.height, y: 0))
                ctx.stroke(line, with: .color(color.opacity(0.7)), lineWidth: 2.5)
                x += 7
            }
        }
    }
}

/// 選んだ日の記録(過去)と予定(未来)
struct DayPanel: View {
    @EnvironmentObject var model: StudyModel
    let day: Date
    @State private var editLog = false
    @State private var goal = false
    @State private var memo = false
    @State private var memoText = ""
    var calendar: Calendar { .current }
    var body: some View {
        let future = day > calendar.startOfDay(for: Date()).addingTimeInterval(86_399)
        let key = StudyState.dayKey(day)
        let hours = model.state.liveSeconds(on: day) / 3600
        let rules = (model.state.schedules ?? []).filter { $0.enabled && $0.weekdays.contains(calendar.component(.weekday, from: day)) }
        VStack(alignment: .leading, spacing: 12) {
            Text(future ? "予定" : "記録").font(.largeTitle.bold()).foregroundStyle(Color.wanText)
            label(future ? "この日の目標とやること" : "目標とメモ")
            VStack(spacing: 0) {
                Button { goal = true } label: {
                    row("目標 " + timeLabel(Double(model.state.goalMinutes(on: day) * 60)), icon: nil, trailing: model.state.dayGoals?[key] == nil ? "plus" : "pencil")
                }.buttonStyle(.plain)
                Divider().padding(.leading, 20)
                Button { memoText = model.state.plans?[key] ?? ""; memo = true } label: {
                    row((model.state.plans?[key]).flatMap { $0.isEmpty ? nil : $0 } ?? "やること(メモ)", icon: nil, trailing: (model.state.plans?[key] ?? "").isEmpty ? "plus" : "pencil")
                }.buttonStyle(.plain)
            }.background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
            if !future {
                label("勉強した時間")
                VStack(spacing: 0) {
                    row(liveTimeLabel(hours * 3600, model), icon: hours > 0 ? AnyView(HeatDog(color: StudyHeat.color(hours: hours) ?? model.timerTint, hours: hours).frame(width: 46, height: 46)) : nil, trailing: nil)
                    Divider().padding(.leading, 20)
                    Button { editLog = true } label: { row("記録を編集", icon: nil, trailing: "plus") }.buttonStyle(.plain)
                }.background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
            }
        }
        .sheet(isPresented: $editLog) { RecordEditorSheet(day: day) }
        .sheet(isPresented: $goal) { DayGoalSheet(day: day) }
        .alert("やること", isPresented: $memo) {
            TextField("例: 英単語を50個", text: $memoText)
            Button("保存") {
                let text = String(memoText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
                model.save { var plans = $0.plans ?? [:]; plans[key] = text.isEmpty ? nil : text; $0.plans = plans }
            }
            Button("キャンセル", role: .cancel) {}
        } message: { Text(day.formatted(.dateTime.month().day().locale(Locale(identifier: "ja_JP")))) }
    }
    func label(_ text: String) -> some View {
        HStack(spacing: 8) { Circle().fill(model.timerTint).frame(width: 10, height: 10); Text(text).font(.subheadline.bold()) }
            .foregroundStyle(Color.wanText).padding(.leading, 8).padding(.top, 6)
    }
    func row(_ text: String, icon: AnyView?, trailing: String?) -> some View {
        HStack(spacing: 12) {
            if let icon { icon }
            Text(text).font(.title3).foregroundStyle(Color.wanText).lineLimit(2)
            Spacer()
            if let trailing { Image(systemName: trailing).font(.title3.bold()).foregroundStyle(model.timerTint) }
        }.padding(.horizontal, 22).frame(minHeight: 64).contentShape(Rectangle())
    }
}

/// その日だけの目標
struct DayGoalSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    let day: Date
    @State private var minutes = 100
    var body: some View {
        let key = StudyState.dayKey(day)
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                GoalDog(minutes: minutes).frame(height: 170)
                RulerPicker(values: Array(stride(from: 0, through: 720, by: 5)), value: $minutes, label: { "\($0)" }, major: { $0 % 15 == 0 }, tint: model.timerTint)
                Text("分").font(.headline).foregroundStyle(Color.wanText).padding(.top, 20)
                Spacer()
                if model.state.dayGoals?[key] != nil {
                    Button("いつもの目標に戻す") {
                        model.save { var goals = $0.dayGoals ?? [:]; goals[key] = nil; $0.dayGoals = goals }
                        dismiss()
                    }.foregroundStyle(Color.wanText)
                }
                Button {
                    model.save { var goals = $0.dayGoals ?? [:]; goals[key] = minutes; $0.dayGoals = goals }
                    dismiss()
                } label: {
                    Text("決定").font(.title3.bold()).foregroundStyle(Color.themeAccent).frame(width: 200, height: 64).liquidGlass(Capsule(), tint: Color.themeAccent)
                }.padding(.bottom, 20)
            }
            .background(Color.focusBackground)
            .greenNavigationTitle(day.formatted(.dateTime.month().day().locale(Locale(identifier: "ja_JP"))) + "の目標")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } } }
            .onAppear { minutes = model.state.goalMinutes(on: day) }
        }
    }
}

/// 統計の上: 横にすべらせて日・週・月・年を選ぶ。どれもワンちゃんがその期間の目標メーター(選んだものは大きく)
struct MeterScroller: View {
    @EnvironmentObject var model: StudyModel
    var unit: Calendar.Component
    @Binding var selected: Date
    var thoughts: AnyView? = nil
    @State private var position: Int?
    @State private var swipeLook: DogLook?
    let cellWidth: CGFloat = 92
    var calendar: Calendar { .current }
    var en: Locale { Locale(identifier: "ja_JP") }
    var offsets: [Int] {
        switch unit {
        case .day: return Array(-120...0)
        case .weekOfYear: return Array(-52...0)
        case .month: return Array(-24...0)
        default: return Array(-5...0)
        }
    }
    func interval(_ offset: Int) -> DateInterval {
        let base = calendar.dateInterval(of: unit, for: Date())!.start
        return calendar.dateInterval(of: unit, for: calendar.date(byAdding: unit, value: offset, to: base)!)!
    }
    func ratio(_ range: DateInterval) -> Double {
        let goal = model.state.periodGoalMinutes(unit, start: range.start)
        guard goal > 0 else { return 0 }
        return min(1, studySeconds(visibleRecords(model.state), in: range) / Double(goal * 60))
    }
    var body: some View {
        VStack(spacing: 6) {
            Text(title(position ?? 0)).font(.title3.bold()).foregroundStyle(Color.wanText)
            if let thoughts { thoughts.padding(.horizontal, 20).padding(.top, 6) }
            GeometryReader { geo in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .bottom, spacing: 4) {
                        ForEach(offsets, id: \.self) { offset in
                            cell(offset).frame(width: cellWidth).id(offset)
                                .onTapGesture { withAnimation(.snappy) { position = offset } }
                        }
                    }.scrollTargetLayout()
                .environment(\.dogLook, swipeLook)
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $position, anchor: .center)
                .contentMargins(.horizontal, (geo.size.width - cellWidth) / 2, for: .scrollContent)
            }.frame(height: 210)
        }
        // 開いたとき・期間を切り替えたときは、いつも今日(今週・今月・今年)
        .onAppear { position = 0; selected = interval(0).start }
        .onChange(of: position) { old, new in
            // 動かした向きに、ワンちゃんが顔を向ける
            if let old, let new, old != new { swipeLook = DogLook(x: new > old ? 0.8 : -0.8, y: -0.1, at: Date()) }
            selected = interval(new ?? 0).start
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
    func title(_ offset: Int) -> String {
        let r = interval(offset)
        switch unit {
        case .day: return offset == 0 ? "今日・" + DayScroller.short(r.start) : offset == -1 ? "昨日・" + DayScroller.short(r.start) : DayScroller.short(r.start)
        case .weekOfYear:
            if offset == 0 { return "今週" }
            if offset == -1 { return "先週" }
            let end = calendar.date(byAdding: .day, value: -1, to: r.end)!
            let a = calendar.dateComponents([.month, .day], from: r.start), b = calendar.dateComponents([.month, .day], from: end)
            return "\(a.month ?? 0)/\(a.day ?? 0) – \(b.month ?? 0)/\(b.day ?? 0)"
        case .month: return r.start.formatted(.dateTime.month(.wide).year().locale(en))
        default: return r.start.formatted(.dateTime.year().locale(en))
        }
    }
    func label(_ offset: Int) -> String {
        let r = interval(offset)
        switch unit {
        case .day: return r.start.formatted(.dateTime.weekday(.narrow).locale(en))
        case .weekOfYear: let c = calendar.dateComponents([.month, .day], from: r.start); return "\(c.month ?? 0)/\(c.day ?? 0)"
        case .month: return r.start.formatted(.dateTime.month(.abbreviated).locale(en))
        default: return r.start.formatted(.dateTime.year().locale(en))
        }
    }
    @ViewBuilder func cell(_ offset: Int) -> some View {
        let isSelected = offset == (position ?? 0)
        let isNow = offset == 0
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            // 並んでいるワンちゃんは全部、同じ時計でそろって動く(出てくるときの動きはなし)
            Group {
                if unit != .day || studySeconds(visibleRecords(model.state), in: interval(offset)) > 0 {
                    FillDog(ratio: ratio(interval(offset)), hours: studySeconds(visibleRecords(model.state), in: interval(offset)) / 3600, reacts: isSelected, moves: true, intro: false)
                        .frame(width: isSelected ? 150 : 62, height: isSelected ? 150 : 62)
                } else { Color.clear.frame(width: 62, height: 62) }
            }.frame(width: cellWidth, height: 150, alignment: .bottom)
            Text(label(offset)).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(isSelected ? Color.themeCard : Color.wanText)
                .padding(.horizontal, unit == .day ? 0 : 8)
                .frame(minWidth: 32, minHeight: 32)
                .background(isSelected ? Color.wanText : .clear, in: Capsule())
                .overlay(Capsule().stroke(Color.wanText.opacity(isNow && !isSelected ? 0.6 : 0), lineWidth: 1.5))
        }
        .animation(.snappy, value: isSelected)
    }
}

/// 科目の内訳をワンちゃんの形で(下から科目ごとに色がつく。パイチャートのかわり)
struct DogPie: View {
    var parts: [(name: String, seconds: Double, color: Color)]
    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let total = max(1, parts.reduce(0) { $0 + $1.seconds })
            let cumulative = parts.indices.map { i in parts[...i].reduce(0) { $0 + $1.seconds } / total }
            ZStack {
                DogFace(tint: Color(UIColor.systemGray4), expression: parts.isEmpty ? .sleepy : .lookUp)
                ForEach(parts.indices.reversed(), id: \.self) { i in
                    DogFace(tint: parts[i].color, expression: .lookUp)
                        .mask(alignment: .bottom) { Rectangle().frame(height: FillDog.level(cumulative[i], height: h)) }
                }
            }
        }
    }
}


/// ワンちゃんが考えているふきだし(雲の形 + 下に小さい丸がふたつ)
struct ThoughtBubble<Content: View>: View {
    var tailLeading = true
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: tailLeading ? .leading : .trailing, spacing: 3) {
            content
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(Color.themeCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
            HStack(spacing: 3) {
                if !tailLeading { Spacer() }
                Circle().fill(Color.themeCard).frame(width: 12, height: 12).shadow(color: .black.opacity(0.05), radius: 3)
                    .offset(x: tailLeading ? 30 : -30)
                if tailLeading { Spacer() }
            }
            HStack {
                if !tailLeading { Spacer() }
                Circle().fill(Color.themeCard).frame(width: 7, height: 7)
                    .offset(x: tailLeading ? 44 : -44)
                if tailLeading { Spacer() }
            }
        }
    }
}

/// 統計: ワンちゃんの上に、目標・達成率・連続を考えているふきだしで出す
struct StatsThoughts: View {
    @EnvironmentObject var model: StudyModel
    var seconds: Double
    var goal: Double
    var streak: Int
    var longest: Double
    @State private var editing = false
    func metric(_ symbol: String, _ label: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2).foregroundStyle(model.timerTint)
            Text(label).font(.subheadline).foregroundStyle(Color.wanMuted)
            (Text(value).font(.title.bold()) + Text(unit).font(.subheadline.bold())).foregroundStyle(Color.wanText)
        }.frame(maxWidth: .infinity)
    }
    func thought(_ symbol: String, _ label: String, _ value: String, _ unit: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.themeAccent)
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.caption).foregroundStyle(Color.wanMuted)
                (Text(value).font(.title3.bold()) + Text(unit).font(.caption.bold())).foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }
    var body: some View {
        let ratio = goal > 0 ? min(1, seconds / goal) : 0
        VStack(spacing: 14) {
            Text(liveTimeLabel(seconds, model)).font(.system(size: 52, weight: .bold)).monospacedDigit().foregroundStyle(model.timerTint).lineLimit(1).minimumScaleFactor(0.5)
            Button { editing = true } label: {
                HStack(spacing: 8) {
                    Text("目標").font(.title3.bold())
                    Text(timeLabel(goal)).font(.title3.bold().monospacedDigit())
                    Image(systemName: "pencil.line").foregroundStyle(model.timerTint)
                }.foregroundStyle(Color.wanMuted)
            }.buttonStyle(.plain)
            HStack(spacing: 0) {
                metric("bolt", "連続", "\(streak)", "日")
                Divider().frame(height: 56)
                metric("chart.pie", "達成率", "\(Int(ratio * 100))", "%")
            }
        }
        .sheet(isPresented: $editing) { TargetEditorView() }
    }
}
