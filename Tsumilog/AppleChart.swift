import SwiftUI
import Charts

/// アップルのスクリーンタイムのような棒グラフの1本(のうちの1色ぶん)
struct BarPiece: Identifiable {
    var x: Date
    var series: String
    var value: Double
    var id: String { "\(x.timeIntervalSince1970)-\(series)" }
}
/// 勉強時間の合計に応じて、テーマの1色を濃くする。値は分。
func seriesColors(_ totals: [(String, Double)]) -> [String: Color] {
    var map: [String: Color] = [:]
    for item in totals { map[item.0] = StudyColorScale.shade(hours: item.1 / 60) }
    return map
}
func seriesTotals(_ pieces: [BarPiece]) -> [(String, Double)] {
    Dictionary(grouping: pieces, by: \.series).map { ($0.key, $0.value.reduce(0) { $0 + $1.value }) }.sorted { $0.1 > $1.1 }
}
func usageDuration(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    return "\(total / 3600)時間\(total / 60 % 60)分"
}

/// 棒グラフ(縦の点線・右の目盛り・平均の点線)。value は分
struct AppleBarChart: View {
    var pieces: [BarPiece]
    var unit: Calendar.Component
    var domain: ClosedRange<Date>
    var colors: [String: Color]
    var dim: (Date) -> Bool = { _ in false }
    var average: Double? = nil
    var stride: (Calendar.Component, Int)
    var format: Date.FormatStyle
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
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(Color.wanText.opacity(0.55))
                    .annotation(position: .trailing, alignment: .center) { Text("平均").font(.caption2).foregroundStyle(Color.wanText) }
            }
        }
        .chartXScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: .stride(by: stride.0, count: stride.1)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [2, 3])).foregroundStyle(Color.wanText.opacity(0.3))
                AxisValueLabel(format: format, centered: false).foregroundStyle(Color.wanText)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Color.wanText.opacity(0.2))
                AxisValueLabel { if let v = value.as(Double.self) { Text(v >= 120 ? "\(Int(v / 60))時間" : "\(Int(v))分").foregroundStyle(Color.wanText) } }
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
                    Text(usageDuration(item.1 * 60)).font(.title3).foregroundStyle(Color.wanText)
                }.frame(maxWidth: .infinity, alignment: i == 0 ? .leading : i == 2 ? .trailing : .center)
            }
        }
    }
}


/// カテゴリもテーマの1色の濃淡で見分ける。
func categoryColor(_ name: String) -> Color {
    let index = name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 7 }
    return StudyColorScale.shade(hours: Double(index + 2))
}
func categoryColors(_ names: [String]) -> [String: Color] {
    Dictionary(uniqueKeysWithValues: Set(names).map { ($0, categoryColor($0)) })
}
