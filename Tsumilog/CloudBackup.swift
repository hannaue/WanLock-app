import CloudKit
import Foundation

/// 記録・設定・メモを、自分の iCloud(自分だけが見られる場所)にとっておく。
/// アプリを消して入れ直しても、iCloud にサインインしていれば、開いたときに元に戻る。
@MainActor final class CloudBackup {
    static let shared = CloudBackup()
    private var container: CKContainer { CKContainer(identifier: SocialModel.containerID) }
    private var database: CKDatabase { container.privateCloudDatabase }
    private let recordID = CKRecord.ID(recordName: "backup")
    /// このアプリを入れてから、iCloud の控えを一度確かめたか(確かめる前に送ると、前の控えを空で上書きしてしまう)
    private var checked: Bool {
        get { UserDefaults.standard.bool(forKey: "cloudBackupChecked") }
        set { UserDefaults.standard.set(newValue, forKey: "cloudBackupChecked") }
    }
    private var lastSave = Date.distantPast
    private var waiting = false
    private var saving = false
    private var restoring = false
    /// 前に送ったときのファイルの時刻(変わっていなければ送らない)
    private var sentStamp = ""
    private var stamp: String {
        [Self.stateURL, MemoStore.url].map { url in
            ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date).map { "\($0.timeIntervalSince1970)" } ?? "-"
        }.joined(separator: "|")
    }

    static var stateURL: URL { StudyDisk.directory.appendingPathComponent("state.json") }

    /// 開いたとき: iCloud の控えがあれば、記録とメモを戻す
    /// 入れ直したばかり(記録がなく、はじめての画面も終わっていない)なら、控えをそのまま使う。
    /// もう使っていたら、控えにしかない記録とメモだけを足す。
    func restoreIfNeeded(into model: StudyModel) async {
        guard !checked, !restoring else { return }
        restoring = true
        defer { restoring = false }
        guard (try? await container.accountStatus()) == .available else { return }
        let record: CKRecord
        do { record = try await database.record(for: recordID) }
        catch let error as CKError where error.code == .unknownItem { checked = true; save(force: true); return }
        catch { return }   // つながらないときは、次に開いたときにもう一度
        if let data = Self.data(record["state"]), var saved = try? JSONDecoder().decode(StudyState.self, from: data) {
            // 動いていたタイマーや、一時的な解除は戻さない
            saved.session = nil
            saved.pendingUnblock = nil
            saved.tempUnblocks = nil
            let fresh = model.state.records.isEmpty && model.state.onboarded != true
            model.save { state in
                if fresh {
                    // スクリーンタイムの許可は入れ直すたびに必要なので、はじめての画面はもう一度出す
                    let onboarded = state.onboarded
                    state = saved
                    state.onboarded = onboarded
                } else {
                    let have = Set(state.records.map(\.id))
                    state.records += saved.records.filter { !have.contains($0.id) }
                    state.records.sort { $0.start < $1.start }
                }
            }
        }
        if let data = Self.data(record["memos"]), let pages = try? JSONDecoder().decode([MemoPage].self, from: data) {
            MemoStore.shared.merge(pages)
        }
        checked = true
        model.refresh()
        save(force: true)
    }

    /// 変わったら iCloud に送る(何度も送らないよう、30秒に1回まで)
    func save(force: Bool = false) {
        guard checked, force || stamp != sentStamp else { return }
        let wait = 30 - Date().timeIntervalSince(lastSave)
        if !force && wait > 0 {
            guard !waiting else { return }
            waiting = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                self.waiting = false
                self.save(force: true)
            }
            return
        }
        guard !saving else { return }
        saving = true
        lastSave = Date()
        let current = stamp
        Task { @MainActor in
            defer { self.saving = false }
            // 送っているあいだにファイルが書きかわらないよう、写しを送る
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("backup", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let record = CKRecord(recordType: "Backup", recordID: self.recordID)
            for (key, source) in [("state", Self.stateURL), ("memos", MemoStore.url)] {
                let copy = folder.appendingPathComponent(key + ".json")
                try? FileManager.default.removeItem(at: copy)
                if (try? FileManager.default.copyItem(at: source, to: copy)) != nil { record[key] = CKAsset(fileURL: copy) }
            }
            record["savedAt"] = Date() as NSDate
            if (try? await self.database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)) != nil { self.sentStamp = current }
        }
    }

    private static func data(_ value: CKRecordValue?) -> Data? {
        guard let asset = value as? CKAsset, let url = asset.fileURL else { return nil }
        return try? Data(contentsOf: url)
    }
}
