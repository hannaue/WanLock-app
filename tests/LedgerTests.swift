import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
    precondition(condition(), label)
    print("PASS: \(label)")
}
let start = ISO8601DateFormatter().date(from: "2026-11-28T23:50:00Z")!
let session = StudySession(start: start, focusEnd: start.addingTimeInterval(1500), restEnd: start.addingTimeInterval(1800), subject: "数学")
var state = StudyState()
state.session = session
expect(state.phase(at: start) == "focus", "Starts in focus")
state.settle(at: start.addingTimeInterval(1499))
expect(state.records.isEmpty, "Does not credit before completion")
state.settle(at: session.focusEnd)
expect(state.phase(at: session.focusEnd) == "rest", "Focus boundary enters rest")
expect(state.records.count == 1 && state.records[0].seconds == 1500, "Credits 25 minutes exactly")
state.settle(at: session.focusEnd.addingTimeInterval(3))
expect(state.records.count == 1, "Foreground and extension reconciliation is idempotent")
state.settle(at: session.restEnd.addingTimeInterval(86400))
expect(state.session == nil && state.records.count == 1, "Reopening next day ends session without fake cycles")
var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
expect(state.seconds(on: start, calendar: calendar) == 600, "Splits 10 minutes before midnight")
expect(state.seconds(on: start.addingTimeInterval(1800), calendar: calendar) == 900, "Splits 15 minutes after midnight")
var partial = StudyState(); partial.session = session
partial.stop(at: start.addingTimeInterval(90))
expect(partial.records.count == 1 && partial.records[0].seconds == 90 && !partial.records[0].completed, "Stopping credits only elapsed focus")
partial.stop(at: start.addingTimeInterval(95))
expect(partial.records.count == 1, "Repeated stop cannot duplicate")
var duringRest = StudyState(); duringRest.session = session
duringRest.stop(at: start.addingTimeInterval(1600))
expect(duringRest.records.count == 1 && duringRest.records[0].seconds == 1500, "Rest never counts as study")
let roundTrip = try JSONDecoder().decode(StudyState.self, from: JSONEncoder().encode(state))
expect(roundTrip.records.count == 1 && roundTrip.records[0].subject == "数学", "Persistence round trip preserves records")

var live = StudyState(); live.session = session
expect(visibleRecords(live, now: start.addingTimeInterval(90)).first!.seconds == 90, "Live display includes elapsed focus")
expect(visibleRecords(live, now: start.addingTimeInterval(1600)).first!.seconds == 1500, "Live display excludes rest")
live.settle(at: session.focusEnd)
expect(visibleRecords(live, now: session.focusEnd).count == 1, "Live and persisted records never double count")
expect(studySeconds(visibleRecords(live, now: session.focusEnd), in: DateInterval(start: start, end: start.addingTimeInterval(600))) == 600, "Statistics clip sessions to selected range")

expect(session.remainingFraction(at: start) == 1, "Countdown ring starts full")
expect(session.remainingFraction(at: start.addingTimeInterval(750)) == 0.5, "Countdown ring is half after half of focus")
expect(session.remainingFraction(at: session.focusEnd.addingTimeInterval(-1)) < 0.001, "Countdown ring shrinks toward zero")
expect(session.remainingFraction(at: session.focusEnd) == 1, "Rest starts with a fresh full ring")
expect(session.remainingFraction(at: session.focusEnd.addingTimeInterval(150)) == 0.5, "Rest ring decreases independently")
expect(session.remainingFraction(at: session.restEnd) == 0, "Countdown ring is empty after rest")
