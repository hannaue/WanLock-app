import SwiftUI

/// 初回案内・ホーム・設定で同じ選択肢を使う。
struct HomeSummaryOptions: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        VStack(spacing: 12) {
                ForEach(HomeSummary.allCases) { option in
                    let selected = model.state.selectedHomeSummary == option
                    Button {
                        model.save { $0.homeSummary = option; $0.homeChoiceConfirmed = true }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: option.symbol).font(.title2).frame(width: 32)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(option.title).font(.headline)
                                Text(option.detail).font(.subheadline).foregroundStyle(Color.wanMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        }
                        .foregroundStyle(Color.wanText).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .background(selected ? model.timerTint.opacity(0.14) : Color.focusCard, in: RoundedRectangle(cornerRadius: 24))
                        .overlay(RoundedRectangle(cornerRadius: 24).stroke(selected ? model.timerTint : Color(UIColor.systemGray4), lineWidth: selected ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("home-summary-" + option.rawValue)
                }
        }.padding(3)
    }
}

/// グラフの位置で選べる、小さな初回案内。選ばずに閉じることもできる。
struct HomeChoiceCard: View {
    @EnvironmentObject var model: StudyModel
    @State private var selection = HomeSummary.study
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ホームに表示する内容").font(.headline)
            Picker("表示する内容", selection: $selection) {
                ForEach(HomeSummary.allCases) { option in Text(option.title).tag(option) }
            }.pickerStyle(.menu)
            Text("あとから設定で変更できます。").font(.caption).foregroundStyle(Color.wanMuted)
            HStack {
                Button("今は選ばない") { model.save { $0.homeChoiceConfirmed = true } }
                Spacer()
                Button("保存") { model.save { $0.homeSummary = selection; $0.homeChoiceConfirmed = true } }
                    .fontWeight(.semibold)
            }.font(.subheadline)
        }.padding(16).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 20))
            .onAppear { selection = model.state.selectedHomeSummary }
    }
}

struct WeeklyStudySummary: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        let now = Date()
        let calendar = Calendar.current
        let week = calendar.dateInterval(of: .weekOfYear, for: now)!
        let rows = visibleRecords(model.state, now: now)
        let total = Int(studySeconds(rows, in: week))
        let bars = (0..<7).map { offset -> BarPiece in
            let day = calendar.date(byAdding: .day, value: offset, to: week.start)!
            let end = calendar.date(byAdding: .day, value: 1, to: day)!
            let minutes = studySeconds(rows, in: DateInterval(start: day, end: end)) / 60
            return BarPiece(x: day, series: String(offset), value: minutes)
        }
        let colors = Dictionary(uniqueKeysWithValues: bars.map { ($0.series, StudyHeat.color(hours: $0.value / 60) ?? StudyHeat.rest) })
        VStack(alignment: .leading, spacing: 16) {
            Label("今週の勉強時間", systemImage: "chart.bar").font(.headline)
            Text("\(total / 3600)時間 \(total / 60 % 60)分")
                .font(.system(size: 36, weight: .bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text("\(week.start.formatted(.dateTime.month().day()))〜\(calendar.date(byAdding: .day, value: -1, to: week.end)!.formatted(.dateTime.month().day()))")
                .font(.subheadline).foregroundStyle(Color.wanMuted)
            AppleBarChart(pieces: bars, unit: .day, domain: week.start...week.end,
                          colors: colors, stride: (.day, 1),
                          format: .dateTime.weekday(.narrow).locale(Locale(identifier: "ja_JP")), height: 160)
            HeatLegend()
            if total == 0 { Text("「すぐ集中」から、今週の勉強を始めよう").font(.subheadline).foregroundStyle(Color.wanMuted) }
        }
        .foregroundStyle(Color.wanText).padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.focusCard, in: RoundedRectangle(cornerRadius: 28))
    }
}
