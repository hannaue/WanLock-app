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
expect(requests.map(\.identifier) == session.notificationBoundaries(at: start).map(\.requestIdentifier), "Schedules both rest boundaries with distinct identifiers")
expect(requests.allSatisfy { $0.content.sound == nil }, "Turning notification sound off does not force an audible alarm")
expect(TimerNotifications.requests(for: session, sound: true, vibration: false, autoRun: false, now: start).allSatisfy { $0.content.sound != nil }, "Sound-enabled reminders use the ordinary notification sound")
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

var choice = StudyState()
expect(choice.needsHomeChoice, "Ask for the home choice once after installation or upgrade")
choice.homeSummary = .both; choice.homeChoiceConfirmed = true
let savedChoice = try JSONDecoder().decode(StudyState.self, from: JSONEncoder().encode(choice))
expect(!savedChoice.needsHomeChoice && savedChoice.selectedHomeSummary.showsStudy && savedChoice.selectedHomeSummary.showsScreenTime, "Both summaries persist without showing the question again")
expect(savedChoice.selectedHomeSummary == .both && savedChoice.selectedHomeSummary.chartSelection == .study, "Legacy both preference opens the statistics chart without losing its saved value")
for selection in HomeSummary.chartOptions {
    var switched = savedChoice
    switched.homeSummary = selection
    let restored = try JSONDecoder().decode(StudyState.self, from: JSONEncoder().encode(switched))
    expect(restored.selectedHomeSummary.chartSelection == selection && !restored.needsHomeChoice, "Home chart switch survives relaunch: \(selection)")
}
expect(!HomeSummary.study.showsScreenTime && !HomeSummary.screenTime.showsStudy, "Single-summary choices hide the other summary")

var repeating = StudyState(); repeating.autoRun = true; repeating.focusMinutes = 25; repeating.restMinutes = 5; repeating.longBreakMinutes = 15
let planned = TimerNotifications.plan(for: session, state: repeating, now: start)
expect(planned.count == 40 && Set(planned.map(\.requestIdentifier)).count == 40, "Repeated sessions are queued ahead with unique identifiers and a bounded queue")
var advanced = next; advanced.notificationSeriesID = session.notificationSeries; advanced.cycle = 2
let afterTransition = TimerNotifications.plan(for: advanced, state: repeating, now: session.restEnd)
expect(afterTransition[0].requestIdentifier == planned[2].requestIdentifier, "App and monitor share the same identifiers for the next cycle")
expect(!afterTransition.map(\.requestIdentifier).contains(planned[1].requestIdentifier), "Next-cycle scheduling does not overwrite the previous rest-end request")
expect(planned[7].date.timeIntervalSince(planned[6].date) == 900, "Fourth cycle uses the configured long break")
expect(TimerNotifications.plan(for: paused, state: repeating, now: start).isEmpty, "Paused timers never schedule future-cycle notices")
expect(TimerNotifications.plan(for: countUp, state: repeating, now: start).isEmpty, "Stopwatch never creates rest alarms")
expect(TimerNotifications.plan(for: session, state: repeating, now: start, limit: 4).count == 4, "Notification budget is honored")
var other = session; other.id = UUID()
expect(other.notificationBoundaries(at: start)[0].requestIdentifier != planned[0].requestIdentifier, "New timer sessions cannot collide with old sessions")
var pendingByID = Dictionary(uniqueKeysWithValues: requests.map { ($0.identifier, $0) })
for request in TimerNotifications.requests(for: advanced, sound: true, vibration: true, autoRun: true, now: session.restEnd, state: repeating) { pendingByID[request.identifier] = request }
expect(pendingByID[requests[1].identifier]?.content.userInfo["wanlockDeadline"] as? Double == session.restEnd.timeIntervalSince1970, "Scheduling the next cycle leaves the due rest-end alert intact")
expect(timeLabel(3900) == "1時間5分" && timeLabel(0) == "0時間0分", "Non-timer durations use Japanese hours and minutes")
expect(clockText(0) == "00:00:00" && clockText(65) == "00:01:05", "Timer readout includes hours, minutes, and seconds")
expect(clockText(3599) == "00:59:59" && clockText(3600) == "01:00:00" && clockText(3900) == "01:05:00", "Timer hour boundary rolls minutes over correctly")
expect(clockText(43200) == "12:00:00", "Long stopwatch sessions retain the hour digits")
for height in [486.0, 540.0, 590.0, 650.0] {
    let layout = TimerLayout(availableHeight: height, footerPadding: 36)
    expect(layout.contentHeight <= height && layout.dogSize >= 80 && layout.readoutHeight >= 64, "Timer controls fit available iPhone height: \(height)")
}
let legacyLayout = TimerLayout(availableHeight: 570, footerPadding: 94)
expect(legacyLayout.contentHeight <= 570, "Timer controls also clear the older navigation overlay")

let defaultSocial = SocialInfo(code: "ABC234")
expect(defaultSocial.name == "ABC234", "Friend code is the default display name")
expect(SocialInfo(code: "ABC234", name: "  ").name == "ABC234", "Blank names fall back to the friend code")
let namedSocial = try JSONDecoder().decode(SocialInfo.self, from: JSONEncoder().encode(SocialInfo(code: "ABC234", name: " Hana ")))
expect(namedSocial.name == "Hana" && namedSocial.code == "ABC234", "Edited display names persist without changing friend code")
