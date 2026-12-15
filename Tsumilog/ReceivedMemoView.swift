import SwiftUI

struct ReceivedMemoView: View {
    let id: String
    @ObservedObject private var sharing = MemoSharing.shared
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    var note: ReceivedMemo? { sharing.received.first { $0.id == id } }
    var body: some View {
        NavigationStack {
            Group {
                if let note {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(note.page.title.isEmpty ? "無題" : note.page.title).font(.largeTitle.bold())
                            Text(note.sender + "から共有されたメモ").font(.subheadline).foregroundStyle(Color.wanMuted)
                            ForEach(Array(note.page.blocks.enumerated()), id: \.element.id) { index, block in
                                blockView(block, index: index, page: note.page)
                            }
                            Button(copied ? "自分のメモにコピーしました" : "自分のメモにコピー") {
                                MemoStore.shared.addCopy(note.page); copied = true
                            }.buttonStyle(.bordered).disabled(copied).padding(.top, 20)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
                    }.refreshable { await sharing.refresh(showErrors: true) }
                } else {
                    Text("このメモは共有が終了したか、削除されました。")
                        .foregroundStyle(Color.wanMuted).padding(24)
                }
            }
            .foregroundStyle(Color.wanText).background(Color.focusBackground)
            .greenNavigationTitle("共有メモ")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } } }
            .task { await sharing.refresh() }
        }.environment(\.locale, Locale(identifier: "ja_JP"))
    }
    @ViewBuilder private func blockView(_ block: MemoBlock, index: Int, page: MemoPage) -> some View {
        if block.kind == .divider { Divider().padding(.vertical, 8) }
        else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                switch block.kind {
                case .todo: Image(systemName: block.done ? "checkmark.square.fill" : "square").foregroundStyle(Color.themeAccent)
                case .bullet: Text("•")
                case .number: Text("\(number(index, in: page)).")
                case .quote: Text("│").foregroundStyle(Color.wanMuted)
                default: EmptyView()
                }
                Text(block.text).font(block.kind == .heading ? .title2.bold() : block.kind == .subheading ? .headline : .body)
                    .strikethrough(block.kind == .todo && block.done)
                    .foregroundStyle(block.kind == .todo && block.done ? Color.wanMuted : Color.wanText)
                    .textSelection(.enabled)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func number(_ index: Int, in page: MemoPage) -> Int {
        var count = 0
        for block in page.blocks.prefix(index + 1).reversed() {
            if block.kind != .number { break }
            count += 1
        }
        return count
    }
}
