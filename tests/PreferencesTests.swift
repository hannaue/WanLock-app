import Foundation
import UserNotifications

func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
    precondition(condition(), label)
    print("PASS: \(label)")
}

var state = StudyState()
state.records = [.init(id: UUID(), start: Date(timeIntervalSince1970: 1000), end: Date(timeIntervalSince1970: 2500), subject: "数学", completed: true)]
var oldJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
oldJSON.removeValue(forKey: "homeSummary")
oldJSON.removeValue(forKey: "rankingEnabled")
let migrated = try JSONDecoder().decode(StudyState.self, from: JSONSerialization.data(withJSONObject: oldJSON))
expect(migrated.selectedHomeSummary == .study && !migrated.showsRanking, "Existing installs keep study summary and no ranking")
expect(migrated.records == state.records, "Adding preferences preserves existing study records")
for summary in HomeSummary.allCases {
    for ranking in [true, false] {
        state.homeSummary = summary
        state.rankingEnabled = ranking
        let restored = try JSONDecoder().decode(StudyState.self, from: JSONEncoder().encode(state))
        expect(restored.selectedHomeSummary == summary && restored.showsRanking == ranking, "Both preferences survive relaunch: \(summary), ranking \(ranking)")
    }
}

let start = ISO8601DateFormatter().date(from: "2026-12-14T23:50:00Z")!
let session = StudySession(start: start, focusEnd: start.addingTimeInterval(1500), restEnd: start.addingTimeInterval(1800), subject: "数学")
let requests = TimerNotifications.requests(for: session, sound: false, vibration: true, autoRun: false, now: start)
expect(requests.map(\.identifier) == ["focus-end", "rest-end"], "Schedules both rest boundaries")
expect(requests.allSatisfy { $0.content.sound != nil }, "Vibration-only preference still enables system notification haptics")
expect((requests[0].trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval == 1500, "Rest-start alert uses the exact focus deadline")
expect(TimerNotifications.requests(for: session, sound: false, vibration: false, autoRun: false, now: start).allSatisfy { $0.content.sound == nil }, "Turning off both feedback options produces silent visual notifications")
expect(session.notificationBoundaries(at: session.focusEnd).map(\.id) == ["rest-end"], "Rescheduling during rest never replays the old focus alert")
expect(session.notificationBoundaries(at: session.restEnd).isEmpty, "Expired timers do not create immediate stale alerts")
var paused = session; paused.pausedAt = start.addingTimeInterval(10)
expect(paused.notificationBoundaries(at: start).isEmpty, "Paused timer has no pending boundaries")
var countUp = session; countUp.countUp = true
expect(countUp.notificationBoundaries(at: start).isEmpty, "Stopwatch has no artificial rest notifications")
var noRest = session; noRest.restEnd = noRest.focusEnd
expect(noRest.notificationBoundaries(at: start).map(\.id) == ["rest-end"], "Zero-length rest has one completion alert")
var next = session; next.start = session.restEnd; next.focusEnd = next.start.addingTimeInterval(1500); next.restEnd = next.start.addingTimeInterval(1800)
expect(next.notificationBoundaries(at: next.start).count == 2, "Next auto-run cycle has both rest alerts")

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 0)!
calendar.firstWeekday = 2
let now = ISO8601DateFormatter().date(from: "2026-12-15T00:05:00Z")!
let week = calendar.dateInterval(of: .weekOfYear, for: now)!
var live = StudyState(); live.session = session
live.records = [.init(id: UUID(), start: week.start.addingTimeInterval(-600), end: week.start.addingTimeInterval(600), subject: "英語", completed: true)]
let rows = visibleRecords(live, now: now)
expect(studySeconds(rows, in: week) == 1500, "Weekly total clips previous week and includes ongoing study across midnight")
live.session?.pausedAt = start.addingTimeInterval(300)
expect(studySeconds(visibleRecords(live, now: now), in: week) == 900, "Weekly total stops accumulating while paused")
live.session = nil; live.records = []
expect(studySeconds(visibleRecords(live, now: now), in: week) == 0, "New install has a zero weekly total")
