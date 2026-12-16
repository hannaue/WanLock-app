import SwiftUI
import CloudKit

struct MemoFriendShareView: View {
    let page: MemoPage
    @EnvironmentObject private var model: StudyModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sharing = MemoSharing.shared
    @ObservedObject private var social = SocialModel.shared
    @State private var selected: Set<String> = []
    @State private var prepared: PreparedMemoShare?
    @State private var addedCodes: [String] = []
    @State private var manage = false
    var codes: [String] {
        let info = model.state.social
        return MemoShareAccess.recipients(selected: info?.friends ?? [], friends: info?.friends ?? [], blocked: info?.blocked ?? [], ownCode: info?.code ?? "")
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(page.title.isEmpty ? "無題" : page.title).font(.headline)
                    Text("選んだ友達に、このメモの現在の内容を共有します。").font(.subheadline).foregroundStyle(.secondary)
                }
                Section("共有する友達") {
                    if codes.isEmpty { Text("友達画面でコードを追加すると、ここから選べます。").foregroundStyle(.secondary) }
                    ForEach(codes, id: \.self) { code in
                        Button {
                            if selected.contains(code) { selected.remove(code) } else { selected.insert(code) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(social.profiles[code]?.name ?? code).foregroundStyle(Color.wanText)
                                    Text(code).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selected.contains(code) ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.themeAccent)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(sharing.preparing)
                    }
                    Button {
                        let recipients = selected.sorted()
                        Task {
                            if let result = await sharing.prepareShare(page, friendCodes: recipients, social: model.state.social) {
                                prepared = result; addedCodes = recipients
                            }
                        }
                    } label: {
                        HStack {
                            Text("選んだ友達を追加")
                            Spacer()
                            if sharing.preparing { ProgressView() }
                        }
                    }.disabled(selected.isEmpty || sharing.preparing)
                }
                if let prepared, !addedCodes.isEmpty, let url = prepared.share.url {
                    Section("招待リンクを送る") {
                        Text(addedCodes.map { social.profiles[$0]?.name ?? $0 }.joined(separator: "、") + "を追加しました。")
                        Text("招待リンクを相手に送り、開いてもらうと共有メモを受け取れます。選んだ相手だけが読めます。").font(.subheadline).foregroundStyle(.secondary)
                        ShareLink(item: url) { Label("招待リンクを送る", systemImage: "square.and.arrow.up") }
                    }
                }
                Section {
                    Button("ほかの共有先・共有の管理") {
                        Task {
                            if let result = await sharing.prepareShare(page, friendCodes: [], social: model.state.social) {
                                prepared = result; manage = true
                            }
                        }
                    }.disabled(sharing.preparing)
                } footer: {
                    Text("共有する内容を更新するときは、このメモからもう一度共有してください。相手は読むことと自分用にコピーすることができます。")
                }
            }
            .navigationTitle("メモを共有").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() }.disabled(sharing.preparing) } }
            .task { await social.refresh(codes) }
            .interactiveDismissDisabled(sharing.preparing)
            .sheet(isPresented: $manage) { if let prepared { MemoCloudShareController(prepared: prepared) } }
            .alert("メモの共有", isPresented: Binding(get: { sharing.problem != nil }, set: { if !$0 { sharing.problem = nil } })) {
                Button("閉じる", role: .cancel) { sharing.problem = nil }
            } message: { Text(sharing.problem ?? "") }
        }
    }
}

struct MemoShareLinkView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sharing = MemoSharing.shared
    @State private var text = ""
    @State private var accepting = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("リンクを貼り付ける", text: $text).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Button {
                        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { sharing.problem = "招待リンクを確認してください。"; return }
                        accepting = true
                        Task {
                            await sharing.accept(url: url, present: false)
                            accepting = false
                            if sharing.problem == nil { dismiss() }
                        }
                    } label: {
                        HStack { Text("共有メモを受け取る"); Spacer(); if accepting { ProgressView() } }
                    }.disabled(text.isEmpty || accepting)
                } header: { Text("友達から届いた招待リンク") }
                footer: { Text("共有する側で、あなたを共有先に追加してもらってください。") }
            }
            .navigationTitle("共有メモを受け取る").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() }.disabled(accepting) } }
            .alert("メモの共有", isPresented: Binding(get: { sharing.problem != nil }, set: { if !$0 { sharing.problem = nil } })) {
                Button("閉じる", role: .cancel) { sharing.problem = nil }
            } message: { Text(sharing.problem ?? "") }
        }
    }
}
