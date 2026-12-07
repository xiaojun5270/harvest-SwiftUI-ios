import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct TelegramServerError: LocalizedError {
    let status: Int
    let message: String
    var retryAfter: Int? = nil
    var errorDescription: String? { message }
}

struct TelegramServerAPI: Equatable, Sendable {
    let baseURL: URL
    private let token: String

    init(address: String, token: String = "", allowsEmptyToken: Bool = false) throws {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: address),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil else {
            throw TelegramServerError(status: 0, message: "请输入完整的 TG 签到服务地址")
        }
        let interfaceSuffixes = ["/api-docs", "/docs", "/tg-checkin-legacy", "/tg-checkin"]
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        if let suffix = interfaceSuffixes.first(where: { parts.path.hasSuffix($0) }) {
            parts.path = String(parts.path.dropLast(suffix.count))
        }
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!value.isEmpty || allowsEmptyToken), !value.contains(where: \.isWhitespace), let url = parts.url else {
            throw TelegramServerError(status: 0, message: "请输入有效的服务访问令牌")
        }
        baseURL = url
        self.token = value
    }

    var address: String { baseURL.absoluteString }

    func request<Value: Decodable>(_ path: String, method: String = "GET",
                                   query: [URLQueryItem] = [], body: Data? = nil,
                                   bearerToken: String? = nil) async throws -> Value {
        let data = try await raw(path, method: method, query: query, body: body, bearerToken: bearerToken)
        do { return try JSONDecoder().decode(Value.self, from: data) }
        catch {
            throw TelegramServerError(status: 0, message: "服务返回了无法识别的数据，请检查 TG 签到服务版本")
        }
    }

    func raw(_ path: String, method: String = "GET", query: [URLQueryItem] = [],
             body: Data? = nil, accepts: String = "application/json",
             bearerToken: String? = nil) async throws -> Data {
        var url = baseURL.appendingPathComponent("api").appendingPathComponent("v1")
        for part in path.split(separator: "/") { url.appendPathComponent(String(part)) }
        if !query.isEmpty, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.queryItems = query
            if let resolved = parts.url { url = resolved }
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
        request.httpMethod = method
        let effectiveToken = (bearerToken ?? token).trimmingCharacters(in: .whitespacesAndNewlines)
        if !effectiveToken.isEmpty {
            request.setValue("Bearer \(effectiveToken)", forHTTPHeaderField: "Authorization")
        }
        request.setValue(accepts, forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Self.session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw TelegramServerError(status: 0, message: "TG 签到服务响应无效")
        }
        guard (200..<300).contains(response.statusCode) else {
            let detail = try? JSONDecoder().decode(ErrorBody.self, from: data)
            let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
            throw TelegramServerError(
                status: response.statusCode,
                message: detail?.detail ?? "TG 签到服务请求失败（\(response.statusCode)）",
                retryAfter: seconds
            )
        }
        return data
    }

    private struct ErrorBody: Decodable { let detail: String }

    private final class DirectRequests: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = 40
        return URLSession(configuration: configuration, delegate: DirectRequests(), delegateQueue: nil)
    }()
}

struct TelegramDiscoveredBot: Identifiable, Equatable, Decodable {
    let peer_id: Int64
    let name: String
    let username: String
    let avatar_id: Int64?

    var id: Int64 { peer_id }
    var avatarPath: String? {
        avatar_id.map { "telegram/bots/\(peer_id)/avatar/\($0)" }
    }
}

struct TelegramServerBot: Codable {
    var id: Int?
    var name: String
    var username: String
    var commands: [String]
    var enabled: Bool
    var schedule: String?
    var weekdays: [Int]
    var successKeywords: [String]
    var failureKeywords: [String]
    var pressPanel: Bool
    var panelKeywords: [String]
    var timeoutSeconds: Int
    var retryCount: Int

    enum CodingKeys: String, CodingKey {
        case id, name, username, commands, enabled, schedule, weekdays
        case successKeywords = "success_keywords"
        case failureKeywords = "failure_keywords"
        case pressPanel = "press_panel"
        case panelKeywords = "panel_keywords"
        case timeoutSeconds = "timeout_seconds"
        case retryCount = "retry_count"
    }

    static func serverWeekday(_ day: Int) -> Int { (day + 5) % 7 + 1 }
    static func appWeekday(_ day: Int) -> Int { day % 7 + 1 }
}

struct TelegramServerJob: Decodable, Equatable {
    struct Result: Decodable, Equatable {
        struct Reply: Decodable, Equatable {
            var command: String
            var response: String
            var state: String?
        }
        var message: String?
        var replies: [Reply]?
        var notification: String?
    }

    var id: Int
    var botID: Int?
    var username: String
    var trigger: String
    var state: String
    var createdAt: String
    var startedAt: String?
    var finishedAt: String?
    var result: Result
    var isActive: Bool { state == "queued" || state == "running" }

    enum CodingKeys: String, CodingKey {
        case id, username, trigger, state, result
        case botID = "bot_id"
        case createdAt = "created_at"
        case startedAt = "started_at"
        case finishedAt = "finished_at"
    }
}
