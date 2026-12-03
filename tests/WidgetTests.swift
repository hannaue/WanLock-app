import Foundation
let parser = ISO8601DateFormatter()
let start = parser.date(from: "2026-11-28T23:50:00Z")!
let end = start.addingTimeInterval(1500)
var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
var snapshot = StudyWidgetData(updated: start, days: [], goal: 100, pendingStart: start, pendingEnd: end)
precondition(snapshot.seconds(on: start, asOf: start, calendar: calendar) == 0)
precondition(snapshot.seconds(on: start, asOf: end, calendar: calendar) == 600)
precondition(snapshot.seconds(on: end, asOf: end, calendar: calendar) == 900)
snapshot.pendingStart = nil; snapshot.pendingEnd = nil
snapshot.days = [.init(date: start, seconds: 600),.init(date: end, seconds: 900)]
precondition(snapshot.seconds(on: start, asOf: end, calendar: calendar) == 600)
precondition(snapshot.seconds(on: end.addingTimeInterval(86400), asOf: end.addingTimeInterval(86400), calendar: calendar) == 0)
let decoded = try JSONDecoder().decode(StudyWidgetData.self, from: JSONEncoder().encode(snapshot))
precondition(decoded.days.count == 2)
print("PASS: widget completion, midnight splitting, reconciliation, next-day reset, persistence")

var inProgress = StudyWidgetData(updated: start, days: [], goal: 100, pendingStart: start, pendingEnd: end)
precondition(inProgress.seconds(on: start, asOf: start.addingTimeInterval(90), calendar: calendar) == 90)
precondition(inProgress.hourlySeconds(on: start, asOf: end, calendar: calendar)[23] == 600)
precondition(inProgress.hourlySeconds(on: end, asOf: end, calendar: calendar)[0] == 900)
precondition(inProgress.hourlySeconds(on: end.addingTimeInterval(86400), asOf: end.addingTimeInterval(86400), calendar: calendar).reduce(0,+) == 0)
let morning = parser.date(from: "2026-11-28T07:00:00Z")!
let evening = parser.date(from: "2026-11-28T19:00:00Z")!
precondition(!appearanceIsDark(nil, at: morning, calendar: calendar))
precondition(appearanceIsDark(nil, at: morning.addingTimeInterval(-1), calendar: calendar))
precondition(appearanceIsDark(nil, at: evening, calendar: calendar))
precondition(!appearanceIsDark("light", at: evening, calendar: calendar))
precondition(appearanceIsDark("dark", at: morning, calendar: calendar))
print("PASS: hourly graph, live study time, midnight reset, automatic day/night boundaries, manual appearance")

let week = snapshot.weeklyDays(containing: start, asOf: start, calendar: calendar)
precondition(week.count == 7)
precondition(calendar.component(.weekday, from: week[0].date) == 2)
precondition(week[5].seconds == 600 && week[6].seconds == 0)
let sunday = snapshot.weeklyDays(containing: end, asOf: end, calendar: calendar)
precondition(sunday[5].seconds == 600 && sunday[6].seconds == 900)
let nextWeek = snapshot.weeklyDays(containing: end.addingTimeInterval(86400), asOf: end.addingTimeInterval(86400), calendar: calendar)
precondition(nextWeek.allSatisfy { $0.seconds == 0 })
let liveWeek = inProgress.weeklyDays(containing: end, asOf: end, calendar: calendar)
precondition(liveWeek[5].seconds == 600 && liveWeek[6].seconds == 900)
print("PASS: Monday-based week, future days zero, Sunday, week rollover, live study across midnight")
