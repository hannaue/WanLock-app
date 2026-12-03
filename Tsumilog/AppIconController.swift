import UIKit

extension StudyState {
    /// 今日(今日がまだなら昨日)から数えて、1分以上勉強した日が何日続いているか
    func studyStreak(at now: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: now)
        if seconds(on: day, calendar: calendar) < 60 {
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        var count = 0
        while seconds(on: day, calendar: calendar) >= 60, count < 3650 {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    /// 途中でやめずに最後まで続けた、いちばん新しい集中の終わった時刻
    var lastCompletedFocusEnd: Date? {
        records.filter(\.completed).map(\.end).max()
    }
}

@MainActor final class AppIconController {
    static let shared = AppIconController()
    static let preferenceKey = "automaticMascotIcon"
    private var changing = false
    private var failedName: String?
    let firstUse: Date
    private init() {
        // アイコンを変えるたびに iOS の通知が出るので、最初はオフ(アプリの中のワンちゃんの表情は変わる)
        UserDefaults.standard.register(defaults: [Self.preferenceKey: false])
        firstUse = UserDefaults.standard.object(forKey: "mascotFirstUse") as? Date ?? Date()
        UserDefaults.standard.set(firstUse, forKey: "mascotFirstUse")
    }
    func mood(for state: StudyState, at now: Date = Date()) -> MascotIconMood {
        let seconds = state.liveSeconds(on: now, now: now)
        // 今の集中が時間どおり終わっていれば、それも「最後まで続けた」に数える
        var completedEnd = state.lastCompletedFocusEnd
        if let session = state.session, now >= session.focusEnd {
            completedEnd = max(completedEnd ?? session.focusEnd, session.focusEnd)
        }
        return MascotIconMood.resolve(todaySeconds: seconds, lastStudy: state.records.map(\.end).max(), firstUse: firstUse,
                                      now: now, phase: state.phase(at: now), streakDays: state.studyStreak(at: now),
                                      lastCompletedFocusEnd: completedEnd)
    }
    func update(_ state: StudyState) {
        let app = UIApplication.shared
        guard app.applicationState == .active, app.supportsAlternateIcons, !changing else { return }
        let mood = UserDefaults.standard.bool(forKey: Self.preferenceKey) ? self.mood(for: state) : .neutral
        let desired = mood.iconName
        guard app.alternateIconName != desired, failedName != mood.rawValue else { return }
        changing = true
        app.setAlternateIconName(desired) { [weak self] error in
            Task { @MainActor in
                self?.changing = false
                self?.failedName = error == nil ? nil : mood.rawValue
            }
        }
    }
}
