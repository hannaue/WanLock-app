import SwiftUI
import CloudKit
import UIKit

struct PreparedMemoShare: Identifiable {
    let id = UUID()
    let pageID: UUID
    let title: String
    let share: CKShare
    let container: CKContainer
}

enum MemoSharingPresentation: Identifiable {
    case send(PreparedMemoShare)
    case received(String)
    var id: String {
        switch self {
        case .send(let prepared): return "send-" + prepared.id.uuidString
        case .received(let id): return "read-" + id
        }
    }
}

/// メモは非公開の共有領域に置き、iPhoneの共有画面で招待した相手にだけ見せる。
@MainActor final class MemoSharing: ObservableObject {
    static let shared = MemoSharing()
    static let zoneName = "WanLockMemoShares"
    @Published private(set) var received: [ReceivedMemo] = []
    @Published private(set) var preparing = false
    @Published private(set) var refreshing = false
    @Published var presentation: MemoSharingPresentation?
    @Published var problem: String?
    private let container = CKContainer(identifier: SocialModel.containerID)
    private var account: String?
    private var cacheLoaded = false
    private var recoveredOwnedShares = false
    private var accepting: Set<String> = []
    private var owned: Set<UUID> = []
    private var pendingDeletes: Set<UUID> = []
    private init() {
        account = UserDefaults.standard.string(forKey: "memo-sharing-last-account")
        owned = Set((UserDefaults.standard.stringArray(forKey: stateKey("owned")) ?? []).compactMap(UUID.init(uuidString:)))
        pendingDeletes = Set((UserDefaults.standard.stringArray(forKey: stateKey("deletes")) ?? []).compactMap(UUID.init(uuidString:)))
    }
    private var cacheURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("received-memos.json")
    }
    private var zoneID: CKRecordZone.ID { .init(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName) }
    private func rootID(_ id: UUID) -> CKRecord.ID { .init(recordName: "memo-" + id.uuidString, zoneID: zoneID) }
    private func stateKey(_ name: String) -> String { "memo-sharing-" + (account ?? "") + "-" + name }
    private func saveOwned() {
        UserDefaults.standard.set(owned.map(\.uuidString), forKey: stateKey("owned"))
        UserDefaults.standard.set(pendingDeletes.map(\.uuidString), forKey: stateKey("deletes"))
    }
    private func checkAccount() async throws {
        guard try await container.accountStatus() == .available else {
            received = []
            throw MemoSharingError.account
        }
        let current = try await container.userRecordID().recordName
        if account != current {
            account = current
            cacheLoaded = false
            recoveredOwnedShares = false
            owned = Set((UserDefaults.standard.stringArray(forKey: stateKey("owned")) ?? []).compactMap(UUID.init(uuidString:)))
            pendingDeletes = Set((UserDefaults.standard.stringArray(forKey: stateKey("deletes")) ?? []).compactMap(UUID.init(uuidString:)))
            received = []
        }
        UserDefaults.standard.set(current, forKey: "memo-sharing-last-account")
        if !cacheLoaded {
            cacheLoaded = true
            if UserDefaults.standard.string(forKey: "memo-sharing-cache-account") == current,
               let data = try? Data(contentsOf: cacheURL), let saved = try? JSONDecoder().decode([ReceivedMemo].self, from: data) { received = saved }
        }
    }
    private func saveReceived() {
        guard let account, let data = try? JSONEncoder().encode(received) else { return }
        do {
            try data.write(to: cacheURL, options: [.atomic, .completeFileProtection])
            UserDefaults.standard.set(account, forKey: "memo-sharing-cache-account")
        } catch { problem = "共有メモを保存できませんでした。空き容量を確認してください。" }
    }
    func requestShare(_ page: MemoPage) async {
        guard !preparing else { return }
        preparing = true
        defer { preparing = false }
        do {
            try await checkAccount()
            let database = container.privateCloudDatabase
            _ = try await database.save(CKRecordZone(zoneID: zoneID))
            let record: CKRecord
            do { record = try await database.record(for: rootID(page.id)) }
            catch let error as CKError where error.code == .unknownItem { record = CKRecord(recordType: "Backup", recordID: rootID(page.id)) }
            let share: CKShare
            if let existing = record.share {
                guard let saved = try await database.record(for: existing.recordID) as? CKShare else { throw MemoSharingError.invalid }
                share = saved
            } else {
                share = CKShare(rootRecord: record)
                share.publicPermission = .none
            }
            let title = page.title.isEmpty ? "無題" : page.title
            share[CKShare.SystemFieldKey.title] = title as CKRecordValue
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("memo-share-" + UUID().uuidString + ".json")
            defer { try? FileManager.default.removeItem(at: file) }
            try MemoSharePayload.data(for: page).write(to: file, options: [.atomic, .completeFileProtection])
            record["memos"] = CKAsset(fileURL: file)
            record["savedAt"] = Date() as CKRecordValue
            let result = try await database.modifyRecords(saving: [record, share], deleting: [], savePolicy: .changedKeys, atomically: true)
            for saved in result.saveResults.values { _ = try saved.get() }
            guard let savedShare = try result.saveResults[share.recordID]?.get() as? CKShare else { throw MemoSharingError.invalid }
            owned.insert(page.id); pendingDeletes.remove(page.id); saveOwned()
            guard MemoStore.shared.page(page.id) != nil else { deleteSharedCopy(page.id); return }
            presentation = .send(.init(pageID: page.id, title: title, share: savedShare, container: container))
        } catch { problem = message(for: error, action: "共有の準備") }
    }
    func didStopSharing(_ id: UUID) { owned.remove(id); saveOwned(); presentation = nil }
    /// 自分のメモを削除したら、共有用のコピーも取り消す。通信できない場合は次回再試行する。
    func deleteSharedCopy(_ id: UUID) {
        guard owned.contains(id) else { return }
        pendingDeletes.insert(id); saveOwned()
        Task { await retryDeletions() }
    }
    private func retryDeletions() async {
        guard !pendingDeletes.isEmpty else { return }
        do { try await checkAccount() } catch { return }
        for id in pendingDeletes {
            do {
                let database = container.privateCloudDatabase
                let record = try await database.record(for: rootID(id))
                if let shareID = record.share?.recordID { _ = try await database.deleteRecord(withID: shareID) }
                _ = try await database.deleteRecord(withID: record.recordID)
                pendingDeletes.remove(id); owned.remove(id); saveOwned()
            } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
                pendingDeletes.remove(id); owned.remove(id); saveOwned()
            } catch { problem = "共有先のメモをまだ削除できていません。通信できるときにメモ画面を開くと再試行します。" }
        }
    }
    func accept(_ metadata: CKShare.Metadata) async {
        guard metadata.containerIdentifier == SocialModel.containerID,
              let root = metadata.hierarchicalRootRecordID,
              root.zoneID.zoneName == Self.zoneName, root.recordName.hasPrefix("memo-") else { return }
        let key = root.zoneID.ownerName + "/" + root.recordName
        guard accepting.insert(key).inserted else { return }
        defer { accepting.remove(key) }
        do {
            try await checkAccount()
            _ = try await container.accept(metadata)
            let record = try await container.sharedCloudDatabase.record(for: root)
            let sender = Self.senderName(metadata.ownerIdentity)
            let note = try Self.note(from: record, sender: sender)
            received.removeAll { $0.id == note.id }; received.insert(note, at: 0); saveReceived()
            presentation = .received(note.id)
        } catch { problem = message(for: error, action: "メモの受け取り") }
        QuickActions.shared.pending = "memos"
    }
    func refresh(showErrors: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            try await checkAccount()
            await recoverOwnedShares()
            await retryDeletions()
            let database = container.sharedCloudDatabase
            let zones = try await database.allRecordZones().filter { $0.zoneID.zoneName == Self.zoneName }
            var next: [ReceivedMemo] = []
            for zone in zones {
                do {
                    let records = try await Self.records(in: zone.zoneID, database: database)
                    let shares = Dictionary(uniqueKeysWithValues: records.compactMap { $0 as? CKShare }.map { ($0.recordID, $0) })
                    for record in records where record.recordType == "Backup" && record.recordID.recordName.hasPrefix("memo-") {
                        let sender = record.share.flatMap { shares[$0.recordID] }.map { Self.senderName($0.owner.userIdentity) }
                            ?? received.first { $0.recordName == record.recordID.recordName && $0.ownerName == zone.zoneID.ownerName }?.sender ?? "友達"
                        if let note = try? Self.note(from: record, sender: sender) { next.append(note) }
                    }
                } catch let error as CKError where [CKError.Code.unknownItem, .zoneNotFound, .permissionFailure, .userDeletedZone].contains(error.code) {
                    continue
                } catch {
                    next += received.filter { $0.zoneName == zone.zoneID.zoneName && $0.ownerName == zone.zoneID.ownerName }
                    if showErrors { problem = "共有メモを更新できませんでした。下に引いてもう一度更新できます。" }
                }
            }
            received = next.sorted { $0.page.updated > $1.page.updated }; saveReceived()
        } catch { if showErrors { problem = message(for: error, action: "共有メモの更新") } }
    }
    /// 再インストール後も、元のメモを削除すると共有を取り消せるようにする。
    private func recoverOwnedShares() async {
        guard !recoveredOwnedShares else { return }
        do {
            let records = try await Self.records(in: zoneID, database: container.privateCloudDatabase)
            for record in records where record.recordType == "Backup" && record.share != nil && record.recordID.recordName.hasPrefix("memo-") {
                if let id = UUID(uuidString: String(record.recordID.recordName.dropFirst(5))) { owned.insert(id) }
            }
            recoveredOwnedShares = true
            saveOwned()
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .unknownItem {
            recoveredOwnedShares = true
        } catch { }
    }
    private static func senderName(_ identity: CKUserIdentity) -> String {
        guard let name = identity.nameComponents else { return "友達" }
        let text = PersonNameComponentsFormatter.localizedString(from: name, style: .default)
        return text.isEmpty ? "友達" : text
    }
    private static func note(from record: CKRecord, sender: String) throws -> ReceivedMemo {
        guard let asset = record["memos"] as? CKAsset, let file = asset.fileURL else { throw MemoSharingError.invalid }
        let page = try MemoSharePayload.page(from: Data(contentsOf: file))
        return .init(recordName: record.recordID.recordName, zoneName: record.recordID.zoneID.zoneName,
                     ownerName: record.recordID.zoneID.ownerName, sender: sender, page: page)
    }
    private static func records(in zone: CKRecordZone.ID, database: CKDatabase) async throws -> [CKRecord] {
        try await withCheckedThrowingContinuation { continuation in
            let accumulator = MemoZoneAccumulator()
            let operation = CKFetchRecordZoneChangesOperation(recordZoneIDs: [zone], configurationsByRecordZoneID: nil)
            operation.fetchAllChanges = true
            operation.recordWasChangedBlock = { id, result in
                switch result { case .success(let record): accumulator.set(record, id: id); case .failure(let error): accumulator.fail(error) }
            }
            operation.recordWithIDWasDeletedBlock = { id, _ in accumulator.remove(id) }
            operation.recordZoneFetchResultBlock = { _, result in if case .failure(let error) = result { accumulator.fail(error) } }
            operation.fetchRecordZoneChangesResultBlock = { result in
                if case .failure(let error) = result { accumulator.fail(error) }
                continuation.resume(with: accumulator.result())
            }
            database.add(operation)
        }
    }
    private func message(for error: Error, action: String) -> String {
        if let sharingError = error as? MemoSharingError, case .account = sharingError { return "メモを共有するには、iPhoneの設定でiCloudにサインインしてください。" }
        if let error = error as? CKError, error.code == .notAuthenticated { return "iPhoneの設定でiCloudへのサインインを確認してください。" }
        return action + "ができませんでした。通信状況を確認して、もう一度お試しください。"
    }
}

private enum MemoSharingError: Error { case account, invalid }

private final class MemoZoneAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var records: [CKRecord.ID: CKRecord] = [:]
    private var error: Error?
    func set(_ record: CKRecord, id: CKRecord.ID) { lock.lock(); defer { lock.unlock() }; records[id] = record }
    func remove(_ id: CKRecord.ID) { lock.lock(); defer { lock.unlock() }; records[id] = nil }
    func fail(_ value: Error) { lock.lock(); defer { lock.unlock() }; error = value }
    func result() -> Result<[CKRecord], Error> { lock.lock(); defer { lock.unlock() }; return error.map { .failure($0) } ?? .success(Array(records.values)) }
}

struct MemoCloudShareController: UIViewControllerRepresentable {
    let prepared: PreparedMemoShare
    func makeCoordinator() -> Coordinator { Coordinator(prepared: prepared) }
    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: prepared.share, container: prepared.container)
        controller.delegate = context.coordinator
        controller.availablePermissions = [.allowPrivate, .allowReadOnly]
        return controller
    }
    func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {}
    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let prepared: PreparedMemoShare
        init(prepared: PreparedMemoShare) { self.prepared = prepared }
        func itemTitle(for csc: UICloudSharingController) -> String? { prepared.title }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            Task { @MainActor in MemoSharing.shared.problem = "共有先を保存できませんでした。通信状況を確認してください。" }
        }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            Task { @MainActor in MemoSharing.shared.didStopSharing(prepared.pageID) }
        }
    }
}
