let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))!
let recent = now.addingTimeInterval(-3600)
precondition(MascotIconMood.resolve(todaySeconds: 0, lastStudy: nil, firstUse: now, now: now) == .neutral)
precondition(MascotIconMood.resolve(todaySeconds: 59, lastStudy: recent, firstUse: recent, now: now) == .neutral)
precondition(MascotIconMood.resolve(todaySeconds: 60, lastStudy: nil, firstUse: now, now: now) == .happy)
precondition(MascotIconMood.resolve(todaySeconds: 0, lastStudy: now.addingTimeInterval(-48*3600+1), firstUse: now, now: now) == .neutral)
precondition(MascotIconMood.resolve(todaySeconds: 0, lastStudy: now.addingTimeInterval(-48*3600), firstUse: now, now: now) == .sad)
precondition(MascotIconMood.resolve(todaySeconds: 0, lastStudy: nil, firstUse: now.addingTimeInterval(-48*3600), now: now) == .sad)
precondition(MascotIconMood.resolve(todaySeconds: 60, lastStudy: now.addingTimeInterval(-72*3600), firstUse: recent, now: now) == .happy)
precondition(MascotIconMood.neutral.iconName == nil && MascotIconMood.happy.iconName == "AppIconHappy" && MascotIconMood.sad.iconName == "AppIconSad")
print("PASS: first launch, minute threshold, 48-hour boundary, no history, return to happy, icon names")

precondition(MascotIconMood.resolve(todaySeconds: 0, lastStudy: nil, firstUse: now, now: now, phase: "focus") == .focused)
precondition(MascotIconMood.resolve(todaySeconds: 3600, lastStudy: now, firstUse: now, now: now, phase: "rest") == .relaxed)
let night = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: now)!
precondition(MascotIconMood.resolve(todaySeconds: 60, lastStudy: now, firstUse: now, now: night) == .sleepy)
precondition(MascotIconMood.resolve(todaySeconds: 0, lastStudy: now.addingTimeInterval(-72*3600), firstUse: now, now: night) == .sad)
precondition(Set(MascotIconMood.allCases.compactMap(\.iconName)).count == 5)
print("PASS: focus and rest precedence, nighttime, absent at night, five unique alternate icons")
