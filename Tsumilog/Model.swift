import SwiftUI
import DeviceActivity
import FamilyControls
import UserNotifications
import ManagedSettings
import AudioToolbox

@MainActor final class StudyModel: ObservableObject {
    @Published var state = StudyState()
    @Published var error: String?
    @Published var authorized = false
    @Published var timerNotice: TimerNotice?
    private var feedbackTask: Task<Void, Never>?
    private var notificationGeneration = 0
    private var notificationObserver: NSObjectProtocol?
    private var lastAlertIdentifier: String?
    /// その場の反応で、少しのあいだだけ出すワンちゃんの表情
    @Published var dogReaction: DogExpression?
    var dogTaps: [Date] = []
    /// ブロック画面から「解除したい」と来たときに出す画面
    @Published var unblockRequest: PendingUnblock?
    private var lastPhase = "idle"
    private var reactionTask: Task<Void, Never>?
    let center = DeviceActivityCenter()

    func react(_ face: DogExpression, seconds: Double) {
        dogReaction = face
        reactionTask?.cancel()
        reactionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.dogReaction = nil
        }
    }
    /// 集中しているあいだ、1秒ごとに画面を描きなおす(統計・ホーム・メーターの時間が、そのまま増えていくように)
    private var ticker: Timer?
    private var lastRefresh = Date.distantPast
    private var lastModified: Date?
    private var lastSchedules: Set<UUID> = []
    private var lastFace: DogExpression?
    /// 前に1秒ごとの確認をした時刻(アプリを開いたまま時間が来たかを見分ける)
    private var lastTickAt = Date.distantPast
    /// 自分で止めたときは、終わりの音を鳴らさない
    private var quietPhaseChange = false
    /// 1秒ごと。何か変わったときだけ refresh する(毎秒ファイルを読み書きしてブロックをかけ直すと、とても重いため)
    private func tick() {
        guard UIApplication.shared.applicationState != .background else { return }
        let now = Date()
        // 直前の1秒にも開いていた = 時間が来た瞬間を見ている
        let live = now.timeIntervalSince(lastTickAt) < 3
        lastTickAt = now
        let phase = state.phase(at: now)
        let schedules = Set(state.activeBlockingSchedules(at: now).map(\.id))
        let ended = state.session.map { session in
            phase == "idle" || (phase == "rest" && !state.records.contains { $0.id == session.id })
        } ?? false
        let reopened = (state.tempUnblocks ?? []).contains { $0.until <= now }
        let allowed = AuthorizationCenter.shared.authorizationStatus == .approved
        if phase != lastPhase || ended || reopened || schedules != lastSchedules || allowed != authorized
            || now.timeIntervalSince(lastRefresh) >= 30 || StudyDisk.modified != lastModified {
            refresh(alert: live)
        } else if phase == "focus", state.session?.pausedAt == nil {
            objectWillChange.send()
        } else {
            // 待っているときの表情(きょろきょろ・休憩のもぐもぐなど)が変わるときだけ描き直す
            let face = state.dogExpression(at: now, firstUse: AppIconController.shared.firstUse)
            if face != lastFace { lastFace = face; objectWillChange.send() }
        }
    }
    init() {
        notificationObserver = NotificationCenter.default.addObserver(forName: .wanlockTimerNotification, object: nil, queue: .main) { [weak self] note in
            guard let identifier = note.object as? String else { return }
            Task { @MainActor in self?.receivedTimerNotification(identifier) }
        }
        refresh()
        restoreBlockingSchedules()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // スクロールしているあいだも止まらないように
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        #if DEBUG
        if ProcessInfo.processInfo.environment["TSUMILOG_RING_PREVIEW"] == "1" {
            let now = Date()
            save { $0.session = StudySession(start: now.addingTimeInterval(-750), focusEnd: now.addingTimeInterval(750), restEnd: now.addingTimeInterval(1050), subject: "勉強") }
        }
        if ProcessInfo.processInfo.environment["TSUMILOG_PREVIEW"] == "1" {
            save { state in
                state.session = nil
                state.records = (0..<7).flatMap { offset -> [StudyRecord] in
                    let day = Calendar.current.date(byAdding: .day, value: -offset, to: Date())!
                    let base = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
                    return (0..<[3, 2, 4, 1, 3, 2, 1][offset]).map { index in
                        let start = base.addingTimeInterval(Double(index * 1800))
                        return StudyRecord(id: UUID(), start: start, end: start.addingTimeInterval(1500), subject: index % 2 == 0 ? "数学" : "英語", completed: true)
                    }
                }
            }
        }
        #endif
    }
    /// alert: アプリを開いたまま集中や休憩の時間が来たら、音とバイブで知らせる
    func refresh(alert: Bool = false) {
        let previousSession = state.session
        defer {
            lastRefresh = Date()
            lastModified = StudyDisk.modified
            lastSchedules = Set(state.activeBlockingSchedules(at: Date()).map(\.id))
        }
        let wasAuthorized = authorized
        authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        do {
            var started: StudySession?
            state = try StudyDisk.update {
                // 目標をまだ自分で決めていなければ、キリのいい1時間に(前の版の100分から)
                if $0.dailyGoal == 100 && $0.goalWeekday == nil && $0.goalWeekend == nil { $0.dailyGoal = 60 }
                // まちがえて押したときの、10秒未満の記録は消す(前の版で残ったもの)
                if $0.records.contains(where: { $0.seconds < 10 }) { $0.records.removeAll { $0.seconds < 10 } }
                // 前の版で、時間を数え上げる集中を途中でやめたときに入ってしまった12時間の記録は消す
                if $0.records.contains(where: { $0.seconds >= 12 * 3600 - 60 }) { $0.records.removeAll { $0.seconds >= 12 * 3600 - 60 } }
                // 前の版で、途中でやめたのに最後までの時間が入った記録は、次の記録と重なる。重なったぶんを切る
                let sorted = $0.records.sorted { $0.start < $1.start }
                var trimmed = sorted
                for i in trimmed.indices.dropLast() where trimmed[i].end > trimmed[i + 1].start { trimmed[i].end = max(trimmed[i].start, trimmed[i + 1].start) }
                if trimmed != sorted { $0.records = trimmed.filter { $0.seconds >= 10 } }
                // 集中中は、いつもすべてのアプリをブロック(使えるアプリは自分で選ぶ)
                if $0.blockAllDefault != true { $0.restrictions = true; $0.blockAllDefault = true }
                started = StudyDisk.continueCycle(&$0, at: Date())
                $0.settle(at: Date())
            }
            if authorized && !wasAuthorized { restoreBlockingSchedules() }
            if let started { try? StudyDisk.monitor(started, restMinutes: state.restLength(cycle: started.cycle ?? 1)); Task { await notifications(for: started) } }
            AppIconController.shared.update(state); ThemeColors.save(state.timerColorHex); SocialModel.shared.push(state)
            CloudBackup.shared.save()
            let phase = state.phase(at: Date())
            if phase != lastPhase {
                if !quietPhaseChange {
                    if phase == "rest" { timerNotice = .rest }
                    else if lastPhase != "idle" { timerNotice = phase == "focus" ? .focus : .finished }
                    if alert, lastPhase != "idle" {
                        let boundary = previousSession.map { TimerNotificationBoundary(id: lastPhase == "focus" ? "focus-end" : "rest-end", date: lastPhase == "focus" ? $0.focusEnd : $0.restEnd, seriesID: $0.notificationSeries) }
                        timerAlert(identifier: boundary?.requestIdentifier)
                    }
                }
                quietPhaseChange = false
                lastPhase = phase
                NoisePlayer.shared.update(noise: state.noise, playing: phase == "focus")
            }
            if let pending = state.pendingUnblock, Date().timeIntervalSince(pending.date) < 600, unblockRequest == nil { unblockRequest = pending }
        }
        catch { self.error = "記録を読み込めませんでした。再起動しても続く場合は、記録を消さずにお問い合わせください。" }
    }
    func save(_ change: (inout StudyState) -> Void) {
        let previousSound = state.sound
        let previousVibration = state.vibration
        let previousAlarm = state.alarmSound
        do { state = try StudyDisk.update(change); lastModified = StudyDisk.modified; AppIconController.shared.update(state); ThemeColors.save(state.timerColorHex); SocialModel.shared.push(state); CloudBackup.shared.save() }
        catch { self.error = "保存できませんでした。空き容量を確認してください。" }
        if previousSound != state.sound || previousVibration != state.vibration || previousAlarm != state.alarmSound {
            feedbackTask?.cancel()
            if let session = state.session, session.pausedAt == nil {
                Task { await notifications(for: session) }
            }
        }
    }
    func authorize() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            authorized = AuthorizationCenter.shared.authorizationStatus == .approved
            refresh()
            restoreBlockingSchedules()
        } catch { self.error = "スクリーンタイムの許可を取得できませんでした。実機と配布権限の設定を確認してください。" }
    }
    private var restoringAuthorization = false
    /// 起動直後の未確定状態を解消してから、保存済みの予定を復元する。
    func restoreAuthorizationIfNeeded() async {
        guard state.onboarded == true, !restoringAuthorization else { return }
        guard AuthorizationCenter.shared.authorizationStatus == .notDetermined else {
            restoreBlockingSchedules()
            return
        }
        restoringAuthorization = true
        defer { restoringAuthorization = false }
        await authorize()
    }
    func start() async {
        guard state.session == nil else { return }
        timerNotice = nil
        if state.restrictions && !authorized { error = "アプリ制限を使うには、設定からスクリーンタイムを許可してください。"; return }
        let oldTimers = center.activities.filter { name in !["block.", "limit.", "unblock."].contains { name.rawValue.hasPrefix($0) } }
        if !oldTimers.isEmpty { center.stopMonitoring(oldTimers) }
        // ちょうどの秒から始める(タイマーの数字が1秒ずつきれいに進むように)
        let now = wholeSecond(Date())
        let session = state.makeSession(at: now)
        save { $0.session = session }
        guard state.session != nil else { return }
        react(.sparkle, seconds: 2.5)   // 集中スタート: キラキラ
        if state.restrictions || state.autoRun == true {
            do { try StudyDisk.monitor(session, restMinutes: state.restLength(cycle: 1)) }
            catch { save { $0.session = nil }; self.error = "OSの自動切り替えを設定できなかったため、開始しませんでした。少し待って再度お試しください。"; return }
        }
        await notifications(for: session)
    }
    func stop() {
        timerNotice = nil
        feedbackTask?.cancel()
        let quitEarly = state.phase(at: Date()) == "focus" && state.session?.countUp != true
        let running = state.session
        // 先に記録してから見張りを止める(止めたときに、見張りが「最後まで集中した」と記録しないように)
        quietPhaseChange = true
        save { $0.stop(at: Date()) }
        if let running { center.stopMonitoring([DeviceActivityName(running.id.uuidString)]) }
        if quitEarly { react(.sulk, seconds: 4) }
        SocialModel.shared.push(state, force: true)   // 集中を途中でやめた: すねる
        cancelTimerNotifications()
    }
    /// 時間が来たときの音とバイブ(アプリを開いているとき)。音はマナーモードでも鳴らす
    func timerAlert(identifier: String? = nil) {
        if let identifier {
            guard identifier != lastAlertIdentifier else { return }
            lastAlertIdentifier = identifier
            if TimerAlarms.shared.handles(identifier) { return }
        }
        feedbackTask?.cancel()
        if state.sound != false { ChimePlayer.shared.play() }
        guard state.vibration != false else { return }
        feedbackTask = Task { [weak self] in
            for pulse in 0..<3 {
                if pulse > 0 { try? await Task.sleep(nanoseconds: 800_000_000) }
                guard !Task.isCancelled, self?.state.vibration != false,
                      UIApplication.shared.applicationState == .active else { return }
                AudioServicesPlayAlertSound(kSystemSoundID_Vibrate)
            }
        }
    }
    private var warnedNotifications = false
    private var warnedAlarms = false
    func acknowledgeTimerNotice() {
        timerNotice = nil
        feedbackTask?.cancel()
        TimerAlarms.shared.acknowledge()
    }
    func notifications(for session: StudySession) async {
        guard state.session?.id == session.id, state.session?.pausedAt == nil else { return }
        notificationGeneration += 1
        let generation = notificationGeneration
        let notifications = UNUserNotificationCenter.current()
        do {
            let allowed = try await notifications.requestAuthorization(options: [.alert, .sound])
            guard generation == notificationGeneration else { return }
            guard let current = state.session, current.id == session.id,
                  current.focusEnd == session.focusEnd, current.restEnd == session.restEnd,
                  current.pausedAt == nil else { return }
            let plan = TimerNotifications.plan(for: current, state: state)
            let alarmError = await TimerAlarms.shared.schedule(plan, enabled: state.sound != false && state.alarmSound != false)
            guard generation == notificationGeneration else { return }
            if let alarmError, !warnedAlarms { error = alarmError; warnedAlarms = true }
            if !allowed && TimerNotifications.alarmBackedIdentifiers.isEmpty && !warnedNotifications {
                warnedNotifications = true
                error = "終了のお知らせを受け取るには、iPhoneの設定でWanLockの通知またはアラームを許可してください。"
            }
            guard allowed else { return }
            let requests = TimerNotifications.requests(for: current, sound: state.sound != false, vibration: state.vibration != false, autoRun: state.autoRun == true, state: state)
            let wanted = Set(requests.map(\.identifier))
            let pending = await notifications.pendingNotificationRequests()
            guard generation == notificationGeneration else { return }
            // 周回が変わっても、今まさに鳴る休憩終了のお知らせを消さない。
            let stale = pending.filter { request in
                guard TimerNotifications.isTimer(request.identifier), !wanted.contains(request.identifier) else { return false }
                let deadline = request.content.userInfo["wanlockDeadline"] as? Double ?? .greatestFiniteMagnitude
                return deadline > Date().timeIntervalSince1970 + 3
            }.map(\.identifier)
            notifications.removePendingNotificationRequests(withIdentifiers: stale)
            for request in requests {
                guard generation == notificationGeneration else { return }
                try await notifications.add(request)
                if generation != notificationGeneration {
                    let currentIDs = state.session.map { Set(TimerNotifications.plan(for: $0, state: state).map(\.requestIdentifier)) } ?? []
                    if !currentIDs.contains(request.identifier) { notifications.removePendingNotificationRequests(withIdentifiers: [request.identifier]) }
                    return
                }
            }
        } catch { self.error = "タイマーは開始しましたが、終了通知を設定できませんでした。" }
    }
    func cancelTimerNotifications(preserveDue: Bool = false) {
        notificationGeneration += 1
        let generation = notificationGeneration
        TimerAlarms.shared.cancel(preserveAlerting: preserveDue)
        Task {
            let notifications = UNUserNotificationCenter.current()
            let pending = await notifications.pendingNotificationRequests()
            guard generation == notificationGeneration else { return }
            let ids = pending.filter {
                guard TimerNotifications.isTimer($0.identifier) else { return false }
                let date = $0.content.userInfo["wanlockDeadline"] as? Double ?? .greatestFiniteMagnitude
                return !preserveDue || date > Date().timeIntervalSince1970 + 3
            }.map(\.identifier)
            notifications.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }
    func restoreTimerNotifications() async {
        if let session = state.session, session.pausedAt == nil { await notifications(for: session) }
        else { cancelTimerNotifications(preserveDue: state.session == nil) }
    }
    private func receivedTimerNotification(_ identifier: String) {
        refresh()
        timerAlert(identifier: identifier)
        if identifier.contains("rest-end") { timerNotice = state.phase(at: Date()) == "focus" ? .focus : .finished }
        else if state.phase(at: Date()) == "rest" { timerNotice = .rest }
    }
    /// 一時停止(ブロックはそのまま。時間だけ止める)
    func pause() {
        guard let session = state.session, session.pausedAt == nil, state.phase(at: Date()) == "focus" else { return }
        // 先に止めた時刻を記録してから、見張りを止める
        save { $0.session?.pausedAt = wholeSecond(Date()) }
        center.stopMonitoring([DeviceActivityName(session.id.uuidString)])
        cancelTimerNotifications()
        react(.notice, seconds: 2)
    }
    /// 再開(止めていたぶん、終わりの時刻をうしろにずらす)
    func resume() async {
        guard let session = state.session, let pausedAt = session.pausedAt else { return }
        let gap = max(0, wholeSecond(Date()).timeIntervalSince(pausedAt).rounded())
        save {
            $0.session?.start += gap
            $0.session?.focusEnd += gap
            $0.session?.restEnd += gap
            $0.session?.pausedAt = nil
        }
        guard let resumed = state.session else { return }
        if state.restrictions || state.autoRun == true {
            try? StudyDisk.monitor(resumed, restMinutes: state.restLength(cycle: resumed.cycle ?? 1))
        }
        react(.focus, seconds: 2)
        await notifications(for: resumed)
    }
    var paused: Bool { state.session?.pausedAt != nil }
    /// ブロックを一時的に解除する(minutes 分だけ)
    func unblock(_ request: PendingUnblock, minutes: Int) {
        let now = Date()
        let open = TempUnblock(token: request.token, until: now.addingTimeInterval(Double(minutes * 60)))
        save {
            $0.tempUnblocks = ($0.tempUnblocks ?? []) + [open]
            $0.unblocks = ($0.unblocks ?? []) + [UnblockEvent(date: now, minutes: minutes)]
            $0.pendingUnblock = nil
        }
        do { try StudyDisk.monitorUnblock(open, from: now) }
        catch { self.error = "解除の時間をOSに設定できませんでした。時間になったらWanLockを開くとブロックが戻ります。" }
        unblockRequest = nil
    }
    func cancelUnblock() { save { $0.pendingUnblock = nil }; unblockRequest = nil }
    /// ロックアウト中(集中のあいだは解除もやめるのもできない)
    var lockedOut: Bool { state.lockout == true && state.phase(at: Date()) == "focus" }
    var mascotMood: MascotIconMood { AppIconController.shared.mood(for: state) }
    var timerTint: Color { selectedTimerColor(state.timerColorHex, dark: appearanceIsDark(state.appearance, at: Date())) }
    func register(_ rule: BlockingSchedule) throws {
        try center.startMonitoring(DeviceActivityName(rule.activityName), during: DeviceActivitySchedule(
            intervalStart: DateComponents(hour: rule.startMinute / 60, minute: rule.startMinute % 60),
            intervalEnd: DateComponents(hour: rule.endMinute / 60, minute: rule.endMinute % 60), repeats: true))
    }
    func restoreBlockingSchedules() {
        guard authorized else { return }
        let rules = (state.schedules ?? []).filter(\.enabled)
        let limitRules = (state.limits ?? []).filter(\.enabled)
        let names = Set(rules.map(\.activityName) + limitRules.map(\.activityName))
        let registered = Set(center.activities.map(\.rawValue))
        let activeTimer = state.session?.id.uuidString
        let stale = center.activities.filter {
            if $0.rawValue.hasPrefix("block.") || $0.rawValue.hasPrefix("limit.") { return !names.contains($0.rawValue) }
            if $0.rawValue.hasPrefix("unblock.") { return false }
            return $0.rawValue != activeTimer
        }
        if !stale.isEmpty { center.stopMonitoring(stale) }
        for rule in limitRules where !registered.contains(rule.activityName) {
            do { try registerLimit(rule) } catch { self.error = "使いすぎブロックを再設定できませんでした。" }
        }
        for rule in rules where !registered.contains(rule.activityName) {
            do { try register(rule) } catch { self.error = "時間帯ブロックを再設定できませんでした。設定を確認してください。" }
        }
    }
    @discardableResult func saveBlockingSchedule(_ proposed: BlockingSchedule) -> Bool {
        var rule = proposed
        rule.revision = UUID()
        guard authorized || !rule.enabled else { error = "スクリーンタイムを許可してください。"; return false }
        guard rule.startMinute != rule.endMinute else { error = "開始と終了は別の時刻にしてください。"; return false }
        guard rule.durationMinutes >= 15 else { error = "15分以上の時間帯を設定してください。"; return false }
        guard !rule.weekdays.isEmpty else { error = "曜日を選んでください。"; return false }
        guard !rule.selection.applicationTokens.isEmpty || !rule.selection.categoryTokens.isEmpty || !rule.selection.webDomainTokens.isEmpty else { error = "ブロックするアプリを選んでください。"; return false }
        let previous = (state.schedules ?? []).first { $0.id == rule.id }
        guard previous != nil || (state.schedules ?? []).count < 12 else { error = "時間帯は12件まで設定できます。"; return false }
        do {
            if rule.enabled { try register(rule) }
            else if let previous { center.stopMonitoring([DeviceActivityName(previous.activityName)]) }
            state = try StudyDisk.update {
                var rules = $0.schedules ?? []
                if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index] = rule } else { rules.append(rule) }
                $0.schedules = rules
            }
            if let previous { center.stopMonitoring([DeviceActivityName(previous.activityName)]) }
            return true
        } catch {
            center.stopMonitoring([DeviceActivityName(rule.activityName)])
            if let previous, previous.enabled { try? register(previous) }
            StudyDisk.apply(state)
            self.error = "時間帯を保存できませんでした。少し待って再度お試しください。"
            return false
        }
    }
    func registerLimit(_ rule: LimitRule) throws {
        let event = DeviceActivityEvent(applications: rule.selection.applicationTokens, categories: rule.selection.categoryTokens, webDomains: rule.selection.webDomainTokens, threshold: DateComponents(minute: rule.minutes))
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [DeviceActivityEvent.Name("limit"): event]
        if rule.minutes > 5 {
            // ブロックの5分前にお知らせ
            events[DeviceActivityEvent.Name("warn")] = DeviceActivityEvent(applications: rule.selection.applicationTokens, categories: rule.selection.categoryTokens, webDomains: rule.selection.webDomainTokens, threshold: DateComponents(minute: rule.minutes - 5))
        }
        try center.startMonitoring(DeviceActivityName(rule.activityName), during: DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0), intervalEnd: DateComponents(hour: 23, minute: 59), repeats: true), events: events)
    }
    @discardableResult func saveLimit(_ proposed: LimitRule) -> Bool {
        var rule = proposed
        rule.revision = UUID()
        guard authorized else { error = "スクリーンタイムを許可してください。"; return false }
        guard rule.minutes > 0 else { error = "1分以上にしてください。"; return false }
        guard !rule.weekdays.isEmpty else { error = "曜日を選んでください。"; return false }
        guard !rule.selection.applicationTokens.isEmpty || !rule.selection.categoryTokens.isEmpty || !rule.selection.webDomainTokens.isEmpty else { error = "アプリを選んでください。"; return false }
        let previous = (state.limits ?? []).first { $0.id == rule.id }
        do {
            if let previous { center.stopMonitoring([DeviceActivityName(previous.activityName)]) }
            if rule.enabled { try registerLimit(rule) }
            save {
                var list = $0.limits ?? []
                if let i = list.firstIndex(where: { $0.id == rule.id }) { list[i] = rule } else { list.append(rule) }
                $0.limits = list
                $0.limitHits?[rule.id.uuidString] = nil
            }
            return true
        } catch {
            self.error = "使いすぎブロックを保存できませんでした。少し待って再度お試しください。"
            return false
        }
    }
    func deleteLimit(_ rule: LimitRule) {
        center.stopMonitoring([DeviceActivityName(rule.activityName)])
        save { $0.limits?.removeAll { $0.id == rule.id }; $0.limitHits?[rule.id.uuidString] = nil }
    }
    func deleteBlockingSchedule(_ rule: BlockingSchedule) {
        center.stopMonitoring([DeviceActivityName(rule.activityName)])
        do { state = try StudyDisk.update { $0.schedules?.removeAll { $0.id == rule.id } } }
        catch {
            if rule.enabled { try? register(rule) }
            StudyDisk.apply(state); self.error = "削除できませんでした。"
        }
    }
    var csv: String {
        let formatter = ISO8601DateFormatter()
        func quote(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return "開始,終了,科目,秒数,完了\n" + state.records.sorted { $0.start < $1.start }.map { "\(formatter.string(from: $0.start)),\(formatter.string(from: $0.end)),\(quote($0.subject)),\(Int($0.seconds)),\($0.completed)" }.joined(separator: "\n")
    }
}
