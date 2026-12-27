import CryptoKit
import Foundation
import Security

/// The user's own Yandex Disk, where the history is kept for all their devices: only the folder of this app there.
struct YandexDisk: Sendable {
    let token: String

    enum Failure: Error {
        case unreachable
        /// The sign-in has run out (it's for a year) or was taken back.
        case signedOut
        case badCode
        /// The history's code, which the Mac shows, isn't known here yet.
        case needsKey
        case badKey
        case newer
        case full
        case busy
        case strange(Int)

        var text: String {
            switch self {
            case .unreachable: "Яндекс Диск не отвечает. Проверьте интернет"
            case .signedOut: "Вход в Яндекс закончился. Войдите ещё раз"
            case .badCode: "Код не подошёл: он действует десять минут и только один раз"
            case .needsKey: "Введите код истории, который показывает КиноЗал на Mac"
            case .badKey: "Код истории не подходит. Проверьте его и то, что Mac подключён к тому же Яндекс Диску"
            case .newer: "Историю записала более новая версия КиноЗала. Обновите приложение"
            case .full: "На Яндекс Диске закончилось место"
            case .busy: "Яндекс Диск просит подождать. Повторим позже"
            case let .strange(status): "Яндекс Диск ответил не так, как ожидалось (\(status))"
            }
        }
    }

    // MARK: Signing in

    /// The app's number at Yandex, given at the build (`YANDEX_CLIENT_ID`): each builds with their own.
    static var client: String? {
        (Bundle.main.object(forInfoDictionaryKey: "YandexClientID") as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// One attempt at signing in: the page to open on the phone, which gives a code to type here. The code is of no use
    /// without `verifier`, so the app needs no secret of its own.
    struct SignIn: Sendable {
        let page: URL
        fileprivate let client: String
        fileprivate let verifier: String

        init?() {
            guard let client = YandexDisk.client else { return nil }
            let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
            let verifier = String((0 ..< 64).map { _ in letters.randomElement()! })
            let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
                .replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
            let page = URL(string: "https://oauth.yandex.ru/authorize")?.appending(queryItems: [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: client),
                URLQueryItem(name: "redirect_uri", value: "https://oauth.yandex.ru/verification_code"),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
            ])
            guard let page else { return nil }
            self.page = page
            self.client = client
            self.verifier = verifier
        }

        func finish(_ code: String) async throws -> YandexDisk {
            struct Answer: Decodable { let access_token: String }
            var body = URLComponents()
            body.queryItems = [
                URLQueryItem(name: "grant_type", value: "authorization_code"),
                // Letters and digits only: whatever else got in with it would spoil the form.
                URLQueryItem(name: "code", value: code.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }),
                URLQueryItem(name: "client_id", value: client),
                URLQueryItem(name: "code_verifier", value: verifier),
            ]
            var request = URLRequest(url: URL(string: "https://oauth.yandex.ru/token")!)
            request.httpMethod = "POST"
            request.httpBody = Data((body.percentEncodedQuery ?? "").utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let (data, status) = try await YandexDisk.load(request)
            if status == 400 { throw Failure.badCode }
            guard status == 200, let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw Failure.strange(status) }
            return YandexDisk(token: answer.access_token)
        }
    }

    // MARK: The files

    /// The names in the app's folder, and the MD5 of what's in each.
    func files() async throws -> [String: String] {
        struct Answer: Decodable {
            struct Embedded: Decodable { let items: [Item] }
            struct Item: Decodable { let name: String; let md5: String? }
            let _embedded: Embedded?
        }
        let answer: Answer = try await ask("", [
            URLQueryItem(name: "path", value: "app:/"),
            URLQueryItem(name: "limit", value: "1000"),
            URLQueryItem(name: "fields", value: "_embedded.items.name,_embedded.items.md5"),
        ])
        return (answer._embedded?.items ?? []).reduce(into: [:]) { $0[$1.name] = $1.md5 }
    }

    func read(_ name: String) async throws -> Data {
        let link: Link = try await ask("/download", [URLQueryItem(name: "path", value: "app:/\(name)")])
        // Not with the token: the link opens by itself, and leads elsewhere.
        let (data, status) = try await Self.load(URLRequest(url: link.address()))
        guard status == 200 else { throw Self.failure(status) }
        return data
    }

    /// Gives the MD5 the Disk will show for it.
    func write(_ data: Data, to name: String) async throws -> String {
        let link: Link = try await ask("/upload", [URLQueryItem(name: "path", value: "app:/\(name)"), URLQueryItem(name: "overwrite", value: "true")])
        var request = URLRequest(url: try link.address())
        request.httpMethod = "PUT"
        request.httpBody = data
        let (_, status) = try await Self.load(request)
        guard status == 201 || status == 202 else { throw Self.failure(status) }
        return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func delete(_ name: String) async throws {
        let query = [URLQueryItem(name: "path", value: "app:/\(name)"), URLQueryItem(name: "permanently", value: "true")]
        let (_, status) = try await Self.load(request("", query, method: "DELETE"))
        guard status == 204 || status == 202 else { throw Self.failure(status) }
    }

    private struct Link: Decodable {
        let href: String

        func address() throws -> URL {
            guard let url = URL(string: href), url.scheme == "https" else { throw Failure.strange(200) }
            return url
        }
    }

    private func ask<Answer: Decodable>(_ path: String, _ query: [URLQueryItem]) async throws -> Answer {
        let (data, status) = try await Self.load(request(path, query))
        guard status == 200 else { throw Self.failure(status) }
        do { return try JSONDecoder().decode(Answer.self, from: data) } catch { throw Failure.strange(status) }
    }

    private func request(_ path: String, _ query: [URLQueryItem], method: String = "GET") -> URLRequest {
        var request = URLRequest(url: URL(string: "https://cloud-api.yandex.net/v1/disk/resources\(path)")!.appending(queryItems: query))
        request.httpMethod = method
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func failure(_ status: Int) -> Failure {
        switch status {
        case 401: .signedOut
        case 423, 429, 503: .busy
        case 413, 507: .full
        default: .strange(status)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    private static func load(_ request: URLRequest) async throws -> (Data, Int) {
        guard let (data, response) = try? await session.data(for: request) else { throw Failure.unreachable }
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// What this device keeps to reach the history on the Disk.
struct SyncAccess: Codable, Sendable {
    let token: String
    let device: String
    let code: String
    /// nil: from before the code was always the Mac's, made here.
    let isFromMac: Bool?

    // In the keychain, not a file: an Apple TV lets an app write only to its caches, and empties those when it needs the
    // room. The history itself then comes back from the Disk.
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "sync-disk", kSecAttrAccount: "access"]
    }

    static var saved: SyncAccess? {
        var found: CFTypeRef?
        let search = query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(SyncAccess.self, from: data)
    }

    func save() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        Self.forget()
        let new = Self.query.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    static func forget() { SecItemDelete(query as CFDictionary) }
}
