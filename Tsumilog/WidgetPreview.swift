#if DEBUG
import SwiftUI
import WidgetKit
import Charts

struct StudyEntry: TimelineEntry { var date: Date; var data: StudyWidgetData }
struct StudyProvider: TimelineProvider {
    func placeholder(in context: Context) -> StudyEntry { .init(date: Date(), data: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (StudyEntry) -> Void) { completion(.init(date: Date(), data: context.isPreview ? .sample : .read())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StudyEntry>) -> Void) {
        let now = Date(), data = StudyWidgetData.read(), calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        var dates = (0...15).map { now.addingTimeInterval(Double($0 * 60)) }
        dates += [midnight] + [data.focusEnd, data.restEnd].compactMap { $0 }
        for hour in [7, 19] {
            if let boundary = calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0), matchingPolicy: .nextTime) { dates.append(boundary) }
        }
        completion(Timeline(entries: Array(Set(dates.filter { $0 >= now })).sorted().map { .init(date: $0, data: data) }, policy: .after(now.addingTimeInterval(900))))
    }
}
struct StudyWidgetView: View {
    let entry: StudyEntry
    @Environment(\.widgetFamily) private var widgetFamily
    var previewFamily: WidgetFamily? = nil
    var family: WidgetFamily { previewFamily ?? widgetFamily }
    var dark: Bool { appearanceIsDark(entry.data.appearance, at: entry.date) }
    var accent: Color { selectedTimerColor(entry.data.timerColorHex, dark: dark) }
    var minutes: Int { Int(entry.data.seconds(on: entry.date, asOf: entry.date) / 60) }
    var hours: [Double] { entry.data.hourlySeconds(on: entry.date, asOf: entry.date) }
    var activeEnd: Date? {
        if let end = entry.data.focusEnd, end > entry.date { return end }
        if let end = entry.data.restEnd, end > entry.date { return end }
        return nil
    }
    var weekDays: [WidgetStudyDay] { entry.data.weeklyDays(containing: entry.date, asOf: entry.date) }
    func duration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%02d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
    }
    var body: some View {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: entry.date)
        let parts = entry.data.subjectParts(on: entry.date, asOf: entry.date)
        let pieces = parts.map { BarPiece(x: $0.date, series: $0.subject, value: $0.seconds / 60) }
        let totals = seriesTotals(pieces)
        let colors = seriesColors(totals)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(duration(Double(minutes * 60))).font(.system(size: family == .systemSmall ? 26 : 34, weight: .regular))
                    .foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.6).privacySensitive()
                AppleBarChart(pieces: pieces, unit: .hour, domain: start...calendar.date(byAdding: .day, value: 1, to: start)!, colors: colors,
                              stride: (.hour, 6), format: .dateTime.hour().locale(Locale(identifier: "en_US")), height: family == .systemSmall ? 80 : 96)
                    .privacySensitive()
            }.padding(.trailing, family == .systemMedium ? 12 : 0).frame(maxWidth: .infinity, alignment: .leading)
            if family == .systemMedium {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(totals.prefix(4).enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 8) {
                            Image(systemName: "tag").font(.caption).foregroundStyle(colors[item.0] ?? Color.themeOther).frame(width: 18)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.0).font(.caption2).lineLimit(1)
                                Text(duration(item.1 * 60)).font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                    }
                    if totals.isEmpty { Text("まだ記録がありません").font(.caption) }
                }.foregroundStyle(Color.wanText).padding(.horizontal, 12).frame(width: 118).frame(maxHeight: .infinity, alignment: .center)
                    .background(Color(UIColor.secondarySystemBackground)).padding(.vertical, -16).padding(.trailing, -16)
            }
        }.foregroundStyle(Color.wanText)
            .containerBackground(Color(UIColor.systemBackground), for: .widget)
            .environment(\.colorScheme, dark ? .dark : .light).environment(\.locale, Locale(identifier: "ja_JP"))
            .widgetURL(URL(string: "tsumilog://records"))
    }
    func chartHeading(_ title: String, seconds: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(title); Spacer(); Text("").font(.caption2) }.font(.caption).foregroundStyle(Color.wanMuted)
            Text(duration(seconds)).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Color.wanText).privacySensitive()
        }
    }
}


struct WidgetPreviewPage: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("表示見本 · 実際の学習記録ではありません").font(.caption).foregroundStyle(.secondary)
                    Text("小サイズ").font(.headline)
                    StudyWidgetView(entry: .init(date: Date(), data: .sample), previewFamily: .systemSmall).padding(16).frame(width: 168, height: 168)
                        .background(.background, in: RoundedRectangle(cornerRadius: 24))
                    Text("中サイズ").font(.headline)
                    StudyWidgetView(entry: .init(date: Date(), data: .sample), previewFamily: .systemMedium).padding(16).frame(height: 168)
                        .background(.background, in: RoundedRectangle(cornerRadius: 24))
                    Text("ホーム画面を長押し → 編集 → ウィジェットを追加 → WanLock").font(.subheadline).foregroundStyle(.secondary)
                }.padding(24)
            }.background(Color(uiColor: .systemGroupedBackground)).greenNavigationTitle("学習ウィジェット")
        }
    }
}
#endif
