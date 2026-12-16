import Foundation
import FamilyControls
import ManagedSettings
import Darwin
import WidgetKit
import DeviceActivity

struct StudyRecord: Codable, Identifiable, Equatable {
    var id: UUID
    var start: Date
    var end: Date
    var subject: String
    var completed: Bool
    var seconds: Double { max(0, end.timeIntervalSince(start)) }
}
struct StudySession: Codable {
    var id = UUID()
    var start: Date
    var focusEnd: Date
    var restEnd: Date
    var subject: String
    var focusFinished: Bool?
    /// ストップウォッチ式(やめるまで数える)
    var countUp: Bool?
    /// 自動でくり返したときの何回目か(1から)
    var cycle: Int?
    /// 一時停止した時刻(止めているあいだは時間が進まない)
    var pausedAt: Date?
    var notificationSeriesID: UUID?
    var notificationSeries: UUID { notificationSeriesID ?? id }
    /// 過ぎた時刻を「1秒後」にずらして通知しない。一時停止・数え上げ中も通知しない。
    func notificationBoundaries(at now: Date) -> [TimerNotificationBoundary] {
        guard countUp != true, pausedAt == nil else { return [] }
        var boundaries: [TimerNotificationBoundary] = []
        if focusFinished != true && focusEnd > now && restEnd > focusEnd {
            boundaries.append(.init(id: "focus-end", date: focusEnd, seriesID: notificationSeries))
        }
        if restEnd > now { boundaries.append(.init(id: "rest-end", date: restEnd, seriesID: notificationSeries)) }
        return boundaries
    }
    func remainingFraction(at now: Date) -> Double {
        let resting = now >= focusEnd || focusFinished == true
        let beginning = resting ? focusEnd : start
        let ending = resting ? restEnd : focusEnd
        let duration = ending.timeIntervalSince(beginning)
        guard duration > 0 else { return 0 }
        return min(1, max(0, ending.timeIntervalSince(now) / duration))
    }
}
struct TimerNotificationBoundary: Equatable {
    var id: String
    var date: Date
    var seriesID: UUID? = nil
    var requestIdentifier: String { "wanlock.timer.\(seriesID?.uuidString ?? "legacy").\(id).\(Int(date.timeIntervalSince1970))" }
}
struct BlockingSchedule: Codable, Identifiable {
    var id = UUID()
    var revision: UUID?
    var name = "時間帯ブロック"
    var startMinute = 7 * 60 + 20
    var endMinute = 8 * 60 + 50
    var weekdays: Set<Int> = Set(1...7)
    var enabled = true
    var selection = FamilyActivitySelection()
    var activityName: String { "block." + id.uuidString + (revision.map { "." + $0.uuidString } ?? "") }
    var durationMinutes: Int { (endMinute - startMinute + 1440) % 1440 }
    var timeText: String { String(format: "%02d:%02d〜%02d:%02d", startMinute / 60, startMinute % 60, endMinute / 60, endMinute % 60) }
    func isActive(at now: Date, calendar: Calendar = .current) -> Bool {
        guard enabled, startMinute != endMinute else { return false }
        let weekday = calendar.component(.weekday, from: now)
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        if startMinute < endMinute { return weekdays.contains(weekday) && minute >= startMinute && minute < endMinute }
        if minute >= startMinute { return weekdays.contains(weekday) }
        let previous = weekday == 1 ? 7 : weekday - 1
        return minute < endMinute && weekdays.contains(previous)
    }
}
enum HomeSummary: String, Codable, CaseIterable, Identifiable {
    case study, screenTime, both
    var id: String { rawValue }
    static let chartOptions: [HomeSummary] = [.screenTime, .study]
    /// 以前の「両方」はデータを残したまま、統計から切り替えられる形にする。
    var chartSelection: HomeSummary { self == .screenTime ? .screenTime : .study }
    var title: String { self == .both ? "両方" : self == .study ? "統計" : "スクリーンタイム" }
    var detail: String { self == .both ? "ホームのボタンで表示を切り替える" : self == .study ? "勉強時間を日・週のグラフで見る" : "スマホを使った時間を見る" }
    var symbol: String { self == .both ? "square.grid.2x2" : self == .study ? "chart.bar" : "hourglass" }
    var showsStudy: Bool { self != .screenTime }
    var showsScreenTime: Bool { self != .study }
}
struct StudyState: Codable {
    var records: [StudyRecord] = []
    var session: StudySession?
    var focusApps = FamilyActivitySelection()
    var restApps = FamilyActivitySelection()
    var freeRest = true
    var restrictions = false
    var schedules: [BlockingSchedule]?
    var timerColorHex: String?
    var appearance: String?
    var subject = "勉強"
    var dailyGoal = 60
    var focusMinutes = 25
    var restMinutes = 5
    // ↓ あとから足した設定(古い記録でも読めるよう、すべて省略可)
    var goalWeekday: Int?
    var goalWeekend: Int?
    var tags: [StudyTag]?
    var userKind: String?
    var countUp: Bool?
    var lockout: Bool?
    var autoRun: Bool?
    var longBreakMinutes: Int?
    var sound: Bool?
    var vibration: Bool?
    var noise: String?
    var unblocks: [UnblockEvent]?
    var tempUnblocks: [TempUnblock]?
    var pendingUnblock: PendingUnblock?
    var blockedDays: [String]?
    /// 日ごとの目標(分)と予定のメモ。キーは "yyyy-MM-dd"
    var dayGoals: [String: Int]?
    var plans: [String: String]?
    /// アプリを消せないようにする
    var noDelete: Bool?
    /// 画面の上のグラデーション(色コード。空ならなし)
    var headerColors: [String]?
    /// 使いすぎブロック(1日に使える時間をこえたらブロック)と、こえた日
    var limits: [LimitRule]?
    var limitHits: [String: String]?
    /// 友達との共有(コード・名前・フォロー中の友達・ブロック・いいね)
    var social: SocialInfo?
    /// はじめての画面を終えたか
    var onboarded: Bool?
    /// 古い記録は、これまでどおり勉強時間・ランキングなしで開く。
    var homeSummary: HomeSummary?
    var homeChoiceConfirmed: Bool?
    var alarmSound: Bool?
    var rankingEnabled: Bool?
    var selectedHomeSummary: HomeSummary { homeSummary ?? .study }
    var needsHomeChoice: Bool { homeChoiceConfirmed != true }
    var showsRanking: Bool { rankingEnabled == true }
    /// 「集中中はすべてのアプリをブロック(使うアプリだけ自分で選ぶ)」に切り替えたか
    var blockAllDefault: Bool?
    /// 今ブロック中の使いすぎブロック
    func activeLimits(at now: Date, calendar: Calendar = .current) -> [LimitRule] {
        let today = StudyState.dayKey(now, calendar: calendar)
        let weekday = calendar.component(.weekday, from: now)
        return (limits ?? []).filter { $0.enabled && $0.weekdays.contains(weekday) && limitHits?[$0.id.uuidString] == today }
    }

    /// その日の目標(分)。平日・週末で分けていなければ dailyGoal
    func goalMinutes(on day: Date, calendar: Calendar = .current) -> Int {
        if let custom = dayGoals?[StudyState.dayKey(day, calendar: calendar)] { return custom }
        return calendar.isDateInWeekend(day) ? (goalWeekend ?? dailyGoal) : (goalWeekday ?? dailyGoal)
    }
    var tagList: [StudyTag] { tags ?? StudyTag.defaults(for: userKind) }
    func tagColor(_ name: String) -> String { timerColorHex ?? "#31B0FF" }
    /// 今、ブロックしているか(集中のブロックか、時間帯ブロック)
    func isBlocking(at now: Date) -> Bool {
        let p = phase(at: now)
        return (restrictions && p != "idle" && !(p == "rest" && freeRest)) || !activeBlockingSchedules(at: now).isEmpty || !activeLimits(at: now).isEmpty
    }
    mutating func noteBlocking(at now: Date) {
        guard isBlocking(at: now) else { return }
        let key = StudyState.dayKey(now)
        if !(blockedDays ?? []).contains(key) { blockedDays = (blockedDays ?? []) + [key] }
    }
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// 期間の目標(分)。日はその日の目標、週・月・年は決まった時間
    func periodGoalMinutes(_ unit: Calendar.Component, start: Date) -> Int {
        switch unit {
        case .weekOfYear: return 10 * 60
        case .month: return 50 * 60
        case .year: return 100 * 60
        default: return goalMinutes(on: start)
        }
    }
    /// 休憩の長さ(4回ごとに長い休憩)
    func restLength(cycle: Int) -> Int {
        if let long = longBreakMinutes, long > 0, cycle % 4 == 0 { return long }
        return restMinutes
    }
    /// 新しい集中を作る(ストップウォッチ式は最大12時間)
    func makeSession(at now: Date, cycle: Int = 1) -> StudySession {
        let up = countUp == true
        let focus = up ? 12 * 3600.0 : Double(focusMinutes * 60)
        let rest = up ? 0 : Double(restLength(cycle: cycle) * 60)
        let name = subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "勉強" : subject
        return StudySession(start: now, focusEnd: now.addingTimeInterval(focus), restEnd: now.addingTimeInterval(focus + rest), subject: name, countUp: up ? true : nil, cycle: cycle)
    }
    func activeBlockingSchedules(at now: Date, calendar: Calendar = .current) -> [BlockingSchedule] {
        (schedules ?? []).filter { $0.isActive(at: now, calendar: calendar) }
    }
    func phase(at now: Date) -> String {
        guard let session else { return "idle" }
        let t = session.pausedAt ?? now
        guard t < session.restEnd else { return "idle" }
        return t < session.focusEnd && session.focusFinished != true ? "focus" : "rest"
    }
    mutating func settle(at time: Date) {
        guard let active = session else { return }
        let now = active.pausedAt ?? time
        if (now >= active.focusEnd || active.focusFinished == true) && !records.contains(where: { $0.id == active.id }) {
            records.append(StudyRecord(id: active.id, start: active.start, end: active.focusEnd, subject: active.subject, completed: true))
        }
        if now >= active.restEnd { session = nil }
    }
    mutating func stop(at time: Date) {
        settle(at: time)
        // 10秒未満で止めたときは記録しない(まちがえて押したときに、数秒の記録が残らないように)
        if let active = session, !records.contains(where: { $0.id == active.id }) {
            let now = min(active.pausedAt ?? time, active.focusEnd)
            if now.timeIntervalSince(active.start) >= 10 {
                records.append(StudyRecord(id: active.id, start: active.start, end: now, subject: active.subject, completed: active.countUp == true))
            }
        }
        session = nil
    }
    /// その日に勉強した秒数(今やっている集中もふくむ。画面に出すときはこちら)
    func liveSeconds(on day: Date, now: Date = Date(), calendar: Calendar = .current) -> Double {
        var total = seconds(on: day, calendar: calendar)
        guard let active = session, !records.contains(where: { $0.id == active.id }) else { return total }
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
        var spans = records.map { ($0.start, $0.end) }
        spans.append((active.start, min(active.pausedAt ?? now, active.focusEnd)))
        total = coveredSeconds(spans, from: dayStart, to: dayEnd)
        return total
    }
    // Split records at local midnight: an overnight session belongs to both days.
    func seconds(on day: Date, calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        return coveredSeconds(records.map { ($0.start, $0.end) }, from: start, to: end)
    }
}
/// 期間の中で、勉強していた秒数。記録が重なっていても、同じ時間を2回数えない
func coveredSeconds(_ spans: [(Date, Date)], from: Date, to: Date) -> Double {
    let clipped = spans.compactMap { span -> (Date, Date)? in
        let a = max(span.0, from), b = min(span.1, to)
        return a < b ? (a, b) : nil
    }.sorted { $0.0 < $1.0 }
    var total = 0.0
    var current: (Date, Date)?
    for (a, b) in clipped {
        if let c = current, a <= c.1 { current = (c.0, max(c.1, b)) }
        else {
            if let c = current { total += c.1.timeIntervalSince(c.0) }
            current = (a, b)
        }
    }
    if let c = current { total += c.1.timeIntervalSince(c.0) }
    return total
}

enum StudyDisk {
    static let group = "group.com.wanlock.app"
    static let shield = ManagedSettingsStore(named: .init("tsumilog"))
    static let scheduledShield = ManagedSettingsStore(named: .init("tsumilog.schedules"))
    static let removal = ManagedSettingsStore(named: .init("tsumilog.nodelete"))
    static let limitShield = ManagedSettingsStore(named: .init("tsumilog.limits"))
    static var directory: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tsumilog")
    }
    /// 記録ファイルが最後に書かれた時刻(拡張機能が書きかえたかを、軽く調べるため)
    static var modified: Date? {
        (try? FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent("state.json").path))?[.modificationDate] as? Date
    }
    @discardableResult static func update(refreshWidgets: Bool = true, _ change: (inout StudyState) -> Void = { _ in }) throws -> StudyState {
        let folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = open(folder.appendingPathComponent("state.lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { flock(fd, LOCK_UN); close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        let url = folder.appendingPathComponent("state.json")
        var state: StudyState
        if FileManager.default.fileExists(atPath: url.path) {
            state = try JSONDecoder().decode(StudyState.self, from: Data(contentsOf: url))
        } else { state = StudyState() }
        change(&state)
        state.noteBlocking(at: Date())
        if let open = state.tempUnblocks { state.tempUnblocks = open.filter { $0.until > Date() } }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let encoded = try encoder.encode(state)
        let changed = (try? Data(contentsOf: url)) != encoded
        if changed { try encoded.write(to: url, options: .atomic) }
        // 制限を先に適用する。拡張のメモリ制限でウィジェット集計が止まっても、ブロックは残す。
        apply(state)
        let missingWidgetData = StudyWidgetData.url.map { !FileManager.default.fileExists(atPath: $0.path) || StudyWidgetData.read().schema != 3 } ?? false
        if refreshWidgets && (changed || missingWidgetData) {
            let pending = state.session.flatMap { active in state.records.contains(where: { $0.id == active.id }) ? nil : active }
            var hours: [WidgetStudyDay] = []
            for offset in 0..<8 {
                let day = Calendar.current.date(byAdding: .day, value: -offset, to: Calendar.current.startOfDay(for: Date()))!
                let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: day)!
                var cursor = day
                while cursor < dayEnd {
                    let next = Calendar.current.date(byAdding: .hour, value: 1, to: cursor)!
                    let seconds = coveredSeconds(state.records.map { ($0.start, $0.end) }, from: cursor, to: next)
                    hours.append(.init(date: cursor, seconds: seconds)); cursor = next
                }
            }
            let snapshot = StudyWidgetData(updated: Date(), days: (0..<8).map { offset in
                let day = Calendar.current.date(byAdding: .day, value: -offset, to: Calendar.current.startOfDay(for: Date()))!
                return WidgetStudyDay(date: day, seconds: state.seconds(on: day))
            }, goal: state.goalMinutes(on: Date()), focusEnd: state.session?.focusEnd, restEnd: state.session?.restEnd, subject: state.session?.subject, pendingStart: pending?.start, pendingEnd: pending.map { min($0.pausedAt ?? $0.focusEnd, $0.focusEnd) }, hours: hours, appearance: state.appearance, schema: 3, timerColorHex: state.timerColorHex, parts: {
                let today = Calendar.current.startOfDay(for: Date())
                var result: [WidgetPart] = []
                var cursor = today
                for _ in 0..<24 {
                    let next = Calendar.current.date(byAdding: .hour, value: 1, to: cursor)!
                    for (subject, list) in Dictionary(grouping: state.records, by: \.subject) {
                        let seconds = coveredSeconds(list.map { ($0.start, $0.end) }, from: cursor, to: next)
                        if seconds > 0 { result.append(.init(date: cursor, subject: subject, seconds: seconds)) }
                    }
                    cursor = next
                }
                return result
            }())
            if let widgetURL = StudyWidgetData.url {
                try? JSONEncoder().encode(snapshot).write(to: widgetURL, options: .atomic)
                WidgetCenter.shared.reloadTimelines(ofKind: "TsumilogStudy")
            }
        }
        return state
    }
    static func apply(_ state: StudyState, at now: Date = Date()) {
        // 許可の要求はアプリ側で行い、権限の強制は OS に任せる。
        // 拡張では AuthorizationCenter が未初期化のため、ここで参照すると制限を誤って解除してしまう。
        removal.application.denyAppRemoval = state.noDelete == true ? true : nil
        let opened = (state.tempUnblocks ?? []).filter { $0.until > now }
        let openTokens = Set(opened.compactMap { $0.token })
        let openAll = opened.contains { $0.token == nil }
        let hitLimits = state.activeLimits(at: now)
        if !hitLimits.isEmpty && !openAll {
            let apps = hitLimits.reduce(into: Set<ApplicationToken>()) { $0.formUnion($1.selection.applicationTokens) }.subtracting(openTokens)
            let cats = hitLimits.reduce(into: Set<ActivityCategoryToken>()) { $0.formUnion($1.selection.categoryTokens) }
            let webs = hitLimits.reduce(into: Set<WebDomainToken>()) { $0.formUnion($1.selection.webDomainTokens) }
            limitShield.shield.applications = apps.isEmpty ? nil : apps
            limitShield.shield.applicationCategories = cats.isEmpty ? nil : .specific(cats)
            limitShield.shield.webDomainCategories = cats.isEmpty ? nil : .specific(cats)
            limitShield.shield.webDomains = webs.isEmpty ? nil : webs
        } else { limitShield.clearAllSettings() }
        // 古い予定の終了コールバックが遅れて来ても、保存済みの時刻・曜日を基準にする。
        let activeRules = state.activeBlockingSchedules(at: now)
        if !activeRules.isEmpty && !openAll {
            let applications = activeRules.reduce(into: Set<ApplicationToken>()) { $0.formUnion($1.selection.applicationTokens) }.subtracting(openTokens)
            let categories = activeRules.reduce(into: Set<ActivityCategoryToken>()) { $0.formUnion($1.selection.categoryTokens) }
            let websites = activeRules.reduce(into: Set<WebDomainToken>()) { $0.formUnion($1.selection.webDomainTokens) }
            scheduledShield.shield.applications = applications.isEmpty ? nil : applications
            scheduledShield.shield.applicationCategories = categories.isEmpty ? nil : .specific(categories)
            scheduledShield.shield.webDomainCategories = categories.isEmpty ? nil : .specific(categories)
            scheduledShield.shield.webDomains = websites.isEmpty ? nil : websites
        } else { scheduledShield.clearAllSettings() }
        guard state.restrictions else {
            shield.clearAllSettings(); return
        }
        let phase = state.phase(at: now)
        guard phase != "idle", !(phase == "rest" && state.freeRest), !openAll else {
            shield.clearAllSettings(); return
        }
        let allowed = phase == "focus" ? state.focusApps : state.restApps
        shield.shield.applicationCategories = .all(except: allowed.applicationTokens.union(openTokens))
        shield.shield.webDomainCategories = .all(except: allowed.webDomainTokens)
    }
}

/// 科目タグ
struct StudyTag: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var colorHex: String
    static let palette = ["#31B0FF"]
    /// はじめから入っているタグ(学生と、それ以外)。色は名前ごとに決めておく
    static let studentDefaults: [(String, String)] = [
        ("課題", "#31B0FF"), ("試験勉強", "#31B0FF"), ("研究", "#31B0FF"), ("授業の復習", "#31B0FF"), ("インターン", "#31B0FF"),
        ("運動", "#31B0FF"), ("読書", "#31B0FF"), ("趣味", "#31B0FF"), ("進路", "#31B0FF"), ("デジタルデトックス", "#31B0FF"), ("その他", "#31B0FF")]
    static let workerDefaults: [(String, String)] = [
        ("仕事", "#31B0FF"), ("勉強", "#31B0FF"), ("読書", "#31B0FF"), ("瞑想", "#31B0FF"), ("ミーティング", "#31B0FF"),
        ("運動", "#31B0FF"), ("趣味", "#31B0FF"), ("デジタルデトックス", "#31B0FF"), ("その他", "#31B0FF")]
    /// 前のバージョンで入っていたタグ(自分で変えていなければ、新しいタグに入れかえる)
    static let oldDefaultNames: [[String]] = [["仕事", "勉強", "読書", "運動", "趣味", "家事", "その他"],
                                              ["総合", "数学", "国語", "英語", "理科", "社会", "読書", "趣味", "その他"]]
    static func defaults(for kind: String?) -> [StudyTag] {
        (kind == "worker" ? workerDefaults : studentDefaults).map { StudyTag(name: $0.0, colorHex: $0.1) }
    }
}
/// ブロックを解除した記録
struct UnblockEvent: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var minutes: Int
}
/// 一時的な解除(token が nil ならすべて)
struct TempUnblock: Codable {
    var id = UUID()
    var token: ApplicationToken?
    var until: Date
}
/// ブロック画面で「解除したい」を押したアプリ
struct PendingUnblock: Codable {
    var token: ApplicationToken?
    var date: Date
}

extension StudyDisk {
    /// 休憩が終わったら、自動で次の集中を始める(アプリとモニターの両方から呼ぶ)
    static func continueCycle(_ state: inout StudyState, at now: Date) -> StudySession? {
        guard state.autoRun == true, state.countUp != true, let active = state.session, now >= active.restEnd, now.timeIntervalSince(active.restEnd) < 120 else { return nil }
        state.settle(at: now)
        var next = state.makeSession(at: active.restEnd, cycle: (active.cycle ?? 1) + 1)
        next.notificationSeriesID = active.notificationSeries
        guard next.restEnd > now else { return nil }
        state.session = next
        return next
    }
    /// 集中のあいだ OS に見張ってもらう(休憩に入るとき・終わるときにモニターが動く)
    static func monitor(_ session: StudySession, restMinutes: Int) throws {
        let calendar = Calendar.current
        let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let begin = max(session.start, Date())
        let end = max(session.restEnd, begin.addingTimeInterval(15 * 60 + 5))
        let warning: DateComponents? = session.countUp == true ? nil : DateComponents(minute: max(0, Int(end.timeIntervalSince(session.focusEnd) / 60)))
        let schedule = DeviceActivitySchedule(intervalStart: calendar.dateComponents(fields, from: begin), intervalEnd: calendar.dateComponents(fields, from: end), repeats: false, warningTime: warning)
        try DeviceActivityCenter().startMonitoring(DeviceActivityName(session.id.uuidString), during: schedule)
    }
    /// 一時的な解除のあと、決まった時間にブロックを戻すための見張り(15分より短いときは「終わる前のお知らせ」を使う)
    static func monitorUnblock(_ unblock: TempUnblock, from now: Date) throws {
        let calendar = Calendar.current
        let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let minutes = max(1, Int(ceil(unblock.until.timeIntervalSince(now) / 60)))
        let length = max(15, minutes)
        let end = now.addingTimeInterval(Double(length * 60))
        let schedule = DeviceActivitySchedule(intervalStart: calendar.dateComponents(fields, from: now), intervalEnd: calendar.dateComponents(fields, from: end), repeats: false, warningTime: length > minutes ? DateComponents(minute: length - minutes) : nil)
        try DeviceActivityCenter().startMonitoring(DeviceActivityName("unblock." + unblock.id.uuidString), during: schedule)
    }
}

/// 名言(ブロック画面・記録のページで表示)
enum Quotes {
    static let all: [(String, String)] = [
        ("千里の道も一歩から", "ことわざ"),
        ("継続は力なり", "ことわざ"),
        ("急がば回れ", "ことわざ"),
        ("塵も積もれば山となる", "ことわざ"),
        ("石の上にも三年", "ことわざ"),
        ("七転び八起き", "ことわざ"),
        ("明日じゃなくて、今やろう。", "ワンちゃん"),
        ("あと5分だけ、いっしょにがんばろ。", "ワンちゃん"),
        ("スマホはあとでも見られるよ。", "ワンちゃん"),
        ("今日の自分に、ちょっとだけ勝とう。", "ワンちゃん"),
    ]
    static func of(day: Date) -> (String, String) {
        all[(Calendar.current.ordinality(of: .day, in: .era, for: day) ?? 0) % all.count]
    }
}


/// 使いすぎブロック: 選んだアプリを1日に minutes 分使ったら、その日はブロック
struct LimitRule: Codable, Identifiable {
    var id = UUID()
    var revision: UUID?
    var name = "使いすぎブロック"
    var minutes = 60
    var weekdays: Set<Int> = Set(1...7)
    var enabled = true
    var selection = FamilyActivitySelection()
    var activityName: String { "limit." + id.uuidString + (revision.map { "." + $0.uuidString } ?? "") }
}

/// 友達との共有の設定(iCloud の公開データベースに、自分の記録を置く)
struct SocialInfo: Codable {
    var code: String
    var name: String
    var enabled = true
    /// 勉強するたびに自動で共有するか(オフなら「今の記録を共有」を押したときだけ)
    var autoShare = false
    var friends: [String] = []
    var blocked: [String] = []
    var likes: [String] = []
    /// 友達の記録へのリアクション(記録のID → ワンちゃんの表情)と、コメント
    var reactions: [String: String] = [:]
    var comments: [SocialComment] = []
    static func displayName(_ name: String, code: String) -> String {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        return trimmed.isEmpty ? code : trimmed
    }
    init(code: String, name: String = "") { self.code = code; self.name = Self.displayName(name, code: code) }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        name = Self.displayName(try c.decodeIfPresent(String.self, forKey: .name) ?? "", code: code)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        autoShare = try c.decodeIfPresent(Bool.self, forKey: .autoShare) ?? false
        friends = try c.decodeIfPresent([String].self, forKey: .friends) ?? []
        blocked = try c.decodeIfPresent([String].self, forKey: .blocked) ?? []
        likes = try c.decodeIfPresent([String].self, forKey: .likes) ?? []
        reactions = try c.decodeIfPresent([String: String].self, forKey: .reactions) ?? [:]
        comments = try c.decodeIfPresent([SocialComment].self, forKey: .comments) ?? []
    }
}
struct SocialComment: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var post: String
    var text: String
    var date: Date
}
