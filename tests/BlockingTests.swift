func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
    precondition(condition(), label)
    print("PASS: \(label)")
}
let calendar = Calendar.current
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9, minute: 30))!
let appA = ApplicationToken(value: "A"), appB = ApplicationToken(value: "B")
var first = BlockingSchedule(startMinute: 9 * 60, endMinute: 10 * 60, weekdays: [calendar.component(.weekday, from: now)])
first.selection.applicationTokens = [appA]
first.selection.categoryTokens = ["social"]
first.selection.webDomainTokens = ["example.test"]
var state = StudyState(); state.schedules = [first]
StudyDisk.apply(state, at: now)
expect(StudyDisk.scheduledShield.shield.applications == [appA], "Scheduled apps are shielded when the extension authorization center is uninitialized")
expect(AuthorizationCenter.shared.reads == 0, "Extension enforcement never consults the app-only authorization state")
expect(StudyDisk.scheduledShield.shield.applicationCategories == .specific(["social"]), "Selected application categories are shielded")
expect(StudyDisk.scheduledShield.shield.webDomainCategories == .specific(["social"]), "Selected website categories are shielded")
expect(StudyDisk.scheduledShield.shield.webDomains == ["example.test"], "Selected websites are shielded")
StudyDisk.apply(state, at: now.addingTimeInterval(-1801))
expect(StudyDisk.scheduledShield.shield.applications == nil, "No scheduled shield before the start minute")
StudyDisk.apply(state, at: now.addingTimeInterval(-1800))
expect(StudyDisk.scheduledShield.shield.applications == [appA], "Shield begins at the exact start minute")
StudyDisk.apply(state, at: now.addingTimeInterval(1800))
expect(StudyDisk.scheduledShield.shield.applications == nil, "Shield releases at the exact end minute")

var second = first; second.id = UUID(); second.startMinute = 9 * 60 + 15; second.endMinute = 11 * 60
second.selection.applicationTokens = [appB]
state.schedules = [first, second]
StudyDisk.apply(state, at: now)
expect(StudyDisk.scheduledShield.shield.applications == [appA, appB], "Overlapping schedules combine selected apps")
StudyDisk.apply(state, at: now)
expect(StudyDisk.scheduledShield.shield.applications == [appA, appB], "Repeated or stale callbacks preserve the current saved schedules")
StudyDisk.apply(state, at: now.addingTimeInterval(3600))
expect(StudyDisk.scheduledShield.shield.applications == [appB], "Ending one schedule preserves another active schedule")
first.enabled = false; state.schedules = [first]
StudyDisk.apply(state, at: now)
expect(StudyDisk.scheduledShield.shield.applications == nil, "Disabling the saved rule releases the shield")

first.enabled = true; state.schedules = [first, second]
state.tempUnblocks = [TempUnblock(token: appA, until: now.addingTimeInterval(60))]
StudyDisk.apply(state, at: now)
expect(StudyDisk.scheduledShield.shield.applications == [appB], "An app-specific temporary unlock preserves other app shields")
state.tempUnblocks = [TempUnblock(token: nil, until: now.addingTimeInterval(60))]
StudyDisk.apply(state, at: now)
expect(StudyDisk.scheduledShield.shield.applications == nil, "An explicit temporary unlock is respected")
StudyDisk.apply(state, at: now.addingTimeInterval(61))
expect(StudyDisk.scheduledShield.shield.applications == [appA, appB], "Scheduled blocking returns after a temporary unlock expires")

let friday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 23, minute: 30))!
first.startMinute = 23 * 60; first.endMinute = 2 * 60; first.weekdays = [calendar.component(.weekday, from: friday)]
state.schedules = [first]; state.tempUnblocks = nil
StudyDisk.apply(state, at: friday.addingTimeInterval(5400))
expect(StudyDisk.scheduledShield.shield.applications == [appA], "Overnight schedule continues after midnight on the next weekday")
StudyDisk.apply(state, at: friday.addingTimeInterval(9000))
expect(StudyDisk.scheduledShield.shield.applications == nil, "Overnight schedule releases at its end time")
