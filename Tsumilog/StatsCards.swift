import SwiftUI

/// 目標の達成メーター(半円の中にワンちゃん)
struct GoalGaugeCard: View {
    @EnvironmentObject var model: StudyModel
    var seconds: Double
    var goal: Double
    var streak: Int
    var longest: Double
    var title: String
    var day: Date = Date()
    var showDog = true
    @State private var editing = false
    @State private var editLog = false
    var body: some View {
        let ratio = goal > 0 ? min(1, seconds / goal) : 0
        VStack(spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "target").font(.title).foregroundStyle(Color.themeAccent).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("目標").font(.title3.bold()).foregroundStyle(Color.themeAccent)
                    Text(title).font(.subheadline).foregroundStyle(Color.wanMuted)
                }
                Spacer()
                Button { editLog = true } label: {
                    Label("記録を編集", systemImage: "pencil.line").font(.subheadline.bold()).foregroundStyle(Color.themeAccent)
                        .padding(.horizontal, 16).padding(.vertical, 12).liquidGlass(Capsule(), tint: Color.themeAccent)
                }
            }
            // ワンちゃんがメーター: 目標に近づくほど、下から色がたまっていく
            if showDog { FillDog(ratio: ratio).frame(width: 190, height: 190).lookOnTap { model.tapDog() } }
            Text(timeLabel(seconds)).font(.system(size: 44, weight: .bold)).monospacedDigit().foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.5)
            HStack(spacing: 10) {
                Text("目標").font(.headline).foregroundStyle(Color.wanMuted)
                Text(timeLabel(goal)).font(.headline.monospacedDigit()).foregroundStyle(Color.wanMuted)
                Button { editing = true } label: { Image(systemName: "pencil.line").foregroundStyle(model.timerTint) }.accessibilityLabel("目標を変える")
            }
            HStack(spacing: 0) {
                metric("chart.pie", "達成率", "\(Int(ratio * 100))", "%")
                Divider().frame(height: 50)
                metric("bolt", "連続", "\(streak)", "日")
                Divider().frame(height: 50)
                metric("clock", "最長", timeLabel(longest), "")
            }
        }.padding(22).background(Color.themeCard, in: RoundedRectangle(cornerRadius: 26))
            .sheet(isPresented: $editing) { TargetEditorView() }
            .sheet(isPresented: $editLog) { RecordEditorSheet(day: day) }
    }
    func metric(_ symbol: String, _ label: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.focusBlue.opacity(0.7))
            Text(label).font(.caption).foregroundStyle(Color.wanMuted)
            (Text(value).font(.title.bold()) + Text(unit).font(.subheadline)).foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.5)
        }.frame(maxWidth: .infinity)
    }
}

/// 月のカレンダー(集中した時間が長い日ほど濃い色)
struct HeatmapCard: View {
    @EnvironmentObject var model: StudyModel
    var month: Date
    var rows: [StudyRecord]
    var title = "集中カレンダー"
    static let levels: [(Double, String)] = [(0, "0+"), (1, "1+"), (3, "3+"), (5, "5+"), (7, "7+")]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "calendar").font(.title).foregroundStyle(Color.themeAccent).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3)
                    Text(month.formatted(.dateTime.year().month().locale(Locale(identifier: "ja_JP")))).font(.subheadline).foregroundStyle(Color.wanMuted)
                }
            }
            MonthGrid(month: month, cellHeight: 52) { d in
                let hours = studySeconds(rows, in: Calendar.current.dateInterval(of: .day, for: d)!) / 3600
                if let color = StudyHeat.dayColor(hours: hours, on: d) { HeatDog(color: color, hours: hours, intro: false).frame(width: 48, height: 48) }
                else {
                    Text("\(Calendar.current.component(.day, from: d))").font(.subheadline.bold())
                        .foregroundStyle(d > Date() ? Color.wanText.opacity(0.4) : Color.wanText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            HeatLegend()
        }.padding(20).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 24)).shadow(color: .black.opacity(0.06), radius: 12, y: 5)
    }
}

/// 集中のデータ(アイコン・名前・数字が3つずつ並ぶ)
struct FocusDataCard: View {
    @EnvironmentObject var model: StudyModel
    @State private var editLog = false
    var rows: [StudyRecord]
    var range: DateInterval
    var streak: Int
    var title: String
    var unit: Calendar.Component = .day
    var calendar: Calendar { .current }
    var body: some View {
        var days: [Date] = []
        var d = range.start
        while d < range.end && d <= Date() { days.append(d); d = calendar.date(byAdding: .day, value: 1, to: d)! }
        let inside = rows.filter { $0.start < range.end && $0.end > range.start }
        let blocked = Set(model.state.blockedDays ?? [])
        let blockDays = days.filter { blocked.contains(StudyState.dayKey($0)) }.count
        let unblocks = (model.state.unblocks ?? []).filter { range.contains($0.date) }.count
        let focusDays = days.filter { studySeconds(rows, in: calendar.dateInterval(of: .day, for: $0)!) > 0 }.count
        let met = days.filter { day in
            let goal = Double(model.state.goalMinutes(on: day) * 60)
            return goal > 0 && studySeconds(rows, in: calendar.dateInterval(of: .day, for: day)!) >= goal
        }.count
        return VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(systemName: "chart.bar").font(.title).foregroundStyle(Color.themeAccent).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) { Text("集中のデータ").font(.title3); Text(title).font(.subheadline).foregroundStyle(Color.wanMuted) }
                Spacer()
                Button { editLog = true } label: {
                    Label("記録を編集", systemImage: "pencil.line").font(.subheadline.bold()).foregroundStyle(Color.themeAccent)
                        .padding(.horizontal, 14).padding(.vertical, 10).liquidGlass(Capsule(), tint: Color.themeAccent)
                }
            }
            Grid(horizontalSpacing: 8, verticalSpacing: 24) {
                GridRow {
                    badge("paperplane", "ブロックした日", "\(blockDays)", "日")
                    badge("calendar", "集中した日", "\(focusDays)", "日")
                    badge("scope", "目標達成", "\(met)", "日")
                }
                GridRow {
                    badge("clock", "集中時間", liveTimeLabel(studySeconds(rows, in: range), model), "")
                    badge("timer", "最長", timeLabel(inside.map(\.seconds).max() ?? 0), "")
                    // 途中でやめた回数と、ブロックを解除した回数の合計
                    badge("xmark.circle", "やめた・解除", "\(inside.filter { !$0.completed }.count + unblocks)", "回")
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.focusCard, in: RoundedRectangle(cornerRadius: 24))
        .sheet(isPresented: $editLog) { RecordEditorSheet(day: min(Date(), range.start)) }
    }
    func badge(_ symbol: String, _ label: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.themeAccent)
            Text(label).font(.caption.bold()).foregroundStyle(Color.themeAccent).lineLimit(1).minimumScaleFactor(0.7)
            (Text(value).font(.title2.bold()) + Text(unit).font(.subheadline)).foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.5)
        }.frame(maxWidth: .infinity)
    }
}

/// 集中の推移(アップルのスクリーンタイムと同じ形。Week / Day を切り替え、‹ › で前後の週や日へ)
struct StudyTrendCard: View, Equatable {
    static func == (a: StudyTrendCard, b: StudyTrendCard) -> Bool {
        a.rows == b.rows && a.period == b.period && a.date == b.date && a.range == b.range && a.theme == b.theme && a.durationColors == b.durationColors
    }
    var rows: [StudyRecord]
    var period: Int = 0
    var date: Date = Date()
    var range: DateInterval? = nil
    /// 色が変わったら描き直すため
    var theme: String? = nil
    /// 棒を、勉強した時間の長さで濃淡にぬる(カレンダーと同じ色)。科目では分けない
    var durationColors = true
    @State private var week = false
    @State private var day = Calendar.current.startOfDay(for: Date())
    var calendar: Calendar { .current }
    var en: Locale { Locale(identifier: "ja_JP") }
    func pieces(_ starts: [Date], _ unit: Calendar.Component) -> [BarPiece] {
        starts.flatMap { start -> [BarPiece] in
            let interval = DateInterval(start: start, end: calendar.date(byAdding: unit, value: 1, to: start)!)
            return Dictionary(grouping: rows, by: \.subject).compactMap { subject, list in
                let minutes = studySeconds(list, in: interval) / 60
                return minutes > 0 ? BarPiece(x: start, series: subject, value: minutes) : nil
            }
        }
    }
    func days(_ interval: DateInterval) -> [Date] {
        var result: [Date] = [], d = interval.start
        while d < interval.end { result.append(d); d = calendar.date(byAdding: .day, value: 1, to: d)! }
        return result
    }
    var weekInterval: DateInterval { calendar.dateInterval(of: .weekOfYear, for: day)! }
    /// 1本の棒を1色にまとめて、その日の合計時間の色をつける(Day の棒は、その日の合計の色)
    func durationBars(_ pieces: [BarPiece], dayColor: Color?) -> (pieces: [BarPiece], colors: [String: Color]) {
        var colors: [String: Color] = [:]
        let bars = Dictionary(grouping: pieces, by: \.x).map { x, list -> BarPiece in
            let total = list.reduce(0) { $0 + $1.value }
            let key = "\(x.timeIntervalSince1970)"
            colors[key] = dayColor ?? StudyHeat.color(hours: total / 60) ?? Color.themeAccent
            return BarPiece(x: x, series: key, value: total)
        }
        return (bars, colors)
    }
    var body: some View {
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: Date())!
        let wk = weekInterval
        let weekPieces = pieces(days(wk), .day)
        let colors = StudyHeat.subjectColors(seriesTotals(weekPieces))
        let elapsedDays = max(1, days(wk).filter { $0 <= Date() }.count)
        let weekTotal = weekPieces.reduce(0) { $0 + $1.value }
        let lastWeek = DateInterval(start: calendar.date(byAdding: .day, value: -7, to: wk.start)!, end: wk.start)
        let lastTotal = pieces(days(lastWeek), .day).reduce(0) { $0 + $1.value }
        let dayInterval = calendar.dateInterval(of: .day, for: day)!
        let hourPieces = pieces((0..<24).map { calendar.date(byAdding: .hour, value: $0, to: dayInterval.start)! }, .hour)
        let dayTotal = hourPieces.reduce(0) { $0 + $1.value }
        let perDay = Dictionary(grouping: weekPieces, by: \.x).map { $0.value.reduce(0) { $0 + $1.value } }
        let average = perDay.isEmpty ? nil : perDay.reduce(0, +) / Double(perDay.count)
        VStack(alignment: .leading, spacing: 16) {
            if !durationColors { Label("科目の内訳", systemImage: "chart.bar.xaxis").font(.headline) }
            Picker("表示", selection: $week) { Text("週").tag(true); Text("日").tag(false) }.pickerStyle(.segmented)
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").font(.subheadline.bold()).foregroundStyle(.white).frame(width: 30, height: 30).background(Color.themeAccent, in: Circle()) }
                Spacer()
                Text(week ? (wk.start == thisWeek.start ? "今週" : wk.start == calendar.date(byAdding: .day, value: -7, to: thisWeek.start)! ? "先週" : weekText(wk)) : dayText(day)).font(.headline)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.white).frame(width: 30, height: 30).background(canGoNext ? Color.themeAccent : Color(UIColor.systemGray3), in: Circle()) }
                    .disabled(!canGoNext)
            }
            if week {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("1日平均").font(.subheadline).foregroundStyle(Color.wanMuted)
                        Text(timeLabel(weekTotal * 60 / Double(elapsedDays))).font(.system(size: 40, weight: .regular)).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Spacer()
                    if lastTotal > 0 {
                        let change = (weekTotal - lastTotal) / lastTotal * 100
                        Label("\(Int(abs(change).rounded()))%（先週比）", systemImage: change >= 0 ? "arrow.up.circle" : "arrow.down.circle")
                            .font(.subheadline).foregroundStyle(Color.wanMuted)
                    }
                }
            } else {
                Text(timeLabel(dayTotal * 60)).font(.system(size: 40, weight: .regular)).lineLimit(1).minimumScaleFactor(0.6)
            }
            // Day は時間ごとのグラフだけ、Week は曜日ごとのグラフだけ
            if durationColors {
                let bars = week ? durationBars(weekPieces, dayColor: nil) : durationBars(hourPieces, dayColor: StudyHeat.color(hours: dayTotal / 60))
                if week {
                    AppleBarChart(pieces: bars.pieces, unit: .day, domain: wk.start...wk.end, colors: bars.colors, average: average,
                                  stride: (.day, 1), format: .dateTime.weekday(.narrow).locale(en), height: 160)
                } else {
                    AppleBarChart(pieces: bars.pieces, unit: .hour, domain: dayInterval.start...dayInterval.end, colors: bars.colors,
                                  stride: (.hour, 6), format: .dateTime.hour().locale(en), height: 140)
                }
                if bars.pieces.isEmpty { Text("この期間の記録はありません").font(.subheadline).foregroundStyle(Color.wanMuted) }
                HeatLegend()
            } else if week {
                AppleBarChart(pieces: weekPieces, unit: .day, domain: wk.start...wk.end, colors: colors, average: average,
                              stride: (.day, 1), format: .dateTime.weekday(.narrow).locale(en), height: 160)
            } else {
                AppleBarChart(pieces: hourPieces, unit: .hour, domain: dayInterval.start...dayInterval.end, colors: colors,
                              stride: (.hour, 6), format: .dateTime.hour().locale(en), height: 140)
            }
            if !durationColors {
                let shown = seriesTotals(week ? weekPieces : hourPieces)
                if shown.isEmpty { Text("この期間の記録はありません").font(.subheadline).foregroundStyle(Color.wanMuted) }
                else { SeriesLegend(totals: shown, colors: colors) }
            }
            Divider()
            HStack { Text("合計集中時間"); Spacer(); Text(timeLabel((week ? weekTotal : dayTotal) * 60)).foregroundStyle(Color.wanMuted) }.font(.title3)
        }
        .foregroundStyle(Color.wanText)
        .padding(20).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 28))
        .onAppear { day = calendar.startOfDay(for: date) }
        .onChange(of: date) { _, new in day = calendar.startOfDay(for: new) }
    }
    var canGoNext: Bool {
        week ? weekInterval.end <= Date() : !calendar.isDateInToday(day)
    }
    func move(_ step: Int) {
        withAnimation(.snappy) {
            day = calendar.date(byAdding: week ? .weekOfYear : .day, value: step, to: day)!
            if day > Date() { day = calendar.startOfDay(for: Date()) }
        }
    }
    func dayText(_ d: Date) -> String {
        calendar.isDateInToday(d) ? "今日" : calendar.isDateInYesterday(d) ? "昨日" : DayScroller.short(d)
    }
    func weekText(_ w: DateInterval) -> String {
        let end = calendar.date(byAdding: .day, value: -1, to: w.end)!
        let a = calendar.dateComponents([.month, .day], from: w.start), b = calendar.dateComponents([.month, .day], from: end)
        return "\(a.month ?? 0)/\(a.day ?? 0) – \(b.month ?? 0)/\(b.day ?? 0)"
    }
}

/// 集中の記録を、あとから足したり消したりする
struct RecordEditorSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    let day: Date
    @State private var subject = ""
    @State private var start = Date()
    @State private var minutes = 25
    var body: some View {
        let dayStart = Calendar.current.startOfDay(for: day)
        let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: dayStart)!
        let rows = model.state.records.filter { $0.start < dayEnd && $0.end > dayStart }.sorted { $0.start < $1.start }
        NavigationStack {
            Form {
                Section("この日の記録") {
                    if rows.isEmpty { Text("記録はありません") }
                    ForEach(rows) { row in
                        HStack {
                            Image(systemName: "tag").foregroundStyle(hexColor(model.state.tagColor(row.subject)))
                            VStack(alignment: .leading) {
                                Text(row.subject)
                                Text("\(row.start.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ja_JP"))))〜\(row.end.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ja_JP"))))").font(.caption)
                            }
                            Spacer()
                            Text(timeLabel(row.seconds))
                        }
                    }.onDelete { offsets in
                        let ids = offsets.map { rows[$0].id }
                        model.save { $0.records.removeAll { ids.contains($0.id) } }
                    }
                }
                Section {
                    Picker("科目", selection: $subject) { ForEach(model.state.tagList) { Text($0.name).tag($0.name) } }
                    DatePicker("始めた時刻", selection: $start, in: dayStart...min(dayEnd, Date()), displayedComponents: .hourAndMinute)
                    Stepper(timeLabel(Double(minutes * 60)), value: $minutes, in: 1...720, step: 5)
                    Button("記録を足す") {
                        let end = min(start.addingTimeInterval(Double(minutes * 60)), Date())
                        guard end > start else { return }
                        model.save { $0.records.append(StudyRecord(id: UUID(), start: start, end: end, subject: subject.isEmpty ? "勉強" : subject, completed: true)) }
                    }
                } header: { Text("記録を足す") } footer: { Text("左にスワイプすると記録を消せます。") }
            }
            .foregroundStyle(Color.wanText).tint(Color.themeAccent)
            .scrollContentBackground(.hidden).background(Color.focusBackground)
            .greenNavigationTitle(day.formatted(.dateTime.month().day().locale(Locale(identifier: "ja_JP"))) + "の記録")
            .toolbar { Button("完了") { dismiss() } }
            .onAppear {
                subject = model.state.subject
                let base = Calendar.current.isDateInToday(day) ? Date().addingTimeInterval(-1500) : Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
                start = max(dayStart, base)
            }
        }
    }
}

/// ワンちゃんのメーター。灰色のワンちゃんに、下からテーマの色がたまっていく。目標を達成すると全身が色になり、表情も変わる
struct FillDog: View {
    @EnvironmentObject var model: StudyModel
    var ratio: Double
    var hours: Double? = nil
    /// タップなど、その場の反応を出すか
    var reacts = true
    /// 息をするなどの動きをするか(指定しなければ reacts と同じ)
    var moves: Bool? = nil
    /// 出てくるときの、ぽよんとした動き
    var intro = true
    /// 色がたまる高さ。体は絵の下から約9%〜81%にある(DogSpec.body の形から計算)
    static func level(_ ratio: Double, height h: CGFloat) -> CGFloat {
        ratio >= 0.999 ? h : h * (0.09 + 0.72 * max(0, min(1, ratio)))
    }
    var face: DogExpression {
        if reacts, let reaction = model.dogReaction { return reaction }
        // 反応がないときは、目標の進み具合で決める
        return progressFace
    }
    /// 目標の進み具合(0〜1)ごとの表情。上から順に、その割合をこえたらこの顔
    static let steps: [(Double, DogExpression)] = [
        (0, .strain), (0.10, .browRaise), (0.25, .normal), (0.40, .lookUp), (0.50, .smirk),
        (0.65, .paws), (0.75, .sparkle), (0.90, .sleepy), (1.0, .shy),
    ]
    var progressFace: DogExpression {
        // 0%はくやしい(ぐぬぬ) → 上がるほど、うれしい顔に
        if ratio <= 0 { return .strainHard }
        return Self.steps.last { ratio >= $0.0 }?.1 ?? .strain
    }
    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let filled = Self.level(ratio, height: h)
            // 灰色と色つきの2匹を重ねる(同じ時計で動くので、ずれない)
            ZStack {
                DogFace(tint: Color(UIColor.systemGray4), animated: moves ?? reacts, expression: face, intro: intro)
                DogFace(tint: hours.map { StudyColorScale.shade(hours: $0) } ?? model.timerTint, animated: moves ?? reacts, expression: face, intro: intro)
                    .mask(alignment: .bottom) { Rectangle().frame(height: filled) }
            }
            .animation(.easeInOut(duration: 0.8), value: ratio)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("目標の\(Int(ratio * 100))%")
    }
}
