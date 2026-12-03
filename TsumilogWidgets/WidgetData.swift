import Foundation

func appearanceIsDark(_ preference: String?, at date: Date, calendar: Calendar = .current) -> Bool {
    if preference == "dark" { return true }
    if preference == "light" { return false }
    return !(7..<19).contains(calendar.component(.hour, from: date))
}

struct WidgetStudyDay: Codable {
    var date: Date
    var seconds: Double
}
struct WidgetPart: Codable {
    var date: Date
    var subject: String
    var seconds: Double
}
struct StudyWidgetData: Codable {
    var updated: Date
    var days: [WidgetStudyDay]
    var goal: Int
    var focusEnd: Date?
    var restEnd: Date?
    var subject: String?
    var pendingStart: Date?
    var pendingEnd: Date?
    var hours: [WidgetStudyDay]?
    var appearance: String?
    var schema: Int?
    var timerColorHex: String?
    /// 今日の時間ごと・科目ごとの秒数(ウィジェットのグラフの色分け用)
    var parts: [WidgetPart]?
    static let group = "group.com.wanlock.app"
    static var url: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("widget.json") }
    static func read() -> StudyWidgetData {
        guard let url, let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data) else {
            return .init(updated: Date(), days: [], goal: 60)
        }
        return value
    }
    func seconds(on day: Date, asOf now: Date = Date(), calendar: Calendar = .current) -> Double {
        var total = days.first { calendar.isDate($0.date, inSameDayAs: day) }?.seconds ?? 0
        if let start = pendingStart, let plannedEnd = pendingEnd, now > start {
            let end = min(now, plannedEnd)
            let dayStart = calendar.startOfDay(for: day)
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
            total += max(0, min(end, dayEnd).timeIntervalSince(max(start, dayStart)))
        }
        return total
    }
    func hourlySeconds(on day: Date, asOf now: Date, calendar: Calendar = .current) -> [Double] {
        var values = Array(repeating: 0.0, count: 24)
        for bucket in hours ?? [] where calendar.isDate(bucket.date, inSameDayAs: day) {
            values[calendar.component(.hour, from: bucket.date)] += bucket.seconds
        }
        if let start = pendingStart, let end = pendingEnd, now > start {
            let dayStart = calendar.startOfDay(for: day)
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
            var cursor = dayStart
            while cursor < dayEnd {
                let next = calendar.date(byAdding: .hour, value: 1, to: cursor)!
                values[calendar.component(.hour, from: cursor)] += max(0, min(min(end, now), next).timeIntervalSince(max(start, cursor)))
                cursor = next
            }
        }
        return values
    }
    /// 今日の時間ごと・科目ごと(進行中の集中もふくむ)
    func subjectParts(on day: Date, asOf now: Date, calendar: Calendar = .current) -> [WidgetPart] {
        var result = (parts ?? []).filter { calendar.isDate($0.date, inSameDayAs: day) }
        if let start = pendingStart, let end = pendingEnd, now > start {
            let dayStart = calendar.startOfDay(for: day)
            var cursor = dayStart
            for _ in 0..<24 {
                let next = calendar.date(byAdding: .hour, value: 1, to: cursor)!
                let seconds = max(0, min(min(end, now), next).timeIntervalSince(max(start, cursor)))
                if seconds > 0 { result.append(.init(date: cursor, subject: subject ?? "勉強", seconds: seconds)) }
                cursor = next
            }
        }
        return result
    }
    func weeklyDays(containing day: Date, asOf now: Date, calendar: Calendar = .current) -> [WidgetStudyDay] {
        let today = calendar.startOfDay(for: day)
        let offset = (calendar.component(.weekday, from: today) + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -offset, to: today)!
        return (0..<7).map { index in
            let date = calendar.date(byAdding: .day, value: index, to: monday)!
            return WidgetStudyDay(date: date, seconds: date > today ? 0 : seconds(on: date, asOf: now, calendar: calendar))
        }
    }
    static var sample: Self {
        let day = Calendar.current.startOfDay(for: Date())
        return .init(updated: Date(), days: [.init(date: day, seconds: 4500)], goal: 60, hours: [
            .init(date: Calendar.current.date(byAdding: .hour, value: 8, to: day)!, seconds: 1500),
            .init(date: Calendar.current.date(byAdding: .hour, value: 9, to: day)!, seconds: 2400),
            .init(date: Calendar.current.date(byAdding: .hour, value: 14, to: day)!, seconds: 600)
        ], schema: 2)
    }
}
