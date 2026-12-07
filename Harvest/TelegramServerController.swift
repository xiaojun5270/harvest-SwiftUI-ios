import Combine
import Foundation
import UIKit

enum TelegramConnectionMode: String, CaseIterable, Equatable, Identifiable {
    case integrated
    case standalone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .integrated:
            return "内置服务"
        case .standalone:
            return "独立服务"
        }
    }
}

enum TelegramAuthorizationPhase: Equatable {
    case disconnected, checking, needsPhone, needsCode, needsPassword, ready

    var label: String {
        switch self {
        case .disconnected: return "配置签到服务"
        case .checking: return "正在连接服务"
        case .needsPhone: return "等待 Telegram 登录"
        case .needsCode: return "等待验证码"
        case .needsPassword: return "等待两步验证"
        case .ready: return "服务端已授权"
        }
    }
}

@MainActor
final class TelegramSessionController: ObservableObject {
    static let shared = TelegramSessionController()
    private static let modeKey = "telegram.checkinConnectionMode"
    private static let addressKey = "telegram.checkinServerAddress"
    private static let tokenKey = "telegram.checkinServerToken"

    @Published private(set) var connectionMode: TelegramConnectionMode = .integrated
    @Published private(set) var serverAddress = ""
    @Published private(set) var phase: TelegramAuthorizationPhase = .disconnected
    @Published private(set) var accountName = ""
    @Published private(set) var bots: [TelegramCheckinBot] = []
    @Published private(set) var runningBotIDs = Set<UUID>()
    @Published private(set) var history: [TelegramCheckinHistory] = []
    @Published private(set) var codeHint = ""
    @Published private(set) var codeRetryAt: Date?
    @Published private(set) var lastError: String?

    private var api: TelegramServerAPI?
    private weak var boundAppState: AppState?
    private var boundSessionID: UUID?
    private var boundBaseURL = ""
    private var configurationID = UUID()
    private var challenge: String?
    private var serverJobs = [Int: TelegramServerJob]()
    private var counters = [UUID: TelegramCheckinCounter]()
    private var loadingJobs = false
    private var refreshing = false
    private var botListRevision = 0
    private static let dateFormatter = ISO8601DateFormatter()

    var isReady: Bool { phase == .ready }
    var isConfigured: Bool { api != nil }
    var isIntegratedMode: Bool { connectionMode == .integrated }
    var hasSavedToken: Bool { KeychainStore.get(Self.tokenKey) != nil }

    private struct Account: Decodable {
        let username: String?
        let first_name: String?
        var name: String { username.map { "@\($0)" } ?? first_name ?? "" }
    }

    private struct Status: Decodable {
        let authorized: Bool
        let account: Account?
    }

    private struct LoginReply: Decodable {
        let state: String
        let account: Account?
        let challenge: String?
        let code_hint: String?
        let retry_after: Int?
    }

    private struct CreatedJob: Decodable {
        let job_id: Int
    }

    struct Batch: Decodable {
        let jobs: [Entry]
        let pending_confirmation: [Int]

        struct Entry: Decodable {
            let bot_id: Int
            let job_id: Int
        }
    }

    private struct ImportReply: Decodable {
        let imported: Int
        let skipped: Int
    }

    private struct LegacySnapshot: Decodable, Sendable {
        let bots: [TelegramCheckinBot]
    }

    private var legacyURL: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("Harvest/Telegram/checkin-bots.json")
    }

    var hasLegacyBots: Bool { FileManager.default.fileExists(atPath: legacyURL.path) }

    private init() {
        let savedAddress = UserDefaults.standard.string(forKey: Self.addressKey) ?? ""
        let savedToken = KeychainStore.get(Self.tokenKey)
        let storedMode = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(TelegramConnectionMode.init(rawValue:))
        if let storedMode {
            connectionMode = storedMode
        } else if !savedAddress.isEmpty, savedToken != nil {
            connectionMode = .standalone
        } else {
            connectionMode = .integrated
        }
        if connectionMode == .standalone, !savedAddress.isEmpty {
            serverAddress = savedAddress
            api = try? TelegramServerAPI(address: savedAddress, token: savedToken ?? "", allowsEmptyToken: true)
            if api != nil { phase = .checking }
        }
    }

    func bindHarvestSession(_ appState: AppState) async {
        boundAppState = appState
        guard connectionMode == .integrated else { return }
        let targetURL = appState.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard appState.isAuthenticated, !targetURL.isEmpty else {
            if api != nil || !serverAddress.isEmpty || !bots.isEmpty {
                clearState()
                api = nil
                serverAddress = ""
                boundSessionID = nil
                boundBaseURL = ""
            }
            return
        }
        let sessionChanged = boundSessionID != appState.sessionID || boundBaseURL != targetURL || api == nil
        guard sessionChanged else { return }
        clearState()
        boundSessionID = appState.sessionID
        boundBaseURL = targetURL
        if let integratedAPI = try? TelegramServerAPI(address: targetURL, token: "", allowsEmptyToken: true) {
            api = integratedAPI
            serverAddress = integratedAPI.address
            phase = .checking
            await refresh(reloadBots: true)
        } else {
            api = nil
            serverAddress = targetURL
            phase = .disconnected
            lastError = "当前主服务地址无效，无法连接内置 TG 签到服务"
        }
    }

    func handleHarvestLogout() {
        boundAppState = nil
        boundSessionID = nil
        boundBaseURL = ""
        guard connectionMode == .integrated else { return }
        clearState()
        api = nil
        serverAddress = ""
    }

    func switchToIntegrated(appState: AppState) async throws {
        boundAppState = appState
        let targetURL = appState.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard appState.isAuthenticated, !targetURL.isEmpty else {
            throw TelegramServerError(status: 0, message: "请先登录 Harvest 主服务")
        }
        let candidate = try TelegramServerAPI(address: targetURL, token: "", allowsEmptyToken: true)
        let liveToken = (try? await appState.realtimeAccessToken()) ?? (appState.accessToken.isEmpty ? nil : appState.accessToken)
        let knownConfiguration = configurationID
        let rows: [TelegramServerBot] = try await candidate.request("bots", bearerToken: liveToken)
        try checkConfiguration(knownConfiguration)
        clearState()
        connectionMode = .integrated
        UserDefaults.standard.set(TelegramConnectionMode.integrated.rawValue, forKey: Self.modeKey)
        api = candidate
        serverAddress = candidate.address
        boundSessionID = appState.sessionID
        boundBaseURL = targetURL
        bots = rows.compactMap(Self.bot)
        applyJobs()
        phase = .checking
        await refresh(reloadBots: false)
    }

    func connect(address: String, token: String) async throws {
        let currentAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedToken = KeychainStore.get(Self.tokenKey) ?? ""
        let resolvedToken: String
        if !trimmedToken.isEmpty {
            resolvedToken = trimmedToken
        } else if connectionMode == .standalone, currentAddress == serverAddress, !savedToken.isEmpty {
            resolvedToken = savedToken
        } else {
            resolvedToken = ""
        }
        let candidate = try TelegramServerAPI(
            address: currentAddress,
            token: resolvedToken,
            allowsEmptyToken: true
        )
        let knownConfiguration = configurationID
        let rows: [TelegramServerBot] = try await candidate.request("bots")
        try checkConfiguration(knownConfiguration)
        if candidate != api || connectionMode != .standalone {
            clearState()
        }
        connectionMode = .standalone
        UserDefaults.standard.set(TelegramConnectionMode.standalone.rawValue, forKey: Self.modeKey)
        api = candidate
        serverAddress = candidate.address
        UserDefaults.standard.set(serverAddress, forKey: Self.addressKey)
        if !trimmedToken.isEmpty {
            KeychainStore.set(trimmedToken, for: Self.tokenKey)
        } else if resolvedToken.isEmpty {
            KeychainStore.delete(Self.tokenKey)
        }
        bots = rows.compactMap(Self.bot)
        applyJobs()
        if phase == .disconnected { phase = .checking }
        await refresh(reloadBots: false)
    }

    func disconnect() {
        clearState()
        api = nil
        serverAddress = ""
        if connectionMode == .standalone {
            UserDefaults.standard.removeObject(forKey: Self.addressKey)
            KeychainStore.delete(Self.tokenKey)
        }
        boundSessionID = nil
        boundBaseURL = ""
    }

    private func clearState() {
        configurationID = UUID()
        bots = []
        history = []
        serverJobs = [:]
        counters = [:]
        runningBotIDs = []
        loadingJobs = false
        refreshing = false
        botListRevision = 0
        phase = .disconnected
        accountName = ""
        challenge = nil
        codeHint = ""
        codeRetryAt = nil
        lastError = nil
    }

    private func connectedAPI() throws -> TelegramServerAPI {
        guard let api else {
            throw TelegramServerError(status: 0, message: "请先配置 TG 签到服务")
        }
        return api
    }

    private func resolvedBearerToken() async -> String? {
        guard connectionMode == .integrated else { return nil }
        guard let appState = boundAppState, appState.isAuthenticated else { return nil }
        if let token = try? await appState.realtimeAccessToken(), !token.isEmpty {
            return token
        }
        return appState.accessToken.isEmpty ? nil : appState.accessToken
    }

    private func performRequest<Value: Decodable>(
        _ path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> Value {
        let client = try connectedAPI()
        let token = await resolvedBearerToken()
        do {
            return try await client.request(path, method: method, query: query, body: body, bearerToken: token)
        } catch let error as TelegramServerError where error.status == 401 && connectionMode == .integrated {
            if let refreshed = await resolvedBearerToken(), refreshed != token {
                return try await client.request(path, method: method, query: query, body: body, bearerToken: refreshed)
            }
            throw error
        }
    }

    private func performRaw(
        _ path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: Data? = nil,
        accepts: String = "application/json"
    ) async throws -> Data {
        let client = try connectedAPI()
        let token = await resolvedBearerToken()
        do {
            return try await client.raw(path, method: method, query: query, body: body, accepts: accepts, bearerToken: token)
        } catch let error as TelegramServerError where error.status == 401 && connectionMode == .integrated {
            if let refreshed = await resolvedBearerToken(), refreshed != token {
                return try await client.raw(path, method: method, query: query, body: body, accepts: accepts, bearerToken: refreshed)
            }
            throw error
        }
    }

    private func checkConfiguration(_ id: UUID) throws {
        guard configurationID == id, !Task.isCancelled else { throw CancellationError() }
    }

    func refresh(reloadBots: Bool = true) async {
        guard api != nil, !refreshing else { return }
        let id = configurationID
        refreshing = true
        defer { if configurationID == id { refreshing = false } }
        do {
            if reloadBots {
                let revision = botListRevision
                let rows: [TelegramServerBot] = try await performRequest("bots")
                try checkConfiguration(id)
                if revision == botListRevision {
                    bots = rows.compactMap(Self.bot)
                    applyJobs()
                }
            }
            let status: Status = try await performRequest("telegram/status")
            try checkConfiguration(id)
            accountName = status.account?.name ?? ""
            if status.authorized {
                phase = .ready
                challenge = nil
            } else if challenge == nil {
                phase = .needsPhone
            }
            lastError = nil
        } catch {
            if configurationID == id, !isRequestCancellation(error) {
                lastError = error.localizedDescription
                if phase == .checking || (error as? TelegramServerError)?.status == 401 {
                    phase = .needsPhone
                }
            }
        }
        if configurationID == id, !Task.isCancelled { await refreshJobs() }
    }

    func login(phone: String) async throws {
        do {
            try await authorize("start", body: ["phone": phone.trimmingCharacters(in: .whitespacesAndNewlines)])
        } catch let error as TelegramServerError {
            if let retry = error.retryAfter, retry > 0 { codeRetryAt = Date().addingTimeInterval(Double(retry)) }
            throw error
        }
    }

    func submitCode(_ code: String) async throws {
        try await authorize("code", body: [
            "challenge": try activeChallenge(), "code": code.trimmingCharacters(in: .whitespacesAndNewlines),
        ])
    }

    func submitPassword(_ password: String) async throws {
        try await authorize("password", body: ["challenge": try activeChallenge(), "password": password])
    }

    private func activeChallenge() throws -> String {
        guard let challenge else {
            throw TelegramServerError(status: 0, message: "请重新发送验证码")
        }
        return challenge
    }

    private func authorize(_ step: String, body: [String: String]) async throws {
        let id = configurationID
        let reply: LoginReply = try await performRequest(
            "telegram/login/\(step)", method: "POST", body: JSONEncoder().encode(body)
        )
        try checkConfiguration(id)
        lastError = nil
        challenge = reply.challenge
        switch reply.state {
        case "code_required":
            codeHint = reply.code_hint ?? "请查看 Telegram 登录验证码"
            codeRetryAt = reply.retry_after.map { Date().addingTimeInterval(Double($0)) }
            phase = .needsCode
        case "password_required":
            phase = .needsPassword
        case "authorized":
            accountName = reply.account?.name ?? ""
            phase = .ready
            await refresh()
        default:
            throw TelegramServerError(status: 0, message: "服务返回了未知的登录状态")
        }
    }

    func discoverBots() async throws -> [TelegramDiscoveredBot] {
        let id = configurationID
        let result: [TelegramDiscoveredBot] = try await performRequest("telegram/bots")
        try checkConfiguration(id)
        return result
    }

    func saveBot(_ bot: TelegramCheckinBot) async throws {
        let id = configurationID
        let path = bot.serverID.map { "bots/\($0)" } ?? "bots"
        let row: TelegramServerBot = try await performRequest(
            path, method: bot.serverID == nil ? "POST" : "PUT",
            body: JSONEncoder().encode(Self.payload(bot))
        )
        try checkConfiguration(id)
        guard let updated = Self.bot(row) else { return }
        botListRevision &+= 1
        bots.removeAll { $0.id == updated.id }
        bots.append(updated)
        bots.sort { ($0.serverID ?? 0) < ($1.serverID ?? 0) }
        applyJobs()
    }

    func deleteBot(_ bot: TelegramCheckinBot) async throws {
        let id = configurationID
        if let serverID = bot.serverID {
            _ = try await performRaw("bots/\(serverID)", method: "DELETE")
        }
        try checkConfiguration(id)
        botListRevision &+= 1
        bots.removeAll { $0.id == bot.id }
    }

    func importDiscovered(_ discovered: [TelegramDiscoveredBot]) async throws -> String {
        let entries = discovered.map { item -> TelegramServerBot in
            var bot = TelegramCheckinBot()
            bot.name = String(item.name.prefix(100))
            bot.username = item.username
            return Self.payload(bot)
        }
        return try await importBots(entries)
    }

    func importLegacyBots() async throws -> String {
        let url = legacyURL
        let id = configurationID
        let legacy = try await Task.detached(priority: .utility) {
            try JSONDecoder().decode(LegacySnapshot.self, from: Data(contentsOf: url))
        }.value
        try checkConfiguration(id)
        let entries = legacy.bots.map(Self.payload)
        guard !entries.isEmpty else { return "没有可导入的本机 Bot" }
        return try await importBots(entries)
    }

    private func importBots(_ entries: [TelegramServerBot]) async throws -> String {
        let id = configurationID
        let reply: ImportReply = try await performRequest(
            "bots/import", method: "POST", body: JSONEncoder().encode(entries)
        )
        try checkConfiguration(id)
        await refresh()
        return "已导入 \(reply.imported) 个 Bot，跳过 \(reply.skipped) 个已存在的 Bot"
    }

    func submit(_ bot: TelegramCheckinBot) async throws -> Int {
        let id = configurationID
        guard let serverID = bot.serverID else { throw TelegramServerError(status: 0, message: "请先保存 Bot") }
        let reply: CreatedJob = try await performRequest("bots/\(serverID)/run", method: "POST")
        try checkConfiguration(id)
        runningBotIDs.insert(bot.id)
        await refreshJobs()
        return reply.job_id
    }

    func submitAll() async throws -> Batch {
        let id = configurationID
        let reply: Batch = try await performRequest("bots/run-all", method: "POST")
        try checkConfiguration(id)
        runningBotIDs.formUnion(reply.jobs.map { Self.stableID($0.bot_id) })
        await refreshJobs()
        return reply
    }

    func refreshJobs() async {
        guard api != nil, !loadingJobs else { return }
        let id = configurationID
        loadingJobs = true
        defer { if configurationID == id { loadingJobs = false } }
        let newest = serverJobs.keys.max()
        let active = serverJobs.values.filter(\.isActive).map(\.id)
        var loaded = [Int: TelegramServerJob]()
        var query = [URLQueryItem(name: "limit", value: "200")]
        do {
            while !Task.isCancelled {
                let page: [TelegramServerJob] = try await performRequest("jobs", query: query)
                try checkConfiguration(id)
                for job in page { loaded[job.id] = job }
                guard page.count == 200, let oldest = page.last?.id,
                      newest.map({ oldest > $0 }) ?? true else { break }
                query = [URLQueryItem(name: "limit", value: "200"), URLQueryItem(name: "before", value: String(oldest))]
            }
            for jobID in active where loaded[jobID] == nil {
                let job: TelegramServerJob = try await performRequest("jobs/\(jobID)")
                loaded[job.id] = job
            }
            try checkConfiguration(id)
            if loaded.contains(where: { serverJobs[$0.key] != $0.value }) {
                serverJobs.merge(loaded) { _, current in current }
                applyJobs()
            }
        } catch {
            if configurationID == id, !isRequestCancellation(error) {
                recordAppLog(.warning, "同步 TG 服务端执行记录失败：\(error.localizedDescription)")
            }
        }
    }

    func isRunning(_ id: UUID) -> Bool { runningBotIDs.contains(id) }
    func statistics(for id: UUID) -> TelegramCheckinCounter { counters[id] ?? TelegramCheckinCounter() }
    func history(for id: UUID) -> [TelegramCheckinHistory] { history.filter { $0.botID == id } }

    func fetchBotAvatar(_ bot: TelegramCheckinBot, identity: String) async -> UIImage? {
        guard let serverID = bot.serverID else { return nil }
        return await fetchAvatar(path: "bots/\(serverID)/avatar", identity: identity)
    }

    func fetchDiscoveredBotAvatar(_ bot: TelegramDiscoveredBot, identity: String) async -> UIImage? {
        guard let path = bot.avatarPath else { return nil }
        return await fetchAvatar(path: path, identity: identity)
    }

    private func fetchAvatar(path: String, identity: String) async -> UIImage? {
        guard api != nil else { return nil }
        let id = configurationID
        guard let data = try? await performRaw(path, accepts: "image/jpeg"),
              configurationID == id, !Task.isCancelled else { return nil }
        return await RemoteImageDataCache.shared.storeTelegramBotAvatar(data, for: identity)
    }

    private func applyJobs() {
        let jobs = serverJobs.values.sorted { $0.id > $1.id }
        let names = Dictionary(uniqueKeysWithValues: bots.compactMap { bot in
            bot.serverID.map { ($0, bot.displayName) }
        })
        let records = jobs.compactMap { Self.historyRecord($0, names: names) }
        var latest = [UUID: TelegramCheckinHistory]()
        var nextCounters = [UUID: TelegramCheckinCounter]()
        for record in records {
            if latest[record.botID] == nil { latest[record.botID] = record }
            if record.status != .queued && record.status != .running && record.status != .skipped {
                nextCounters[record.botID, default: TelegramCheckinCounter()].include(record)
            }
        }
        let nextBots = bots.map { current in
            var bot = current
            if let record = latest[bot.id] {
                bot.lastRunAt = record.createdAt
                bot.lastStatus = record.status
                bot.lastResponse = record.response
            }
            return bot
        }
        counters = nextCounters
        if nextBots != bots { bots = nextBots }
        let activeIDs = Set(jobs.filter(\.isActive).compactMap { $0.botID.map { Self.stableID($0) } })
        if activeIDs != runningBotIDs { runningBotIDs = activeIDs }
        if records != history { history = records }
    }

    private static func bot(_ row: TelegramServerBot) -> TelegramCheckinBot? {
        guard let id = row.id, let command = row.commands.first else { return nil }
        var bot = TelegramCheckinBot()
        bot.id = stableID(id)
        bot.serverID = id
        bot.name = row.name
        bot.username = row.username
        bot.command = command
        bot.additionalCommands = Array(row.commands.dropFirst())
        bot.isEnabled = row.enabled
        bot.scheduleEnabled = row.schedule != nil
        if let pieces = row.schedule?.split(separator: ":"), pieces.count == 2,
           let hour = Int(pieces[0]), let minute = Int(pieces[1]) {
            bot.scheduleMinute = hour * 60 + minute
        }
        bot.weekdays = row.weekdays.map(TelegramServerBot.appWeekday).sorted()
        bot.successKeywords = row.successKeywords
        bot.failureKeywords = row.failureKeywords
        bot.automaticallyPressPanelButton = row.pressPanel
        bot.panelButtonKeywords = row.panelKeywords
        bot.timeoutSeconds = row.timeoutSeconds
        bot.retryCount = row.retryCount
        return bot
    }

    private static func payload(_ bot: TelegramCheckinBot) -> TelegramServerBot {
        let formattedTime = String(format: "%02d:%02d", bot.scheduleMinute / 60, bot.scheduleMinute % 60)
        let weekdays = bot.weekdays.isEmpty ? Array(1...7) : bot.weekdays.map(TelegramServerBot.serverWeekday).sorted()
        return TelegramServerBot(
            id: nil, name: bot.name, username: bot.normalizedUsername, commands: bot.commands,
            enabled: bot.isEnabled, schedule: bot.scheduleEnabled ? formattedTime : nil, weekdays: weekdays,
            successKeywords: bot.successKeywords, failureKeywords: bot.failureKeywords,
            pressPanel: bot.pressesPanelButton, panelKeywords: bot.effectivePanelButtonKeywords,
            timeoutSeconds: bot.timeoutSeconds, retryCount: bot.retryCount
        )
    }

    private static func stableID(_ id: Int, step: Int = 0) -> UUID {
        let hex = String(format: "%016llx", UInt64(bitPattern: Int64(id)))
        return UUID(uuidString: "00000000-\(String(format: "%04x", step))-0000-\(hex.prefix(4))-\(hex.suffix(12))")!
    }

    private static func status(_ state: String) -> TelegramCheckinRunStatus {
        switch state {
        case "queued": .queued
        case "running": .running
        case "success": .success
        case "unmatched": .unmatched
        case "uncertain": .uncertain
        case "skipped": .skipped
        default: .failure
        }
    }

    private static func historyRecord(_ job: TelegramServerJob, names: [Int: String]) -> TelegramCheckinHistory? {
        guard let botID = job.botID, let createdAt = dateFormatter.date(from: job.createdAt) else { return nil }
        let began = job.startedAt.flatMap { dateFormatter.date(from: $0) }
        let ended = job.finishedAt.flatMap { dateFormatter.date(from: $0) }
        let duration = max(0, ended?.timeIntervalSince(began ?? createdAt) ?? 0)
        let replies = job.result.replies ?? []
        let state = status(job.state)
        var steps = replies.enumerated().map { index, reply in
            TelegramCheckinStep(id: stableID(job.id, step: index + 1), kind: .receiveResponse,
                                status: reply.state.map(status) ?? state, detail: reply.command,
                                rawPayload: reply.response, createdAt: createdAt)
        }
        if let message = job.result.message {
            steps.append(TelegramCheckinStep(id: stableID(job.id, step: steps.count + 1), kind: .parseResult,
                                             status: state, detail: message, createdAt: createdAt))
        }
        if let notification = job.result.notification {
            steps.append(TelegramCheckinStep(id: stableID(job.id, step: steps.count + 1), kind: .forwardNotification,
                                             status: notification == "sent" ? .success : .failure,
                                             detail: notification == "sent" ? "企业微信通知已发送" : "企业微信通知失败",
                                             createdAt: createdAt))
        }
        let text = (replies.map { "\($0.command)：\($0.response)" } + [job.result.message].compactMap { $0 })
            .joined(separator: "\n")
        return TelegramCheckinHistory(
            id: stableID(job.id), botID: stableID(botID), botName: names[botID] ?? job.username,
            username: job.username, command: replies.map(\.command).joined(separator: " → "),
            trigger: job.trigger == "scheduled" ? .scheduled : .manual, status: state,
            response: text, createdAt: ended ?? createdAt, duration: duration,
            attemptCount: replies.count, steps: steps
        )
    }
}
