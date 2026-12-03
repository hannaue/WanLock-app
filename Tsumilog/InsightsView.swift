import SwiftUI
import Charts
import DeviceActivity

struct InsightsView: View {
    @State private var week = false
    @State private var help = false
    var body: some View {
        VStack(spacing: 0) {
            Picker("期間", selection: $week) { Text("週").tag(true); Text("日").tag(false) }
                .pickerStyle(.segmented).padding(.horizontal, 20).padding(.bottom, 12)
            ScreenTimeView(week: week)
        }.background(Color.focusBackground).greenNavigationTitle("スクリーンタイム")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button { help = true } label: { Label("ウィジェット", systemImage: "rectangle.grid.2x2") } }
            .sheet(isPresented: $help) { WidgetHelpView() }
    }
}
struct ScreenTimeView: View {
    @EnvironmentObject var model: StudyModel
    let week: Bool
    @State private var refreshID = UUID()
    var filter: DeviceActivityFilter {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: Date()))!
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        return .init(segment: week ? .daily(during: DateInterval(start: start, end: end)) : .hourly(during: DateInterval(start: start, end: end)), users: .all, devices: .init([.iPhone]))
    }
    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TSUMILOG_USAGE_PREVIEW"] == "1" {
            UsageDashboard(summary: .sample, week: week, sample: true)
        } else { report }
        #else
        report
        #endif
    }
    @ViewBuilder var report: some View {
        if model.authorized {
            VStack(spacing: 0) {
                HStack { Text("iPhoneの利用状況").font(.caption).foregroundStyle(Color.wanMuted); Spacer(); Button("更新") { refreshID = UUID() }.font(.subheadline).frame(minHeight: 44) }.padding(.horizontal, 20)
                DeviceActivityReport(.init(week ? "tsumilog.week" : "tsumilog.day"), filter: filter).id(refreshID)
            }
        } else {
            ContentUnavailableView {
                Label("スクリーンタイム", systemImage: "hourglass")
            } description: {
                Text("許可するとアプリ別の利用時間を表示します。")
            } actions: {
                Button("スクリーンタイムを許可") { Task { await model.authorize() } }.buttonStyle(.borderedProminent)
            }
        }
    }
}
struct WidgetHelpView: View {
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("学習時間のウィジェット") {
                    Text("1. ホーム画面の空いている場所を長押し。\n2.「編集」→「ウィジェットを追加」。\n3.「WanLock」を検索。\n4. 小または中サイズを選んで追加。")
                    Text("左に今日の時間帯別、右に今週の日別の棒グラフを表示します。小サイズは今日のグラフです。")
                }
                Section("スクリーンタイムも並べる") {
                    Text("追加画面で「スクリーンタイム」を検索して追加します。")
                }
                Section {
                    Text("表示が更新されない場合は、WanLockを開いてください。").foregroundStyle(Color.wanMuted)
                }
            }.foregroundStyle(Color.wanText).tint(Color.themeAccent).greenNavigationTitle("ウィジェットを追加").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("閉じる") { dismiss() } }
        }
    }
}
