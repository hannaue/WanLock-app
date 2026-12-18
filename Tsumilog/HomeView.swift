import SwiftUI
import DeviceActivity
import FamilyControls

struct HomeView: View {
    @EnvironmentObject var model: StudyModel
    var openQuick: () -> Void
    @State private var settings = false
    @State private var editing: BlockingSchedule?
    @State private var deleting: BlockingSchedule?
    @State private var refreshID = UUID()
    @State private var usage = false
    @State private var adding = false
    @State private var usageWeek = false
    @State private var deletingLimit: LimitRule?
    @State private var editingLimit: LimitRule?
    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    var rules: [BlockingSchedule] { (model.state.schedules ?? []).sorted { $0.startMinute < $1.startMinute } }
    var minuteRows: [StudyRecord] {
        visibleRecords(model.state, now: Date(timeIntervalSinceReferenceDate: (Date().timeIntervalSinceReferenceDate / 60).rounded(.down) * 60))
    }
    var body: some View {
        VStack(spacing: 0) {
            PageHeader("WanLock", titleHint: "今日の日付に戻る", titleAction: { withAnimation(.snappy) { selectedDay = Calendar.current.startOfDay(for: Date()) } }) {
                Button { refreshID = UUID(); model.refresh() } label: { Image(systemName: "arrow.clockwise").font(.title3.bold()).foregroundStyle(Color.wanText).frame(width: 50, height: 50).liquidGlass(Circle()) }.accessibilityLabel("更新")
                Button { settings = true } label: {
                    Image(systemName: "gearshape").font(.title3).foregroundStyle(Color.wanText).frame(width: 50, height: 50).liquidGlass(Circle())
                }.accessibilityLabel("設定")
            }
            ScrollView {
                VStack(spacing: 18) {
                    DayScroller(selected: $selectedDay).padding(.horizontal, -20)
                    HStack(spacing: 14) {
                        modeCard(title: "ブロックを追加", sub: "時間帯・使いすぎ", symbol: "plus", color: .focusBlue, face: .normal, filled: false) {
                            adding = true
                        }.disabled(rules.count >= 12)
                        modeCard(title: "すぐ集中", sub: "今すぐ集中する", symbol: "play", color: model.timerTint, face: .lookUp, filled: true, action: openQuick)
                    }
                    ForEach(rules) { rule in ruleRow(rule) }
                    ForEach(model.state.limits ?? []) { limit in limitRow(limit) }
                    DayPanel(day: selectedDay)
                    HeatmapCard(month: selectedDay, rows: visibleRecords(model.state), title: "カレンダー")
                    if rules.isEmpty && (model.state.limits ?? []).isEmpty {
                        Text("「ブロックを追加」の＋で、時間帯ブロックや使いすぎブロックを作れます").font(.footnote).foregroundStyle(Color.wanMuted).multilineTextAlignment(.center).padding(.top, 6)
                    }
                    Picker("ホームのグラフ", selection: Binding(
                        get: { model.state.selectedHomeSummary.chartSelection },
                        set: { value in model.save { $0.homeSummary = value; $0.homeChoiceConfirmed = true } })) {
                        ForEach(HomeSummary.chartOptions) { option in Text(option.title).tag(option) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("home-chart-switch")
                    if model.state.selectedHomeSummary.chartSelection == .screenTime {
                        usageCard
                    } else {
                        StudyTrendCard(rows: minuteRows, date: selectedDay, theme: model.state.timerColorHex).equatable()
                    }
                }.padding(20)
            }.contentMargins(.bottom, 110, for: .scrollContent)
        }
        .sheet(isPresented: $settings) { NavigationStack { SettingsView() } }
        .sheet(isPresented: $usage) { NavigationStack { InsightsView() } }
        .sheet(isPresented: $adding) { AddBlockFlow() }
        .confirmationDialog("この使いすぎブロックを削除しますか？", isPresented: Binding(get: { deletingLimit != nil }, set: { if !$0 { deletingLimit = nil } }), titleVisibility: .visible) {
            Button("削除", role: .destructive) { if let rule = deletingLimit { model.deleteLimit(rule) }; deletingLimit = nil }
        }
        .sheet(item: $editing) { rule in AddBlockFlow(rule: rule) }
        .sheet(item: $editingLimit) { rule in AddBlockFlow(limit: rule) }
        .confirmationDialog("この時間帯を削除しますか？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("削除", role: .destructive) { if let rule = deleting { model.deleteBlockingSchedule(rule) }; deleting = nil }
        }
    }
    @ViewBuilder var usageCard: some View {
        if model.authorized {
            VStack(spacing: 12) {
                Text("スクリーンタイム").font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                Picker("期間", selection: $usageWeek) { Text("週").tag(true); Text("日").tag(false) }.pickerStyle(.segmented)
                DeviceActivityReport(.init(usageWeek ? "tsumilog.homeweek" : "tsumilog.home"), filter: homeFilter).id("\(refreshID)\(usageWeek)")
                    .frame(height: usageWeek ? 760 : 720)
            }
        } else {
            VStack(spacing: 14) {
                Image(systemName: "hourglass").font(.largeTitle).foregroundStyle(Color.focusBlue)
                Text("スクリーンタイムを許可すると、今日の使用時間・持ち上げた回数・通知の数が見られます").font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Color.wanMuted)
                Button("スクリーンタイムを許可") { Task { await model.authorize() } }.buttonStyle(.borderedProminent).tint(Color.focusCard).foregroundStyle(Color.wanText)
            }.padding(24).frame(maxWidth: .infinity).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
        }
    }
    /// iPhone の設定の「スクリーンタイム」を開く(開けないときは設定アプリを開く)
    func openScreenTime() {
        let urls = ["App-prefs:SCREEN_TIME&path=SCREEN_TIME_SUMMARY", "App-prefs:SCREEN_TIME", "App-Prefs:SCREEN_TIME", "App-prefs:root=SCREEN_TIME", "prefs:root=SCREEN_TIME"].compactMap(URL.init(string:))
        func tryOpen(_ i: Int) {
            guard i < urls.count else {
                if let settings = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(settings) }
                return
            }
            UIApplication.shared.open(urls[i]) { ok in if !ok { tryOpen(i + 1) } }
        }
        tryOpen(0)
    }
    var homeFilter: DeviceActivityFilter {
        // 正確にするため、Day は今日を1時間ごと、Week は先週の頭から今日までを1日ごとに集計(iPhone の設定と同じ区切り)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 1, to: today)!
        if usageWeek {
            let week = calendar.dateInterval(of: .weekOfYear, for: Date())!
            let start = calendar.date(byAdding: .day, value: -7, to: week.start)!
            return .init(segment: .daily(during: DateInterval(start: start, end: end)), users: .all, devices: .init([.iPhone]))
        }
        return .init(segment: .hourly(during: DateInterval(start: today, end: end)), users: .all, devices: .init([.iPhone]))
    }
    func modeCard(title: String, sub: String, symbol: String, color: Color, face: DogExpression, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    DogFace(tint: model.timerTint, expression: face).frame(width: 54, height: 54)
                    Spacer()
                    Image(systemName: symbol).font(.headline.bold()).foregroundStyle(Color.wanText).frame(width: 46, height: 46).background(color, in: RoundedRectangle(cornerRadius: 14))
                }
                Text(title).font(.title3.bold()).foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.7)
                Text(sub).font(.subheadline).foregroundStyle(Color.wanMuted).lineLimit(1).minimumScaleFactor(0.7)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(filled ? color.opacity(0.14) : Color.focusCard, in: RoundedRectangle(cornerRadius: 28))
                .shadow(color: .black.opacity(0.06), radius: 12, y: 5)
        }.buttonStyle(.plain)
    }
    func limitRow(_ rule: LimitRule) -> some View {
        let hit = model.state.activeLimits(at: Date()).contains { $0.id == rule.id }
        return HStack(spacing: 16) {
            Button { editingLimit = rule } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        Text(rule.name).font(.headline).lineLimit(1)
                        Text("1日 \(timeLabel(Double(rule.minutes * 60))) まで").font(.subheadline).foregroundStyle(Color.wanMuted)
                    }
                    ScheduleAppIcons(selection: rule.selection)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button("編集") { editingLimit = rule }
                Button(rule.enabled ? "オフにする" : "オンにする") { var changed = rule; changed.enabled.toggle(); model.saveLimit(changed) }
                Button("削除", role: .destructive) { deletingLimit = rule }
            } label: {
                VStack(spacing: 10) {
                    Image(systemName: rule.enabled && rule.weekdays.contains(Calendar.current.component(.weekday, from: Date())) ? "lock" : "lock.open").font(.system(size: 32, weight: .bold))
                }.foregroundStyle(rule.enabled && rule.weekdays.contains(Calendar.current.component(.weekday, from: Date())) && model.authorized ? Color.themeAccent : Color(UIColor.systemGray3)).frame(minWidth: 64, minHeight: 64)
            }
        }.padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
    }
    func ruleRow(_ rule: BlockingSchedule) -> some View {
        let active = model.authorized && rule.isActive(at: Date())
        let today = rule.enabled && rule.weekdays.contains(Calendar.current.component(.weekday, from: Date()))
        return HStack(spacing: 16) {
            Button { editing = rule } label: {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Text(rule.name).font(.headline).lineLimit(1)
                            Text(rule.timeText).font(.subheadline).foregroundStyle(Color.wanMuted).monospacedDigit()
                        }
                        ScheduleAppIcons(selection: rule.selection)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button("編集") { editing = rule }
                Button(rule.enabled ? "オフにする" : "オンにする") { var changed = rule; changed.enabled.toggle(); model.saveBlockingSchedule(changed) }
                Button("削除", role: .destructive) { deleting = rule }
            } label: {
                VStack(spacing: 10) {
                    Image(systemName: rule.enabled && today ? "lock" : "lock.open").font(.system(size: 32, weight: .bold))
                        .opacity(active || !(rule.enabled && today) ? 1 : 0.85)
                }.foregroundStyle(rule.enabled && today && model.authorized ? Color.themeAccent : Color(UIColor.systemGray3)).frame(minWidth: 64, minHeight: 64)
            }.accessibilityLabel("\(rule.timeText)の操作")
        }.padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26)).shadow(color: .black.opacity(0.06), radius: 12, y: 5)
    }
}

/// 今週の曜日(今日に色)
struct WeekStrip: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                let day = calendar.date(byAdding: .day, value: i, to: start)!
                let today = calendar.isDateInToday(day)
                let studied = model.state.liveSeconds(on: day) > 0
                VStack(spacing: 8) {
                    Text(["日", "月", "火", "水", "木", "金", "土"][i]).font(.subheadline)
                    Text("\(calendar.component(.day, from: day))").font(.title3.bold())
                    Circle().fill(studied ? (today ? Color.wanText : model.timerTint) : .clear).frame(width: 6, height: 6)
                }.foregroundStyle(today ? Color.wanText : day > Date() ? Color.wanText.opacity(0.5) : Color.wanMuted)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(today ? Color.focusCard : Color.clear, in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}
