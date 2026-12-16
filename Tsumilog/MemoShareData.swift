import Foundation

enum MemoShareAccess {
    static func recipients(selected: [String], friends: [String], blocked: [String], ownCode: String) -> [String] {
        let allowed = Set(friends.map { $0.uppercased() }).subtracting(blocked.map { $0.uppercased() }).subtracting([ownCode.uppercased()])
        return Array(Set(selected.map { $0.uppercased() }).intersection(allowed)).sorted()
    }
    static func isShareURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && ["icloud.com", "www.icloud.com"].contains(url.host?.lowercased() ?? "") && url.path.hasPrefix("/share/")
    }
}

/// 共有用のデータには、選んだメモ1件だけを入れる。
struct MemoSharePayload: Codable {
    var format = "wanlock.memo"
    var version = 1
    var page: MemoPage
    static func data(for page: MemoPage) throws -> Data {
        try JSONEncoder().encode(Self(page: page))
    }
    static func page(from data: Data) throws -> MemoPage {
        let payload = try JSONDecoder().decode(Self.self, from: data)
        guard payload.format == "wanlock.memo", payload.version == 1 else {
            throw CocoaError(.coderReadCorrupt)
        }
        return payload.page
    }
}

struct ReceivedMemo: Codable, Identifiable {
    var recordName: String
    var zoneName: String
    var ownerName: String
    var sender: String
    var page: MemoPage
    var id: String { ownerName + "/" + zoneName + "/" + recordName }
}

extension MemoPage {
    func localCopy() -> MemoPage {
        var copy = self
        copy.id = UUID()
        copy.updated = Date()
        copy.pinned = false
        copy.blocks = blocks.map { block in var next = block; next.id = UUID(); return next }
        return copy
    }
}
