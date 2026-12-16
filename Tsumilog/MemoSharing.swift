import SwiftUI
import CloudKit
import UIKit

struct PreparedMemoShare: Identifiable {
    let id = UUID()
    let pageID: UUID
    let title: String
    let accountIdentifier: String
    let share: CKShare
    let container: CKContainer
}

enum MemoSharingPresentation: Identifiable {
    case choose(MemoPage)
    case send(PreparedMemoShare)
    case received(String)
    var id: String {
        switch self {
        case .choose(let page): return "choose-" + page.id.uuidString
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
    private var accountRevision = 0
    private var accountObserver: NSObjectProtocol?
    private var cacheLoaded = false
    private var recoveredOwnedShares = false
    private var accepting: Set<String> = []
    private var owned: Set<UUID> = []
    private var pendingDeletes: Set<UUID> = []
    private init() {
        account = UserDefaults.standard.string(forKey: "memo-sharing-last-account")
        owned = Set((UserDefaults.standard.stringArray(forKey: stateKey("owned")) ?? []).compactMap(UUID.init(uuidString:)))
        pendingDeletes = Set((UserDefaults.standard.stringArray(forKey: stateKey("deletes")) ?? []).compactMap(UUID.init(uuidString:)))
        accountObserver = NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.accountChanged() }
        }
    }
    private func accountChanged() {
        accountRevision += 1
        account = nil; cacheLoaded = false; recoveredOwnedShares = false
        received = []; owned = []; pendingDeletes = []; presentation = nil; problem = nil
    }
    private func verifyAccount(_ revision: Int) throws {
        guard revision == accountRevision else { throw MemoSharingError.accountChanged }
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
        let started = accountRevision
        guard try await container.accountStatus() == .available else {
            if started == accountRevision { received = [] }
            throw MemoSharingError.account
        }
        let current = try await container.userRecordID().recordName
        guard started == accountRevision || account == current else { throw MemoSharingError.accountChanged }
        if account != current {
            accountRevision += 1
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
        problem = nil
        presentation = .choose(page)
    }
    func prepareShare(_ page: MemoPage, friendCodes: [String], social: SocialInfo?) async -> PreparedMemoShare? {
        guard !preparing else { return nil }
        preparing = true
        problem = nil
        defer { preparing = false }
        do {
            try await checkAccount()
            let generation = accountRevision
            let database = container.privateCloudDatabase
            _ = try await database.save(CKRecordZone(zoneID: zoneID))
            try verifyAccount(generation)
            let record: CKRecord
            do { record = try await database.record(for: rootID(page.id)) }
            catch let error as CKError where error.code == .unknownItem { record = CKRecord(recordType: "Backup", recordID: rootID(page.id)) }
            try verifyAccount(generation)
            let share: CKShare
            if let existing = record.share {
                guard let saved = try await database.record(for: existing.recordID) as? CKShare else { throw MemoSharingError.invalid }
                share = saved
            } else {
                share = CKShare(rootRecord: record)
                share.publicPermission = .none
            }
            try verifyAccount(generation)
            let allowed = MemoShareAccess.recipients(selected: friendCodes, friends: social?.friends ?? [], blocked: social?.blocked ?? [], ownCode: social?.code ?? "")
            guard Set(allowed) == Set(friendCodes.map { $0.uppercased() }) else { throw MemoSharingError.friendUnavailable }
            for code in allowed {
                let profile: CKRecord
                do { profile = try await container.publicCloudDatabase.record(for: SocialModel.recordID(code)) }
                catch let error as CKError where error.code == .unknownItem { throw MemoSharingError.friendUnavailable }
                try verifyAccount(generation)
                guard let ownerID = profile.creatorUserRecordID, ownerID.recordName != account else { throw MemoSharingError.friendUnavailable }
                if !share.participants.contains(where: { $0.userIdentity.userRecordID == ownerID }) {
                    let participant = try await container.shareParticipant(forUserRecordID: ownerID)
                    try verifyAccount(generation)
                    participant.permission = .readOnly
                    share.addParticipant(participant)
                }
            }
            let title = page.title.isEmpty ? "無題" : page.title
            share[CKShare.SystemFieldKey.title] = title as CKRecordValue
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("memo-share-" + UUID().uuidString + ".json")
            defer { try? FileManager.default.removeItem(at: file) }
            try MemoSharePayload.data(for: page).write(to: file, options: [.atomic, .completeFileProtection])
            record["memos"] = CKAsset(fileURL: file)
            record["savedAt"] = Date() as CKRecordValue
            let result = try await database.modifyRecords(saving: [record, share], deleting: [], savePolicy: .changedKeys, atomically: true)
            try verifyAccount(generation)
            for saved in result.saveResults.values { _ = try saved.get() }
            guard var savedShare = try result.saveResults[share.recordID]?.get() as? CKShare else { throw MemoSharingError.invalid }
            if savedShare.url == nil {
                guard let fetched = try await database.record(for: savedShare.recordID) as? CKShare else { throw MemoSharingError.invalid }
                try verifyAccount(generation)
                savedShare = fetched
            }
            guard savedShare.url != nil else { throw MemoSharingError.invalid }
            owned.insert(page.id); pendingDeletes.remove(page.id); saveOwned()
            guard MemoStore.shared.page(page.id) != nil else { deleteSharedCopy(page.id); return nil }
            guard let account else { throw MemoSharingError.accountChanged }
            return .init(pageID: page.id, title: title, accountIdentifier: account, share: savedShare, container: container)
        } catch { problem = message(for: error, action: "共有の準備") }
        return nil
    }
    func didStopSharing(_ id: UUID, accountIdentifier: String) {
        guard account == accountIdentifier else { return }
        owned.remove(id); saveOwned(); presentation = nil
    }
    func reportShareError(_ error: Error, accountIdentifier: String) {
        guard account == accountIdentifier else { return }
        problem = message(for: error, action: "共有先の保存")
    }
    /// 自分のメモを削除したら、共有用のコピーも取り消す。通信できない場合は次回再試行する。
    func deleteSharedCopy(_ id: UUID) {
        guard owned.contains(id) else { return }
        pendingDeletes.insert(id); saveOwned()
        Task { await retryDeletions() }
    }
    private func retryDeletions() async {
        guard !pendingDeletes.isEmpty else { return }
        do { try await checkAccount() } catch { return }
        let generation = accountRevision
        for id in pendingDeletes {
            do {
                let database = container.privateCloudDatabase
                let record = try await database.record(for: rootID(id))
                guard generation == accountRevision else { return }
                if let shareID = record.share?.recordID { _ = try await database.deleteRecord(withID: shareID) }
                guard generation == accountRevision else { return }
                _ = try await database.deleteRecord(withID: record.recordID)
                guard generation == accountRevision else { return }
                pendingDeletes.remove(id); owned.remove(id); saveOwned()
            } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
                guard generation == accountRevision else { return }
                pendingDeletes.remove(id); owned.remove(id); saveOwned()
            } catch {
                guard generation == accountRevision else { return }
                problem = "共有先のメモをまだ削除できていません。通信できるときにメモ画面を開くと再試行します。"
            }
        }
    }
    func accept(url: URL, present: Bool = true) async {
        problem = nil
        guard MemoShareAccess.isShareURL(url) else { problem = "WanLockのメモ招待リンクを入力してください。"; return }
        do {
            try await checkAccount()
            let generation = accountRevision
            let metadata = try await container.shareMetadata(for: url)
            try verifyAccount(generation)
            await accept(metadata, present: present)
        } catch { problem = message(for: error, action: "招待リンクの読み込み") }
    }
    func accept(_ metadata: CKShare.Metadata, present: Bool = true) async {
        problem = nil
        guard metadata.containerIdentifier == SocialModel.containerID,
              let root = metadata.hierarchicalRootRecordID,
              root.zoneID.zoneName == Self.zoneName, root.recordName.hasPrefix("memo-") else { problem = "このリンクはWanLockの共有メモではありません。"; return }
        let key = root.zoneID.ownerName + "/" + root.recordName
        guard accepting.insert(key).inserted else { return }
        defer { accepting.remove(key) }
        do {
            try await checkAccount()
            let generation = accountRevision
            _ = try await container.accept(metadata)
            try verifyAccount(generation)
            let record = try await sharedRoot(root, generation: generation)
            try verifyAccount(generation)
            let sender = Self.senderName(metadata.ownerIdentity)
            let note = try Self.note(from: record, sender: sender)
            received.removeAll { $0.id == note.id }; received.insert(note, at: 0); saveReceived()
            if present { presentation = .received(note.id) }
        } catch { problem = message(for: error, action: "メモの受け取り") }
        QuickActions.shared.pending = "memos"
    }
    private func sharedRoot(_ id: CKRecord.ID, generation: Int) async throws -> CKRecord {
        for attempt in 0..<3 {
            do { return try await container.sharedCloudDatabase.record(for: id) }
            catch let error as CKError where error.code == .unknownItem && attempt < 2 {
                try await Task.sleep(for: .milliseconds(300 * (attempt + 1)))
                try verifyAccount(generation)
            }
        }
        throw MemoSharingError.invalid
    }
    func refresh(showErrors: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            try await checkAccount()
            let generation = accountRevision
            await recoverOwnedShares()
            try verifyAccount(generation)
            await retryDeletions()
            try verifyAccount(generation)
            let database = container.sharedCloudDatabase
            let zones = try await database.allRecordZones().filter { $0.zoneID.zoneName == Self.zoneName }
            try verifyAccount(generation)
            var next: [ReceivedMemo] = []
            for zone in zones {
                do {
                    let records = try await Self.records(in: zone.zoneID, database: database)
                    try verifyAccount(generation)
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
            try verifyAccount(generation)
            received = next.sorted { $0.page.updated > $1.page.updated }; saveReceived()
        } catch { if showErrors { problem = message(for: error, action: "共有メモの更新") } }
    }
    /// 再インストール後も、元のメモを削除すると共有を取り消せるようにする。
    private func recoverOwnedShares() async {
        guard !recoveredOwnedShares else { return }
        let generation = accountRevision
        do {
            let records = try await Self.records(in: zoneID, database: container.privateCloudDatabase)
            try verifyAccount(generation)
            for record in records where record.recordType == "Backup" && record.share != nil && record.recordID.recordName.hasPrefix("memo-") {
                if let id = UUID(uuidString: String(record.recordID.recordName.dropFirst(5))) { owned.insert(id) }
            }
            if generation == accountRevision { recoveredOwnedShares = true }
            saveOwned()
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .unknownItem {
            if generation == accountRevision { recoveredOwnedShares = true }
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
        if let sharingError = error as? MemoSharingError, case .friendUnavailable = sharingError { return "選んだ友達のiCloud共有先を確認できませんでした。友達にもWanLockを開いてもらい、記録の共有を済ませてから試してください。" }
        if let sharingError = error as? MemoSharingError, case .accountChanged = sharingError { return "iCloudのアカウントが変わりました。もう一度操作してください。" }
        if let sharingError = error as? MemoSharingError, case .account = sharingError { return "メモを共有するには、iPhoneの設定でiCloudにサインインしてください。" }
        if let error = error as? CKError {
            if error.code == .partialFailure,
               let failures = error.partialErrorsByItemID,
               let underlying = failures.values.first(where: { ($0 as? CKError)?.code != .batchRequestFailed }) { return message(for: underlying, action: action) }
            switch error.code {
            case .notAuthenticated: return "iPhoneの設定でiCloudへのサインインを確認してください。"
            case .permissionFailure: return "このメモを読む権限がありません。共有する側で友達を追加してから、招待リンクをもう一度開いてください。"
            case .unknownItem, .zoneNotFound: return "共有メモが見つかりません。共有する側でメモを共有し直して、新しい招待リンクを送ってください。"
            case .serverRecordChanged: return "共有内容が更新されました。もう一度「友達を追加」を押してください。"
            case .quotaExceeded: return "iCloudの空き容量が足りません。空き容量を増やしてから、もう一度お試しください。"
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited: return "iCloudに接続できませんでした。通信できる場所で、少し待ってからもう一度お試しください。"
            default: break
            }
        }
        return action + "ができませんでした。通信状況を確認して、もう一度お試しください。"
    }
}

private enum MemoSharingError: Error { case account, invalid, accountChanged, friendUnavailable }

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
            Task { @MainActor in MemoSharing.shared.reportShareError(error, accountIdentifier: prepared.accountIdentifier) }
        }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            Task { @MainActor in MemoSharing.shared.didStopSharing(prepared.pageID, accountIdentifier: prepared.accountIdentifier) }
        }
    }
}
