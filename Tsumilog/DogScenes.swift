import Foundation

/// アプリの状況から、ワンちゃんの表情を決める(上にあるものほど優先)。
/// タップ・開いた瞬間・集中スタートなど「その場の反応」は StudyModel.react で一時的に上書きする。
extension StudyState {
    func dogExpression(at now: Date, firstUse: Date, calendar: Calendar = .current) -> DogExpression {
        let phase = phase(at: now)
        let hour = calendar.component(.hour, from: now)

        // 集中中: 残り1分は あせっ、それ以外は キリッ
        if phase == "focus" {
            if let session, session.focusEnd.timeIntervalSince(now) <= 60 { return .sweat }
            return .focus
        }
        // 集中を最後まで続けた直後は にんまり
        var completedEnd = lastCompletedFocusEnd
        if let session, now >= session.focusEnd { completedEnd = max(completedEnd ?? session.focusEnd, session.focusEnd) }
        if let end = completedEnd, now >= end, now.timeIntervalSince(end) < MascotIconMood.proudAfterFocus { return .smug }
        // 休憩中: よだれ と もぐもぐ を20秒ごとに交互に
        if phase == "rest" { return Int(now.timeIntervalSince1970 / 20) % 2 == 0 ? .drool : .munch }
        // 時間帯ブロックの時間中: ぐぬぬ(22時からは ぐぬぬ!!)
        if !activeBlockingSchedules(at: now, calendar: calendar).isEmpty { return hour >= 22 ? .strainHard : .strain }

        let today = liveSeconds(on: now, now: now, calendar: calendar)
        // 勉強しない日が続いたとき: 1日 うるっ / 2日 なみだ / 3日以上 号泣
        if today < 60 {
            let last = records.map(\.end).max() ?? firstUse
            let gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: now)).day ?? 0
            if gap >= 4 { return .sob }
            if gap == 3 { return .tear }
            if gap == 2 { return .tearSmall }
        }
        // 夜は すやすや
        if hour >= 22 || hour < 7 { return .sleepy }
        // 勉強の合計が100時間をこえた日は ハート
        let total = records.reduce(0) { $0 + $1.seconds }
        if total >= 100 * 3600, total - today < 100 * 3600 { return .heart }
        // 続けている日数: 30日 メロメロ / 7日 キメッ / 3日 にんまり
        let streak = studyStreak(at: now, calendar: calendar)
        if streak >= 30 { return .love }
        if streak >= 7 { return .cool }
        if streak >= MascotIconMood.proudStreakDays { return .smug }
        // 今日の目標: 達成 うれし泣き / 半分 ふふん / 少しでも 見上げる
        let goal = Double(goalMinutes(on: now, calendar: calendar)) * 60
        if goal > 0, today >= goal { return .joy }
        if goal > 0, today >= goal / 2 { return .smirk }
        if today >= 60 { return .lookUp }
        // 何もしていないときは、ときどき きょろきょろ
        if Int(now.timeIntervalSince1970) % 30 < 3 { return .lookRight }
        // 夕方は ほっこり
        if hour >= 18 { return .calm }
        return .normal
    }
}

extension StudyModel {
    /// 今のワンちゃんの表情(その場の反応があればそちらを優先)
    var dogExpression: DogExpression {
        dogReaction ?? state.dogExpression(at: Date(), firstUse: AppIconController.shared.firstUse)
    }

    /// アプリを開いた瞬間: 夜中は ゾーッ、朝早くは ブルブル、それ以外は ピクッ
    func greetDog(at now: Date = Date()) {
        let hour = Calendar.current.component(.hour, from: now)
        let face: DogExpression = hour < 4 ? .gloom : (hour >= 5 && hour < 7 ? .shiver : .notice)
        react(face, seconds: 3.5)
    }

    /// ワンちゃんをタップ: てれてれ。3秒のうちに4回以上なら むかっ
    func tapDog() {
        let now = Date()
        dogTaps = dogTaps.filter { now.timeIntervalSince($0) < 3 } + [now]
        // 1回 てれてれ / 2〜3回 べー / 4回以上 むかっ
        react(dogTaps.count >= 4 ? .anger : dogTaps.count >= 2 ? .tongue : .shy, seconds: 2.5)
    }

    /// 集中の設定を変えたとき: まゆ上げ
    func settingsChanged() { react(.browRaise, seconds: 2.5) }
}
