import Foundation
import Security

/// The server the history goes through (`sync-server` in the repository): the user's own, its address entered by hand.
struct SyncServer: Codable, Sendable {
    let address: URL
    let deviceId: String
    let token: String

    struct Device: Decodable, Identifiable, Sendable {
        let id: String
        let name: String
        /// Milliseconds since 1970; to the hour.
        let seenAt: Double
        let isThis: Bool

        var seen: Date { Date(timeIntervalSince1970: seenAt / 1000) }
    }

    /// Entered on another device, it connects that one: once, within ten minutes.
    struct Code: Decodable, Equatable, Sendable {
        let code: String
        let expiresAt: Double

        var ends: Date { Date(timeIntervalSince1970: expiresAt / 1000) }
        /// «ABCD-EFGH».
        var shown: String { "\(code.prefix(4))-\(code.dropFirst(4))" }
    }

    enum Failure: Error {
        case unreachable
        /// No such name: a slip in the address.
        case unknownAddress
        /// It doesn't know this device, or no longer does.
        case unauthorized
        case badCode
        /// It answered, but not as it should: another site at that address, say, or its day's limit is used up.
        case strange(Int)

        var text: String {
            switch self {
            case .unreachable: "Сервер не отвечает. Возможно, его не пускает сеть, к которой подключена приставка"
            case .unknownAddress: "Такого адреса нет. Сверьте его с тем, что показывает Mac"
            case .unauthorized: "Сервер не знает это устройство. Подключите его заново по коду"
            case .badCode: "Код не подошёл: он действует десять минут и только один раз"
            case let .strange(status): "Сервер ответил не так, как ожидалось (\(status))"
            }
        }
    }

    // MARK: Requests

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    static func pair(_ address: URL, code: String, name: String) async throws -> SyncServer {
        struct Answer: Decodable { let deviceId: String; let token: String }
        let body = try JSONEncoder().encode(["code": code, "name": name])
        let answer = try decoded(Answer.self, await send("POST", address, "v1/pair", token: nil, body: body))
        return SyncServer(address: address, deviceId: answer.deviceId, token: answer.token)
    }

    /// The request and the answer as they are: the database makes the one and reads the other (see `SyncJournal`).
    func sync(_ request: String) async throws -> String {
        String(decoding: try await send("POST", "v1/sync", body: Data(request.utf8)), as: UTF8.self)
    }

    func newCode() async throws -> Code { try Self.decoded(Code.self, await send("POST", "v1/codes")) }

    func devices() async throws -> [Device] {
        struct Answer: Decodable { let devices: [Device] }
        return try Self.decoded(Answer.self, await send("GET", "v1/devices")).devices
    }

    func disconnect(_ id: String) async throws { _ = try await send("DELETE", "v1/devices/\(id)") }

    private func send(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
        try await Self.send(method, address, path, token: token, body: body)
    }

    private static func decoded<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw Failure.strange(200) }
    }

    private static func send(_ method: String, _ address: URL, _ path: String, token: String?, body: Data?) async throws -> Data {
        var request = URLRequest(url: address.appending(path: path))
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw (error as? URLError)?.code == .cannotFindHost ? Failure.unknownAddress : Failure.unreachable
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401: throw Failure.unauthorized
        case 403 where path == "v1/pair": throw Failure.badCode
        case let status: throw Failure.strange(status)
        }
    }

    // MARK: In the keychain

    // Not a file: an Apple TV lets an app write only to its caches, and empties those when it needs the room. The history
    // itself then comes back from the server.
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "sync-server", kSecAttrAccount: "server"]
    }

    static var saved: SyncServer? {
        var found: CFTypeRef?
        let search = query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(SyncServer.self, from: data)
    }

    func save() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        Self.forget()
        let new = Self.query.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    static func forget() { SecItemDelete(query as CFDictionary) }
}
