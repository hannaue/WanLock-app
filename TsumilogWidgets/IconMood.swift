import Foundation

enum MascotIconMood: String, CaseIterable {
    case neutral, focused, relaxed, happy, sleepy, sad
    /// にんまり: 何日も続けて勉強している / 集中を最後まで続けられた
    case proud
    var iconName: String? {
        switch self {
        case .neutral: return nil
        case .focused: return "AppIconFocused"
        case .relaxed: return "AppIconRelaxed"
        case .happy, .proud: return "AppIconHappy"
        case .sleepy: return "AppIconSleepy"
        case .sad: return "AppIconSad"
        }
    }
    /// にんまりになる連続日数
    static let proudStreakDays = 3
    /// 集中を最後まで続けたあと、にんまりでいる時間(秒)
    static let proudAfterFocus: TimeInterval = 90

    static func resolve(todaySeconds: Double, lastStudy: Date?, firstUse: Date, now: Date, phase: String = "idle",
                        streakDays: Int = 0, lastCompletedFocusEnd: Date? = nil, calendar: Calendar = .current) -> Self {
        if phase == "focus" { return .focused }
        // 集中を最後まで続けられた直後は、にんまり
        if let end = lastCompletedFocusEnd, now >= end, now.timeIntervalSince(end) < proudAfterFocus { return .proud }
        if phase == "rest" { return .relaxed }
        if todaySeconds < 60 && now.timeIntervalSince(lastStudy ?? firstUse) >= 48 * 3600 { return .sad }
        let hour = calendar.component(.hour, from: now)
        if hour >= 22 || hour < 7 { return .sleepy }
        if streakDays >= proudStreakDays { return .proud }
        return todaySeconds >= 60 ? .happy : .neutral
    }
}
