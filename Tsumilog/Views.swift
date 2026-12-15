import SwiftUI
import Charts
import FamilyControls
import UniformTypeIdentifiers

struct CSVFile: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(("\u{FEFF}" + text).utf8)) }
}
/// タイマー以外の長さは「1時間5分」で統一。
@MainActor func liveTimeLabel(_ seconds: Double, _ model: StudyModel) -> String {
    let focusing = model.state.session?.pausedAt == nil && model.state.phase(at: Date()) == "focus"
    return timeLabel(seconds, live: focusing)
}
func timeLabel(_ seconds: Double, live: Bool = false) -> String {
    let total = max(0, Int(seconds))
    return "\(total / 3600)時間\(total / 60 % 60)分"
}
struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @State private var exporting = false
    @State private var clearing = false
    @EnvironmentObject var model: StudyModel
    @State private var picker: String?
    @State private var showPicker = false
    var active: Bool { model.state.session != nil }
    func binding<T>(_ path: WritableKeyPath<StudyState, T>) -> Binding<T> {
        Binding(get: { model.state[keyPath: path] }, set: { value in model.save { $0[keyPath: path] = value }; model.settingsChanged() })
    }
    var body: some View {
        Form {
            Section {
                HomeSummaryOptions().listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                Toggle("友達とのランキングを表示", isOn: Binding(
                    get: { model.state.showsRanking },
                    set: { value in model.save { $0.rankingEnabled = value } }))
            } header: { Text("ホーム・ランキング") } footer: {
                Text("ホームを下にスクロールしたときに表示する内容です。ランキングをオフにしても、友達の記録は見られます。")
            }
            TimerNotificationSettings()
            Section {
                Picker("外観", selection: Binding(get: { model.state.appearance ?? "auto" }, set: { value in model.save { $0.appearance = value } })) {
                    Text("自動").tag("auto"); Text("白").tag("light"); Text("黒").tag("dark")
                }
            } footer: { Text("自動：7〜19時は白、それ以外は黒。") }
            Section {
                Button { Task { await model.authorize() } } label: {
                    HStack { Text("スクリーンタイムを許可"); Spacer(); Text(model.authorized ? "許可済み" : "未設定").foregroundStyle(Color.wanMuted) }
                }
                if !model.authorized { Text("許可が解除されています。アプリをブロックできません。").foregroundStyle(Color.wanText) }
            } header: { Text("アプリ制限") } footer: {
                Text("iOSの必須アプリは制限対象外です。")
            }
            Section {
                Button { picker = "focus"; showPicker = true } label: { selectionRow("集中中に使えるアプリ", model.state.focusApps) }
                    .disabled(!model.authorized || active)
                Toggle("休憩中は制限しない", isOn: binding(\.freeRest)).disabled(active)
                if !model.state.freeRest {
                    Button { picker = "rest"; showPicker = true } label: { selectionRow("休憩中に許可", model.state.restApps) }
                        .disabled(!model.authorized || active)
                }
            } header: { Text("許可するアプリ") } footer: {
                Text("アプリを個別に選んでください。未選択の場合はすべて制限します。")
            }
            Section {
                Toggle("アイコンの表情も変える", isOn: Binding(get: { UserDefaults.standard.object(forKey: AppIconController.preferenceKey) as? Bool ?? false }, set: { value in
                    UserDefaults.standard.set(value, forKey: AppIconController.preferenceKey)
                    AppIconController.shared.update(model.state)
                }))
            } header: { Text("アプリアイコン") } footer: {
                Text("オンにすると、ホーム画面のアイコンも勉強中・休憩中・夜などに合わせて変わります。変わるたびにiOSの通知が表示されます。アプリの中のワンちゃんは、オフでも表情が変わります。")
            }
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(["#039BE5", "#7986CB", "#3F51B5", "#8E24AA", "#E67C73", "#D50000", "#F4511E", "#F6BF26", "#33B679", "#0B8043", "#616161"], id: \.self) { hex in
                        let selected = (model.state.timerColorHex ?? "#039BE5").uppercased() == hex
                        Button { model.save { $0.timerColorHex = hex == "#039BE5" ? nil : hex } } label: {
                            Circle().fill(selectedTimerColor(hex, dark: false)).frame(width: 34, height: 34)
                                .overlay(Circle().stroke(Color.primary.opacity(selected ? 0.8 : 0), lineWidth: 3).padding(-4))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hex == "#039BE5" ? "青(標準)" : hex)
                    }
                }
                .padding(4)
                }
                ColorPicker("ほかの色を選ぶ", selection: Binding(get: { model.timerTint }, set: { value in model.save { $0.timerColorHex = timerColorHex(value) } }), supportsOpacity: false)
                if model.state.timerColorHex != nil { Button("標準(青)に戻す") { model.save { $0.timerColorHex = nil } } }
            } header: { Text("テーマの色") } footer: {
                Text("ボタン・タイマー・グラフ・ワンちゃんの色がまとめて変わります。文字は黒のままです。")
            }
            HeaderColorSection()
            Section {
                Toggle("アプリを消せないようにする", isOn: Binding(get: { model.state.noDelete == true }, set: { value in
                    Task {
                        if value && !model.authorized { await model.authorize() }
                        if !value || model.authorized { model.save { $0.noDelete = value ? true : nil } }
                    }
                }))
            } header: { Text("削除の防止") } footer: { Text("オンのあいだは、WanLock もほかのアプリも消せません。消したいときはオフにしてください。ホーム画面でWanLockのアイコンを長押ししても設定できます。") }
            Section("時間") {
                Picker("勉強", selection: binding(\.focusMinutes)) { ForEach(Set([15, 25, 30, 45, 50, model.state.focusMinutes]).sorted(), id: \.self) { Text(timeLabel(Double($0 * 60))).tag($0) } }.disabled(active)
                Picker("休憩", selection: binding(\.restMinutes)) { ForEach(Set([5, 10, 15, model.state.restMinutes]).sorted(), id: \.self) { Text(timeLabel(Double($0 * 60))).tag($0) } }.disabled(active)
            }
            Section("データ") {
                Button("記録を書き出す") { exporting = true }.disabled(model.state.records.isEmpty)
                // 前の版で入ってしまったおかしな記録を、まとめて消せるように
                Button("集中の記録をすべて消す", role: .destructive) { clearing = true }.disabled(model.state.records.isEmpty || active)
                Text("記録は端末内に保存します。アプリを削除すると記録も消えます。")
                Text("WanLock 1.0 · テスト版").foregroundStyle(Color.wanMuted)
            }
        }.foregroundStyle(Color.wanText).tint(Color.themeAccent).greenNavigationTitle("設定")
            .toolbar { Button("完了") { dismiss() } }
            .confirmationDialog("集中の記録をすべて消しますか？", isPresented: $clearing, titleVisibility: .visible) {
                Button("すべて消す", role: .destructive) { model.save { $0.records = [] } }
                Button("やめる", role: .cancel) {}
            } message: { Text("今日の合計・統計・グラフが0に戻ります。元に戻せません。") }
            .fileExporter(isPresented: $exporting, document: CSVFile(text: model.csv), contentType: .commaSeparatedText, defaultFilename: "WanLock") { result in
                if case .failure = result { model.error = "書き出せませんでした。" }
            }
            .sheet(isPresented: $showPicker) {
                NavigationStack {
                    FamilyActivityPicker(selection: picker == "focus" ? binding(\.focusApps) : binding(\.restApps))
                        .greenNavigationTitle(picker == "focus" ? "勉強中に許可" : "休憩中に許可")
                        .toolbar { Button("完了") { showPicker = false } }
                }
            }
            .onChange(of: showPicker) { _, shown in
                if !shown {
                    model.save {
                        if !$0.focusApps.categoryTokens.isEmpty || !$0.restApps.categoryTokens.isEmpty {
                            model.error = "カテゴリ単位の許可には対応していません。使いたいアプリを個別に選び直してください。"
                        }
                        $0.focusApps.categoryTokens = []; $0.restApps.categoryTokens = []
                    }
                }
            }
    }
    func selectionRow(_ title: String, _ selection: FamilyActivitySelection) -> some View {
        HStack { Text(title); Spacer(); Text("\(selection.applicationTokens.count)個").foregroundStyle(Color.wanMuted) }.frame(minHeight: 32)
    }
}
