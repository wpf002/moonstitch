import Foundation
import Security

// MARK: - DTOs (mirror packages/types)

struct StoryRequest: Encodable {
    let ageYears: Int
    let pronoun: String
    let theme: String
    let mood: String
    let lengthMinutes: Int
    let interests: [String]
    let sidekickKind: String?
}

struct StoryPageDTO: Codable, Hashable {
    let index: Int
    let text: String
    let imageStatus: String
    let imageUrl: String?

    var isWaitingForImage: Bool { imageStatus == "PENDING" }
}

struct StoryDTO: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let theme: String
    let mood: String
    let lengthMinutes: Int
    let createdAt: String
    let pages: [StoryPageDTO]
}

struct StorySummaryDTO: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let theme: String
    let createdAt: String
    let coverUrl: String?
}

enum ReportReason: String, CaseIterable, Identifiable {
    case scary, unsafe
    case notSleepy = "not_sleepy"
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .scary: "Too Scary"
        case .unsafe: "Not Safe for Kids"
        case .notSleepy: "Not a Bedtime Story"
        case .other: "Something Else"
        }
    }
}

struct MeDTO: Decodable {
    let plan: String
    let storiesToday: Int
    let dailyLimit: Int
    let maxKids: Int
    let libraryLimit: Int?
    let allPagesIllustrated: Bool

    var remaining: Int { max(0, dailyLimit - storiesToday) }
}

private struct ErrorDTO: Decodable {
    let error: String
    let message: String
}

enum APIError: LocalizedError {
    case server(code: String, message: String, status: Int)
    case badResponse
    case misconfigured

    var errorDescription: String? {
        switch self {
        case .server(_, let message, _): message
        case .badResponse: "The story server sent something unexpected."
        case .misconfigured: "The app is missing its server address."
        }
    }

    var isBusy: Bool {
        if case let .server(code, _, _) = self { return code == "busy" }
        return false
    }

    var isDailyLimit: Bool {
        if case let .server(code, _, _) = self { return code == "daily_limit" }
        return false
    }
}

/// When a story request may still be running on the server, the app asks again with the same key.
enum WriteRetry {
    static let attemptTimeout: TimeInterval = 150
    static let pause: Duration = .seconds(5)
    static let deadline: Duration = .seconds(240)

    private static let droppedConnection: Set<URLError.Code> = [
        .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost,
    ]

    static func shouldRetry(_ error: Error, elapsed: Duration) -> Bool {
        guard elapsed < deadline else { return false }
        if let urlError = error as? URLError { return droppedConnection.contains(urlError.code) }
        return (error as? APIError)?.isBusy == true
    }
}

// MARK: - Client

actor APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let baseURL: URL?
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private let imageCache = NSCache<NSString, NSData>()

    init(session: URLSession = .shared, bundle: Bundle = .main) {
        self.session = session
        let raw = bundle.object(forInfoDictionaryKey: "APIBaseURL") as? String
        self.baseURL = raw.flatMap(URL.init(string:))
        imageCache.countLimit = 60
    }

    func me() async throws -> MeDTO {
        try await send("GET", "/v1/me")
    }

    func verifySubscription(signedTransaction: String) async throws -> MeDTO {
        let body = try encoder.encode(["signedTransaction": signedTransaction])
        return try await send("POST", "/v1/subscriptions/verify", body: body)
    }

    /// Writes a story, retrying with the same idempotency key so a dropped connection never
    /// costs a story or writes two. The server returns the finished story to a retry.
    func createStory(_ request: StoryRequest) async throws -> StoryDTO {
        let key = UUID().uuidString.lowercased()
        let body = try encoder.encode(request)
        let start = ContinuousClock.now
        while true {
            do {
                return try await send("POST", "/v1/stories", body: body, timeout: WriteRetry.attemptTimeout,
                                      headers: ["Idempotency-Key": key])
            } catch where WriteRetry.shouldRetry(error, elapsed: ContinuousClock.now - start) {
                try await Task.sleep(for: WriteRetry.pause)
            }
        }
    }

    func story(id: String) async throws -> StoryDTO {
        try await send("GET", "/v1/stories/\(id)")
    }

    func stories() async throws -> [StorySummaryDTO] {
        struct Page: Decodable { let stories: [StorySummaryDTO] }
        let page: Page = try await send("GET", "/v1/stories?limit=50")
        return page.stories
    }

    func reportStory(id: String, reason: ReportReason) async throws {
        let body = try encoder.encode(["reason": reason.rawValue])
        _ = try await raw("POST", "/v1/stories/\(id)/report", body: body)
    }

    func deleteStory(id: String) async throws {
        _ = try await raw("DELETE", "/v1/stories/\(id)")
    }

    func image(path: String) async throws -> Data {
        if let hit = imageCache.object(forKey: path as NSString) { return hit as Data }
        if let kept = await StoryShelf.shared.image(path: path) {
            imageCache.setObject(kept as NSData, forKey: path as NSString)
            return kept
        }
        let data = try await raw("GET", path)
        imageCache.setObject(data as NSData, forKey: path as NSString)
        return data
    }

    // MARK: Plumbing

    private func send<T: Decodable>(_ method: String, _ path: String, body: Data? = nil,
                                    timeout: TimeInterval = 30, headers: [String: String] = [:]) async throws -> T {
        let data = try await raw(method, path, body: body, timeout: timeout, headers: headers)
        do { return try decoder.decode(T.self, from: data) } catch { throw APIError.badResponse }
    }

    private func raw(_ method: String, _ path: String, body: Data? = nil,
                     timeout: TimeInterval = 30, headers: [String: String] = [:],
                     retried: Bool = false) async throws -> Data {
        guard let baseURL, let url = URL(string: path, relativeTo: baseURL) else { throw APIError.misconfigured }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        let token = try await token()
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Time-Zone")
        for (field, value) in headers { req.setValue(value, forHTTPHeaderField: field) }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }

        // Server no longer knows this install: get a fresh token once.
        if http.statusCode == 401 && !retried {
            Keychain.delete(Self.tokenKey)
            return try await raw(method, path, body: body, timeout: timeout, headers: headers, retried: true)
        }
        guard (200..<300).contains(http.statusCode) else { throw failure(data, status: http.statusCode) }
        return data
    }

    private static let tokenKey = "device-token"

    private func challenge(baseURL: URL) async throws -> String {
        guard let url = URL(string: "/v1/devices/challenge", relativeTo: baseURL) else { throw APIError.misconfigured }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        let (data, response) = try await session.data(for: req)
        try expect(201, data, response)
        struct ChallengeDTO: Decodable { let challenge: String }
        return try decoder.decode(ChallengeDTO.self, from: data).challenge
    }

    private func expect(_ status: Int, _ data: Data, _ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard http.statusCode == status else { throw failure(data, status: http.statusCode) }
    }

    /// The server's own error message when it sent one.
    private func failure(_ data: Data, status: Int) -> APIError {
        if let err = try? decoder.decode(ErrorDTO.self, from: data) {
            return .server(code: err.error, message: err.message, status: status)
        }
        return .server(code: "http_\(status)", message: "Server error \(status)", status: status)
    }

    private func token() async throws -> String {
        if let existing = Keychain.read(Self.tokenKey) { return existing }
        guard let baseURL, let url = URL(string: "/v1/devices", relativeTo: baseURL) else {
            throw APIError.misconfigured
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        if DeviceAttestation.isSupported {
            let registration = try await DeviceAttestation.register(challenge: try await challenge(baseURL: baseURL))
            req.httpBody = try encoder.encode(registration)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: req)
        try expect(201, data, response)
        struct TokenDTO: Decodable { let token: String }
        let token = try decoder.decode(TokenDTO.self, from: data).token
        Keychain.save(token, for: Self.tokenKey)
        return token
    }
}

// MARK: - Keychain

enum Keychain {
    private static let service = "com.fotiventures.moonstitch"

    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ value: String, for key: String) {
        delete(key)
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
