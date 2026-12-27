import CryptoKit
import Foundation

/// What locks the history on the user's Yandex Disk: sixteen characters made on the first device and typed on the others.
/// They never go to the Disk.
struct SyncKey: Equatable, Sendable {
    /// No I, L, O or U: they're read as something else.
    private static let letters = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

    let code: String

    static func new() -> SyncKey { SyncKey(code: String((0 ..< 16).map { _ in letters.randomElement()! })) }

    private init(code: String) { self.code = code }

    /// As it's typed: in any case, with or without dashes.
    init?(_ text: String) {
        let code = text.uppercased().replacing("O", with: "0").replacing("I", with: "1").replacing("L", with: "1")
            .filter { $0 != "-" && !$0.isWhitespace }
        guard code.count == 16, code.allSatisfy(Self.letters.contains) else { return nil }
        self.init(code: code)
    }

    /// «ABCD-EFGH-JKMN-PQRS».
    var shown: String {
        stride(from: 0, to: 16, by: 4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }

    fileprivate var files: SymmetricKey { key("kinozal-files") }

    /// Stands for the account in the names of the files: its number stays off the Disk.
    func name(of account: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(account.utf8), using: key("kinozal-names")).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private func key(_ purpose: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(code.utf8)), salt: Data(), info: Data(purpose.utf8), outputByteCount: 32)
    }
}

/// One file of the history on the Disk: whose it is and its records, each a line of JSON (see `SyncJournal`).
struct SyncFile: Sendable {
    enum Failure: Error {
        /// Locked with another key, or damaged.
        case locked
        /// Written by a later version of the app.
        case newer
    }

    private struct Header: Codable {
        let version: Int
        let device: String
        let name: String
    }

    private static let version = 1

    let device: String
    let name: String
    let records: [String]

    init(device: String, name: String, records: [String]) {
        self.device = device
        self.name = name
        self.records = records
    }

    /// `file`: its name on the Disk; under another one it doesn't open.
    init(_ data: Data, file: String, key: SyncKey) throws {
        guard let box = try? AES.GCM.SealedBox(combined: data),
              let packed = try? AES.GCM.open(box, using: key.files, authenticating: Data(file.utf8)),
              let text = try? (packed as NSData).decompressed(using: .zlib) as Data
        else { throw Failure.locked }
        let lines = text.split(separator: UInt8(ascii: "\n"))
        guard let first = lines.first, let header = try? JSONDecoder().decode(Header.self, from: first) else { throw Failure.locked }
        guard header.version <= Self.version else { throw Failure.newer }
        self.init(device: header.device, name: header.name, records: lines.dropFirst().map { String(decoding: $0, as: UTF8.self) })
    }

    func sealed(file: String, key: SyncKey) throws -> Data {
        let header = try JSONEncoder().encode(Header(version: Self.version, device: device, name: name))
        let text = ([String(decoding: header, as: UTF8.self)] + records).joined(separator: "\n")
        let packed = try (Data(text.utf8) as NSData).compressed(using: .zlib) as Data
        guard let sealed = try AES.GCM.seal(packed, using: key.files, authenticating: Data(file.utf8)).combined else { throw Failure.locked }
        return sealed
    }
}

/// One account's files on the Disk, as this device knows them. Each device writes only its own two: `all`, everything it
/// has, and `new`, what has changed on it since, so two at once don't get in each other's way.
struct SyncFolder: Sendable {
    /// With more than this in `new`, `all` is written again.
    static let limit = 300

    let account: String
    let device: String

    var all: String { "\(account)-\(device)-all" }
    var new: String { "\(account)-\(device)-new" }

    /// What of each file has been read: its MD5, as the Disk gives it.
    private var read: [String: String] = [:]
    /// What's in `new`, by its kind and id.
    private var changes: [String: (stamp: Int64, record: String)] = [:]

    init(account: String, device: String) {
        self.account = account
        self.device = device
    }

    /// Whether a file on the Disk is one of the history's, any account's.
    static func isHistory(_ name: String) -> Bool { name.hasSuffix("-all") || name.hasSuffix("-new") }

    /// Those with something not seen yet. The device's own too: they bring back what it has lost.
    func unread(_ listed: [String: String]) -> [String] {
        listed.filter { $0.key.hasPrefix(account + "-") && Self.isHistory($0.key) && read[$0.key] != $0.value }.keys.sorted()
    }

    mutating func didRead(_ name: String, md5: String, records: [String]) {
        // Joined, not put in place of what's here: the list may give the file as it was before it was last written.
        if name == new { add(records) }
        read[name] = md5
    }

    mutating func didWrite(_ name: String, md5: String) {
        if name == all { changes = [:] }
        read[name] = md5
    }

    mutating func add(_ records: [String]) {
        struct Head: Decodable { let kind: String; let id: String; let stamp: Int64 }
        for record in records {
            guard let head = try? JSONDecoder().decode(Head.self, from: Data(record.utf8)) else { continue }
            let key = "\(head.kind)|\(head.id)"
            if head.stamp >= changes[key]?.stamp ?? 0 { changes[key] = (head.stamp, record) }
        }
    }

    /// Whether `all` has to be written: there's none, or `new` has grown.
    func needsAll(_ listed: [String: String]) -> Bool { listed[all] == nil || changes.count > Self.limit }

    /// The records for `new`, the oldest first.
    var records: [String] { changes.sorted { ($0.value.stamp, $0.key) < ($1.value.stamp, $1.key) }.map(\.value.record) }
}
