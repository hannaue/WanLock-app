import SwiftUI
import Charts
import ManagedSettings
import FamilyControls

struct UsageBucket: Identifiable {
    var date: Date
    var category: String
    var seconds: Double
    var id: String { "\(date.timeIntervalSince1970)-\(category)" }
}
struct UsageApp: Identifiable {
    var application: Application
    var seconds: Double
    var id: String { application.token.map { String(describing: $0) } ?? application.bundleIdentifier ?? application.localizedDisplayName ?? "app" }
}
struct UsageTotal: Identifiable {
    var date: Date
    var seconds: Double
    var id: Date { date }
}
struct UsageSummary {
    var totals: [UsageTotal] = []
    var buckets: [UsageBucket] = []
    var apps: [UsageApp] = []
    var updated: Date?
    var weekApps: [UsageApp] = []
    var pickups = 0
    var notifications = 0
    static var sample: Self {
        let start = Calendar.current.startOfDay(for: Date())
        var buckets: [UsageBucket] = []
        for day in 0..<7 {
            for hour in [7,8,9,12,18] {
                let date = Calendar.current.date(byAdding: .hour, value: hour - day * 24, to: start)!
                for (index, name) in ["ユーティリティ", "エンターテインメント", "ソーシャル"].enumerated() {
                    buckets.append(.init(date: date, category: name, seconds: Double((day + hour + index) % 7 + 1) * 110))
                }
            }
        }
        return .init(totals: Dictionary(grouping: buckets, by: \.date).map { .init(date: $0.key, seconds: $0.value.reduce(0) { $0 + $1.seconds }) }, buckets: buckets, apps: [.init(application: .init(bundleIdentifier: "com.apple.mobilesafari"), seconds: 2580), .init(application: .init(bundleIdentifier: "com.apple.camera"), seconds: 900)], updated: Date())
    }
}
struct UsageDashboard: View {
    var summary: UsageSummary
    var week: Bool
    var sample = false
    var calendar: Calendar { .current }
    var today: Date { calendar.startOfDay(for: Date()) }
    var days: [Date] { (0..<7).reversed().map { calendar.date(byAdding: .day, value: -$0, to: today)! } }
    /// 日ごと・カテゴリごと(分)
    var dayPieces: [BarPiece] {
        Dictionary(grouping: summary.buckets, by: { "\(calendar.startOfDay(for: $0.date).timeIntervalSince1970)|\($0.category)" }).compactMap { _, rows in
            guard let first = rows.first else { return nil }
            return BarPiece(x: calendar.startOfDay(for: first.date), series: first.category, value: rows.reduce(0) { $0 + $1.seconds } / 60)
        }
    }
    var hourPieces: [BarPiece] {
        summary.buckets.filter { calendar.isDateInToday($0.date) }.map { BarPiece(x: $0.date, series: $0.category, value: $0.seconds / 60) }
    }
    var total: Double {
        summary.totals.filter { week || calendar.isDateInToday($0.date) }.reduce(0) { $0 + $1.seconds }
    }
    var body: some View {
        let shown = week ? dayPieces : hourPieces
        let totals = seriesTotals(shown)
        let colors = categoryColors(summary.buckets.map(\.category))
        let dailyTotals = days.map { d in dayPieces.filter { calendar.isDate($0.x, inSameDayAs: d) }.reduce(0) { $0 + $1.value } }.filter { $0 > 0 }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if sample { Text("サンプル表示 · 実際の利用履歴ではありません").font(.caption).foregroundStyle(Color.wanText) }
                Text("スクリーンタイム").font(.title3.bold()).foregroundStyle(Color.wanText).padding(.leading, 4)
                VStack(alignment: .leading, spacing: 18) {
                    Text(week ? "過去7日間" : "今日、" + Date().formatted(.dateTime.month().day().locale(Locale(identifier: "ja_JP")))).font(.title3).foregroundStyle(Color.wanText)
                    Text(usageDuration(total)).font(.system(size: 52, weight: .regular)).foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.6)
                    AppleBarChart(pieces: dayPieces, unit: .day, domain: days[0]...calendar.date(byAdding: .day, value: 1, to: today)!, colors: colors,
                                  dim: { week ? false : !calendar.isDateInToday($0) }, average: dailyTotals.isEmpty ? nil : dailyTotals.reduce(0, +) / Double(dailyTotals.count),
                                  stride: (.day, 1), format: .dateTime.weekday(.narrow).locale(Locale(identifier: "en_US")), height: 170)
                    if !week {
                        AppleBarChart(pieces: hourPieces, unit: .hour, domain: today...calendar.date(byAdding: .day, value: 1, to: today)!, colors: colors,
                                      stride: (.hour, 6), format: .dateTime.hour().locale(Locale(identifier: "en_US")), height: 150)
                    }
                    SeriesLegend(totals: totals, colors: colors)
                    if summary.totals.isEmpty { Text("利用データがまだありません。スクリーンタイムをオンにしてアプリを使ったあと、更新してください。").font(.footnote).foregroundStyle(Color.wanText) }
                }.padding(22).background(Color.themeCard, in: RoundedRectangle(cornerRadius: 28))
                if let updated = summary.updated {
                    Text("更新: 今日 " + updated.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ja_JP")))).font(.subheadline).foregroundStyle(Color.wanText).padding(.leading, 4)
                }
                Text("よく使うアプリ").font(.title3.bold()).foregroundStyle(Color.wanText).padding(.leading, 4).padding(.top, 10)
                VStack(spacing: 0) {
                    let apps = summary.apps.sorted { $0.seconds > $1.seconds }.prefix(10)
                    ForEach(Array(apps.enumerated()), id: \.element.id) { i, app in
                        HStack(spacing: 14) {
                            if let token = app.application.token { Label(token).labelStyle(.iconOnly).frame(width: 40, height: 40) }
                            else { Image(systemName: "app").font(.title).foregroundStyle(Color.wanText).frame(width: 40, height: 40) }
                            VStack(alignment: .leading, spacing: 8) {
                                Text(app.application.localizedDisplayName ?? (sample ? "アプリ(サンプル)" : "アプリ")).font(.title3).foregroundStyle(Color.wanText).lineLimit(1)
                                HStack(spacing: 10) {
                                    GeometryReader { geo in
                                        Capsule().fill(Color.themeOther).frame(width: max(8, geo.size.width * app.seconds / max(1, apps.first?.seconds ?? 1)), height: 7)
                                    }.frame(height: 7)
                                    Text(usageDuration(app.seconds)).font(.subheadline).foregroundStyle(Color.wanText).fixedSize()
                                }
                            }
                        }.padding(.vertical, 12)
                        if i < apps.count - 1 { Divider().padding(.leading, 54) }
                    }
                    if apps.isEmpty { Text("まだデータがありません").foregroundStyle(Color.wanText).padding(.vertical, 16) }
                }.padding(.horizontal, 20).padding(.vertical, 6).background(Color.themeCard, in: RoundedRectangle(cornerRadius: 28))
                Text("iPhoneの利用状況です。iOSの集計や更新のタイミングにより、設定アプリの表示と少しちがう場合があります。").font(.footnote).foregroundStyle(Color.wanText).padding(.top, 6)
            }.padding(20)
        }.background(Color.themePage).foregroundStyle(Color.wanText).tint(Color.themeAccent)
    }
}

/// ホームのスクリーンタイム(アップルのスクリーンタイムと同じ形。Day: 今日 / Week: 今週)
struct HomeUsageCard: View {
    var summary: UsageSummary
    var week = false
    var body: some View {
        let calendar = Calendar.current
        let en = Locale(identifier: "en_US")
        let today = calendar.startOfDay(for: Date())
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)!
        let lastWeek = DateInterval(start: calendar.date(byAdding: .day, value: -7, to: thisWeek.start)!, end: thisWeek.start)
        // 1時間ごと・カテゴリごと → 日ごと・カテゴリごと
        let dayPieces: [BarPiece] = Dictionary(grouping: summary.buckets.filter { thisWeek.contains($0.date) }, by: { "\(calendar.startOfDay(for: $0.date).timeIntervalSince1970)|\($0.category)" })
            .compactMap { _, list in list.first.map { BarPiece(x: calendar.startOfDay(for: $0.date), series: $0.category, value: list.reduce(0) { $0 + $1.seconds } / 60) } }
        let hourPieces = summary.buckets.filter { calendar.isDateInToday($0.date) }.map { BarPiece(x: $0.date, series: $0.category, value: $0.seconds / 60) }
        let colors = categoryColors(summary.buckets.map(\.category))
        let todayTotal = summary.totals.filter { calendar.isDateInToday($0.date) }.reduce(0) { $0 + $1.seconds }
        let weekTotal = summary.totals.filter { thisWeek.contains($0.date) }.reduce(0) { $0 + $1.seconds }
        let lastTotal = summary.totals.filter { lastWeek.contains($0.date) }.reduce(0) { $0 + $1.seconds }
        let elapsed = Double(max(1, (calendar.dateComponents([.day], from: thisWeek.start, to: today).day ?? 0) + 1))
        let perDay = Dictionary(grouping: dayPieces, by: \.x).map { $0.value.reduce(0) { $0 + $1.value } }
        let average = perDay.isEmpty ? nil : perDay.reduce(0, +) / Double(perDay.count)
        let apps = (week ? summary.weekApps : summary.apps).sorted { $0.seconds > $1.seconds }.prefix(3)
        VStack(alignment: .leading, spacing: 12) {
            Text("Screen Time").font(.title3.bold()).foregroundStyle(Color.wanMuted).padding(.leading, 6)
            VStack(alignment: .leading, spacing: 16) {
                if week {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Daily Average").font(.subheadline).foregroundStyle(Color.wanMuted)
                            Text(usageDuration(weekTotal / elapsed)).font(.system(size: 40))
                        }
                        Spacer()
                        if lastTotal > 0 {
                            let change = (weekTotal / elapsed - lastTotal / 7) / (lastTotal / 7) * 100
                            Label("\(Int(abs(change).rounded()))% from last week", systemImage: change >= 0 ? "arrow.up.circle" : "arrow.down.circle")
                                .font(.subheadline).foregroundStyle(Color.wanMuted)
                        }
                    }
                } else {
                    Text(usageDuration(todayTotal)).font(.system(size: 40))
                }
                if week {
                    AppleBarChart(pieces: dayPieces, unit: .day, domain: thisWeek.start...thisWeek.end, colors: colors, average: average,
                                  stride: (.day, 1), format: .dateTime.weekday(.narrow).locale(en), height: 150)
                } else {
                    AppleBarChart(pieces: hourPieces, unit: .hour, domain: today...calendar.date(byAdding: .day, value: 1, to: today)!, colors: colors,
                                  stride: (.hour, 6), format: .dateTime.hour().locale(en), height: 130)
                }
                SeriesLegend(totals: seriesTotals(week ? dayPieces : hourPieces), colors: colors)
                if week {
                    Divider()
                    HStack { Text("Total Screen Time"); Spacer(); Text(usageDuration(weekTotal)).foregroundStyle(Color.wanMuted) }.font(.title3)
                } else {
                    HStack(spacing: 16) {
                        Label("\(summary.pickups) pickups", systemImage: "iphone.gen3")
                        Label("\(summary.notifications) notifications", systemImage: "bell")
                    }.font(.caption).foregroundStyle(Color.wanMuted)
                }
            }.padding(20).background(Color.themeCard, in: RoundedRectangle(cornerRadius: 28))
            if let updated = summary.updated {
                Text("Updated today at " + updated.formatted(.dateTime.hour().minute().locale(en))).font(.subheadline).foregroundStyle(Color.wanMuted).padding(.leading, 6)
            }
            Text("Most Used").font(.title3.bold()).foregroundStyle(Color.wanMuted).padding(.leading, 6).padding(.top, 6)
            VStack(spacing: 0) {
                ForEach(Array(apps.enumerated()), id: \.offset) { i, app in
                    HStack(spacing: 14) {
                        if let token = app.application.token { Label(token).labelStyle(.iconOnly).frame(width: 40, height: 40) }
                        else { Image(systemName: "app").font(.title).frame(width: 40, height: 40) }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(app.application.localizedDisplayName ?? "App").font(.title3).foregroundStyle(Color.wanText).lineLimit(1)
                            HStack(spacing: 10) {
                                GeometryReader { geo in
                                    Capsule().fill(Color(UIColor.systemGray3)).frame(width: max(8, geo.size.width * app.seconds / max(1, apps.first?.seconds ?? 1)), height: 7)
                                }.frame(height: 7)
                                Text(usageDuration(app.seconds)).font(.subheadline).foregroundStyle(Color.wanMuted).fixedSize()
                            }
                        }
                        Image(systemName: "chevron.right").foregroundStyle(Color(UIColor.systemGray3))
                    }.padding(.vertical, 10)
                    if i < apps.count - 1 { Divider().padding(.leading, 54) }
                }
                if apps.isEmpty { Text("No data yet").foregroundStyle(Color.wanMuted).padding(.vertical, 16) }
            }.padding(.horizontal, 18).padding(.vertical, 4).background(Color.themeCard, in: RoundedRectangle(cornerRadius: 28))
        }
    }
}

struct UsagePoint: Identifiable { var date: Date; var minutes: Double; var id: Date { date } }
