import SwiftUI
import CloudKit
import Charts

/// 友達に見せる1回ぶんの記録
struct SharedPost: Codable, Identifiable, Hashable {
    var id: String
    var subject: String
    var start: Date
    var seconds: Double
    var completed: Bool
}

/// 友達のプロフィール(iCloud の公開データベースから読む)
struct FriendProfile: Identifiable {
    var code: String
    var name: String
    var today: Double
    var week: Double
    var streak: Int
    var goal: Int
    var days: [String: Double]
    var posts: [SharedPost]
    var likes: [String]
    var reactions: [String: String]
    var comments: [SocialComment]
    var total: Double
    var updated: Date
    var color: String?
    var id: String { code }
    var tint: Color { StudyHeat.color(hours: today / 3600) ?? Color.themeOther }
    /// その日に勉強した秒数(古いデータのときは 0)
    func seconds(on day: Date) -> Double { days[StudyState.dayKey(day)] ?? 0 }
}

/// 友達との共有。自分の記録を「p_<コード>」という名前で置き、友達のぶんはコードで読みにいく
@MainActor final class SocialModel: ObservableObject {
    static let shared = SocialModel()
    static let containerID = "iCloud.com.wanlock.app"
    @Published var profiles: [String: FriendProfile] = [:]
    @Published var loading = false
    @Published var problem: String?
    private var lastPush = Date.distantPast
    private var pushing = false
    private var database: CKDatabase { CKContainer(identifier: Self.containerID).publicCloudDatabase }

    static func newCode() -> String {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in letters.randomElement()! })
    }
    static func recordID(_ code: String) -> CKRecord.ID { CKRecord.ID(recordName: "p_" + code.uppercased()) }

    /// iCloud にサインインしているか
    func checkAccount() async -> Bool {
        do {
            let status = try await CKContainer(identifier: Self.containerID).accountStatus()
            if status == .available { problem = nil; return true }
            problem = "iPhoneの設定で iCloud にサインインすると、友達と記録を共有できます。"
        } catch { problem = "iCloud に接続できませんでした。少し待ってからもう一度お試しください。" }
        return false
    }

    /// 自分の記録を送る(何度も送らないよう、少し間をあける)。
    /// manual: 自分で押したとき。自動の共有がオフなら、自分で押したときだけ送る
    func push(_ state: StudyState, force: Bool = false, manual: Bool = false) {
        guard let social = state.social, social.enabled, manual || social.autoShare, !pushing else { return }
        guard force || Date().timeIntervalSince(lastPush) > 120 else { return }
        pushing = true
        lastPush = Date()
        let calendar = Calendar.current
        let now = Date()
        let record = CKRecord(recordType: "Profile", recordID: Self.recordID(social.code))
        record["name"] = social.name as CKRecordValue
        record["color"] = (state.timerColorHex ?? "#31B0FF") as CKRecordValue
        record["today"] = state.liveSeconds(on: now) as CKRecordValue
        let week = (0..<7).reduce(0.0) { $0 + state.liveSeconds(on: calendar.date(byAdding: .day, value: -$1, to: now)!) }
        record["week"] = week as CKRecordValue
        record["streak"] = state.studyStreak(at: now) as CKRecordValue
        record["goal"] = state.goalMinutes(on: now) as CKRecordValue
        var days: [String: Double] = [:]
        for offset in 0..<62 {
            let day = calendar.date(byAdding: .day, value: -offset, to: now)!
            let s = state.liveSeconds(on: day)
            if s > 0 { days[StudyState.dayKey(day)] = s }
        }
        let posts = state.records.sorted { $0.start > $1.start }.prefix(60).map {
            SharedPost(id: $0.id.uuidString, subject: String($0.subject.prefix(30)), start: $0.start, seconds: $0.seconds, completed: $0.completed)
        }
        let encoder = JSONEncoder()
        record["days"] = (String(data: (try? encoder.encode(days)) ?? Data(), encoding: .utf8) ?? "{}") as CKRecordValue
        record["posts"] = (String(data: (try? encoder.encode(Array(posts))) ?? Data(), encoding: .utf8) ?? "[]") as CKRecordValue
        record["likes"] = (social.likes.isEmpty ? ["-"] : Array(social.likes.suffix(300))) as CKRecordValue
        record["reactions"] = (String(data: (try? encoder.encode(social.reactions)) ?? Data(), encoding: .utf8) ?? "{}") as CKRecordValue
        record["comments"] = (String(data: (try? encoder.encode(Array(social.comments.suffix(100)))) ?? Data(), encoding: .utf8) ?? "[]") as CKRecordValue
        record["total"] = state.records.reduce(0.0) { $0 + $1.seconds } as CKRecordValue
        record["updated"] = now as CKRecordValue
        Task {
            defer { pushing = false }
            guard await checkAccount() else { return }
            do {
                _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
                profiles[social.code] = Self.profile(from: record)
            } catch {
                problem = "記録を共有できませんでした。通信状況を確認し、少し待ってからもう一度お試しください。"
            }
        }
    }

    /// 友達(と自分)の記録を読み直す
    func refresh(_ codes: [String]) async {
        guard !codes.isEmpty else { return }
        loading = true
        defer { loading = false }
        guard await checkAccount() else { return }
        do {
            let results = try await database.records(for: codes.map(Self.recordID))
            for (_, result) in results {
                if case .success(let record) = result, let profile = Self.profile(from: record) { profiles[profile.code] = profile }
            }
        } catch { problem = "友達の記録を読み込めませんでした。" }
    }

    /// コードから友達を探す
    func find(_ code: String) async -> FriendProfile? {
        guard await checkAccount() else { return nil }
        do {
            let record = try await database.record(for: Self.recordID(code))
            let profile = Self.profile(from: record)
            if let profile { profiles[profile.code] = profile }
            return profile
        } catch { return nil }
    }

    /// 不適切な名前などを通報する(開発者が確認する)
    func report(_ code: String, reason: String, from me: String) async {
        let record = CKRecord(recordType: "Report")
        record["target"] = code as CKRecordValue
        record["reason"] = reason as CKRecordValue
        record["reporter"] = me as CKRecordValue
        _ = try? await database.save(record)
    }

    static func profile(from record: CKRecord) -> FriendProfile? {
        let name = record.recordID.recordName
        guard name.hasPrefix("p_") else { return nil }
        let decoder = JSONDecoder()
        let posts = (record["posts"] as? String).flatMap { try? decoder.decode([SharedPost].self, from: Data($0.utf8)) } ?? []
        let days = (record["days"] as? String).flatMap { try? decoder.decode([String: Double].self, from: Data($0.utf8)) } ?? [:]
        let reactions = (record["reactions"] as? String).flatMap { try? decoder.decode([String: String].self, from: Data($0.utf8)) } ?? [:]
        let comments = (record["comments"] as? String).flatMap { try? decoder.decode([SocialComment].self, from: Data($0.utf8)) } ?? []
        return FriendProfile(code: String(name.dropFirst(2)), name: record["name"] as? String ?? "?",
                             today: record["today"] as? Double ?? 0, week: record["week"] as? Double ?? 0,
                             streak: record["streak"] as? Int ?? 0, goal: record["goal"] as? Int ?? 0, days: days, posts: posts,
                             likes: (record["likes"] as? [String] ?? []).filter { $0 != "-" }, reactions: reactions, comments: comments,
                             total: record["total"] as? Double ?? 0, updated: record["updated"] as? Date ?? .distantPast,
                             color: record["color"] as? String)
    }
}

// MARK: - 画面

struct FriendsView: View {
    @EnvironmentObject var model: StudyModel
    @ObservedObject var social = SocialModel.shared
    @State private var tab = 0
    @State private var socialPage = 0
    @State private var pageHeights: [Int: CGFloat] = [:]
    @State private var adding = false
    @State private var codeText = ""
    @State private var addMessage: String?
    @State private var list = false
    @State private var reporting: FriendProfile?
    @State private var commentPost: String?
    @State private var commentText = ""
    @State private var detail: FriendProfile?
    var info: SocialInfo? { model.state.social }
    var visibleCodes: [String] { info.map { [$0.code] + $0.friends.filter { !$0.isEmpty && !(info?.blocked.contains($0) ?? false) } } ?? [] }
    var body: some View {
        VStack(spacing: 0) {
            PageHeader("友達") {
                if info != nil {
                    Button { list = true } label: { Image(systemName: "person.2").font(.title3).frame(width: 50, height: 50).liquidGlass(Circle()) }.accessibilityLabel("友達の一覧")
                    Button { codeText = ""; adding = true } label: { Image(systemName: "person.badge.plus").font(.title3).frame(width: 50, height: 50).liquidGlass(Circle()) }.accessibilityLabel("友達を追加")
                }
            }
            if let info {
                ScrollView {
                    VStack(spacing: 18) {
                        MyShareCard(info: info)
                        if let problem = social.problem { Text(problem).font(.footnote).foregroundStyle(Color.wanMuted).frame(maxWidth: .infinity, alignment: .leading) }
                        if model.state.showsRanking {
                            Picker("表示する内容", selection: $socialPage) {
                                Text("友達").tag(0)
                                Text("週間ランキング").tag(1)
                            }.pickerStyle(.segmented)
                            TabView(selection: $socialPage) {
                                measuredPage(timeline, page: 0).tag(0)
                                measuredPage(weeklyRankingContent, page: 1).tag(1)
                            }
                            .tabViewStyle(.page(indexDisplayMode: .never))
                            .frame(height: pageHeights[socialPage] ?? 360)
                            .onPreferenceChange(SocialPageHeightKey.self) { heights in
                                for (page, height) in heights where height.isFinite && height > 1 {
                                    if abs((pageHeights[page] ?? 0) - height) > 1 { pageHeights[page] = height }
                                }
                            }
                        } else { timeline }
                    }.padding(20)
                }
                .refreshable { await social.refresh(visibleCodes) }
                .contentMargins(.bottom, 110, for: .scrollContent)
                .task { social.push(model.state, force: true); await social.refresh(visibleCodes) }
                .onChange(of: model.state.showsRanking) { _, shown in if !shown { socialPage = 0 } }
            } else {
                SocialStart()
            }
        }
        .alert("友達を追加", isPresented: $adding) {
            TextField("友達コード(6文字)", text: $codeText).textInputAutocapitalization(.characters)
            Button("追加") { Task { await add() } }
            Button("キャンセル", role: .cancel) {}
        } message: { Text("友達の「友達」ページに出ているコードを入力してください。") }
        .alert("友達の追加", isPresented: Binding(get: { addMessage != nil }, set: { if !$0 { addMessage = nil } })) {
            Button("確認") { addMessage = nil }
        } message: { Text(addMessage ?? "") }
        .sheet(isPresented: $list) { FriendListSheet() }
        .sheet(item: $detail) { p in FriendDetailSheet(profile: p) }
        .confirmationDialog("通報する理由", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
            ForEach(["不適切な名前", "不適切な科目名", "なりすまし", "その他"], id: \.self) { reason in
                Button(reason, role: .destructive) {
                    if let target = reporting, let me = info?.code {
                        Task { await social.report(target.code, reason: reason, from: me) }
                        block(target.code)
                    }
                    reporting = nil
                }
            }
        } message: { Text("通報すると、この人は表示されなくなります。") }
    }
    func add() async {
        let code = codeText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().replacingOccurrences(of: "WAN-", with: "")
        guard let info, code.count == 6 else { addMessage = "6文字のコードを入力してください。"; return }
        guard code != info.code else { addMessage = "自分のコードです。"; return }
        guard !info.friends.contains(code) else { addMessage = "もう追加しています。"; return }
        if let profile = await social.find(code) {
            model.save { $0.social?.friends.append(code); $0.social?.blocked.removeAll { $0 == code } }
            addMessage = "\(profile.name) さんを追加しました。"
        } else { addMessage = "見つかりませんでした。コードを確かめてください。" }
    }
    func block(_ code: String) { model.save { $0.social?.friends.removeAll { $0 == code }; if !($0.social?.blocked.contains(code) ?? true) { $0.social?.blocked.append(code) } } }
    /// 友達(と自分)の、日ごとのまとめ。犬の色で勉強した量がわかる
    var timeline: some View {
        let calendar = Calendar.current
        let people = visibleCodes.compactMap { social.profiles[$0] }
        let items: [TimelineItem] = people.flatMap { p in
            (0..<7).compactMap { offset -> TimelineItem? in
                let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -offset, to: Date())!)
                let seconds = p.seconds(on: day)
                let posts = p.posts.filter { calendar.isDate($0.start, inSameDayAs: day) }
                guard seconds > 0 || !posts.isEmpty else { return nil }
                return TimelineItem(profile: p, day: day, seconds: max(seconds, posts.reduce(0) { $0 + $1.seconds }), posts: posts)
            }
        }.sorted { ($0.day, $0.latest) > ($1.day, $1.latest) }
        return VStack(spacing: 14) {
            if items.isEmpty {
                VStack(spacing: 12) {
                    DogFace(tint: model.timerTint, animated: true, expression: .lookRight).frame(width: 90, height: 90)
                    Text(people.count <= 1 ? "右上の＋から友達を追加しよう" : "まだ今週の記録がありません").font(.subheadline).foregroundStyle(Color.wanMuted)
                }.padding(.vertical, 40)
            }
            ForEach(items) { item in
                DayCard(item: item, people: people, mine: item.profile.code == info?.code,
                        react: { face in
                            model.save { s in
                                guard var social = s.social else { return }
                                social.reactions[item.postID] = face?.rawValue
                                s.social = social
                            }
                            social.push(model.state, force: true, manual: true)
                        },
                        comment: { commentPost = item.postID },
                        open: { detail = item.profile },
                        report: { reporting = item.profile }, block: { block(item.profile.code) })
            }
        }
        .sheet(isPresented: Binding(get: { commentPost != nil }, set: { if !$0 { commentPost = nil } })) {
            CommentSheet { text in
                if let post = commentPost {
                    model.save { s in s.social?.comments.append(SocialComment(post: post, text: text, date: Date())) }
                    social.push(model.state, force: true, manual: true)
                }
                commentPost = nil
            }
        }
    }
    private func measuredPage<Content: View>(_ content: Content, page: Int) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { geometry in
                Color.clear.preference(key: SocialPageHeightKey.self, value: [page: geometry.size.height])
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
    var weeklyRankingContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("週間ランキング").font(.headline).foregroundStyle(Color.wanText)
            Text("過去7日間の勉強時間").font(.caption).foregroundStyle(Color.wanMuted)
            ranking
        }
    }
    var ranking: some View {
        let people = visibleCodes.compactMap { social.profiles[$0] }.sorted {
            let a = $0.week
            let b = $1.week
            return a == b ? $0.code < $1.code : a > b
        }
        return VStack(spacing: 0) {
            ForEach(Array(people.enumerated()), id: \.element.code) { i, p in
                HStack(spacing: 14) {
                    Group { if i == 0 { Image(systemName: "crown").foregroundStyle(Color.themeAccent) } else { Text("\(i + 1)") } }.font(.title3.bold()).frame(width: 34)
                    DogFace(tint: StudyHeat.color(hours: p.week / 3600) ?? Color.themeOther, expression: i == 0 ? .cool : p.week > 0 ? .lookUp : .sleepy).frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.name + (p.code == info?.code ? "(自分)" : "")).font(.headline)
                        (Text(Image(systemName: "flame")) + Text(" \(p.streak)日連続")).font(.caption).foregroundStyle(Color.wanMuted)
                    }
                    Spacer()
                    Text(timeLabel(p.week)).font(.headline.monospacedDigit())
                }.padding(.horizontal, 18).padding(.vertical, 12).contentShape(Rectangle()).onTapGesture { detail = p }
                if i < people.count - 1 { Divider().padding(.leading, 66) }
            }
            if people.isEmpty { Text("まだデータがありません").foregroundStyle(Color.wanMuted).padding(30) }
        }.foregroundStyle(Color.wanText).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
    }
}

struct TimelineItem: Identifiable {
    var profile: FriendProfile
    var day: Date
    var seconds: Double
    var posts: [SharedPost]
    var latest: Date { posts.map(\.start).max() ?? day }
    /// その人のその日の投稿(スタンプとコメントはこの単位)
    var postID: String { profile.code + "|" + StudyState.dayKey(day) }
    var id: String { postID }
    /// 同じ科目はまとめる(新しく勉強した科目が上)
    var subjects: [(name: String, seconds: Double, latest: Date)] {
        Dictionary(grouping: posts, by: \.subject).map { (name: $0.key, seconds: $0.value.reduce(0) { $0 + $1.seconds }, latest: $0.value.map(\.start).max() ?? day) }
            .sorted { $0.latest > $1.latest }
    }
}

/// スタンプに使えるワンちゃんの絵
enum DogStamp {
    static let faces: [DogExpression] = DogExpression.allCases.filter { ![.focus, .strain, .strainHard].contains($0) }
}

/// 1人の1日ぶん。その人の色のワンちゃんと時間、科目ごとの時間。スタンプとコメントは1日の投稿に
struct DayCard: View {
    @EnvironmentObject var model: StudyModel
    let item: TimelineItem
    let people: [FriendProfile]
    let mine: Bool
    var react: (DogExpression?) -> Void
    var comment: () -> Void
    var open: () -> Void
    var report: () -> Void
    var block: () -> Void
    @State private var picking = false
    struct Stamp: Identifiable { var face: DogExpression; var names: [String]; var id: String { face.rawValue } }
    struct Note: Identifiable { var name: String; var comment: SocialComment; var id: String { comment.id } }
    var body: some View {
        let postID = item.postID
        let faces = people.compactMap { p in p.reactions[postID].flatMap { DogExpression(rawValue: $0) }.map { (p.name, $0) } }
        let stamps = Dictionary(grouping: faces, by: { $0.1 }).map { Stamp(face: $0.key, names: $0.value.map(\.0)) }.sorted { $0.names.count > $1.names.count }
        let notes = people.flatMap { p in p.comments.filter { $0.post == postID }.map { Note(name: p.name, comment: $0) } }.sorted { $0.comment.date < $1.comment.date }
        let myFace = model.state.social?.reactions[postID].flatMap { DogExpression(rawValue: $0) }
        let tint = mine ? model.timerTint : item.profile.tint
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Button(action: open) {
                    HStack(spacing: 14) {
                        DogFace(tint: tint, expression: item.seconds >= 3 * 3600 ? .joy : item.seconds >= 3600 ? .lookUp : .normal).frame(width: 74, height: 74)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.profile.name + (mine ? "(自分)" : "")).font(.headline)
                            Text(DayScroller.short(item.day)).font(.caption).foregroundStyle(Color.wanMuted)
                        }
                    }
                }.buttonStyle(.plain)
                Spacer()
                Text(timeLabel(item.seconds)).font(.title2.bold().monospacedDigit())
                if !mine {
                    Menu {
                        Button("ブロック", role: .destructive, action: block)
                        Button("通報", role: .destructive, action: report)
                    } label: { Image(systemName: "ellipsis").frame(width: 32, height: 32) }
                }
            }
            ForEach(item.subjects, id: \.name) { subject in
                HStack(spacing: 10) {
                    Image(systemName: "tag").foregroundStyle(hexColor(model.state.tagColor(subject.name)))
                    Text(subject.name).lineLimit(1)
                    Spacer()
                    Text(timeLabel(subject.seconds)).foregroundStyle(Color.wanMuted).monospacedDigit()
                }.font(.subheadline).padding(.leading, 6)
            }
            Divider()
            // 左下: ワンちゃんのスタンプボタンとコメント、その右にもらったスタンプ
            HStack(spacing: 10) {
                Button { picking = true } label: {
                    DogFace(tint: myFace == nil ? Color(UIColor.systemGray3) : model.timerTint, expression: myFace ?? .lookUp)
                        .frame(width: 40, height: 40)
                        .overlay(alignment: .bottomTrailing) {
                            if myFace == nil { Image(systemName: "plus.circle").font(.caption).foregroundStyle(Color.themeAccent).background(Circle().fill(Color.focusCard)) }
                        }
                }.buttonStyle(.plain).accessibilityLabel("スタンプ")
                Button(action: comment) { Image(systemName: "bubble.left").font(.title2).foregroundStyle(Color.wanMuted).frame(width: 40, height: 40) }
                    .buttonStyle(.plain).accessibilityLabel("コメント")
                ForEach(stamps) { stamp in
                    HStack(spacing: 3) {
                        DogFace(tint: model.timerTint, expression: stamp.face).frame(width: 28, height: 28)
                        Text("\(stamp.names.count)").font(.caption.bold())
                    }.padding(.horizontal, 8).padding(.vertical, 3).liquidGlass(Capsule(), tint: Color.themeAccent)
                }
                Spacer()
            }
            ForEach(notes) { note in
                (Text(note.name).bold() + Text("  " + note.comment.text)).font(.subheadline).foregroundStyle(Color.wanText)
            }
        }
        .foregroundStyle(Color.wanText)
        .padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
        .sheet(isPresented: $picking) {
            StampPicker(current: myFace) { face in react(face); picking = false }
        }
    }
}

/// ワンちゃんの絵からスタンプを選ぶ
struct StampPicker: View {
    @EnvironmentObject var model: StudyModel
    var current: DogExpression?
    var choose: (DogExpression?) -> Void
    var body: some View {
        VStack(spacing: 16) {
            Text("スタンプを送る").font(.headline).padding(.top, 22)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 14) {
                    ForEach(DogStamp.faces, id: \.self) { face in
                        Button { choose(face) } label: {
                            VStack(spacing: 4) {
                                DogFace(tint: model.timerTint, expression: face).frame(width: 64, height: 64)
                                Text(face.label).font(.caption2).foregroundStyle(Color.wanMuted).lineLimit(1)
                            }
                            .padding(6).frame(maxWidth: .infinity)
                            .background(current == face ? Color.themeTint : .clear, in: RoundedRectangle(cornerRadius: 16))
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 18)
            }
            if current != nil {
                Button("スタンプを消す", role: .destructive) { choose(nil) }.padding(.bottom, 12)
            }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}

/// コメント(決まったひとこと + 自分で書く)
struct CommentSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    var send: (String) -> Void
    @State private var text = ""
    static let presets = ["すごい！", "おつかれさま！", "いっしょにがんばろう", "えらい！", "負けないぞ!", "ナイス集中！", "明日もがんばろ", "見習います！"]
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("コメント").font(.headline).frame(maxWidth: .infinity).padding(.top, 22)
            FlowLayout(spacing: 10) {
                ForEach(Self.presets, id: \.self) { preset in
                    Button { send(preset); dismiss() } label: {
                        Text(preset).font(.subheadline).foregroundStyle(Color.themeAccent)
                            .padding(.horizontal, 14).padding(.vertical, 10).liquidGlass(Capsule(), tint: Color.themeAccent)
                    }.buttonStyle(.plain)
                }
            }
            Text("自分で書く").font(.subheadline).foregroundStyle(Color.wanMuted)
            HStack(spacing: 10) {
                TextField("ひとこと(60文字まで)", text: $text).padding(12).background(Color(UIColor.systemGray6), in: RoundedRectangle(cornerRadius: 14))
                Button {
                    let value = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
                    guard !value.isEmpty else { return }
                    send(value); dismiss()
                } label: {
                    Image(systemName: "paperplane").font(.title3).foregroundStyle(.white).frame(width: 46, height: 46).background(model.timerTint, in: Circle())
                }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Spacer()
        }.padding(.horizontal, 20).foregroundStyle(Color.wanText).presentationDetents([.medium]).presentationDragIndicator(.visible)
    }
}

/// 友達のページ(勉強すればするほど、ワンちゃんのカレンダーがうまっていく)
struct FriendDetailSheet: View {
    @EnvironmentObject var model: StudyModel
    @Environment(\.dismiss) var dismiss
    let profile: FriendProfile
    @State private var month = Date()
    var body: some View {
        let today = profile.seconds(on: Date()) / 3600
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    DogFace(tint: profile.tint, animated: true, expression: today > 0 ? .joy : .normal).frame(width: 120, height: 120)
                    Text(profile.name).font(.title.bold())
                    HStack(spacing: 0) {
                        stat("今日", timeLabel(profile.today))
                        stat("今週", timeLabel(profile.week))
                        stat("これまで", timeLabel(profile.total))
                        stat("連続", "\(profile.streak)日")
                    }.padding(.vertical, 16).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 22))
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text(month.formatted(.dateTime.year().month().locale(Locale(identifier: "ja_JP")))).font(.headline)
                            Spacer()
                            Button { month = Calendar.current.date(byAdding: .month, value: -1, to: month)! } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
                            Button { month = Calendar.current.date(byAdding: .month, value: 1, to: month)! } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
                                .disabled(Calendar.current.isDate(month, equalTo: Date(), toGranularity: .month))
                        }
                        MonthGrid(month: month) { d in
                            let hours = profile.seconds(on: d) / 3600
                            if let color = StudyHeat.dayColor(hours: hours, on: d) { HeatDog(color: color, hours: hours, intro: false).frame(width: 36, height: 36) }
                            else {
                                Text("\(Calendar.current.component(.day, from: d))").font(.subheadline).foregroundStyle(Color.wanMuted)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        HeatLegend()
                        Text("直近2か月の記録が見られます").font(.caption).foregroundStyle(Color.wanMuted)
                    }.padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 22))
                    FriendReport(profile: profile)
                }.padding(20).foregroundStyle(Color.wanText)
            }
            .background(Color.focusBackground)
            .greenNavigationTitle(profile.name)
            .toolbar { Button("閉じる") { dismiss() } }
        }
    }
    func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(label).font(.caption).foregroundStyle(Color.wanMuted)
            Text(value).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
        }.frame(maxWidth: .infinity)
    }
}

/// 自分のカード(コード・招待・今の記録を友達に共有)
struct MyShareCard: View {
    @EnvironmentObject var model: StudyModel
    @ObservedObject private var social = SocialModel.shared
    let info: SocialInfo
    @State private var copied = false
    @State private var editingName = false
    @State private var name = ""
    var body: some View {
        let today = model.state.liveSeconds(on: Date())
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                DogFace(tint: StudyHeat.color(hours: today / 3600) ?? Color.themeOther, expression: today > 0 ? .lookUp : .normal).frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Button { name = info.name; editingName = true } label: {
                        HStack { Text(info.name).font(.title3.bold()); Image(systemName: "pencil").font(.caption) }
                    }.buttonStyle(.plain).accessibilityLabel("表示名を編集: " + info.name)
                    Text("今日 " + timeLabel(today)).font(.subheadline).foregroundStyle(Color.wanMuted)
                }
                Spacer()
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("あなたの友達コード").font(.caption).foregroundStyle(Color.wanMuted)
                    Text(info.code).font(.title2.bold().monospacedDigit())
                }
                Spacer()
                Button { UIPasteboard.general.string = info.code; copied = true } label: {
                    Label(copied ? "コピーしました" : "コピー", systemImage: "doc.on.doc").font(.subheadline.bold())
                        .foregroundStyle(Color.themeAccent).padding(.horizontal, 14).padding(.vertical, 10).liquidGlass(Capsule(), tint: Color.themeAccent)
                }
            }
            HStack(spacing: 10) {
                ShareLink(item: "WanLockで一緒に勉強しよう！ 友達コード: \(info.code)") {
                    Label("友達を招待", systemImage: "person.badge.plus").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Color.themeAccent).liquidGlass(Capsule(), tint: Color.themeAccent)
                }
                Button { social.push(model.state, force: true, manual: true) } label: {
                    Label("今の記録を共有する", systemImage: "square.and.arrow.up")
                        .font(.subheadline.bold()).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Color.themeAccent).liquidGlass(Capsule(), tint: Color.themeAccent)
                }
                .disabled(!info.enabled)
            }
            if let updated = social.profiles[info.code]?.updated {
                Text("最後に共有: " + updated.formatted(.dateTime.year().month().day().hour().minute().locale(Locale(identifier: "ja_JP"))))
                    .font(.caption).foregroundStyle(Color.wanMuted)
            }
        }
        .foregroundStyle(Color.wanText)
        .padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 26))
        .alert("表示名を編集", isPresented: $editingName) {
            TextField("表示名", text: $name)
            Button("キャンセル", role: .cancel) {}
            Button("保存") {
                model.save { $0.social?.name = SocialInfo.displayName(name, code: info.code) }
                SocialModel.shared.push(model.state, force: true, manual: true)
            }
        } message: { Text("20文字まで。空欄にすると友達コードが表示名になります。") }
    }
}

/// LINEやインスタに送る画像(犬の色 + 時間)
struct ShareCardImage: View {
    let name: String
    let seconds: Double
    let streak: Int
    var body: some View {
        let hours = seconds / 3600
        VStack(spacing: 14) {
            Text(DayScroller.short(Date())).font(.headline).foregroundStyle(.secondary)
            DogFace(tint: StudyHeat.color(hours: hours) ?? Color(UIColor.systemGray4), expression: hours >= 10 ? .cool : hours >= 6 ? .sparkle : hours >= 3 ? .joy : hours > 0 ? .lookUp : .sleepy)
                .frame(width: 180, height: 180)
            Text(timeLabel(seconds)).font(.system(size: 48, weight: .bold))
            (Text("\(name) · ") + Text(Image(systemName: "flame")) + Text(" \(streak)日連続")).font(.subheadline).foregroundStyle(.secondary)
            Capsule().fill(StudyHeat.gradient).frame(width: 220, height: 8)
            Text("WanLock").font(.caption.bold()).foregroundStyle(.secondary)
        }
        .foregroundStyle(.black)
        .padding(30).frame(width: 340, height: 440)
        .background(.white)
    }
}

/// はじめて使うとき: 友達コードを表示名にして始める
struct SocialStart: View {
    @EnvironmentObject var model: StudyModel
    @ObservedObject var social = SocialModel.shared
    @State private var working = false
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                DogFace(tint: model.timerTint, animated: true, expression: .joy).frame(width: 130, height: 130).padding(.top, 30)
                Text("友達といっしょにがんばろう").font(.title2.bold())
                Text("友達コードでつながると、おたがいの勉強時間がワンちゃんの色と時間で見られます。いいねもできます。").multilineTextAlignment(.center).foregroundStyle(Color.wanMuted)
                Text("最初の表示名は友達コードです。あとから名前の横の鉛筆ボタンで変更できます。友達には表示名・勉強した時間・科目名が見えます。").font(.caption).foregroundStyle(Color.wanMuted)
                if let problem = social.problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                Button {
                    working = true
                    Task {
                        defer { working = false }
                        guard await social.checkAccount() else { return }
                        model.save { $0.social = SocialInfo(code: SocialModel.newCode()) }
                        social.push(model.state, force: true, manual: true)
                    }
                } label: {
                    Text("はじめる").font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 56)
                        .background(model.timerTint, in: Capsule())
                }.disabled(working)
            }.padding(24).foregroundStyle(Color.wanText)
        }
    }
}

/// 友達の一覧(外す・ブロックを解除)と共有のオンオフ
struct FriendListSheet: View {
    @EnvironmentObject var model: StudyModel
    @ObservedObject var social = SocialModel.shared
    @Environment(\.dismiss) var dismiss
    @State private var rename = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("友達") {
                    if (model.state.social?.friends ?? []).isEmpty { Text("まだいません") }
                    ForEach(model.state.social?.friends ?? [], id: \.self) { code in
                        HStack { Text(social.profiles[code]?.name ?? code); Spacer(); Text(code).font(.caption.monospacedDigit()).foregroundStyle(Color.wanMuted) }
                    }.onDelete { offsets in
                        let codes = offsets.map { (model.state.social?.friends ?? [])[$0] }
                        model.save { $0.social?.friends.removeAll { codes.contains($0) } }
                    }
                }
                if !(model.state.social?.blocked ?? []).isEmpty {
                    Section("ブロック中") {
                        ForEach(model.state.social?.blocked ?? [], id: \.self) { code in
                            HStack { Text(code).font(.body.monospacedDigit()); Spacer(); Button("解除") { model.save { $0.social?.blocked.removeAll { $0 == code } } } }
                        }
                    }
                }
                Section {
                    TextField("ニックネーム", text: $rename)
                    Button("ニックネームを変える") {
                        let nick = SocialInfo.displayName(rename, code: model.state.social?.code ?? "")
                        model.save { $0.social?.name = nick }
                        social.push(model.state, force: true, manual: true)
                    }
                    Toggle("自分の記録を共有する", isOn: Binding(get: { model.state.social?.enabled ?? false }, set: { v in model.save { $0.social?.enabled = v } }))
                    Toggle("勉強するたびに自動で共有", isOn: Binding(get: { model.state.social?.autoShare ?? false }, set: { v in model.save { $0.social?.autoShare = v } }))
                } footer: { Text("自動の共有がオフのときは、友達の画面で「今の記録を共有する」を押したときだけ、友達に新しい記録が見えます。左にスワイプすると友達を外せます。") }
            }
            .foregroundStyle(Color.wanText).tint(Color.themeAccent)
            .greenNavigationTitle("友達の一覧")
            .toolbar { Button("完了") { dismiss() } }
            .onAppear { rename = model.state.social?.name ?? "" }
        }
    }
}

/// 友達のレポート(スタディプラスのように: 学習推移・時間配分・学習履歴)
struct FriendReport: View {
    let profile: FriendProfile
    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -6, to: today)!
        let recent = profile.posts.filter { $0.start >= start }
        let pieces: [BarPiece] = recent.map { BarPiece(x: calendar.startOfDay(for: $0.start), series: $0.subject, value: $0.seconds / 60) }
        let merged = Dictionary(grouping: pieces, by: { $0.id }).compactMap { _, list -> BarPiece? in
            guard let first = list.first else { return nil }
            return BarPiece(x: first.x, series: first.series, value: list.reduce(0) { $0 + $1.value })
        }
        let totals = seriesTotals(merged)
        let colors = seriesColors(totals)
        let sum = max(1, totals.reduce(0) { $0 + $1.1 })
        VStack(alignment: .leading, spacing: 22) {
            Text("学習推移").font(.headline)
            AppleBarChart(pieces: merged, unit: .day, domain: start...calendar.date(byAdding: .day, value: 1, to: today)!, colors: colors,
                          stride: (.day, 1), format: .dateTime.weekday(.narrow).locale(Locale(identifier: "ja_JP")), height: 180)
            Text("時間配分").font(.headline)
            if totals.isEmpty { Text("この1週間の記録はありません").font(.subheadline).foregroundStyle(Color.wanMuted) }
            else {
                HStack(spacing: 18) {
                    Chart(totals.indices, id: \.self) { i in
                        let item = totals[i]
                        SectorMark(angle: .value("分", item.1)).foregroundStyle(colors[item.0] ?? Color.themeOther)
                    }.frame(width: 120, height: 120)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(totals.prefix(5).enumerated()), id: \.offset) { _, item in
                            HStack(spacing: 8) {
                                Circle().fill(colors[item.0] ?? Color.themeOther).frame(width: 10, height: 10)
                                Text(item.0).lineLimit(1)
                                Spacer()
                                Text("\(Int(item.1 / sum * 100))%").foregroundStyle(Color.wanMuted)
                            }.font(.subheadline)
                        }
                    }
                }
            }
            Text("学習履歴").font(.headline)
            VStack(spacing: 0) {
                ForEach(profile.posts.sorted { $0.start > $1.start }.prefix(10)) { post in
                    HStack {
                        Image(systemName: "clock").foregroundStyle(Color.wanMuted)
                        Text(post.subject).lineLimit(1)
                        Spacer()
                        Text(DayScroller.short(post.start)).font(.caption).foregroundStyle(Color.wanMuted)
                        Text(timeLabel(post.seconds)).font(.subheadline.monospacedDigit())
                    }.padding(.vertical, 10)
                    Divider()
                }
                if profile.posts.isEmpty { Text("まだ記録がありません").foregroundStyle(Color.wanMuted).padding(.vertical, 10) }
            }
        }.padding(18).background(Color.focusCard, in: RoundedRectangle(cornerRadius: 22))
    }
}

private struct SocialPageHeightKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}
