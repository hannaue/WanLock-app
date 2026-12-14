import SwiftUI

/// その日の集中時間でワンちゃんの大きさを決める(30分〜12時間)
enum DogSize {
    static let steps: [(Double, String)] = [(0.5, "30m"), (1, "1h"), (3, "3h"), (6, "6h"), (8, "8h"), (10, "10h"), (12, "12h")]
    static func scale(hours: Double) -> CGFloat? {
        guard let i = steps.lastIndex(where: { hours >= $0.0 }) else { return nil }
        return 0.55 + CGFloat(i) * 0.13
    }
}

struct MonthGrid<Cell: View>: View {
    let month: Date
    let cell: (Date) -> Cell
    var cellHeight: CGFloat = 40
    init(month: Date, cellHeight: CGFloat = 40, @ViewBuilder cell: @escaping (Date) -> Cell) { self.month = month; self.cellHeight = cellHeight; self.cell = cell }
    var body: some View {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .month, for: month)!.start
        let lead = calendar.component(.weekday, from: start) - 1
        let count = calendar.range(of: .day, in: .month, for: month)!.count
        VStack(spacing: 12) {
            HStack {
                ForEach(0..<7, id: \.self) { i in
                    Text(["日", "月", "火", "水", "木", "金", "土"][i]).font(.subheadline).foregroundStyle(i == 0 ? Color.wanText : Color.wanMuted).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 6) {
                ForEach(0..<(lead + count), id: \.self) { i in
                    if i < lead { Color.clear.frame(height: cellHeight) }
                    else { cell(calendar.date(byAdding: .day, value: i - lead, to: start)!).frame(height: cellHeight) }
                }
            }
        }
    }
}

struct BlockLogView: View {
    @EnvironmentObject var model: StudyModel
    @State private var month = Date()
    @State private var mode = 0
    @State private var day: Date?
    @State private var info = false
    var calendar: Calendar { .current }
    var range: DateInterval { calendar.dateInterval(of: .month, for: month)! }
    var rows: [StudyRecord] { visibleRecords(model.state) }
    var days: [Date] {
        var result: [Date] = [], d = range.start
        while d < range.end && d <= Date() { result.append(d); d = calendar.date(byAdding: .day, value: 1, to: d)! }
        return result
    }
    func seconds(_ d: Date) -> Double { studySeconds(rows, in: calendar.dateInterval(of: .day, for: d)!) }
    func blocked(_ d: Date) -> Bool { (model.state.blockedDays ?? []).contains(StudyState.dayKey(d)) }
    func unblocks(_ d: Date) -> Int { (model.state.unblocks ?? []).filter { calendar.isDate($0.date, inSameDayAs: d) }.count }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("ブロックの記録").font(.largeTitle.bold())
                Spacer()
                Button { info = true } label: { Image(systemName: "info").font(.headline).frame(width: 44, height: 44).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 14)) }.accessibilityLabel("説明")
            }.padding(.horizontal, 22).padding(.top, 12)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(month.formatted(.dateTime.month(.wide).locale(Locale(identifier: "ja_JP")))).font(.title2.bold())
                    Text(month.formatted(.dateTime.year().locale(Locale(identifier: "ja_JP")))).font(.subheadline).foregroundStyle(Color.wanMuted)
                }
                Spacer()
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 48, height: 48).overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.wanText.opacity(0.3))) }.accessibilityLabel("前の月")
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 48, height: 48).overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.wanText.opacity(0.3))) }.disabled(range.contains(Date())).accessibilityLabel("次の月")
            }.padding(.horizontal, 22).padding(.vertical, 14)
            calendarPage
        }
        .sheet(item: Binding(get: { day.map { DayBox(date: $0) } }, set: { day = $0?.date })) { box in DayRecordsSheet(day: box.date) }
        .sheet(isPresented: $info) { BlockLogInfo() }
    }
    var calendarPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                sectionTitle("list.bullet.rectangle", "ブロックの記録", "今月のまとめ")
                let blockDays = days.filter(blocked)
                let focusDays = days.filter { seconds($0) > 0 }
                let met = days.filter { seconds($0) >= Double(model.state.goalMinutes(on: $0) * 60) && model.state.goalMinutes(on: $0) > 0 }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 26) {
                    stat("paperplane", "ブロックした日", "\(blockDays.count)", "日", .focusBlue)
                    stat("checkmark.circle", "パーフェクト", "\(blockDays.filter { unblocks($0) == 0 }.count)", "日", .focusBlue)
                    stat("lock.open", "解除", "\(days.reduce(0) { $0 + unblocks($1) })", "回", .focusBlue)
                    stat("calendar", "集中した日", "\(focusDays.count)", "日", model.timerTint)
                    stat("scope", "目標達成", "\(met.count)", "日", model.timerTint)
                    stat("clock", "集中時間", timeLabel(days.reduce(0) { $0 + seconds($1) }), "", model.timerTint)
                }.padding(.vertical, 24).padding(.horizontal, 8).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 24)).shadow(color: .black.opacity(0.06), radius: 12, y: 5)
                Text("パーフェクト = ブロックを一度も解除しなかった日").font(.caption).foregroundStyle(Color.wanMuted).frame(maxWidth: .infinity, alignment: .trailing)
                sectionTitle("clock", "時間帯ブロック", "ブロックした日")
                MonthGrid(month: month) { d in
                    Button { day = d } label: {
                        if blocked(d) { DogFace(tint: .focusBlue, expression: unblocks(d) == 0 ? .smug : .sulk).frame(width: 36, height: 36) }
                        else { dayNumber(d) }
                    }.buttonStyle(.plain)
                }.padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 24)).shadow(color: .black.opacity(0.06), radius: 12, y: 5)
            }.padding(20)
        }.contentMargins(.bottom, 110, for: .scrollContent)
    }
    func dayNumber(_ d: Date) -> some View {
        Text("\(calendar.component(.day, from: d))").font(.headline).foregroundStyle(d > Date() ? Color.wanText.opacity(0.4) : calendar.component(.weekday, from: d) == 1 ? Color.wanText : Color.wanText).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    func sectionTitle(_ symbol: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title).foregroundStyle(Color.themeAccent).frame(width: 40)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.title3); Text(sub).font(.subheadline).foregroundStyle(Color.wanMuted) }
        }
    }
    func stat(_ symbol: String, _ title: String, _ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title).foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(color)
            (Text(value).font(.title2.bold()) + Text(unit).font(.subheadline)).foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.5)
        }
    }
    func move(_ offset: Int) { month = calendar.date(byAdding: .month, value: offset, to: month)! }
}

struct DayBox: Identifiable { var date: Date; var id: Date { date } }

/// その日の集中の記録
struct DayRecordsSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    let day: Date
    var body: some View {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let rows = visibleRecords(model.state).filter { $0.start < end && $0.end > start }.sorted { $0.start > $1.start }
        let opened = (model.state.unblocks ?? []).filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
        NavigationStack {
            List {
                Section("集中") {
                    if rows.isEmpty { Text("記録はありません").foregroundStyle(Color.wanMuted) }
                    ForEach(rows) { row in
                        HStack {
                            Image(systemName: "tag").foregroundStyle(hexColor(model.state.tagColor(row.subject)))
                            VStack(alignment: .leading) {
                                Text(row.subject)
                                Text("\(row.start.formatted(date: .omitted, time: .shortened))–\(row.end.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(Color.wanMuted)
                            }
                            Spacer()
                            Text(timeLabel(row.seconds))
                            Image(systemName: row.completed ? "checkmark.circle" : "circle.lefthalf.filled").foregroundStyle(row.completed ? model.timerTint : .gray)
                        }
                    }
                }
                if !opened.isEmpty {
                    Section("ブロックの解除") {
                        ForEach(opened) { e in HStack { Text(e.date.formatted(date: .omitted, time: .shortened)); Spacer(); Text(timeLabel(Double(e.minutes * 60))) } }
                    }
                }
            }.foregroundStyle(Color.wanText)
                .greenNavigationTitle(day.formatted(.dateTime.month().day().weekday().locale(Locale(identifier: "ja_JP"))))
                .toolbar { Button("閉じる") { dismiss() } }
        }.presentationDetents([.medium, .large])
    }
}

/// 記録のページの説明
struct BlockLogInfo: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("ブロックの記録").font(.title2.bold()).padding(.top, 28)
            Label("ブロックした日: 時間帯ブロックや集中でアプリをブロックした日", systemImage: "paperplane")
            Label("パーフェクト: ブロックを一度も解除しなかった日", systemImage: "checkmark.circle")
            Label("解除: ブロック画面から「ちょっとだけ使う」をした回数", systemImage: "lock.open")
            Label("カレンダー: 解除しなかった日は ふつう、解除した日は すねる 顔", systemImage: "calendar")
            Spacer()
            Button("閉じる") { dismiss() }.font(.headline).frame(maxWidth: .infinity).padding(.bottom, 16)
        }.padding(.horizontal, 24).foregroundStyle(Color.wanText).presentationDetents([.medium])
    }
}

/// 勉強した量で色が変わる(見本の色だけを使う: 白っぽい灰色 → 水色 → 青 → 緑 → 黄緑 → 黄 → オレンジ → むらさき → 黒)
enum StudyHeat {
    private static let raw: [(Double, Int, Int, Int)] = [
        (0, 0xE2, 0xEA, 0xF1), (0.5, 0x96, 0xE0, 0xFF), (1, 0x31, 0xB0, 0xFF), (2, 0x2D, 0xB5, 0x68), (3, 0xB6, 0xD3, 0x44),
        (4, 0xFF, 0xCF, 0x33), (5, 0xFF, 0xA2, 0x27), (7, 0xB9, 0x4F, 0xD9), (10, 0x15, 0x15, 0x19),
    ]
    /// 白をまぜて淡くする(0 = そのまま、1 = まっ白)
    private static let paleness = 0.0
    private static func pale(_ v: Int) -> Double { let c = Double(v) / 255; return c + (1 - c) * paleness }
    static let stops: [(hours: Double, r: Double, g: Double, b: Double)] = raw.map { (hours: $0.0, r: pale($0.1), g: pale($0.2), b: pale($0.3)) }
    /// 勉強しなかった日(すぎた日)の色。見本と同じ白っぽい灰色
    static let rest = Color(red: 0xE2 / 255.0, green: 0xEA / 255.0, blue: 0xF1 / 255.0)
    /// カレンダーの1日の色: 勉強した日は虹色、勉強しなかったすぎた日は灰色、今日とこれからの日は nil
    static func dayColor(hours: Double, on day: Date) -> Color? {
        if let c = color(hours: hours) { return c }
        return day < Calendar.current.startOfDay(for: Date()) ? rest : nil
    }
    static let labels: [(Double, String)] = [(0, "0分"), (2, "2h"), (4, "4h"), (7, "7h"), (10, "10h+")]
    /// 色の見本で、いちばん右の段(10時間〜)の終わり
    static let legendEnd = 11.0
    /// 少しでも勉強した日は色をつける(しなかった日は nil)。
    /// あいだの色は混ぜない(混ぜるとにごるので)。その時間をこえた段の、すっきりした色にする
    static func color(hours: Double) -> Color? {
        guard hours > 0 else { return nil }
        let stop = stops.last { hours >= $0.hours } ?? stops[0]
        return Color(red: stop.r, green: stop.g, blue: stop.b)
    }
    /// 科目ごとのグラフの色(同じ虹色から、見分けやすい順に)
    private static let subjectRaw: [(Int, Int, Int)] = [(0x31, 0xB0, 0xFF), (0x2D, 0xB5, 0x68), (0xFF, 0xCF, 0x33), (0xFF, 0xA2, 0x27), (0xB9, 0x4F, 0xD9), (0x96, 0xE0, 0xFF), (0xB6, 0xD3, 0x44)]
    static let subjectPalette: [Color] = subjectRaw.map { Color(red: pale($0.0), green: pale($0.1), blue: pale($0.2)) }
    static func subjectColors(_ totals: [(String, Double)]) -> [String: Color] {
        var map: [String: Color] = [:]
        for (i, item) in totals.sorted(by: { $0.1 > $1.1 }).prefix(subjectPalette.count).enumerated() { map[item.0] = subjectPalette[i] }
        return map
    }
    static var gradient: LinearGradient {
        // 色は混ぜずに、段ごとにくっきり分ける(カレンダーのワンちゃんと同じ色だけが並ぶように)
        var list: [Gradient.Stop] = []
        for (i, s) in stops.enumerated() {
            let c = Color(red: s.r, green: s.g, blue: s.b)
            let end = i + 1 < stops.count ? stops[i + 1].hours : legendEnd
            list.append(.init(color: c, location: s.hours / legendEnd))
            list.append(.init(color: c, location: end / legendEnd))
        }
        return LinearGradient(stops: list, startPoint: .leading, endPoint: .trailing)
    }
}

/// カレンダーの日のワンちゃん(たくさん勉強した日ほど、うれしい顔)
struct HeatDog: View {
    var color: Color
    var hours: Double
    /// 出てくるときの動き(カレンダーのようにたくさん並ぶときは、重いので動かさない)
    var intro = true
    var body: some View {
        // 目標の時間を決めるときのワンちゃんと同じ顔
        DogFace(tint: color, expression: Self.face(hours: hours), intro: intro)
    }
    /// その日の勉強時間ごとの表情。その時間をこえたらこの顔
    static let steps: [(Double, DogExpression)] = [
        (0, .strain), (0.5, .browRaise), (1, .normal), (1.5, .lookUp), (2, .smirk), (3, .paws),
        (4, .sparkle), (5, .sleepy), (6, .shy), (8, .cool), (10, .love),
    ]
    static func face(hours: Double) -> DogExpression {
        if hours <= 0 { return .strainHard }
        return steps.last { hours >= $0.0 }?.1 ?? .strain
    }
}

/// 色の見本(グラデーション)
struct HeatLegend: View {
    var body: some View {
        VStack(spacing: 4) {
            Capsule().fill(StudyHeat.gradient).frame(height: 12)
            GeometryReader { geo in
                ForEach(StudyHeat.labels, id: \.1) { item in
                    Text(item.1).font(.caption2).foregroundStyle(Color.wanText).fixedSize()
                        .position(x: min(geo.size.width - 22, max(14, geo.size.width * item.0 / StudyHeat.legendEnd)), y: 8)
                }
            }.frame(height: 16)
        }
    }
}
