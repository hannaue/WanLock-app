import SwiftUI
import Charts

/// アップルのスクリーンタイムのような棒グラフの1本(のうちの1色ぶん)
struct BarPiece: Identifiable {
    var x: Date
    var series: String
    var value: Double
    var id: String { "\(x.timeIntervalSince1970)-\(series)" }
}
/// 多い順に3つまでテーマの色(こい・ふつう・うすい)、のこりは灰色
func seriesColors(_ totals: [(String, Double)]) -> [String: Color] {
    var map: [String: Color] = [:]
    for (i, item) in totals.sorted(by: { $0.1 > $1.1 }).prefix(3).enumerated() { map[item.0] = Color.themeShades[i] }
    return map
}
func seriesTotals(_ pieces: [BarPiece]) -> [(String, Double)] {
    Dictionary(grouping: pieces, by: \.series).map { ($0.key, $0.value.reduce(0) { $0 + $1.value }) }.sorted { $0.1 > $1.1 }
}
/// 「9時間」「12時間30分」「33分」(スクリーンタイムと同じ書き方)
func jaDuration(_ seconds: Double) -> String {
    let total = max(0, Int(seconds)) / 60
    let h = total / 60, m = total % 60
    if h > 0 { return m > 0 ? "\(h)時間\(m)分" : "\(h)時間" }
    return "\(m)分"
}
func usageDuration(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    if total < 3600 { return String(format: "%02d:%02d", total / 60, total % 60) }
    return String(format: "%02d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
}

/// 棒グラフ(縦の点線・右の目盛り・平均の点線)。value は分
struct AppleBarChart: View {
    var pieces: [BarPiece]
    var unit: Calendar.Component
    var domain: ClosedRange<Date>
    var colors: [String: Color]
    var dim: (Date) -> Bool = { _ in false }
    var average: Double? = nil
    var averageColor: Color = Color.wanMuted
    var stride: (Calendar.Component, Int)
    var format: Date.FormatStyle
    /// 下の目盛りの文字を自分で決めたいとき(「午前6時」など)
    var label: ((Date) -> String)? = nil
    var height: CGFloat = 160
    var body: some View {
        // 色を積む順番を、どの棒でも同じにする(多いものが下。その他はいちばん上)
        let rank = Dictionary(uniqueKeysWithValues: seriesTotals(pieces).enumerated().map { ($0.element.0, $0.offset) })
        let ordered = pieces.sorted {
            let a = $0.series.contains("その他") || $0.series.lowercased().contains("other") ? Int.max : (rank[$0.series] ?? 0)
            let b = $1.series.contains("その他") || $1.series.lowercased().contains("other") ? Int.max : (rank[$1.series] ?? 0)
            return a != b ? a < b : $0.x < $1.x
        }
        Chart {
            ForEach(ordered) { p in
                BarMark(x: .value("時", p.x, unit: unit), y: .value("分", p.value), width: .ratio(0.55))
                    .foregroundStyle(dim(p.x) ? Color.themeOther : (colors[p.series] ?? Color.themeOther))
                    .cornerRadius(5)
            }
            if let average, average > 0 {
                RuleMark(y: .value("平均", average))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(averageColor)
                    .annotation(position: .trailing, alignment: .center) { Text("平均").font(.caption2).foregroundStyle(averageColor) }
            }
        }
        .chartXScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: .stride(by: stride.0, count: stride.1)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [2, 3])).foregroundStyle(Color.wanText.opacity(0.3))
                AxisValueLabel(centered: false) {
                    if let d = value.as(Date.self) { Text(label?(d) ?? d.formatted(format)).foregroundStyle(Color.wanMuted) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Color.wanText.opacity(0.2))
                AxisValueLabel { if let v = value.as(Double.self) { Text(v <= 0 ? "0" : v >= 120 ? "\(Int(v / 60))時間" : "\(Int(v))分").foregroundStyle(Color.wanMuted) } }
            }
        }
        .frame(height: height)
    }
}

/// グラフの下の「名前と時間」(3列)
struct SeriesLegend: View {
    var totals: [(String, Double)]
    var colors: [String: Color]
    var body: some View {
        HStack(alignment: .top) {
            ForEach(Array(totals.prefix(3).enumerated()), id: \.offset) { i, item in
                VStack(alignment: i == 0 ? .leading : i == 2 ? .trailing : .center, spacing: 4) {
                    Text(item.0).font(.headline).foregroundStyle(colors[item.0] ?? Color.wanText).lineLimit(1).minimumScaleFactor(0.6)
                    Text(jaDuration(item.1 * 60)).font(.title3).foregroundStyle(Color.wanText)
                }.frame(maxWidth: .infinity, alignment: i == 0 ? .leading : i == 2 ? .trailing : .center)
            }
        }
    }
}


/// スクリーンタイムのカテゴリは、いつも同じ色(アップルのスクリーンタイムと同じ考え方。順位で色が変わらない)
func categoryColor(_ name: String) -> Color {
    let n = name.lowercased()
    func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
    if has("social", "ソーシャル") { return Color(red: 0.35, green: 0.78, blue: 0.86) }
    if has("productivity", "仕事効率", "finance", "ファイナンス") { return Color(red: 0.23, green: 0.51, blue: 0.96) }
    if has("entertainment", "エンターテインメント") { return Color(red: 0.96, green: 0.58, blue: 0.24) }
    if has("game", "ゲーム") { return Color(red: 0.62, green: 0.42, blue: 0.93) }
    if has("creativ", "クリエイティブ", "クリエイティビティ") { return Color(red: 0.93, green: 0.40, blue: 0.62) }
    if has("education", "教育") { return Color(red: 0.30, green: 0.75, blue: 0.45) }
    if has("reading", "information", "情報", "読書") { return Color(red: 0.70, green: 0.55, blue: 0.40) }
    if has("health", "fitness", "ヘルスケア", "フィットネス") { return Color(red: 0.93, green: 0.33, blue: 0.33) }
    if has("shopping", "food", "ショッピング", "フード") { return Color(red: 0.95, green: 0.78, blue: 0.20) }
    if has("travel", "旅行") { return Color(red: 0.25, green: 0.75, blue: 0.72) }
    if has("utilit", "ユーティリティ") { return Color(red: 0.45, green: 0.55, blue: 0.70) }
    if has("other", "その他") { return Color(UIColor.systemGray2) }
    // 知らないカテゴリは、名前から毎回同じ色を決める
    let palette: [Color] = [.teal, .indigo, .mint, .brown, .cyan, .pink]
    let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
    return palette[abs(sum) % palette.count]
}
func categoryColors(_ names: [String]) -> [String: Color] {
    var map: [String: Color] = [:]
    for name in Set(names) { map[name] = categoryColor(name) }
    return map
}
