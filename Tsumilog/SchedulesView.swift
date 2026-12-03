import SwiftUI
import FamilyControls

extension BlockingSchedule {
    var weekdayText: String {
        if weekdays == Set(1...7) { return "毎日" }
        if weekdays == Set(2...6) { return "平日" }
        return weekdays.sorted().map { ["日", "月", "火", "水", "木", "金", "土"][$0 - 1] }.joined(separator: "・")
    }
}
struct ScheduleListView: View {
    @EnvironmentObject var model: StudyModel
    @State private var editing: BlockingSchedule?
    @State private var deleting: BlockingSchedule?
    var rules: [BlockingSchedule] { (model.state.schedules ?? []).sorted { $0.startMinute < $1.startMinute } }
    var body: some View {
        VStack(spacing: 0) {
            FocusHeader(title: "時間帯ブロック")
            ScrollView {
                VStack(spacing: 16) {
                    Button { editing = BlockingSchedule() } label: {
                        Label("時間帯を追加", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent).tint(.focusCard).foregroundStyle(Color.wanText).controlSize(.large).disabled(rules.count >= 12)
                    if rules.isEmpty {
                        DogFace(tint: model.timerTint, animated: true, expression: model.dogExpression).frame(width: 110, height: 110)
                            .lookOnTap { model.tapDog() }.padding(.top, 50)
                        Text("時間とアプリを選んで追加").font(.subheadline).foregroundStyle(Color.wanMuted)
                    }
                    ForEach(rules) { rule in
                        let active = model.authorized && rule.isActive(at: Date())
                        HStack(spacing: 14) {
                            Button { editing = rule } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "clock").font(.title2).foregroundStyle(Color.focusBlue)
                                        .frame(width: 38, height: 44)
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text(rule.timeText).font(.headline).monospacedDigit()
                                        Text(rule.name == "時間帯ブロック" ? rule.weekdayText : "\(rule.name) · \(rule.weekdayText)").font(.caption).foregroundStyle(Color.wanMuted)
                                        ScheduleAppIcons(selection: rule.selection)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Menu {
                                Button("編集") { editing = rule }
                                Button(rule.enabled ? "オフにする" : "オンにする") {
                                    var changed = rule; changed.enabled.toggle()
                                    model.saveBlockingSchedule(changed)
                                }
                                Button("削除", role: .destructive) { deleting = rule }
                            } label: {
                                VStack(spacing: 12) {
                                    Text(!rule.enabled ? "オフ" : !model.authorized ? "許可が必要" : active ? "ブロック中" : "待機中").font(.caption)
                                    Image(systemName: active ? "lock" : "lock.open").font(.system(size: 28, weight: .bold))
                                }.foregroundStyle(active ? Color.wanText : Color.wanMuted).frame(minWidth: 72, minHeight: 80)
                            }.accessibilityLabel("\(rule.timeText)の操作")
                        }.padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
                    }
                    if rules.count >= 12 { Text("時間帯は12件まで設定できます").font(.caption).foregroundStyle(Color.wanMuted) }
                }.padding(20)
            }.contentMargins(.bottom, 100, for: .scrollContent)
        }.sheet(item: $editing) { rule in ScheduleEditorView(rule: rule, isNew: !rules.contains { $0.id == rule.id }) }
            .confirmationDialog("この時間帯を削除しますか？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("削除", role: .destructive) { if let rule = deleting { model.deleteBlockingSchedule(rule) }; deleting = nil }
            }
    }
}
struct ScheduleAppIcons: View {
    let selection: FamilyActivitySelection
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(selection.applicationTokens.prefix(4)), id: \.self) { token in Label(token).labelStyle(.iconOnly).frame(width: 24, height: 24) }
            ForEach(Array(selection.categoryTokens.prefix(2)), id: \.self) { token in Label(token).labelStyle(.iconOnly).frame(width: 24, height: 24) }
            if !selection.webDomainTokens.isEmpty { Image(systemName: "globe").font(.title3) }
            let extra = max(0, selection.applicationTokens.count - 4) + max(0, selection.categoryTokens.count - 2)
            if extra > 0 { Text("+\(extra)").font(.caption).foregroundStyle(Color.wanMuted) }
            if selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty && selection.webDomainTokens.isEmpty { Text("アプリ未選択").font(.caption).foregroundStyle(Color.wanMuted) }
        }.frame(minHeight: 24)
    }
}
struct ScheduleEditorView: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    @State var rule: BlockingSchedule
    let isNew: Bool
    @State private var picker = false
    @State private var saving = false
    func timeBinding(start: Bool) -> Binding<Date> {
        Binding(get: {
            let minute = start ? rule.startMinute : rule.endMinute
            return Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date())!
        }, set: { value in
            let minute = Calendar.current.component(.hour, from: value) * 60 + Calendar.current.component(.minute, from: value)
            if start { rule.startMinute = minute } else { rule.endMinute = minute }
        })
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("時間") {
                    DatePicker("開始", selection: timeBinding(start: true), displayedComponents: .hourAndMinute)
                    DatePicker("終了", selection: timeBinding(start: false), displayedComponents: .hourAndMinute)
                    if rule.endMinute < rule.startMinute { Text("終了は翌日です").font(.caption).foregroundStyle(Color.wanMuted) }
                }
                Section {
                    HStack(spacing: 2) {
                        ForEach(1...7, id: \.self) { day in
                            Button {
                                if rule.weekdays.contains(day) { rule.weekdays.remove(day) } else { rule.weekdays.insert(day) }
                            } label: {
                                Text(["日", "月", "火", "水", "木", "金", "土"][day - 1]).font(.subheadline.bold())
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(rule.weekdays.contains(day) ? Color.focusBlue.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).foregroundStyle(rule.weekdays.contains(day) ? Color.wanText : Color.wanMuted)
                                .accessibilityAddTraits(rule.weekdays.contains(day) ? .isSelected : [])
                        }
                    }
                } header: { Text("繰り返す曜日") }
                Section {
                    Button { picker = true } label: {
                        HStack { Text("ブロックするアプリ"); Spacer(); Image(systemName: "chevron.right") }
                    }
                    ScheduleAppIcons(selection: rule.selection)
                    if !rule.selection.applicationTokens.isEmpty {
                        ForEach(Array(rule.selection.applicationTokens.prefix(8)), id: \.self) { token in Label(token).labelStyle(.titleAndIcon) }
                    }
                }
                Section {
                    TextField("名前（任意）", text: $rule.name)
                    Toggle("有効", isOn: $rule.enabled)
                } footer: { Text("15分以上で設定してください。時間帯が重なる場合は、両方のアプリを制限します。") }
            }.foregroundStyle(Color.wanText).tint(Color.themeAccent).greenNavigationTitle(isNew ? "時間帯を追加" : "時間帯を編集").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            saving = true
                            Task {
                                if rule.enabled && !model.authorized { await model.authorize() }
                                rule.name = String(rule.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
                                if rule.name.isEmpty { rule.name = "時間帯ブロック" }
                                if model.saveBlockingSchedule(rule) { dismiss() }
                                saving = false
                            }
                        }.disabled(saving)
                    }
                }
                .sheet(isPresented: $picker) {
                    NavigationStack {
                        FamilyActivityPicker(selection: $rule.selection)
                            .greenNavigationTitle("ブロックするアプリ").navigationBarTitleDisplayMode(.inline)
                            .toolbar { Button("完了") { picker = false } }
                    }
                }
        }.environment(\.locale, Locale(identifier: "ja_JP"))
    }
}
