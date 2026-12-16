import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
    precondition(condition(), label)
    print("PASS: \(label)")
}
var selected = MemoPage()
selected.title = "友達と勉強"
selected.blocks = MemoKind.allCases.map { .init(id: UUID(), kind: $0, text: "日本語の内容・" + $0.rawValue, done: $0 == .todo) }
selected.pinned = true
let privatePage = MemoPage(id: UUID(), title: "これは共有しない秘密のメモ", blocks: [.init(text: "非公開の内容")])
let pages = [selected, privatePage]
let data = try MemoSharePayload.data(for: pages[0])
let decoded = try MemoSharePayload.page(from: data)
expect(decoded == selected, "The selected memo preserves Japanese text, rich blocks and checkmarks")
expect(!String(decoding: data, as: UTF8.self).contains(privatePage.title), "Unselected notes never enter the sharing payload")
expect(!String(decoding: data, as: UTF8.self).contains("非公開の内容"), "Private note content stays outside the sharing payload")
let copy = decoded.localCopy()
expect(copy.id != decoded.id && copy.blocks.map(\.id) != decoded.blocks.map(\.id), "Copying a received memo creates separate page and block identities")
expect(copy.title == decoded.title && copy.blocks.map(\.text) == decoded.blocks.map(\.text), "A private copy retains the shared content")
expect(!copy.pinned && selected.pinned, "Copying does not change the original note or its pin")
var future = try JSONSerialization.jsonObject(with: data) as! [String: Any]
future["version"] = 999
do { _ = try MemoSharePayload.page(from: JSONSerialization.data(withJSONObject: future)); preconditionFailure("Unexpected future format accepted") }
catch { print("PASS: Unknown sharing versions are rejected") }
do { _ = try MemoSharePayload.page(from: JSONEncoder().encode(pages)); preconditionFailure("Whole backup accepted as a shared memo") }
catch { print("PASS: Whole note backups cannot be read as a single shared memo") }
let received = ReceivedMemo(recordName: "memo-1", zoneName: "notes", ownerName: "owner-a", sender: "友達", page: selected)
let otherOwner = ReceivedMemo(recordName: "memo-1", zoneName: "notes", ownerName: "owner-b", sender: "別の友達", page: selected)
expect(received.id != otherOwner.id, "Shared-note identities include their owner")
let restored = try JSONDecoder().decode(ReceivedMemo.self, from: JSONEncoder().encode(received))
expect(restored.page == received.page && restored.id == received.id, "The received-note cache round trips without losing rich content")
expect(MemoShareAccess.recipients(selected: ["friend1", "FRIEND1", "BLOCK1", "MYCODE", "OTHER1"], friends: ["FRIEND1", "BLOCK1", "MYCODE"], blocked: ["BLOCK1"], ownCode: "MYCODE") == ["FRIEND1"], "Memo recipients exclude blocked users, self, duplicates and people outside the friend list")
expect(MemoShareAccess.isShareURL(URL(string: "https://www.icloud.com/share/example")!), "Apple share links are accepted")
expect(!MemoShareAccess.isShareURL(URL(string: "https://www.icloud.com.example.com/share/example")!) && !MemoShareAccess.isShareURL(URL(string: "http://www.icloud.com/share/example")!), "Impersonated or insecure share links are rejected")
