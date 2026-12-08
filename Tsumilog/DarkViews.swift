import SwiftUI
import Charts
import FamilyControls

extension Color {
    private static func adaptive(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static var focusBackground: Color { .themePage }
    static var focusCard: Color { .themeCard }
    /// テーマの色(設定の「テーマの色」で変わる)
    static var focusLime: Color { .themeAccent }
    static var focusBlue: Color { .themeAccent }
    static var focusPink: Color { .themeAccent }
    static var focusInk: Color { .wanText }
}
/// 毎秒の表示の基準。画面が描き直されても、いつも「ちょうどの秒」で1つずつ進むように
let secondEpoch = Date(timeIntervalSinceReferenceDate: 0)
func wholeSecond(_ date: Date) -> Date { Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded(.down)) }
func clockText(_ seconds: Double, hours: Bool = true) -> String {
    let value = max(0, Int(seconds))
    return hours ? String(format: "%02d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) : String(format: "%02d:%02d", value / 60, value % 60)
}
func visibleRecords(_ state: StudyState, now: Date = Date()) -> [StudyRecord] {
    var rows = state.records
    if let active = state.session, !rows.contains(where: { $0.id == active.id }), (active.pausedAt ?? now) > active.start {
        rows.append(.init(id: active.id, start: active.start, end: min(active.pausedAt ?? now, active.focusEnd), subject: active.subject, completed: false))
    }
    return rows
}
func studySeconds(_ rows: [StudyRecord], in range: DateInterval) -> Double {
    coveredSeconds(rows.map { ($0.start, $0.end) }, from: range.start, to: range.end)
}
struct RootView: View {
    @EnvironmentObject var model: StudyModel
    @State private var tab: Int = {
        #if DEBUG
        return Int(ProcessInfo.processInfo.environment["TSUMILOG_TAB"] ?? "0") ?? 0
        #else
        return 0
        #endif
    }()
    @State private var settings = false
    @State private var noDelete = false
    @ObservedObject private var actions = QuickActions.shared
    var body: some View {
        // はじめての画面は、いちばん最初に開いたときだけ(そのあとは、許可がなくても出さない)
        if model.state.onboarded != true {
            OnboardingView().preferredColorScheme(appearanceIsDark(model.state.appearance, at: Date()) ? .dark : .light)
        } else { main }
    }
    /// 1つの画面(上のグラデーション + 背景)
    func page<V: View>(_ content: V) -> some View {
        content
            .background { ZStack(alignment: .top) { Color.focusBackground; HeaderGradient() }.ignoresSafeArea() }
            .toolbar(.hidden, for: .navigationBar)
    }
    /// iOS 18 からは、アップル純正のタブバー(iOS 26 ではリキッドグラス。選んだところがなめらかに動く)
    @ViewBuilder var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $tab) {
                // アイコンは塗りつぶさない、細い線のもの
                Tab(value: 0) { page(HomeView { tab = 4 }) } label: { tabLabel("ホーム", "house") }
                Tab(value: 2) { page(FocusStatsView()) } label: { tabLabel("統計", "chart.bar") }
                Tab(value: 1) { page(FriendsView()) } label: { tabLabel("友達", "person.2") }
                // 右の丸いボタン(アップルの検索ボタンと同じ場所)
                Tab(value: 4, role: .search) { page(QuickBlockView()) } label: { tabLabel("集中", "play") }
            }
            .tint(model.timerTint)
        } else {
            NavigationStack {
                Group {
                    switch tab {
                    case 1: FriendsView()
                    case 2: FocusStatsView()
                    case 3: InsightsView()
                    case 4: QuickBlockView()
                    default: HomeView { tab = 4 }
                    }
                }
                .background { ZStack(alignment: .top) { Color.focusBackground; HeaderGradient() }.ignoresSafeArea() }
                .overlay(alignment: .bottom) { navigation }
                .toolbar(.hidden, for: .navigationBar)
            }
        }
    }
    var main: some View {
        tabs.preferredColorScheme(appearanceIsDark(model.state.appearance, at: Date()) ? .dark : .light).environment(\.locale, Locale(identifier: "ja_JP")).tint(Color.themeAccent).foregroundStyle(Color.wanText)
            .onOpenURL { url in tab = url.host == "records" ? 2 : 4 }
            .onAppear { if model.state.session != nil { tab = 4 } }
            .sheet(isPresented: $settings) { NavigationStack { SettingsView() } }
            .sheet(isPresented: $noDelete) { NoDeleteSheet() }
            .onReceive(actions.$pending) { action in
                guard let action else { return }
                actions.pending = nil
                switch action {
                case "stats": tab = 2
                case "start": tab = 4; if model.state.session == nil { Task { await model.start() } }
                case "nodelete": noDelete = true
                default: break
                }
            }
            .fullScreenCover(item: Binding(get: { model.unblockRequest.map { UnblockBox(request: $0) } }, set: { if $0 == nil { model.unblockRequest = nil } })) { box in
                UnblockView(request: box.request).environmentObject(model)
            }
            .onOpenURL { url in if url.host == "unblock" { model.refresh() } }
            #if DEBUG
            .sheet(isPresented: .constant(ProcessInfo.processInfo.environment["TSUMILOG_WIDGET_PREVIEW"] == "1")) { WidgetPreviewPage() }
            #endif
    }
    /// タブのアイコン: 線だけ(塗りつぶしにしない)
    func tabLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).environment(\.symbolVariants, .none)
    }
    /// 下のメニュー(ヘルスケアのように: 左はホーム・統計・友達がまとまったカプセル、右に丸い ▶)
    var navigation: some View {
        HStack(alignment: .center, spacing: 14) {
            HStack(spacing: 0) {
                navButton(0, "house", "ホーム")
                navButton(2, "chart.bar", "統計")
                navButton(1, "person.2", "友達")
            }
            .padding(5)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            Button { tab = 4 } label: {
                Image(systemName: "play").font(.title2).foregroundStyle(model.timerTint)
                    .frame(width: 66, height: 66)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            }.accessibilityLabel(model.state.session == nil ? "開始" : "タイマー")
        }.padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 6)
    }
    func navButton(_ value: Int, _ symbol: String, _ label: String) -> some View {
        Button { withAnimation(.snappy) { tab = value } } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.title2).symbolVariant(.none)
                Text(label).font(.caption.bold())
            }
            .foregroundStyle(tab == value ? model.timerTint : Color.wanText)
            .frame(maxWidth: .infinity).frame(height: 58)
            .background(tab == value ? Color(UIColor.systemGray5) : .clear, in: Capsule())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}
struct FocusHeader: View {
    let title: String
    @State private var settings = false
    var body: some View {
        HStack {
            Text(title).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Button { settings = true } label: {
                Image(systemName: "gearshape").font(.title3).foregroundStyle(Color.wanText).frame(width: 50, height: 50).liquidGlass(Circle())
            }.accessibilityLabel("設定")
        }.padding(.horizontal, 22).padding(.top, 8).frame(height: 64)
            .sheet(isPresented: $settings) { NavigationStack { SettingsView() } }
    }
}
struct FocusHomeView: View {
    @EnvironmentObject var model: StudyModel
    @State private var subjectSheet = false
    @State private var appsSheet = false
    @State private var finish = false
    @State private var subject = ""
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize = 108
    var body: some View {
        VStack(spacing: 0) {
            FocusHeader(title: model.state.phase(at: Date()) == "rest" ? "休憩" : "集中")
            ScrollView {
                TimelineView(.periodic(from: secondEpoch, by: 1)) { context in
                    // 一時停止中は、止めた時刻のまま(残り時間が減らないように)
                    let now = model.state.session?.pausedAt ?? wholeSecond(context.date)
                    let phase = model.state.phase(at: now)
                    let end = phase == "focus" ? model.state.session?.focusEnd : model.state.session?.restEnd
                    let remaining = end.map { max(0, ceil($0.timeIntervalSince(now))) } ?? Double(model.state.focusMinutes * 60)
                    let today = Calendar.current.dateInterval(of: .day, for: now)!
                    let allowed = phase == "rest" ? model.state.restApps : model.state.focusApps
                    let rows = visibleRecords(model.state, now: now)
                    let seconds = studySeconds(rows, in: today)
                    VStack(spacing: 28) {
                        DailyStudyStrip(seconds: seconds)
                        Button {
                            subject = model.state.subject; subjectSheet = true
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "tag").foregroundStyle(Color.focusPink)
                                Text(model.state.session?.subject ?? model.state.subject).lineLimit(1)
                                if model.state.session == nil { Image(systemName: "square.and.pencil").foregroundStyle(Color.wanMuted) }
                            }.font(.headline).foregroundStyle(Color.focusInk).padding(.horizontal, 22).padding(.vertical, 14)
                                .background(Color.focusCard, in: Capsule())
                        }.disabled(model.state.session != nil).padding(.top, model.state.session == nil ? 30 : 0)
                        CountdownTimerView(remaining: remaining, fraction: model.state.session?.remainingFraction(at: now) ?? 1)
                        Button { appsSheet = true } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "lock")
                                ForEach(Array(allowed.applicationTokens.prefix(3)), id: \.self) { token in Label(token).labelStyle(.iconOnly).frame(width: 24, height: 24) }
                                Text(phase == "rest" && model.state.freeRest ? "休憩中は制限なし" : allowed.applicationTokens.isEmpty ? "許可するアプリ" : "\(allowed.applicationTokens.count)個を許可")
                                Image(systemName: "chevron.right").font(.caption)
                            }.foregroundStyle(Color.wanMuted).font(.subheadline).frame(minHeight: 44)
                        }.disabled(phase == "rest")
                        if model.state.session == nil {
                            Text("勉強 " + timeLabel(Double(model.state.focusMinutes * 60)) + "  ·  休憩 " + timeLabel(Double(model.state.restMinutes * 60))).font(.subheadline).foregroundStyle(Color.wanMuted).lineLimit(1).minimumScaleFactor(0.6)
                            if !model.authorized { Text("スクリーンタイムの許可が必要です").font(.caption).foregroundStyle(Color.wanMuted) }
                        } else {
                            Button(role: .destructive) { finish = true } label: {
                                VStack(spacing: 10) {
                                    Image(systemName: "stop").font(.title2).frame(width: 64, height: 64).overlay(Circle().stroke(Color.gray, lineWidth: 1.5))
                                    Text("終了").font(.subheadline)
                                }.foregroundStyle(Color.focusInk.opacity(0.7))
                            }.padding(.top, 4)
                        }
                    }.padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 28)
                }
            }.contentMargins(.bottom, 100, for: .scrollContent)
        }
        .sheet(isPresented: $appsSheet) { AllowedAppsSheet() }
        .sheet(isPresented: $subjectSheet) {
            NavigationStack {
                Form { TextField("科目", text: $subject).submitLabel(.done) }
                    .greenNavigationTitle("科目").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { subjectSheet = false } }
                        ToolbarItem(placement: .confirmationAction) { Button("保存") { model.save { $0.subject = subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "勉強" : String(subject.prefix(60)) }; subjectSheet = false } }
                    }
            }.presentationDetents([.medium])
        }
        .confirmationDialog("終了しますか？", isPresented: $finish, titleVisibility: .visible) {
            Button("記録して終了", role: .destructive) { model.stop() }
        }
    }
}
struct DailyStudyStrip: View {
    @EnvironmentObject var model: StudyModel
    var seconds: Double
    var body: some View {
        HStack {
            DogFace(tint: model.timerTint, expression: model.dogExpression).frame(width: 42, height: 42)
            Text("今日の学習").font(.subheadline).foregroundStyle(Color.wanMuted)
            Spacer()
            Text(liveTimeLabel(seconds, model)).font(.title3.bold().monospacedDigit()).foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.5)
        }.padding(16).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 22))
    }
}
struct CountdownTimerView: View {
    @EnvironmentObject var model: StudyModel
    var remaining: Double
    var fraction: Double
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        ZStack {
            Circle().stroke(Color.focusCard, lineWidth: 14)
            Circle().trim(from: 0, to: fraction).stroke(model.timerTint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90)).animation(reduceMotion ? nil : .linear(duration: 0.9), value: fraction)
            VStack(spacing: 4) {
                DogFace(tint: model.timerTint, animated: true, expression: model.dogExpression).frame(width: 80, height: 80)
                    .lookOnTap { model.tapDog() }
                Text(clockText(remaining, hours: false)).font(.largeTitle.bold()).monospacedDigit().foregroundStyle(Color.wanText)
            }
        }.frame(width: 250, height: 250)
            .accessibilityElement(children: .ignore).accessibilityLabel("残り\(Int(remaining) / 60)分\(Int(remaining) % 60)秒")
    }
}
struct AllowedAppsSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    @State private var picker = false
    /// スタートを押したときに出す: 使えるアプリを確かめてから始める
    var starting = false
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(starting ? "使えるアプリを選んで始める(ほかはすべてブロック)" : "集中中に使えるアプリ(ほかはすべてブロック)").font(.title3.bold()).lineLimit(2).minimumScaleFactor(0.7)
            Button { Task { await selectApps() } } label: {
                HStack(spacing: 10) {
                    ForEach(Array(model.state.focusApps.applicationTokens.prefix(4)), id: \.self) { token in Label(token).labelStyle(.iconOnly).frame(width: 30, height: 30) }
                    Text(model.state.focusApps.applicationTokens.isEmpty ? "未選択" : "\(model.state.focusApps.applicationTokens.count)個")
                    Spacer(); Image(systemName: "chevron.right")
                }.foregroundStyle(Color.focusInk).padding(20).frame(minHeight: 72).overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.gray))
            }.disabled(model.state.session != nil)
            HStack(spacing: 12) {
                Button("戻る") { dismiss() }.buttonStyle(.bordered).tint(.wanMuted).frame(maxWidth: .infinity)
                if starting {
                    Button("この内容で始める") { Task { await begin() } }.buttonStyle(.borderedProminent).tint(Color.themeAccent).frame(maxWidth: .infinity).disabled(model.state.session != nil)
                } else {
                    Button("アプリを選ぶ") { Task { await selectApps() } }.buttonStyle(.borderedProminent).tint(.focusCard).foregroundStyle(Color.wanText).frame(maxWidth: .infinity).disabled(model.state.session != nil)
                }
            }.controlSize(.large)
        }.padding(28).presentationDetents([.height(starting ? 340 : 310)]).presentationDragIndicator(.visible)
            .sheet(isPresented: $picker) {
                NavigationStack {
                    FamilyActivityPicker(selection: Binding(get: { model.state.focusApps }, set: { value in model.save { $0.focusApps = value }; model.settingsChanged() }))
                        .greenNavigationTitle("許可するアプリ").navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("完了") {
                            model.save {
                                if !$0.focusApps.categoryTokens.isEmpty { model.error = "アプリを個別に選んでください。" }
                                $0.focusApps.categoryTokens = []; $0.restrictions = true
                            }; picker = false
                        } }
                }
            }
    }
    func selectApps() async {
        if !model.authorized { await model.authorize() }
        if model.authorized { picker = true }
    }
    /// タイマー中はすべてのアプリをブロック(選んだアプリだけ使える)してから始める
    func begin() async {
        if !model.authorized { await model.authorize() }
        guard model.authorized else { return }
        model.save { $0.focusApps.categoryTokens = []; $0.restrictions = true }
        await model.start()
        if model.state.session != nil { dismiss() }
    }
}
struct SubjectDonut: View {
    @EnvironmentObject var model: StudyModel
    var records: [StudyRecord]
    var range: DateInterval
    var subjects: [(name: String, seconds: Double)] {
        Dictionary(grouping: records, by: \.subject).map { ($0.key, studySeconds($0.value, in: range)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
    }
    var body: some View {
        let colors = seriesColors(subjects.map { ($0.name, $0.seconds) })
        let total = max(1, subjects.reduce(0) { $0 + $1.seconds })
        VStack(alignment: .leading, spacing: 14) {
            Label("科目の内訳", systemImage: "chart.pie").font(.headline).foregroundStyle(Color.themeAccent)
            HStack(spacing: 22) {
                DogPie(parts: subjects.map { (name: $0.name, seconds: $0.seconds, color: colors[$0.name] ?? Color.themeOther) }).frame(width: 140, height: 140)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(subjects.prefix(5), id: \.name) { row in
                        HStack(spacing: 8) {
                            Circle().fill(colors[row.name] ?? Color.themeOther).frame(width: 10, height: 10)
                            Text(row.name).lineLimit(1)
                            Spacer()
                            Text("\(Int((row.seconds / total * 100).rounded()))%").foregroundStyle(Color.wanMuted).monospacedDigit()
                        }.font(.subheadline)
                    }
                    if subjects.isEmpty { Text("まだ記録がありません").font(.subheadline).foregroundStyle(Color.wanMuted) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.foregroundStyle(Color.wanText).padding(20).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 22))
    }
}
struct FocusStatsView: View {
    @EnvironmentObject var model: StudyModel
    @State private var period = 0
    @State private var date = Date()
    @State private var showUsage = false
    @State private var datePicker = false
    @State private var widgetHelp = false
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize = 46
    var unit: Calendar.Component { [.day, .weekOfYear, .month, .year][period] }
    var range: DateInterval { Calendar.current.dateInterval(of: unit, for: date)! }
    var rows: [StudyRecord] { visibleRecords(model.state) }
    /// グラフ用(1分ごとに進む。毎秒グラフを描き直すと重いため)
    var minuteRows: [StudyRecord] { visibleRecords(model.state, now: Date(timeIntervalSinceReferenceDate: (Date().timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)) }
    var seconds: Double { studySeconds(rows, in: range) }
    var streak: Int {
        var day = Calendar.current.startOfDay(for: Date()), count = 0
        if model.state.liveSeconds(on: day) == 0 { day = Calendar.current.date(byAdding: .day, value: -1, to: day)! }
        while model.state.liveSeconds(on: day) > 0 && count < 10000 { count += 1; day = Calendar.current.date(byAdding: .day, value: -1, to: day)! }
        return count
    }
    var body: some View {
        let rows = self.rows
        let streak = self.streak
        VStack(spacing: 0) {
            FocusHeader(title: "集中の統計")
            ScrollView {
                VStack(spacing: 22) {
                    Picker("期間", selection: $period) { Text("日").tag(0); Text("週").tag(1); Text("月").tag(2); Text("年").tag(3) }.pickerStyle(.segmented).padding(.top, 8)
                    MeterScroller(unit: unit, selected: $date, thoughts: AnyView(StatsThoughts(seconds: seconds, goal: goal, streak: streak, longest: rows.filter { $0.start < range.end && $0.end > range.start }.map(\.seconds).max() ?? 0))).id(period).padding(.horizontal, -20).padding(.bottom, 8)
                    FocusDataCard(rows: rows, range: range, streak: streak, title: periodTitle, unit: unit)
                    SubjectDonut(records: rows, range: range)
                    StudyTrendCard(rows: minuteRows, period: period, date: date, range: range, theme: model.state.timerColorHex).equatable()
                    Button("ウィジェットを追加") { widgetHelp = true }.font(.subheadline).padding(.bottom, 12)
                }.padding(.horizontal, 20).padding(.bottom, 20)
            }.contentMargins(.bottom, 100, for: .scrollContent)
        }
        // 日・週・月・年を切り替えたら、いつも今日(今週・今月・今年)から
        .onChange(of: period) { _, _ in date = Date() }
        .sheet(isPresented: $showUsage) { NavigationStack { InsightsView() } }
            .sheet(isPresented: $widgetHelp) { WidgetHelpView() }
            .sheet(isPresented: $datePicker) { DatePicker("日付", selection: $date, in: ...Date(), displayedComponents: .date).datePickerStyle(.graphical).padding().presentationDetents([.medium]) }
    }
    var chartDays: [Date] {
        if period == 0 { return (0..<7).reversed().map { Calendar.current.date(byAdding: .day, value: -$0, to: range.start)! } }
        var result: [Date] = [], day = range.start
        while day < min(range.end, Date()) { result.append(day); day = Calendar.current.date(byAdding: period == 3 ? .month : .day, value: 1, to: day)! }
        return result
    }
    func move(_ offset: Int) { date = Calendar.current.date(byAdding: unit, value: offset, to: date)! }
    /// 期間の目標(今日までの日の目標の合計)
    var goal: Double {
        Double(model.state.periodGoalMinutes(unit, start: range.start) * 60)
    }
    var periodTitle: String {
        let ja = Locale(identifier: "ja_JP")
        switch period {
        case 0: return date.formatted(.dateTime.month().day().locale(ja))
        case 1: return range.start.formatted(.dateTime.month().day().locale(ja)) + "の週"
        case 2: return date.formatted(.dateTime.year().month().locale(ja))
        default: return date.formatted(.dateTime.year().locale(ja))
        }
    }
    func metric(_ symbol: String, _ label: String, _ value: String) -> some View {
        VStack(spacing: 9) { Image(systemName: symbol).foregroundStyle(Color.focusBlue).font(.title3); Text(label).font(.caption).foregroundStyle(Color.wanMuted); Text(value).font(.headline).lineLimit(1).minimumScaleFactor(0.6) }.frame(maxWidth: .infinity)
    }
}
struct StudyCalendarView: View {
    @EnvironmentObject var model: StudyModel
    @State private var date = Date()
    var rows: [StudyRecord] { visibleRecords(model.state).filter { $0.start < Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: date))! && $0.end > Calendar.current.startOfDay(for: date) }.sorted { $0.start > $1.start } }
    var body: some View {
        VStack(spacing: 0) {
            FocusHeader(title: "履歴")
            ScrollView {
                VStack(spacing: 18) {
                    DatePicker("日付", selection: $date, in: ...Date(), displayedComponents: .date).datePickerStyle(.graphical).tint(Color.themeAccent).padding(8).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 22))
                    ForEach(rows) { row in
                        HStack(spacing: 16) {
                            Image(systemName: "clock").font(.title2).foregroundStyle(Color.focusBlue)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(row.subject).font(.headline)
                                Text("\(row.start.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ja_JP"))))–\(row.end.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ja_JP"))))").font(.subheadline).foregroundStyle(Color.wanMuted)
                            }
                            Spacer()
                            VStack(spacing: 8) { Text(timeLabel(row.seconds)).font(.subheadline); Image(systemName: row.completed ? "checkmark.circle" : "circle.lefthalf.filled").font(.title2).foregroundStyle(row.completed ? Color.focusBlue : .gray) }
                        }.padding(22).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 24))
                    }
                    if rows.isEmpty { Text("記録はありません").foregroundStyle(Color.wanMuted).padding(.vertical, 24) }
                }.padding(20)
            }.contentMargins(.bottom, 100, for: .scrollContent)
        }
    }
}

struct UnblockBox: Identifiable { var request: PendingUnblock; var id: Date { request.date } }

/// アプリを消せないようにする(オンのあいだは、どのアプリも消せなくなる)
struct NoDeleteSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing: 22) {
            Label("消せないようにする", systemImage: "trash.slash").font(.title2.bold()).padding(.top, 30)
            DogFace(tint: model.timerTint, animated: true, expression: model.state.noDelete == true ? .smug : .tear).frame(width: 110, height: 110)
            Text("消したくなったときのために、iPhoneからアプリを消せないようにします。オンのあいだは、WanLock も ほかのアプリも消せません。").multilineTextAlignment(.center)
            Toggle("アプリを消せないようにする", isOn: Binding(get: { model.state.noDelete == true }, set: { value in
                Task {
                    if value && !model.authorized { await model.authorize() }
                    if !value || model.authorized { model.save { $0.noDelete = value ? true : nil } }
                }
            })).padding(20).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 22))
            Text("アプリを消したいときは、ここでオフにしてください。").font(.footnote)
            Spacer()
            Button("閉じる") { dismiss() }.font(.headline).padding(.bottom, 16)
        }.padding(24).foregroundStyle(Color.wanText).tint(model.timerTint).background(Color.focusBackground).presentationDetents([.large])
    }
}

/// ワンちゃんの体と同じ、もこもこの形(下のボタンの枠)
struct FluffyShape: Shape {
    var bumps = 12
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let bumpR = r * 0.26
        let ringR = r - bumpR
        var path = Path(ellipseIn: CGRect(x: c.x - ringR, y: c.y - ringR, width: ringR * 2, height: ringR * 2))
        for i in 0..<bumps {
            let a = Double(i) / Double(bumps) * 2 * .pi
            let p = CGPoint(x: c.x + ringR * CGFloat(Foundation.cos(a)), y: c.y + ringR * CGFloat(Foundation.sin(a)))
            path.addEllipse(in: CGRect(x: p.x - bumpR, y: p.y - bumpR, width: bumpR * 2, height: bumpR * 2))
        }
        return path
    }
}

extension View {
    /// iOS 26 ではリキッドグラス(ガラスのようなボタン)。それより前は、すりガラスの背景
    @ViewBuilder func liquidGlass<S: Shape>(_ shape: S, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(tint.map { Glass.regular.tint($0.opacity(0.25)).interactive() } ?? Glass.regular.interactive(), in: shape)
        } else {
            self.background(tint.map { AnyShapeStyle($0.opacity(0.15)) } ?? AnyShapeStyle(.regularMaterial), in: shape)
        }
    }
}
