import Defaults
import Dependencies
import Foundation
import GRDB
import Observation
import UIKit

/// How the exchange is going, for the settings.
@Observable
@MainActor
final class SyncState {
    static let shared = SyncState()

    fileprivate(set) var isConnected = SyncAccess.saved != nil
    /// The code is the Mac's, not one made here: without it the two don't see each other's history.
    fileprivate(set) var isWithMac = SyncAccess.saved?.isFromMac == true
    /// The sign-in at Yandex has run out.
    fileprivate(set) var isSignedOut = false
    fileprivate(set) var isRunning = false
    fileprivate(set) var lastAt: Date?
    fileprivate(set) var trouble: String?
}

/// Keeps «История» and where things were left the same on the user's devices, through their own Yandex Disk. With no
/// connection the journal is as it always was; what's missed goes later. It only writes the journal: nothing it brings is
/// told to the site or MyShows, the device it was watched on has done that.
actor HistorySync {
    static let shared = HistorySync()

    @Dependency(\.defaultDatabase) private var database

    private var access = SyncAccess.saved
    private var folder: SyncFolder?
    /// This device's files under its former code, to be deleted once all is written under the new one.
    private var leftovers: [String] = []
    private var running: Task<Void, Never>?
    private var again = false
    private var isSignedOut = false

    /// Called once, at launch, after `SiteAccount.start`.
    nonisolated func start() {
        // What's changed here goes soon after; the player's place comes every ~15 s, so not at each.
        let changes = AsyncStream<Void>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            @Dependency(\.defaultDatabase) var database
            let tables = ["viewings", "past_viewings", "select_positions"].map { Table($0) as any DatabaseRegionConvertible }
            let watching = DatabaseRegionObservation(tracking: tables).start(in: database, onError: { _ in }, onChange: { _ in continuation.yield() })
            let settings = Task {
                for await _ in Defaults.updates([.historyEdits, .placesForgottenAt, .removedTitles, .untickedFilms, .releaseReminders, .watchingOverrides], initial: false) { continuation.yield() }
            }
            continuation.onTermination = { _ in
                watching.cancel()
                settings.cancel()
            }
        }
        Task.detached(priority: .utility) { [self] in
            for await _ in changes {
                try? await Task.sleep(for: .seconds(3))
                if await hasNews() { await sync() }
                try? await Task.sleep(for: .seconds(12))
            }
        }
        // What the others have.
        Task.detached(priority: .utility) { [self] in
            while !Task.isCancelled {
                await sync()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    // MARK: The exchange

    /// One at a time; asked for meanwhile, it runs once more after.
    func sync() async {
        if let running {
            again = true
            return await running.value
        }
        let task = Task {
            repeat {
                again = false
                await exchange()
            } while again
            running = nil
        }
        running = task
        await task.value
    }

    private func exchange() async {
        guard let access, !isSignedOut, Defaults[.isLoggedIn], let account = Defaults[.historyAccount], !Connectivity.shared.isOffline else { return }
        await MainActor.run { SyncState.shared.isRunning = true }
        var trouble: String?
        do {
            try await exchange(account, access)
        } catch let failure as YandexDisk.Failure {
            trouble = failure.text
            // Not if it's connected anew meanwhile.
            if case .signedOut = failure, self.access?.token == access.token { isSignedOut = true }
        } catch {
            trouble = "Не удалось обменяться историей: \(error.localizedDescription)"
        }
        let (result, isSignedOut) = (trouble, isSignedOut)
        await MainActor.run {
            SyncState.shared.isRunning = false
            SyncState.shared.isSignedOut = isSignedOut
            SyncState.shared.trouble = result
            if result == nil { SyncState.shared.lastAt = .now }
        }
    }

    /// Takes what the others have written, then writes what's new here. Everything on the Disk is read before anything is
    /// written: a device that has lost its history gets it back first.
    private func exchange(_ account: String, _ access: SyncAccess) async throws {
        guard let key = SyncKey(access.code) else { throw YandexDisk.Failure.badKey }
        let disk = YandexDisk(token: access.token)
        var folder = SyncFolder(account: key.name(of: account), device: access.device)
        if let known = self.folder, known.account == folder.account, known.device == folder.device { folder = known }

        let listed = try await disk.files()
        for name in folder.unread(listed) {
            let file = try await Self.open(name, on: disk, key)
            for start in stride(from: 0, to: file.records.count, by: SyncJournal.page) {
                guard isCurrent(access), try await take(Array(file.records[start...].prefix(SyncJournal.page)), account) else { return }
            }
            folder.didRead(name, md5: listed[name] ?? "", records: file.records)
        }

        let needsAll = folder.needsAll(listed)
        let unsent = try await database.write { db -> [String]? in
            guard try Self.look(account, db) else { return nil }
            try Self.run(SyncJournal.met, db)
            return try String.fetchAll(db, sql: needsAll ? SyncJournal.all : SyncJournal.unsent)
        }
        guard let unsent, isCurrent(access) else { return }
        self.folder = folder
        guard !unsent.isEmpty else { return }

        let device = await UIDevice.current.name
        func write(_ records: [String], to name: String) async throws -> String {
            let data = try SyncFile(device: access.device, name: device, records: records).sealed(file: name, key: key)
            return try await disk.write(data, to: name)
        }
        if needsAll {
            let (all, new) = (folder.all, folder.new)
            folder.didWrite(all, md5: try await write(unsent, to: all))
            if listed[new] != nil { folder.didWrite(new, md5: try await write([], to: new)) }
        } else {
            folder.add(unsent)
            let (new, records) = (folder.new, folder.records)
            folder.didWrite(new, md5: try await write(records, to: new))
        }
        guard isCurrent(access) else { return }
        self.folder = folder
        try await database.write { db in
            guard try SiteAccount.active(db) == account else { return }
            try Self.run(SyncJournal.sent(unsent), db)
        }
        if needsAll, !leftovers.isEmpty {
            for name in leftovers where listed[name] != nil { try? await disk.delete(name) }
            leftovers = []
        }
    }

    /// Neither disconnected nor connected to another one meanwhile.
    private func isCurrent(_ access: SyncAccess) -> Bool { self.access?.token == access.token && self.access?.code == access.code }

    private static func open(_ name: String, on disk: YandexDisk, _ key: SyncKey) async throws -> SyncFile {
        do {
            return try SyncFile(await disk.read(name), file: name, key: key)
        } catch SyncFile.Failure.newer {
            throw YandexDisk.Failure.newer
        } catch is SyncFile.Failure {
            throw YandexDisk.Failure.badKey
        }
    }

    /// Something here that the Disk hasn't.
    private func hasNews() async -> Bool {
        guard access != nil, let account = Defaults[.historyAccount] else { return false }
        return (try? await database.write { db in
            guard try Self.look(account, db) else { return false }
            return try Int.fetchOne(db, sql: SyncJournal.waiting) ?? 0 > 0
        }) ?? false
    }

    /// false: the history here is being changed for another account's.
    private func take(_ records: [String], _ account: String) async throws -> Bool {
        try await database.write { db in
            // What's changed here is noted first: it's later than what came.
            guard try Self.look(account, db) else { return false }
            let news = SyncJournal.news(records)
            for record in try String.fetchAll(db, sql: news.sql, arguments: StatementArguments(news.values)) {
                // One that can't be written here doesn't hold up the rest.
                try? db.inSavepoint {
                    try Self.take(record, db)
                    return .commit
                }
            }
            return true
        }
    }

    // MARK: Rows

    /// false: the history in the tables or the settings isn't this account's now (see `SiteAccount.apply`: they change one
    /// after the other).
    private static func look(_ account: String, _ db: Database) throws -> Bool {
        guard try SiteAccount.active(db) == account, Defaults[.historyAccount] == account else { return false }
        let settings = Dictionary(uniqueKeysWithValues: SyncJournal.Setting.allCases.compactMap { setting in setting.text.map { (setting, $0) } })
        guard Defaults[.historyAccount] == account else { return false }
        for step in SyncJournal.look(settings: settings, now: Int64(Date.now.timeIntervalSince1970 * 1000)) { try run(step, db) }
        return true
    }

    private static func take(_ record: String, _ db: Database) throws {
        struct Head: Decodable { let kind: String; let id: String }
        let data = Data(record.utf8)
        let head = try JSONDecoder().decode(Head.self, from: data)
        if let step = SyncJournal.take(record, kind: head.kind) {
            try run(step, db)
            try run(SyncJournal.taken(record, kind: head.kind, settings: nil), db)
        } else if let setting = SyncJournal.Setting(rawValue: head.kind) {
            try setting.take(head.id, data)
            try run(SyncJournal.taken(record, kind: head.kind, settings: setting.text), db)
        }
    }

    private static func run(_ step: SyncJournal.Step, _ db: Database) throws {
        try db.execute(sql: step.sql, arguments: StatementArguments(step.values))
    }

    // MARK: Connecting

    /// `code`: the history's, as the Mac shows it. nil: signed in to Yandex again, it's known already.
    func connect(_ disk: YandexDisk, code: String?) async throws {
        let saved = SyncAccess.saved
        guard let code = code ?? saved?.code else { throw YandexDisk.Failure.needsKey }
        guard let key = SyncKey(code) else { throw YandexDisk.Failure.badKey }
        let isNew = key.code != saved?.code
        if isNew { try await check(key, on: disk) }

        let device = saved?.device ?? UUID().uuidString.lowercased().replacing("-", with: "")
        let new = SyncAccess(token: disk.token, device: device, code: key.code, isFromMac: isNew ? true : saved?.isFromMac)
        try await database.write { db in for step in SyncJournal.forget { try Self.run(step, db) } }
        guard new.save() else { throw CocoaError(.fileWriteUnknown) }
        // Under another code everything here is written anew; what was written under the former one is of no use then.
        if isNew, let former = saved.flatMap({ SyncKey($0.code) }), let account = Defaults[.historyAccount] {
            let folder = SyncFolder(account: former.name(of: account), device: device)
            leftovers = [folder.all, folder.new]
        }
        access = new
        folder = nil
        isSignedOut = false
        await MainActor.run {
            SyncState.shared.isConnected = true
            SyncState.shared.isWithMac = new.isFromMac == true
            SyncState.shared.isSignedOut = false
            SyncState.shared.trouble = nil
        }
        // The first exchange may take a while: the settings don't wait for it.
        Task { await sync() }
    }

    /// Whether anything on the Disk opens with the code: the Mac writes there as soon as it's connected.
    private func check(_ key: SyncKey, on disk: YandexDisk) async throws {
        let history = try await disk.files().keys.filter(SyncFolder.isHistory).sorted()
        // Those under this code first: the others may be under another one.
        let account = Defaults[.historyAccount].map { key.name(of: $0) } ?? ""
        let files = history.filter { $0.hasPrefix(account) } + history.filter { !$0.hasPrefix(account) }
        for file in files {
            do {
                _ = try await Self.open(file, on: disk, key)
                return
            } catch YandexDisk.Failure.badKey {}
        }
        throw YandexDisk.Failure.badKey
    }

    /// The history stays here, and on the Disk for the others.
    func disconnect() async {
        access = nil
        folder = nil
        leftovers = []
        isSignedOut = false
        SyncAccess.forget()
        await MainActor.run {
            SyncState.shared.isConnected = false
            SyncState.shared.isWithMac = false
            SyncState.shared.isSignedOut = false
            SyncState.shared.lastAt = nil
            SyncState.shared.trouble = nil
        }
    }
}

/// The parts of the history that are kept in the settings.
private extension SyncJournal.Setting {
    struct Moment: Codable { let at: Double }

    private struct Record<Value: Decodable>: Decodable { let data: Value? }

    /// An awaited title. When its page was last looked at stays with each device.
    private struct Awaited: Codable {
        let path: String
        let name: String
        let poster: String
        let released: String
    }

    private struct Moved: Codable {
        let segment: WatchingSegment
        let at: Double
    }

    /// All of them as they are now. nil, if they can't be written out: none is then taken for deleted.
    var text: String? {
        switch self {
        case .edit: Self.text(Defaults[.historyEdits])
        case .forgotten: Self.text(Defaults[.placesForgottenAt].mapValues(Moment.init))
        case .removed: Self.text(Defaults[.removedTitles].mapValues(Moment.init))
        case .unticked: Self.text(Defaults[.untickedFilms].mapValues(Moment.init))
        case .reminder:
            Self.text(Dictionary(Defaults[.releaseReminders].compactMap { reminder in
                reminder.id.id.map { ($0, Awaited(path: reminder.id, name: reminder.movie.name ?? "", poster: reminder.movie.poster ?? "", released: reminder.releaseDate ?? "")) }
            }) { first, _ in first })
        case .moved: Self.text(Defaults[.watchingOverrides].mapValues { Moved(segment: $0.segment, at: $0.date.timeIntervalSince1970) })
        }
    }

    private static func text(_ values: some Encodable) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(values)).map { String(decoding: $0, as: UTF8.self) }
    }

    func take(_ id: String, _ record: Data) throws {
        if self == .edit {
            Defaults[.historyEdits][id] = try JSONDecoder().decode(Record<HistoryEdit>.self, from: record).data
            return
        }
        if self == .reminder {
            let awaited = try JSONDecoder().decode(Record<Awaited>.self, from: record).data
            let known = Defaults[.releaseReminders].first { $0.id.id == id }
            Defaults[.releaseReminders].removeAll { $0.id.id == id }
            if let awaited {
                Defaults[.releaseReminders].append(ReleaseReminder(
                    movie: MovieSimple(movieId: awaited.path, name: awaited.name, poster: awaited.poster),
                    releaseDate: awaited.released.isEmpty ? nil : awaited.released,
                    availableSince: known?.availableSince,
                    checkedAt: known?.checkedAt ?? .now
                ))
            }
            return
        }
        if self == .moved {
            let moved = try JSONDecoder().decode(Record<Moved>.self, from: record).data
            Defaults[.watchingOverrides][id] = moved.map { WatchingOverride(segment: $0.segment, date: Date(timeIntervalSince1970: $0.at)) }
            return
        }
        guard let at = try JSONDecoder().decode(Record<Moment>.self, from: record).data?.at else { return }
        switch self {
        case .edit, .reminder, .moved: break
        case .forgotten: Defaults[.placesForgottenAt][id] = max(at, Defaults[.placesForgottenAt][id] ?? 0)
        case .removed:
            // On the site's list here: it's back on the lists since, or will leave them with it.
            guard !Defaults[.siteList].contains(where: { $0.watchLaterId.id == id }) else { return }
            Defaults[.removedTitles][id] = max(at, Defaults[.removedTitles][id] ?? 0)
        case .unticked: Defaults[.untickedFilms][id] = max(at, Defaults[.untickedFilms][id] ?? 0)
        }
    }
}
