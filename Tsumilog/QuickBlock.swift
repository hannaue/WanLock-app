import SwiftUI
import FamilyControls

func hexColor(_ hex: String) -> Color {
    let clean = hex.replacingOccurrences(of: "#", with: "")
    guard clean.count == 6, let v = UInt32(clean, radix: 16) else { return .gray }
    return Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
}

/// 左から順に並べて、はみ出したら次の行へ
struct FlowLayout: Layout {
    var spacing: CGFloat = 10
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += row + spacing; row = 0 }
            x += size.width + spacing; row = max(row, size.height)
        }
        return CGSize(width: width, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: .init(size))
            x += size.width + spacing; row = max(row, size.height)
        }
    }
}

/// 目盛りを横にすべらせて数を選ぶ
struct RulerPicker: View {
    let values: [Int]
    @Binding var value: Int
    var label: (Int) -> String = { "\($0)" }
    var major: (Int) -> Bool = { _ in true }
    var tint: Color = .themeAccent
    var step: CGFloat = 64
    @State private var position: Int?
    var body: some View {
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(values, id: \.self) { v in
                        let selected = v == (position ?? value)
                        VStack(spacing: 14) {
                            Text(major(v) || selected ? label(v) : " ")
                                .font(.system(size: selected ? 54 : 30, weight: .bold))
                                .foregroundStyle(selected ? tint : Color.wanText.opacity(0.35))
                                .lineLimit(1).minimumScaleFactor(0.4).frame(height: 64)
                            Capsule().fill(selected ? tint : Color.wanText.opacity(0.3))
                                .frame(width: 7, height: major(v) ? 64 : 40)
                        }.frame(width: step).id(v)
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $position, anchor: .center)
            .contentMargins(.horizontal, (geo.size.width - step) / 2, for: .scrollContent)
            .onAppear { position = value }
            .onChange(of: position) { _, new in if let new, new != value { value = new; UISelectionFeedbackGenerator().selectionChanged() } }
            .onChange(of: value) { _, new in if position != new { withAnimation { position = new } } }
        }.frame(height: 160)
            .overlay(alignment: .bottom) { Image(systemName: "triangle.fill").font(.title2).foregroundStyle(tint.opacity(0.5)).offset(y: 34) }
    }
}

struct QuickBlockView: View {
    @EnvironmentObject var model: StudyModel
    @State private var target = false
    @State private var tags = false
    @State private var noise = false
    @State private var settings = false
    @State private var appPicker = false
    @State private var finish = false
    @State private var info = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                // 上の文字はいつも「すぐ集中」で、大きさと場所はほかのタブと同じ(状態が変わっても動かない)
                Text("すぐ集中").font(.largeTitle.bold()).foregroundStyle(Color.wanText).lineLimit(1)
                Spacer()
                Button { noise = true } label: {
                    Image(systemName: model.state.noise.flatMap(NoiseKind.init(rawValue:)).map { $0 == .off ? "headphones" : $0.symbol } ?? "headphones")
                        .font(.title3.bold()).foregroundStyle(Color.wanText).frame(width: 50, height: 50).liquidGlass(Circle())
                }.accessibilityLabel("環境音")
                // 集中中は押せないだけで、場所はそのまま(文字がずれないように)
                Button { settings = true } label: {
                    Image(systemName: "gearshape").font(.title3).foregroundStyle(Color.wanText).frame(width: 50, height: 50).liquidGlass(Circle())
                }.accessibilityLabel("集中の設定").disabled(model.state.session != nil).opacity(model.state.session == nil ? 1 : 0)
            }.padding(.horizontal, 22).padding(.top, 8).frame(height: 64)
            TimelineView(.periodic(from: secondEpoch, by: 1)) { context in
                // 一時停止中は、止めた時刻のまま
                let now = model.state.session?.pausedAt ?? wholeSecond(context.date)
                let phase = model.state.phase(at: now)
                let today = Calendar.current.dateInterval(of: .day, for: now)!
                let done = studySeconds(visibleRecords(model.state, now: now), in: today)
                let goal = Double(model.state.goalMinutes(on: now) * 60)
                if model.state.session == nil {
                    idle(now: now, done: done, goal: goal)
                } else {
                    running(now: now, phase: phase, done: done, goal: goal)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(isPresented: $target) { TargetEditorView() }
        .sheet(isPresented: $tags) { TagPickerView() }
        .sheet(isPresented: $noise) { NoiseSheet() }
        .sheet(isPresented: $settings) { FocusSettingsSheet() }
        .sheet(isPresented: $appPicker) {
            NavigationStack {
                FamilyActivityPicker(selection: Binding(get: { model.state.focusApps }, set: { value in model.save { $0.focusApps = value }; model.settingsChanged() }))
                    .greenNavigationTitle("ブロックしないアプリ").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完了") {
                        model.save {
                            if !$0.focusApps.categoryTokens.isEmpty { model.error = "アプリを個別に選んでください。" }
                            $0.focusApps.categoryTokens = []; $0.restrictions = true
                        }; appPicker = false
                    } }
            }
        }
    }
    /// 始める前: 今日の目標・タグ・ワンちゃん・アプリ・スタート
    func idle(now: Date, done: Double, goal: Double) -> some View {
        VStack(spacing: 0) {
            // スクロールしなくても全部見えるように。画面が小さいときは、ワンちゃんと時間が少し小さくなる
            VStack(spacing: 16) {
                TargetCard(seconds: done, goal: goal) { target = true }
                tagPill(enabled: true)
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    FillDog(ratio: goal > 0 ? min(1, done / goal) : 0)
                        .frame(minWidth: 80, maxWidth: 150, minHeight: 80, maxHeight: 150).aspectRatio(1, contentMode: .fit)
                        .lookOnTap { model.tapDog() }
                    Text(clockText(Double(model.state.countUp == true ? 0 : model.state.focusMinutes * 60), hours: false))
                        .font(.system(size: 170, weight: .heavy, design: .monospaced))
                        .foregroundStyle(model.timerTint).lineLimit(1).minimumScaleFactor(0.2)
                        // 画面の横いっぱいに大きく(縦が足りないときは小さく)
                        .frame(maxWidth: .infinity, maxHeight: 190)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
            // 始める前に、ブロックしないアプリを選ぶ(ほかはすべてブロック)。スクロールしなくても見えるよう、スタートのすぐ上に置く
            VStack(spacing: 4) {
                Button { Task { await pickApps() } } label: { appsRow }.buttonStyle(.plain)
                if !model.authorized {
                    Text("ブロックするには、スクリーンタイムの許可が必要です").font(.caption).foregroundStyle(Color.wanMuted)
                }
            }.padding(.horizontal, 20).padding(.bottom, 12)
            Button { Task { await model.start() } } label: {
                Text("スタート").font(.title2.bold()).foregroundStyle(Color.themeAccent).frame(width: 190, height: 72).liquidGlass(Capsule(), tint: Color.themeAccent)
            }.padding(.bottom, 110)
        }
    }
    /// 集中中・休憩中・一時停止中: 情報は少なく(タグ・ワンちゃん・時間・アプリ)
    func running(now: Date, phase: String, done: Double, goal: Double) -> some View {
        VStack(spacing: 22) {
            tagPill(enabled: false).padding(.top, 8)
            Spacer(minLength: 0)
            // 統計のメーターと同じ、今日の目標の進み具合(集中中も休憩中も同じ意味)
            FillDog(ratio: goal > 0 ? min(1, done / goal) : 0).frame(width: 150, height: 150)
                .lookOnTap { model.tapDog() }
            Text(clockText(display(now: now, phase: phase), hours: false))
                .font(.system(size: 170, weight: .heavy, design: .monospaced))
                .foregroundStyle(model.paused ? Color.wanMuted : model.timerTint).lineLimit(1).minimumScaleFactor(0.2)
                // 画面の横いっぱいに大きく
                .frame(maxWidth: .infinity)
            // 今日の目標までの進み具合(集中しているあいだも、1秒ずつ増える)
            HStack(spacing: 6) {
                Image(systemName: "flame").foregroundStyle(model.timerTint)
                // 秒まで出して、1秒ごとに増えるのが見えるように
                Text("今日 " + liveTimeLabel(done, model)).monospacedDigit()
                Text("/ 目標 " + timeLabel(goal)).foregroundStyle(Color.wanMuted)
            }.font(.headline).lineLimit(1).minimumScaleFactor(0.5)
            appsRow
            Spacer(minLength: 0)
            controls(phase: phase).padding(.bottom, 110)
        }.padding(.horizontal, 20)
    }
    /// 下のボタン: 集中中は「長押しで終える」と「一時停止」、止めたら「長押しで終える」と「再開」
    @ViewBuilder func controls(phase: String) -> some View {
        if model.paused {
            // 左: 長押しで終える(灰色の四角)、右: 再開(色つきの丸に白い三角)
            HStack(alignment: .top) {
                VStack(spacing: 16) {
                    Text("長押しで集中を終える").font(.title3.weight(.medium)).foregroundStyle(Color.wanMuted).lineLimit(1).minimumScaleFactor(0.7)
                    HoldButton(symbol: "stop", size: 100) { model.stop() }
                }.frame(maxWidth: .infinity)
                VStack(spacing: 16) {
                    Text("再開").font(.title3.weight(.medium)).foregroundStyle(Color.wanMuted)
                    Button { Task { await model.resume() } } label: {
                        Image(systemName: "play.fill").font(.system(size: 40, weight: .bold)).foregroundStyle(.white).offset(x: 3)
                            .frame(width: 100, height: 100).background(model.timerTint, in: Circle())
                    }.accessibilityLabel("再開")
                }.frame(maxWidth: .infinity)
            }
        } else if phase == "rest" {
            VStack(spacing: 12) {
                Text("長押しで休憩を終える").font(.subheadline).foregroundStyle(Color.wanMuted)
                HoldButton(symbol: "stop", size: 100) { model.stop() }
            }
        } else if model.lockedOut {
            VStack(spacing: 8) {
                Image(systemName: "lock").font(.title)
                Text("ロックアウト中").font(.subheadline.bold())
            }.foregroundStyle(Color.wanMuted).frame(height: 96)
        } else {
            // 集中中: 左に「長押しで終える」、右に「一時停止」(止めなくても、すぐ終えられる)
            HStack(alignment: .top) {
                VStack(spacing: 16) {
                    Text("長押しで終える").font(.title3.weight(.medium)).foregroundStyle(Color.wanMuted).lineLimit(1).minimumScaleFactor(0.7)
                    HoldButton(symbol: "stop", size: 100) { model.stop() }
                }.frame(maxWidth: .infinity)
                VStack(spacing: 16) {
                    Text("一時停止").font(.title3.weight(.medium)).foregroundStyle(Color.wanMuted)
                    Button { model.pause() } label: {
                        Image(systemName: "pause.fill").font(.system(size: 38, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 100, height: 100).background(model.timerTint, in: Circle())
                    }.accessibilityLabel("一時停止")
                }.frame(maxWidth: .infinity)
            }
        }
    }
    func tagPill(enabled: Bool) -> some View {
        Button { tags = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "tag").foregroundStyle(hexColor(model.state.tagColor(model.state.session?.subject ?? model.state.subject)))
                Text(model.state.session?.subject ?? model.state.subject).lineLimit(1)
            }.font(.title3).foregroundStyle(Color.wanText).padding(.horizontal, 24).padding(.vertical, 14)
                .liquidGlass(Capsule())
        }.buttonStyle(.plain).disabled(!enabled).accessibilityLabel("科目タグ")
    }
    var appsRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock")
            ForEach(Array(model.state.focusApps.applicationTokens.prefix(3)), id: \.self) { token in Label(token).labelStyle(.iconOnly).frame(width: 24, height: 24) }
            Text(appsText).lineLimit(1).minimumScaleFactor(0.7)
            if model.state.session == nil { Image(systemName: "chevron.right").font(.caption) }
        }.font(.headline).foregroundStyle(Color.wanText).frame(minHeight: 44)
    }
    var appsText: String {
        let count = model.state.focusApps.applicationTokens.count
        if model.state.session != nil { return count == 0 ? "すべてのアプリをブロック中" : "\(count)個のほかはブロック中" }
        return count == 0 ? "ブロックしないアプリを選ぶ" : "\(count)個はブロックしない"
    }
    func pickApps() async {
        if !model.authorized { await model.authorize() }
        if model.authorized { appPicker = true }
    }
    var title: String {
        if model.paused { return "一時停止中" }
        switch model.state.phase(at: Date()) { case "focus": return "集中中"; case "rest": return "休憩中"; default: return "すぐ集中" }
    }
    func display(now: Date, phase: String) -> Double {
        guard let session = model.state.session else { return Double(model.state.countUp == true ? 0 : model.state.focusMinutes * 60) }
        if session.countUp == true { return now.timeIntervalSince(session.start) }
        let end = phase == "focus" ? session.focusEnd : session.restEnd
        return max(0, ceil(end.timeIntervalSince(now)))
    }
    @ViewBuilder var mainButton: some View {
        if model.state.session == nil {
            Button { Task { await model.start() } } label: {
                Text("スタート").font(.title2.bold()).foregroundStyle(Color.themeAccent).frame(width: 170, height: 76).liquidGlass(Capsule(), tint: Color.themeAccent)
            }
        } else if model.lockedOut {
            VStack(spacing: 4) { Image(systemName: "lock"); Text("ロックアウト中").font(.caption.bold()) }
                .foregroundStyle(Color.wanMuted).frame(width: 170, height: 76).background(Color.focusCard, in: Capsule())
        } else {
            Button { if model.state.session?.countUp == true { model.stop() } else { finish = true } } label: {
                Text(model.state.session?.countUp == true ? "おわり" : "やめる").font(.title2.bold()).foregroundStyle(Color.themeAccent).frame(width: 170, height: 76).liquidGlass(Capsule(), tint: Color.themeAccent)
            }
        }
    }
    func circleButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.bold()).foregroundStyle(Color.wanMuted).frame(width: 60, height: 60)
                .background(Color.focusCard, in: Circle()).shadow(color: .black.opacity(0.1), radius: 8, y: 3)
        }.accessibilityLabel(label)
    }
}

/// 今日の目標と進み具合
struct TargetCard: View {
    @EnvironmentObject var model: StudyModel
    var seconds: Double
    var goal: Double
    var edit: () -> Void
    var body: some View {
        let ratio = goal > 0 ? min(1, seconds / goal) : 0
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日の目標").font(.subheadline.bold()).foregroundStyle(Color.wanMuted)
                Spacer()
                DogFace(tint: model.timerTint, expression: model.dogExpression).frame(width: 28, height: 28)
                Text("進み具合").font(.subheadline.bold()).foregroundStyle(Color.wanMuted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "flame").foregroundStyle(Color.themeAccent)
                Text(liveTimeLabel(seconds, model)).font(.title.bold().monospacedDigit()).foregroundStyle(model.timerTint).lineLimit(1).minimumScaleFactor(0.4)
                Text("/ " + timeLabel(goal)).font(.headline.monospacedDigit()).foregroundStyle(Color.wanMuted).lineLimit(1).minimumScaleFactor(0.4)
                Button(action: edit) { Image(systemName: "pencil.line").foregroundStyle(model.timerTint) }.accessibilityLabel("目標を変える")
                Spacer()
                Text("\(Int(ratio * 100))").font(.title.bold()) + Text("%").font(.subheadline)
            }
        }.padding(.horizontal, 4)
    }
}

/// 目標の時間(平日と週末)
struct TargetEditorView: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    @State private var weekend = Calendar.current.isDateInWeekend(Date())
    @State private var weekday = 100
    @State private var weekendValue = 100
    var body: some View {
        NavigationStack {
            VStack(spacing: 30) {
                Spacer()
                GoalDog(minutes: weekend ? weekendValue : weekday).frame(height: 200)
                RulerPicker(values: Array(stride(from: 0, through: 720, by: 5)), value: weekend ? $weekendValue : $weekday,
                            label: { "\($0)" }, major: { $0 % 15 == 0 }, tint: model.timerTint)
                Text("min").font(.headline).foregroundStyle(Color.wanMuted).padding(.top, 20)
                Spacer()
                HStack(spacing: 16) {
                    choice("平日", weekday, selected: !weekend) { weekend = false }
                    choice("週末", weekendValue, selected: weekend) { weekend = true }
                }.padding(.horizontal, 24)
                Button {
                    model.save { $0.goalWeekday = weekday; $0.goalWeekend = weekendValue; $0.dailyGoal = weekday }
                    model.settingsChanged(); dismiss()
                } label: {
                    Text("決定").font(.title3.bold()).foregroundStyle(Color.themeAccent).frame(width: 200, height: 64).liquidGlass(Capsule(), tint: Color.themeAccent)
                }.padding(.bottom, 20)
            }
            .greenNavigationTitle("目標の時間")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "chevron.left") }.accessibilityLabel("戻る") } }
            .onAppear {
                weekday = model.state.goalWeekday ?? model.state.dailyGoal
                weekendValue = model.state.goalWeekend ?? model.state.dailyGoal
            }
        }
    }
    func choice(_ title: String, _ minutes: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Label(title, systemImage: selected ? "checkmark.circle" : "circle").font(.headline).foregroundStyle(selected ? model.timerTint : Color.wanMuted)
                Text(timeLabel(Double(minutes * 60))).font(.title3.bold().monospacedDigit()).foregroundStyle(model.timerTint)
                    .frame(maxWidth: .infinity).padding(.vertical, 14).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 18))
            }
        }.buttonStyle(.plain)
    }
}

/// 科目タグを選ぶ(はじめてのときは、学生かどうかを聞く)
struct TagPickerView: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    @State private var adding = false
    @State private var newName = ""
    @State private var manage = false
    @State private var chooseKind = false
    var body: some View {
        NavigationStack {
            Group {
                if model.state.userKind == nil || chooseKind { kindChooser } else { tagList }
            }
            .greenNavigationTitle(model.state.userKind == nil || chooseKind ? "あなたについて" : "タグを選ぶ")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { if chooseKind && model.state.userKind != nil { chooseKind = false } else { dismiss() } } label: { Image(systemName: "chevron.left") }.accessibilityLabel("戻る")
                }
                if model.state.userKind != nil && !chooseKind {
                    ToolbarItem(placement: .primaryAction) {
                        Button { chooseKind = true } label: { Image(systemName: model.state.userKind == "worker" ? "laptopcomputer" : "graduationcap") }.accessibilityLabel("学生かどうかを変える")
                    }
                }
            }
            .alert("新しいタグ", isPresented: $adding) {
                TextField("名前", text: $newName)
                Button("追加") {
                    let name = String(newName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
                    guard !name.isEmpty else { return }
                    model.save {
                        var list = $0.tagList
                        if !list.contains(where: { $0.name == name }) { list.append(StudyTag(name: name, colorHex: StudyTag.palette[list.count % StudyTag.palette.count])) }
                        $0.tags = list; $0.subject = name
                    }
                    newName = ""
                }
                Button("キャンセル", role: .cancel) { newName = "" }
            }
            .sheet(isPresented: $manage) { TagManagerView() }
            .onAppear(perform: upgradeDefaults)
        }.presentationDetents([.large])
    }
    /// 前のバージョンのタグのままなら、新しいタグに入れかえる(自分で変えたタグはそのまま)
    func upgradeDefaults() {
        guard let tags = model.state.tags, StudyTag.oldDefaultNames.contains(tags.map(\.name)) else { return }
        model.save { state in
            let fresh = StudyTag.defaults(for: state.userKind)
            state.tags = fresh
            let current = state.subject
            if !fresh.contains(where: { tag in tag.name == current }), let first = fresh.first { state.subject = first.name }
        }
    }
    var tagList: some View {
        ScrollView {
            VStack(spacing: 28) {
                HStack(spacing: 8) {
                    Text("タグはいつでも変えられます")
                    Image(systemName: "arrow.triangle.2.circlepath").font(.footnote.bold()).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(Color(red: 0.36, green: 0.62, blue: 0.95), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }.font(.body).foregroundStyle(Color.wanText)
                FlowLayout(spacing: 14) {
                    Button { adding = true } label: {
                        chip(Image(systemName: "plus.square").foregroundStyle(Color.wanText), "タグを追加", selected: false)
                    }.buttonStyle(.plain)
                    ForEach(model.state.tagList) { tag in
                        let selected = tag.name == model.state.subject
                        let color = hexColor(tag.colorHex)
                        Button { model.save { $0.subject = tag.name } } label: {
                            chip(Image(systemName: selected ? "checkmark.circle.fill" : "tag.fill")
                                    .symbolRenderingMode(selected ? .palette : .monochrome)
                                    .foregroundStyle(selected ? Color.black.opacity(0.75) : color, color),
                                 tag.name, selected: selected, color: color)
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)
        }
        // 下に固定: タグを整理する、決定
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 18) {
                Button { manage = true } label: { Label("タグを整理する", systemImage: "tag").font(.title3) }.foregroundStyle(Color.wanMuted)
                Button { dismiss() } label: {
                    Text("決定").font(.title3.bold()).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 60)
                        .background(LinearGradient(colors: [model.timerTint.opacity(0.75), model.timerTint], startPoint: .leading, endPoint: .trailing), in: Capsule())
                }
            }.padding(.horizontal, 24).padding(.bottom, 12).padding(.top, 8)
        }
    }
    func chip(_ icon: some View, _ text: String, selected: Bool, color: Color? = nil) -> some View {
        HStack(spacing: 10) { icon.font(.title3); Text(text).font(.title3.weight(.medium)).lineLimit(1) }.foregroundStyle(Color.wanText)
            .padding(.horizontal, 22).frame(minHeight: 50)
            .background(Color.focusCard, in: Capsule())
            .overlay(Capsule().inset(by: 1.25).stroke(selected ? (color ?? model.timerTint) : .clear, lineWidth: 2.5))
            .contentShape(Capsule())
    }
    var kindChooser: some View {
        VStack(spacing: 24) {
            Text("あなたに合ったタグを用意します").font(.subheadline).foregroundStyle(Color.wanMuted)
            HStack(spacing: 16) {
                kindButton("worker", "laptopcomputer", "社会人など")
                kindButton("student", "graduationcap", "学生")
            }
            Spacer()
        }.padding(24)
    }
    func kindButton(_ kind: String, _ symbol: String, _ title: String) -> some View {
        Button {
            model.save {
                // まだタグを自分で変えていなければ、選んだほうのタグにする
                if $0.tags == nil || $0.userKind != kind { $0.tags = StudyTag.defaults(for: kind) }
                $0.userKind = kind
            }
            chooseKind = false
        } label: {
            VStack(spacing: 16) {
                Image(systemName: symbol).font(.system(size: 46)).foregroundStyle(model.timerTint).frame(width: 110, height: 110).background(model.timerTint.opacity(0.15), in: Circle())
                Text(title).font(.title3.bold()).foregroundStyle(Color.wanText)
            }.frame(maxWidth: .infinity).padding(.vertical, 26).overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.wanText.opacity(0.3)))
        }.buttonStyle(.plain)
    }
}

struct TagManagerView: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach(model.state.tagList) { tag in
                    HStack {
                        Menu {
                            ForEach(StudyTag.palette, id: \.self) { hex in
                                Button { update(tag) { $0.colorHex = hex } } label: { Label(hex, systemImage: "circle.fill") }
                            }
                        } label: { Image(systemName: "tag").foregroundStyle(hexColor(tag.colorHex)).frame(width: 32, height: 32) }
                        TextField("名前", text: Binding(get: { tag.name }, set: { value in update(tag) { $0.name = String(value.prefix(20)) } }))
                    }
                }
                .onDelete { offsets in model.save { var list = $0.tagList; list.remove(atOffsets: offsets); $0.tags = list } }
                .onMove { from, to in model.save { var list = $0.tagList; list.move(fromOffsets: from, toOffset: to); $0.tags = list } }
            }
            .greenNavigationTitle("タグを整理する")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { EditButton() }
                ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } }
            }
        }
    }
    func update(_ tag: StudyTag, _ change: @escaping (inout StudyTag) -> Void) {
        model.save { state in
            var list = state.tagList
            if let i = list.firstIndex(where: { $0.id == tag.id }) { change(&list[i]) }
            state.tags = list
        }
    }
}

struct NoiseSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing: 0) {
            Text("環境音").font(.title3.bold()).padding(.top, 28).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(NoiseKind.allCases) { kind in
                        let selected = (model.state.noise ?? "off") == kind.rawValue
                        Button {
                            model.save { $0.noise = kind == .off ? nil : kind.rawValue }
                            NoisePlayer.shared.sample(kind, keepPlaying: model.state.phase(at: Date()) == "focus")
                        } label: {
                            HStack(spacing: 18) {
                                Image(systemName: kind.symbol).font(.title3).frame(width: 52, height: 52).overlay(Circle().stroke(Color.wanText.opacity(0.6)))
                                Text(kind.label).font(.title3)
                                Spacer()
                                Image(systemName: selected ? "largecircle.fill.circle" : "circle").font(.title2).foregroundStyle(model.timerTint)
                            }.foregroundStyle(Color.wanText).padding(.horizontal, 28).padding(.vertical, 8).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            Text("集中しているあいだだけ流れます。").font(.caption).foregroundStyle(Color.wanMuted)
            Button { dismiss() } label: {
                Text("完了").font(.title3.bold()).foregroundStyle(Color.themeAccent).frame(maxWidth: .infinity, minHeight: 60).liquidGlass(Capsule(), tint: Color.themeAccent)
            }.padding(24)
        }.presentationDragIndicator(.visible)
    }
}

/// 集中の設定(音・タイマーの種類・ロックアウト・自動くり返し・休憩)
struct FocusSettingsSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    @State private var more = false
    /// どちらのアプリを選んでいるか("focus" / "rest")
    @State private var picking: String?
    /// 時間のくるくる(iPhone のタイマーと同じ、時間と分)を開いている行("focus" / "rest" / "long")
    @State private var wheel: String?
    /// 集中・休憩の時間の行。押すと、すぐ下にくるくるが開く(開くのは1つだけ)
    @ViewBuilder func timeRow(_ id: String, _ title: String, _ symbol: String, _ minutes: Binding<Int>, minimum: Int = 1) -> some View {
        let off = model.state.countUp == true
        Button { withAnimation(.snappy) { wheel = wheel == id ? nil : id } } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Text(minutes.wrappedValue == 0 ? "なし" : timeLabel(Double(minutes.wrappedValue * 60))).monospacedDigit()
                    .foregroundStyle(wheel == id ? model.timerTint : Color.wanMuted)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(off)
        if wheel == id && !off { TimerWheel(minutes: minutes, minimum: minimum) }
    }
    func flag(_ path: WritableKeyPath<StudyState, Bool?>, default value: Bool) -> Binding<Bool> {
        Binding(get: { model.state[keyPath: path] ?? value }, set: { v in model.save { $0[keyPath: path] = v }; model.settingsChanged() })
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("お知らせ") {
                    Toggle(isOn: flag(\.sound, default: true)) { Label("音", systemImage: "bell") }
                    Toggle(isOn: flag(\.vibration, default: true)) { Label("バイブ", systemImage: "iphone.radiowaves.left.and.right") }
                }
                Section {
                    Picker(selection: flag(\.countUp, default: false)) {
                        Text("カウントダウン").tag(false); Text("ストップウォッチ").tag(true)
                    } label: { Label("タイマー", systemImage: "arrow.up.arrow.down") }
                    Toggle(isOn: flag(\.lockout, default: false)) { Label("ロックアウト", systemImage: "lock") }
                    Toggle(isOn: flag(\.autoRun, default: false)) { Label("自動でくり返す(集中⇄休憩)", systemImage: "repeat") }
                    timeRow("focus", "集中", "timer", Binding(get: { model.state.focusMinutes }, set: { v in model.save { $0.focusMinutes = v }; model.settingsChanged() }))
                    timeRow("rest", "短い休憩", "cup.and.saucer", Binding(get: { model.state.restMinutes }, set: { v in model.save { $0.restMinutes = v }; model.settingsChanged() }))
                    // 長い休憩は、0分にすると「なし」
                    timeRow("long", "長い休憩(4回ごと)", "clock", Binding(get: { model.state.longBreakMinutes ?? 0 }, set: { v in model.save { $0.longBreakMinutes = v == 0 ? nil : v }; model.settingsChanged() }), minimum: 0)
                } header: { Text("集中の時間") } footer: {
                    Text("ロックアウト: 集中のあいだは、途中でやめることも、ブロックの解除もできなくなります。\nストップウォッチ: 「おわり」を押すまで数えます(最大12時間)。\n長い休憩: 0分にすると「なし」になります。")
                }
                // 集中中と休憩中で、使えるアプリを別々に選ぶ
                Section {
                    Button { Task { await pick("focus") } } label: { appsRow("集中中に使えるアプリ", "timer", model.state.focusApps) }
                    Toggle(isOn: Binding(get: { model.state.freeRest }, set: { v in model.save { $0.freeRest = v }; model.settingsChanged() })) {
                        Label("休憩中は制限しない", systemImage: "cup.and.saucer")
                    }
                    if !model.state.freeRest {
                        Button { Task { await pick("rest") } } label: { appsRow("休憩中に使えるアプリ", "cup.and.saucer", model.state.restApps) }
                    }
                } header: { Text("使えるアプリ") } footer: {
                    Text("選ばなかったアプリは、すべてブロックします。集中と休憩で、別々に選べます。")
                }
                Section { Button("その他の設定") { more = true } }
            }
            .foregroundStyle(Color.wanText).tint(model.timerTint)
            .greenNavigationTitle("設定")
            .toolbar { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("閉じる") }
            .sheet(isPresented: $more) { NavigationStack { SettingsView() } }
            .sheet(isPresented: Binding(get: { picking != nil }, set: { if !$0 { finishPicking() } })) {
                NavigationStack {
                    FamilyActivityPicker(selection: Binding(
                        get: { picking == "rest" ? model.state.restApps : model.state.focusApps },
                        set: { value in model.save { if picking == "rest" { $0.restApps = value } else { $0.focusApps = value } } }))
                        .greenNavigationTitle(picking == "rest" ? "休憩中に使えるアプリ" : "集中中に使えるアプリ").navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("完了") { finishPicking() } }
                }
            }
        }
    }
    func appsRow(_ title: String, _ symbol: String, _ selection: FamilyActivitySelection) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text(selection.applicationTokens.isEmpty ? "なし" : "\(selection.applicationTokens.count)個").foregroundStyle(Color.wanMuted)
        }.foregroundStyle(Color.wanText)
    }
    func pick(_ which: String) async {
        if !model.authorized { await model.authorize() }
        if model.authorized { picking = which }
    }
    /// カテゴリごとの許可には対応していないので、アプリを個別に選んでもらう
    func finishPicking() {
        model.save {
            if !$0.focusApps.categoryTokens.isEmpty || !$0.restApps.categoryTokens.isEmpty { model.error = "アプリを個別に選んでください。" }
            $0.focusApps.categoryTokens = []; $0.restApps.categoryTokens = []; $0.restrictions = true
        }
        picking = nil
        model.settingsChanged()
    }
}

struct QuickInfoSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing: 22) {
            Label("すぐ集中", systemImage: "timer").font(.title2.bold()).padding(.top, 30)
            DogFace(tint: model.timerTint, animated: true, expression: .sparkle).frame(width: 90, height: 90)
            VStack(alignment: .leading, spacing: 14) {
                Label("スタートを押すと、選んだアプリ以外がブロックされます。", systemImage: "lock")
                Label("集中が終わると休憩。自動くり返しをオンにすると、次の集中も勝手に始まります。", systemImage: "repeat")
                Label("今日の目標を達成すると、ワンちゃんが大よろこびします。", systemImage: "star")
            }.font(.body).foregroundStyle(Color.wanText)
            Spacer()
            Button("閉じる") { dismiss() }.font(.headline).padding(.bottom, 20)
        }.padding(24).presentationDetents([.medium, .large])
    }
}

/// 目標の時間が長いほど、大きいワンちゃん
struct GoalDog: View {
    @EnvironmentObject var model: StudyModel
    var minutes: Int
    var body: some View {
        // 大きさは変えず、目標の時間で色が変わる(勉強の量の色と同じ)
        DogFace(tint: StudyHeat.color(hours: Double(minutes) / 60) ?? Color(UIColor.systemGray4), animated: true, expression: HeatDog.face(hours: Double(minutes) / 60))
            .frame(width: 180, height: 180)
            .animation(.easeInOut(duration: 0.3), value: minutes)
    }
}

/// すぐ集中の「i」: 1ページ目は目標の時間、2ページ目はワンちゃんの大きさの表
struct AchievementsModal: View {
    @EnvironmentObject var model: StudyModel
    var close: () -> Void
    @State private var page = 0
    @State private var weekend = Calendar.current.isDateInWeekend(Date())
    @State private var weekday = 100
    @State private var weekendValue = 100
    var body: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea().onTapGesture { finish() }
            VStack(spacing: 14) {
                Label("1日の目標", systemImage: "target").font(.title2.bold()).padding(.top, 26)
                Text("1日に集中する時間を決めよう").font(.subheadline)
                VStack(spacing: 10) {
                    GoalDog(minutes: weekend ? weekendValue : weekday).frame(height: 130)
                    RulerPicker(values: Array(stride(from: 0, through: 720, by: 5)), value: weekend ? $weekendValue : $weekday,
                                label: { "\($0)" }, major: { $0 % 15 == 0 }, tint: model.timerTint, step: 52)
                        .scaleEffect(0.8).frame(height: 130)
                    HStack(spacing: 12) {
                        goalBox("平日の目標", weekday, selected: !weekend) { weekend = false }
                        goalBox("週末の目標", weekendValue, selected: weekend) { weekend = true }
                    }.padding(.top, 18)
                    Text("平日と週末で、別の目標を決められます").font(.caption)
                }.padding(.horizontal, 18)
                Button("閉じる") { finish() }.font(.title3.bold()).padding(.vertical, 14)
            }
            .foregroundStyle(Color.wanText)
            .background(Color.focusBackground, in: RoundedRectangle(cornerRadius: 36))
            .padding(.horizontal, 26)
        }
        .onAppear {
            weekday = model.state.goalWeekday ?? model.state.dailyGoal
            weekendValue = model.state.goalWeekend ?? model.state.dailyGoal
        }
    }
    func goalBox(_ title: String, _ minutes: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.subheadline.bold())
                Text(timeLabel(Double(minutes * 60))).font(.headline.monospacedDigit())
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Color.focusCard, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? model.timerTint : .clear, lineWidth: 2))
            }
        }.buttonStyle(.plain)
    }
    func finish() {
        model.save { $0.goalWeekday = weekday; $0.goalWeekend = weekendValue; $0.dailyGoal = weekday }
        close()
    }
}

/// 長押しで押せるボタン(押しているあいだ、まわりの輪がたまっていく)
struct HoldButton: View {
    var symbol: String
    var size: CGFloat
    var seconds = 1.5
    var action: () -> Void
    @State private var progress = 0.0
    @State private var timer: Timer?
    var body: some View {
        ZStack {
            Circle().fill(Color.focusCard)
            Circle().inset(by: 1.5).stroke(Color.wanMuted.opacity(0.7), lineWidth: 3)
            Circle().inset(by: 1.5).trim(from: 0, to: progress).stroke(Color.themeAccent, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
            if symbol == "stop" {
                // 角の丸い四角(止める)
                RoundedRectangle(cornerRadius: size * 0.11, style: .continuous).fill(Color.wanMuted).frame(width: size * 0.4, height: size * 0.4)
            } else {
                Image(systemName: symbol).font(.system(size: size * 0.32, weight: .bold)).foregroundStyle(Color.wanMuted)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .onLongPressGesture(minimumDuration: seconds, maximumDistance: 40, perform: {
            timer?.invalidate(); progress = 1
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            action()
        }, onPressingChanged: { pressing in
            timer?.invalidate()
            if pressing {
                let begin = Date()
                timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { _ in
                    Task { @MainActor in progress = min(1, Date().timeIntervalSince(begin) / seconds) }
                }
            } else if progress < 1 { withAnimation { progress = 0 } }
        })
        .accessibilityLabel("長押しで終える")
        .accessibilityAction(named: "終える") { action() }
    }
}

/// iPhone の時計アプリのタイマーと同じ、「時間」と「分」のくるくる(1分〜12時間。minimum を 0 にすると「なし」も選べる)
struct TimerWheel: View {
    @Binding var minutes: Int
    var minimum = 1
    var body: some View {
        let hour = Binding(get: { minutes / 60 }, set: { minutes = min(12 * 60, max(minimum, $0 * 60 + minutes % 60)) })
        let minute = Binding(get: { minutes % 60 }, set: { minutes = min(12 * 60, max(minimum, minutes / 60 * 60 + $0)) })
        HStack(spacing: 0) {
            column(hour, 0...12, "時間")
            column(minute, 0...59, "分")
        }.frame(height: 180)
    }
    func column(_ value: Binding<Int>, _ range: ClosedRange<Int>, _ unit: String) -> some View {
        HStack(spacing: 6) {
            Picker(unit, selection: value) {
                ForEach(range, id: \.self) { Text("\($0)").monospacedDigit().tag($0) }
            }.pickerStyle(.wheel).frame(width: 70).clipped()
            Text(unit).font(.headline)
        }.frame(maxWidth: .infinity)
    }
}
