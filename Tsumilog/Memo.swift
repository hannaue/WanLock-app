import SwiftUI

// Notion風のメモ: 1つのメモ(ページ)の中に、見出し・箇条書き・チェックなどの行(ブロック)を並べる

enum MemoKind: String, Codable, CaseIterable {
    case text, heading, subheading, bullet, number, todo, quote, divider
    var label: String {
        switch self {
        case .text: return "テキスト"
        case .heading: return "見出し"
        case .subheading: return "小見出し"
        case .bullet: return "箇条書き"
        case .number: return "番号"
        case .todo: return "チェック"
        case .quote: return "引用"
        case .divider: return "区切り線"
        }
    }
    var symbol: String {
        switch self {
        case .text: return "textformat"
        case .heading: return "textformat.size.larger"
        case .subheading: return "textformat.size"
        case .bullet: return "list.bullet"
        case .number: return "list.number"
        case .todo: return "checklist"
        case .quote: return "text.quote"
        case .divider: return "minus"
        }
    }
    /// 行の最初にこう打つと、その種類の行になる(Notionと同じ書き方)
    static let shortcuts: [(String, MemoKind)] = [
        ("## ", .subheading), ("# ", .heading), ("- ", .bullet), ("* ", .bullet), ("・ ", .bullet),
        ("1. ", .number), ("[] ", .todo), ("[ ] ", .todo), ("> ", .quote)
    ]
}

struct MemoBlock: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: MemoKind = .text
    var text = ""
    var done = false
}

struct MemoPage: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var blocks: [MemoBlock] = [MemoBlock()]
    var updated = Date()
    var pinned = false
    var preview: String { blocks.first { !$0.text.isEmpty }?.text ?? "" }
    var isEmpty: Bool { title.isEmpty && blocks.allSatisfy { $0.text.isEmpty && $0.kind != .divider } }
}

/// 自分のメモを保存する。共有するメモは、選んだ1件だけを別に用意する。
@MainActor final class MemoStore: ObservableObject {
    static let shared = MemoStore()
    @Published private(set) var pages: [MemoPage] = []
    static let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("memos.json")
    private var url: URL { Self.url }
    init() {
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([MemoPage].self, from: data) { pages = saved }
    }
    private func save() {
        if let data = try? JSONEncoder().encode(pages) { try? data.write(to: url, options: .atomic) }
        CloudBackup.shared.save()
    }
    /// iCloud の控えから戻すとき: ここにないメモだけ足す(同じメモは、新しいほうを使う)
    func merge(_ saved: [MemoPage]) {
        for page in saved {
            if let i = pages.firstIndex(where: { $0.id == page.id }) {
                if page.updated > pages[i].updated { pages[i] = page }
            } else { pages.append(page) }
        }
        save()
    }
    /// 固定したメモが上、そのあとは新しく書いた順
    var sorted: [MemoPage] {
        pages.sorted { a, b in a.pinned != b.pinned ? a.pinned : a.updated > b.updated }
    }
    func page(_ id: UUID) -> MemoPage? { pages.first { $0.id == id } }
    func addCopy(_ page: MemoPage) { pages.insert(page.localCopy(), at: 0); save() }
    func newPage() -> UUID {
        let page = MemoPage()
        pages.insert(page, at: 0); save()
        return page.id
    }
    func edit(_ id: UUID, _ change: (inout MemoPage) -> Void) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        var page = pages[i]
        change(&page)
        guard page != pages[i] else { return }
        page.updated = Date()
        pages[i] = page; save()
    }
    func togglePin(_ id: UUID) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[i].pinned.toggle(); save()
    }
    func delete(_ id: UUID) { pages.removeAll { $0.id == id }; save(); MemoSharing.shared.deleteSharedCopy(id) }
}

/// メモのタブ: メモの一覧
struct MemoListView: View {
    @ObservedObject private var store = MemoStore.shared
    @ObservedObject private var sharing = MemoSharing.shared
    @State private var path: [UUID] = []
    @State private var search = ""
    @State private var importingShare = false
    @Environment(\.scenePhase) private var scene
    var shown: [MemoPage] {
        let word = search.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty else { return store.sorted }
        return store.sorted.filter { page in page.title.localizedCaseInsensitiveContains(word) || page.blocks.contains { $0.text.localizedCaseInsensitiveContains(word) } }
    }
    var shownShared: [ReceivedMemo] {
        let word = search.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty else { return sharing.received }
        return sharing.received.filter { $0.page.title.localizedCaseInsensitiveContains(word) || $0.page.blocks.contains { $0.text.localizedCaseInsensitiveContains(word) } }
    }
    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                PageHeader("メモ") {
                    Button { sharing.problem = nil; importingShare = true } label: {
                        Image(systemName: "link").font(.title3).foregroundStyle(Color.wanText).frame(width: 44, height: 50)
                    }.accessibilityLabel("招待リンクから共有メモを受け取る")
                    Button { Task { await sharing.refresh(showErrors: true) } } label: {
                        Image(systemName: "arrow.clockwise").font(.title3).foregroundStyle(Color.wanText).frame(width: 44, height: 50)
                    }.accessibilityLabel("共有メモを更新").disabled(sharing.refreshing)
                    Button { path.append(store.newPage()) } label: {
                        Image(systemName: "square.and.pencil").font(.title3.bold()).foregroundStyle(Color.wanText).frame(width: 50, height: 50).liquidGlass(Circle())
                    }.accessibilityLabel("新しいメモ")
            }
                if store.pages.isEmpty && sharing.received.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "note.text").font(.system(size: 44)).foregroundStyle(Color.wanMuted)
                        Text("まだメモがありません").font(.headline).foregroundStyle(Color.wanText)
                        Button { path.append(store.newPage()) } label: {
                            Text("新しいメモを書く").font(.headline).padding(.horizontal, 22).padding(.vertical, 12)
                        }.buttonStyle(.borderedProminent).tint(Color.themeAccent)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 80)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.wanMuted)
                        TextField("メモをさがす", text: $search).foregroundStyle(Color.wanText)
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.wanMuted) }.accessibilityLabel("さがす言葉を消す")
                        }
                    }
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(Color.focusCard, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 20).padding(.bottom, 6)
                    List {
                        if !shown.isEmpty {
                            Section("自分のメモ") {
                        ForEach(shown) { page in
                            NavigationLink(value: page.id) { row(page) }
                                .listRowBackground(Color.focusCard)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { store.delete(page.id) } label: { Label("消す", systemImage: "trash") }
                                }
                                .swipeActions(edge: .leading) {
                                    Button { store.togglePin(page.id) } label: {
                                        Label(page.pinned ? "固定をやめる" : "上に固定", systemImage: page.pinned ? "pin.slash" : "pin")
                                    }.tint(Color.themeAccent)
                                }
                                .contextMenu {
                                    Button { Task { await sharing.requestShare(page) } } label: { Label("友達に共有", systemImage: "square.and.arrow.up") }
                                        .disabled(sharing.preparing || page.isEmpty)
                                    Button { store.togglePin(page.id) } label: { Label(page.pinned ? "固定をやめる" : "上に固定", systemImage: page.pinned ? "pin.slash" : "pin") }
                                    Button(role: .destructive) { store.delete(page.id) } label: { Label("消す", systemImage: "trash") }
                                }
                        }
                            }
                        }
                        if !shownShared.isEmpty {
                            Section("友達からのメモ") {
                                ForEach(shownShared) { note in
                                    Button { sharing.presentation = .received(note.id) } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            row(note.page)
                                            Text(note.sender + "から共有").font(.caption).foregroundStyle(Color.wanMuted)
                                        }
                                    }.buttonStyle(.plain).listRowBackground(Color.focusCard)
                                }
                            }
                        }
                        if shown.isEmpty && shownShared.isEmpty { Text("見つかりませんでした").foregroundStyle(Color.wanMuted) }
                    }
                    .refreshable { await sharing.refresh(showErrors: true) }
                    .scrollContentBackground(.hidden)
                    .scrollDismissesKeyboard(.immediately)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background { ZStack(alignment: .top) { Color.focusBackground; HeaderGradient() }.ignoresSafeArea() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in MemoEditor(id: id) }
            .task { await sharing.refresh() }
            .onChange(of: scene) { _, phase in if phase == .active { Task { await sharing.refresh() } } }
            .sheet(item: $sharing.presentation) { presentation in
                switch presentation {
                case .choose(let page): MemoFriendShareView(page: page)
                case .send(let prepared): MemoCloudShareController(prepared: prepared)
                case .received(let id): ReceivedMemoView(id: id)
                }
            }
            .sheet(isPresented: $importingShare) { MemoShareLinkView() }
            .alert("メモの共有", isPresented: Binding(get: { sharing.problem != nil && sharing.presentation == nil && !importingShare }, set: { if !$0 && sharing.presentation == nil && !importingShare { sharing.problem = nil } })) {
                Button("閉じる", role: .cancel) { sharing.problem = nil }
            } message: { Text(sharing.problem ?? "") }

        }
    }
    func row(_ page: MemoPage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if page.pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(Color.themeAccent) }
                Text(page.title.isEmpty ? "無題" : page.title).font(.headline)
                    .foregroundStyle(page.title.isEmpty ? Color.wanMuted : Color.wanText).lineLimit(1)
            }
            if !page.preview.isEmpty {
                Text(page.preview).font(.subheadline).foregroundStyle(Color.wanMuted).lineLimit(2)
            }
            Text(page.updated.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier: "ja_JP")))).font(.caption).foregroundStyle(Color.wanMuted)
        }.padding(.vertical, 4)
    }
}

/// 1つのメモを書く画面
struct MemoEditor: View {
    @ObservedObject private var store = MemoStore.shared
    @ObservedObject private var sharing = MemoSharing.shared
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @FocusState private var focus: UUID?
    @FocusState private var titleFocused: Bool
    @State private var confirmDelete = false
    var body: some View {
        Group {
            if let page = store.page(id) { editor(page) } else { Text("このメモは消されました").foregroundStyle(Color.wanMuted).padding(.top, 40) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.focusBackground.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    focus = nil; titleFocused = false
                    if let page = store.page(id) { Task { await sharing.requestShare(page) } }
                } label: {
                    if sharing.preparing { ProgressView() }
                    else { Image(systemName: "square.and.arrow.up") }
                }.accessibilityLabel("友達に共有")
                    .accessibilityHint("このメモの現在の内容を共有します。更新した内容も、ここから共有できます。")
                    .disabled(sharing.preparing || store.page(id)?.isEmpty != false)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { store.togglePin(id) } label: {
                        let pinned = store.page(id)?.pinned == true
                        Label(pinned ? "固定をやめる" : "上に固定", systemImage: pinned ? "pin.slash" : "pin")
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("このメモを消す", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("メモのメニュー")
            }
            ToolbarItem(placement: .keyboard) { keyboardBar }
        }
        .confirmationDialog("このメモを消しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("消す", role: .destructive) { store.delete(id); dismiss() }
        }
        .onAppear {
            // 新しいメモは、すぐ題名から書ける
            if store.page(id)?.isEmpty == true { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { titleFocused = true } }
        }
        // 何も書かずに戻ったメモは残さない
        .onDisappear { if store.page(id)?.isEmpty == true { store.delete(id) } }
    }

    func editor(_ page: MemoPage) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                TextField("無題", text: titleBinding, axis: .vertical)
                    .font(.largeTitle.bold()).foregroundStyle(Color.wanText)
                    .focused($titleFocused)
                    .padding(.bottom, 8)
                ForEach(Array(page.blocks.enumerated()), id: \.element.id) { k, block in
                    blockRow(page, k, block)
                }
                // 下の空いたところを押すと、最後に続けて書ける
                Color.clear.frame(height: 260).contentShape(Rectangle()).onTapGesture { tapEnd() }
            }
            .padding(.horizontal, 22).padding(.top, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder func blockRow(_ page: MemoPage, _ k: Int, _ block: MemoBlock) -> some View {
        if block.kind == .divider {
            Rectangle().fill(Color.wanMuted.opacity(0.4)).frame(height: 1).padding(.vertical, 12)
                .contentShape(Rectangle().inset(by: -10))
                .contextMenu { Button(role: .destructive) { remove(block.id) } label: { Label("区切り線を消す", systemImage: "trash") } }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                marker(page, k, block)
                TextField(placeholder(page, block), text: textBinding(block.id), axis: .vertical)
                    .font(font(block.kind))
                    .strikethrough(block.kind == .todo && block.done)
                    .foregroundStyle(block.kind == .todo && block.done ? Color.wanMuted : Color.wanText)
                    .focused($focus, equals: block.id)
            }
            .padding(.leading, block.kind == .quote ? 14 : 0)
            .overlay(alignment: .leading) {
                if block.kind == .quote { RoundedRectangle(cornerRadius: 2).fill(Color.wanText).frame(width: 3) }
            }
            .padding(.top, block.kind == .heading ? 14 : block.kind == .subheading ? 8 : 0)
        }
    }

    @ViewBuilder func marker(_ page: MemoPage, _ k: Int, _ block: MemoBlock) -> some View {
        switch block.kind {
        case .bullet:
            Text("•").font(.body.bold()).foregroundStyle(Color.wanText)
        case .number:
            Text("\(number(page, k)).").font(.body.monospacedDigit()).foregroundStyle(Color.wanText)
        case .todo:
            Button { toggle(block.id) } label: {
                Image(systemName: block.done ? "checkmark.square.fill" : "square").font(.title3)
                    .foregroundStyle(block.done ? Color.themeAccent : Color.wanText)
            }.buttonStyle(.plain).accessibilityLabel(block.done ? "チェックを外す" : "チェックする")
        default:
            EmptyView()
        }
    }

    /// キーボードの上: 行の種類を変えるボタン
    var keyboardBar: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(MemoKind.allCases, id: \.self) { kind in
                        Button { setKind(kind) } label: {
                            VStack(spacing: 1) {
                                Image(systemName: kind.symbol).font(.system(size: 15))
                                Text(kind.label).font(.system(size: 9)).lineLimit(1)
                            }.frame(minWidth: 46, minHeight: 36)
                        }.foregroundStyle(currentKind == kind ? Color.themeAccent : Color.wanText)
                    }
                    Button { removeFocused() } label: {
                        VStack(spacing: 1) {
                            Image(systemName: "trash").font(.system(size: 15))
                            Text("行を消す").font(.system(size: 9)).lineLimit(1)
                        }.frame(minWidth: 46, minHeight: 36)
                    }.foregroundStyle(Color.wanText)
                }
            }
            Button("完了") { focus = nil; titleFocused = false }.bold()
        }
    }

    var currentKind: MemoKind? {
        guard let focus, let page = store.page(id) else { return nil }
        return page.blocks.first { $0.id == focus }?.kind
    }
    func font(_ kind: MemoKind) -> Font {
        switch kind {
        case .heading: return .title2.bold()
        case .subheading: return .title3.bold()
        default: return .body
        }
    }
    func placeholder(_ page: MemoPage, _ block: MemoBlock) -> String {
        guard block.text.isEmpty else { return "" }
        switch block.kind {
        case .heading: return "見出し"
        case .subheading: return "小見出し"
        case .bullet, .number: return "書く"
        case .todo: return "やること"
        case .quote: return "引用"
        default:
            // 1行目か、書いている行にだけ、書き方の案内を出す
            if focus == block.id || (page.blocks.count == 1) { return "ここに書く(下のボタンで見出しやチェックにできます)" }
            return ""
        }
    }
    func number(_ page: MemoPage, _ k: Int) -> Int {
        var n = 1, j = k - 1
        while j >= 0 && page.blocks[j].kind == .number { n += 1; j -= 1 }
        return n
    }

    var titleBinding: Binding<String> {
        Binding(get: { store.page(id)?.title ?? "" }, set: { new in
            // 題名で改行したら、本文の1行目へ
            if new.contains("\n") {
                store.edit(id) { $0.title = new.replacingOccurrences(of: "\n", with: "") }
                if let first = store.page(id)?.blocks.first(where: { $0.kind != .divider }) { focus = first.id } else { tapEnd() }
            } else {
                store.edit(id) { $0.title = new }
            }
        })
    }
    func textBinding(_ bid: UUID) -> Binding<String> {
        Binding(get: { store.page(id)?.blocks.first { $0.id == bid }?.text ?? "" }, set: { new in typed(bid, new) })
    }

    func typed(_ bid: UUID, _ new: String) {
        var nextFocus: UUID?
        store.edit(id) { p in
            guard let k = p.blocks.firstIndex(where: { $0.id == bid }) else { return }
            var text = new
            if p.blocks[k].kind == .text {
                // 行の最初に「- 」「[] 」「# 」などを打つと、その種類の行になる
                for (prefix, kind) in MemoKind.shortcuts where text.hasPrefix(prefix) {
                    p.blocks[k].kind = kind
                    text.removeFirst(prefix.count)
                    break
                }
                // 「---」で区切り線
                if text == "---" {
                    p.blocks[k].kind = .divider
                    p.blocks[k].text = ""
                    let next = MemoBlock()
                    p.blocks.insert(next, at: k + 1)
                    nextFocus = next.id
                    return
                }
            }
            // 改行したら、そこで行を分けて次の行へ
            if let r = text.firstIndex(of: "\n") {
                let head = String(text[..<r])
                let tail = String(text[text.index(after: r)...]).replacingOccurrences(of: "\n", with: " ")
                let kind = p.blocks[k].kind
                // 空の箇条書きやチェックで改行したら、ふつうの行にもどす
                if head.isEmpty && tail.isEmpty && [.bullet, .number, .todo, .quote].contains(kind) {
                    p.blocks[k].kind = .text
                    p.blocks[k].text = ""
                    return
                }
                p.blocks[k].text = head
                let keep: MemoKind = [.bullet, .number, .todo].contains(kind) ? kind : .text
                let next = MemoBlock(kind: keep, text: tail)
                p.blocks.insert(next, at: k + 1)
                nextFocus = next.id
                return
            }
            p.blocks[k].text = text
        }
        if let nextFocus { DispatchQueue.main.async { focus = nextFocus } }
    }

    func setKind(_ kind: MemoKind) {
        guard let bid = focus else { return }
        var nextFocus: UUID?
        store.edit(id) { p in
            guard let k = p.blocks.firstIndex(where: { $0.id == bid }) else { return }
            if kind == .divider {
                let next = MemoBlock()
                p.blocks.insert(contentsOf: [MemoBlock(kind: .divider), next], at: k + 1)
                nextFocus = next.id
            } else {
                // 同じボタンをもう一度押すと、ふつうの行にもどる
                p.blocks[k].kind = p.blocks[k].kind == kind ? .text : kind
            }
        }
        if let nextFocus { DispatchQueue.main.async { focus = nextFocus } }
    }
    func toggle(_ bid: UUID) {
        store.edit(id) { p in
            if let k = p.blocks.firstIndex(where: { $0.id == bid }) { p.blocks[k].done.toggle() }
        }
    }
    func remove(_ bid: UUID) {
        store.edit(id) { p in
            p.blocks.removeAll { $0.id == bid }
            if p.blocks.isEmpty { p.blocks = [MemoBlock()] }
        }
    }
    func removeFocused() {
        guard let bid = focus, let page = store.page(id), let k = page.blocks.firstIndex(where: { $0.id == bid }) else { return }
        remove(bid)
        // 消した行の1つ上の行へ
        let rest = store.page(id)?.blocks ?? []
        let above = rest.prefix(k).last { $0.kind != .divider } ?? rest.first { $0.kind != .divider }
        focus = above?.id
    }
    func tapEnd() {
        var target: UUID?
        store.edit(id) { p in
            if let last = p.blocks.last, last.kind == .text, last.text.isEmpty { target = last.id; return }
            let next = MemoBlock()
            p.blocks.append(next)
            target = next.id
        }
        if target == nil { target = store.page(id)?.blocks.last?.id }
        DispatchQueue.main.async { focus = target }
    }
}
