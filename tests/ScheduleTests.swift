import Foundation
func check(_ value: @autoclosure () -> Bool, _ message: String) { precondition(value(), message); print("PASS: \(message)") }
let iso = ISO8601DateFormatter()
func date(_ text: String) -> Date { iso.date(from: text)! }
var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
var rule = BlockingSchedule()
rule.weekdays = [2]
check(!rule.isActive(at: date("2026-11-30T07:19:59Z"), calendar: calendar), "Inactive before start")
check(rule.isActive(at: date("2026-11-30T07:20:00Z"), calendar: calendar), "Starts at selected minute")
check(rule.isActive(at: date("2026-11-30T08:49:59Z"), calendar: calendar), "Active through final minute")
check(!rule.isActive(at: date("2026-11-30T08:50:00Z"), calendar: calendar), "Ends at selected minute")
check(!rule.isActive(at: date("2026-12-01T08:00:00Z"), calendar: calendar), "Skips unselected weekdays")
rule.enabled = false
check(!rule.isActive(at: date("2026-11-30T08:00:00Z"), calendar: calendar), "Disabled rule never blocks")
rule.enabled = true; rule.startMinute = 23 * 60; rule.endMinute = 2 * 60; rule.weekdays = [6]
check(rule.durationMinutes == 180, "Overnight duration wraps midnight")
check(rule.isActive(at: date("2026-12-04T23:00:00Z"), calendar: calendar), "Friday overnight starts Friday")
check(rule.isActive(at: date("2026-12-05T01:59:59Z"), calendar: calendar), "Friday rule continues Saturday morning")
check(!rule.isActive(at: date("2026-12-05T02:00:00Z"), calendar: calendar), "Overnight rule releases at end")
check(!rule.isActive(at: date("2026-12-05T23:30:00Z"), calendar: calendar), "Does not restart on unselected Saturday")
var second = rule; second.id = UUID(); second.startMinute = 60; second.endMinute = 180; second.weekdays = [7]
var state = StudyState(); state.schedules = [rule, second]
check(state.activeBlockingSchedules(at: date("2026-12-05T01:30:00Z"), calendar: calendar).count == 2, "Overlapping rules both remain active")
check(state.activeBlockingSchedules(at: date("2026-12-05T02:30:00Z"), calendar: calendar).map(\.id) == [second.id], "Ending one rule keeps the other")
let encoded = try JSONEncoder().encode(state)
let restored = try JSONDecoder().decode(StudyState.self, from: encoded)
check(restored.schedules?.count == 2, "Schedules persist alongside study records")
var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
legacy.removeValue(forKey: "schedules"); legacy.removeValue(forKey: "timerColorHex")
let oldState = try JSONDecoder().decode(StudyState.self, from: JSONSerialization.data(withJSONObject: legacy))
check(oldState.schedules == nil && oldState.timerColorHex == nil, "Existing installations migrate without losing records")
