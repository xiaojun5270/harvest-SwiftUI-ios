import Foundation
import Charts
import SwiftUI
import UIKit

@MainActor
func optionalAddTorrentAPIValue(
    _ appState: AppState,
    path: String,
    label: String,
    query: [String: Any] = [:],
    timeoutInterval: TimeInterval? = nil
) async -> Any? {
    do { return try await appState.api(path, query: query, timeoutInterval: timeoutInterval) }
    catch {
        guard !Task.isCancelled, !isRequestCancellation(error) else { return nil }
        recordAppLog(.warning, "添加种子时读取\(label)失败：\(error.localizedDescription)")
        return nil
    }
}

func downloaderDefaultSavePath(from raw: Any) -> String {
    guard let dictionary = jsonPayloadDictionary(raw) ?? jsonDictionary(raw) else { return "" }
    for key in ["save_path", "savePath", "download-dir", "download_dir", "downloadDir"] {
        guard let value = dictionary[key] as? String else { continue }
        let path = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !path.isEmpty { return path }
    }
    for key in ["preferences", "prefs", "data"] {
        guard let nested = dictionary[key] else { continue }
        let path = downloaderDefaultSavePath(from: nested)
        if !path.isEmpty { return path }
    }
    return ""
}

struct DownloaderItem: Identifiable {
    let id: Int
    var name: String
    var category: String
    var networkProtocol: String
    var host: String
    var externalHost: String
    var port: Int
    var username: String
    var password: String
    var enabled: Bool
    var brush: Bool
    var sortID: Int
    var torrentPath: String
    var main: Bool
    var uploadSpeed: Double
    var downloadSpeed: Double
    var activeTorrentCount: Int
    var pausedTorrentCount: Int
    var totalTorrentCount: Int
    var freeSpace: Double
    var uploadedSession: Double
    var downloadedSession: Double
    var uploadLimit: Double
    var downloadLimit: Double
    var alternativeSpeedEnabled: Bool
    var connectionStatus: String
    var version: String
    var hasLiveStatus: Bool
    var raw: [String: Any]

    init(_ json: [String: Any]) {
        let envelope = json.dict("status") ?? [:]
        let payload = envelope.dict("data") ?? envelope
        let preferences = payload.dict("prefs", "preferences") ?? json.dict("prefs", "preferences") ?? [:]
        let status = payload.dict("info", "status", "server_state") ?? payload
        let currentStats = status.dict("current-stats", "currentStats") ?? [:]
        let resolvedName = json.string("name", "nickname", "title") ?? "下载器"
        let categoryValue = json.string("category", "type", "client") ?? "qBittorrent"
        let resolvedHost = json.string("host", "external_host", "url") ?? ""
        id = json.int("id") ?? stableIdentifier(
            resolvedName,
            categoryValue,
            resolvedHost,
            String(json.int("port") ?? 0)
        )
        name = resolvedName
        category = categoryValue
        networkProtocol = json.string("protocol") ?? "http"
        host = resolvedHost
        externalHost = json.string("external_host", "externalHost") ?? ""
        port = json.int("port") ?? 0
        username = json.string("username") ?? ""
        password = json.string("password") ?? ""
        enabled = json.bool("enable", "enabled", "is_active") ?? true
        brush = json.bool("brush") ?? false
        sortID = json.int("sort_id", "sortId") ?? 0
        torrentPath = json.string("torrent_path", "torrentPath") ?? ""
        main = json.bool("main", "is_main", "default") ?? false
        uploadSpeed = status.double("uploadSpeed", "upload_speed", "up_info_speed") ?? 0
        downloadSpeed = status.double("downloadSpeed", "download_speed", "dl_info_speed") ?? 0
        activeTorrentCount = downloaderActiveMetricInt(status, category: categoryValue)
            ?? downloaderActiveMetricInt(json, category: categoryValue)
            ?? 0
        pausedTorrentCount = downloaderPausedMetricInt(status, category: categoryValue)
            ?? downloaderPausedMetricInt(json, category: categoryValue)
            ?? 0
        totalTorrentCount = downloaderTotalMetricInt(status, category: categoryValue)
            ?? downloaderTotalMetricInt(json, category: categoryValue)
            ?? 0
        freeSpace = downloaderFreeSpace(status) ?? downloaderFreeSpace(preferences) ?? 0
        if downloaderIsTransmission(categoryValue) {
            uploadedSession = currentStats.double("uploadedBytes", "uploaded_bytes") ?? 0
            downloadedSession = currentStats.double("downloadedBytes", "downloaded_bytes") ?? 0
            let alternativeEnabled = preferences.bool(
                "alt-speed-enabled", "altSpeedEnabled", "alternativeSpeedEnabled", "speed_limit_mode"
            ) ?? status.bool(
                "alt-speed-enabled", "altSpeedEnabled", "alternativeSpeedEnabled", "speed_limit_mode"
            ) ?? false
            let storedUploadLimit = status.double("uploadLimit") ?? 0
            let storedDownloadLimit = status.double("downloadLimit") ?? 0
            let uploadEnabled = preferences.bool(
                "speed-limit-up-enabled", "speedLimitUpEnabled"
            ) ?? status.bool(
                "speed-limit-up-enabled", "speedLimitUpEnabled"
            ) ?? (storedUploadLimit > 0)
            let downloadEnabled = preferences.bool(
                "speed-limit-down-enabled", "speedLimitDownEnabled"
            ) ?? status.bool(
                "speed-limit-down-enabled", "speedLimitDownEnabled"
            ) ?? (storedDownloadLimit > 0)

            let parsedUploadLimit: Double
            let parsedDownloadLimit: Double
            if alternativeEnabled {
                parsedUploadLimit = preferences.double("alt-speed-up", "altSpeedUp") ?? storedUploadLimit
                parsedDownloadLimit = preferences.double("alt-speed-down", "altSpeedDown") ?? storedDownloadLimit
            } else {
                parsedUploadLimit = uploadEnabled
                    ? (preferences.double("speed-limit-up", "speedLimitUp") ?? storedUploadLimit)
                    : 0
                parsedDownloadLimit = downloadEnabled
                    ? (preferences.double("speed-limit-down", "speedLimitDown") ?? storedDownloadLimit)
                    : 0
            }

            alternativeSpeedEnabled = alternativeEnabled
            uploadLimit = max(0, parsedUploadLimit)
            downloadLimit = max(0, parsedDownloadLimit)
        } else {
            uploadedSession = status.double("up_info_data", "uploadedSession", "uploadedBytes") ?? 0
            downloadedSession = status.double("dl_info_data", "downloadedSession", "downloadedBytes") ?? 0
            uploadLimit = max(0, status.double("up_rate_limit", "uploadLimit")
                ?? preferences.double("up_limit", "uploadLimit") ?? 0)
            downloadLimit = max(0, status.double("dl_rate_limit", "downloadLimit")
                ?? preferences.double("dl_limit", "downloadLimit") ?? 0)
            alternativeSpeedEnabled = status.bool(
                "use_alt_speed_limits", "alternativeSpeedEnabled", "alt-speed-enabled", "altSpeedEnabled", "slow_mode", "speed_limit_mode"
            ) ?? preferences.bool(
                "use_alt_speed_limits", "alternativeSpeedEnabled", "alt-speed-enabled", "altSpeedEnabled", "speed_limit_mode"
            ) ?? false
        }
        let rawConnectionStatus = status.string("connection_status", "connectionStatus") ?? ""
        if !rawConnectionStatus.isEmpty {
            connectionStatus = rawConnectionStatus
        } else if let online = status.bool("online") {
            connectionStatus = online ? "connected" : "offline"
        } else {
            connectionStatus = ""
        }
        version = downloaderVersion(status, preferences: preferences)
        hasLiveStatus = !status.isEmpty
        raw = json
    }
}

func downloaderIsTransmission(_ category: String) -> Bool {
    let value = category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return value == "tr" || value.contains("transmission")
}

private func downloaderDisplayAddress(_ downloader: DownloaderItem) -> String {
    let host = downloader.host.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !host.isEmpty else { return "" }
    let protocolName = downloader.networkProtocol.trimmingCharacters(in: .whitespacesAndNewlines)
    let baseAddress = host.contains("://") || protocolName.isEmpty ? host : "\(protocolName)://\(host)"
    guard downloader.port > 0 else { return baseAddress }
    guard var components = URLComponents(string: baseAddress), components.port == nil else { return baseAddress }
    components.port = downloader.port
    return components.string ?? "\(baseAddress):\(downloader.port)"
}

private let downloaderActiveCountKeys = [
    "activeTorrentCount",
    "active_torrent_count",
    "activeTorrents",
    "active_torrents"
]

private let downloaderPausedCountKeys = [
    "pausedTorrentCount",
    "paused_torrent_count",
    "pausedTorrents",
    "paused_torrents",
    "stoppedTorrentCount",
    "stopped_torrent_count"
]

private let downloaderTotalCountKeys = [
    "torrentCount",
    "torrent_count",
    "totalTorrentCount",
    "total_torrent_count",
    "totalTorrents",
    "total_torrents"
]

private func downloaderActiveMetricInt(_ dictionary: [String: Any], category _: String) -> Int? {
    downloaderMetricInt(dictionary, keys: downloaderActiveCountKeys)
}

private func downloaderPausedMetricInt(_ dictionary: [String: Any], category _: String) -> Int? {
    downloaderMetricInt(dictionary, keys: downloaderPausedCountKeys)
}

private func downloaderTotalMetricInt(_ dictionary: [String: Any], category _: String) -> Int? {
    downloaderMetricInt(dictionary, keys: downloaderTotalCountKeys)
}

private struct DownloaderSnapshotCounts: Sendable {
    let active: Int
    let paused: Int
    let total: Int
}

private struct DownloaderCountResponse: @unchecked Sendable {
    let value: Any
}

private func downloaderTorrentRows(_ value: Any, depth: Int = 0) -> [[String: Any]]? {
    guard depth < 6 else { return nil }
    if let rows = value as? [[String: Any]] { return rows }
    guard let dictionary = value as? [String: Any] else { return nil }
    if let torrents = dictionary["torrents"] {
        if let rows = torrents as? [[String: Any]] { return rows }
        if let rows = torrents as? [String: Any] {
            return rows.keys.sorted().compactMap { key in
                guard var row = rows[key] as? [String: Any] else { return nil }
                if row.string("hash", "hashString", "hash_string", "torrent_hash") == nil,
                   row.int("id", "torrent_id") == nil {
                    row["hash"] = key
                }
                return row
            }
        }
    }
    for key in ["data", "result"] {
        guard let nested = dictionary[key],
              let rows = downloaderTorrentRows(nested, depth: depth + 1) else { continue }
        return rows
    }
    return nil
}

private func downloaderSnapshotCounts(_ value: Any) -> DownloaderSnapshotCounts? {
    guard let rows = downloaderTorrentRows(value) else { return nil }
    var active = 0
    var paused = 0
    for row in rows {
        let state = (row.string("state", "status") ?? "").lowercased()
        let downloadSpeed = row.double("rateDownload", "dlspeed", "download_speed", "rate_download") ?? 0
        let uploadSpeed = row.double("rateUpload", "upspeed", "upload_speed", "rate_upload") ?? 0
        if downloadSpeed > 0 || uploadSpeed > 0 { active += 1 }
        if state.contains("paused") || state.contains("stopped") || state == "0" { paused += 1 }
    }
    return DownloaderSnapshotCounts(active: active, paused: paused, total: rows.count)
}

private func downloaderMetricInt(
    _ dictionary: [String: Any],
    keys: [String],
    depth: Int = 0
) -> Int? {
    guard depth < 6 else { return nil }
    for key in keys {
        if let value = dictionary.int(key) { return value }
    }
    for key in ["data", "result", "info", "status", "server_state", "serverState", "current-stats", "currentStats"] {
        guard let nested = dictionary.dict(key),
              let value = downloaderMetricInt(nested, keys: keys, depth: depth + 1) else { continue }
        return value
    }
    return nil
}

private func mergingDownloaderStatus(
    _ values: [String: Any],
    into raw: [String: Any]
) -> [String: Any] {
    var merged = raw
    var envelope = merged.dict("status") ?? [:]

    if var data = envelope.dict("data") {
        if var info = data.dict("info") {
            values.forEach { info[$0.key] = $0.value }
            data["info"] = info
        } else if var status = data.dict("status") {
            values.forEach { status[$0.key] = $0.value }
            data["status"] = status
        } else if var serverState = data.dict("server_state") {
            values.forEach { serverState[$0.key] = $0.value }
            data["server_state"] = serverState
        } else {
            values.forEach { data[$0.key] = $0.value }
        }
        envelope["data"] = data
    } else if var info = envelope.dict("info") {
        values.forEach { info[$0.key] = $0.value }
        envelope["info"] = info
    } else if var status = envelope.dict("status") {
        values.forEach { status[$0.key] = $0.value }
        envelope["status"] = status
    } else if var serverState = envelope.dict("server_state") {
        values.forEach { serverState[$0.key] = $0.value }
        envelope["server_state"] = serverState
    } else {
        values.forEach { envelope[$0.key] = $0.value }
    }
    merged["status"] = envelope
    return merged
}

private func downloaderFreeSpace(_ dictionary: [String: Any]) -> Double? {
    let keys = [
        "free_space_on_disk", "freeSpaceOnDisk", "free_space", "freeSpace",
        "download-dir-free-space", "downloadDirFreeSpace", "download_dir_free_space",
        "downloadDirFree", "downloadDirFreeSpaceBytes", "freeSpaceBytes", "free_space_bytes",
        "disk_free_space", "diskFreeSpace", "available_space", "availableSpace"
    ]
    if let value = keys.compactMap({ dictionary.double($0) }).first { return value }
    for value in dictionary.values {
        if let nested = value as? [String: Any], let result = downloaderFreeSpace(nested), result > 0 { return result }
        if let rows = value as? [[String: Any]] {
            for row in rows {
                if let result = downloaderFreeSpace(row), result > 0 { return result }
            }
        }
    }
    return nil
}

private func downloaderVersion(_ status: [String: Any], preferences: [String: Any]) -> String {
    let candidates = [
        status.string("version", "app_version", "appVersion", "qb_version", "qbVersion"),
        preferences.string("version", "app_version", "appVersion", "qb_version", "qbVersion")
    ]
    guard var value = candidates.compactMap({ $0 }).first?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return "" }
    if let separator = value.firstIndex(of: " ") { value = String(value[..<separator]) }
    return value.lowercased().hasPrefix("v") ? value : "v" + value
}

enum TorrentSortField: String, CaseIterable, Identifiable {
    case queuePosition = "队列顺序"
    case name = "名称"
    case selectedSize = "选定大小"
    case totalSize = "总大小"
    case progress = "进度"
    case status = "状态"
    case seeds = "种子"
    case peers = "用户"
    case downloadSpeed = "下载速度"
    case uploadSpeed = "上传速度"
    case eta = "剩余时间"
    case ratio = "分享率"
    case category = "分类"
    case tags = "标签"
    case addedDate = "添加时间"
    case completedDate = "完成时间"
    case tracker = "Tracker"
    case speedLimit = "下载/上传限速"
    case downloaded = "已下载"
    case uploaded = "已上传"
    case sessionTransfer = "本次会话上传/下载"
    case savePath = "保存路径"
    case ratioLimit = "分享率限制"
    case lastSeenComplete = "最后完整可见"
    case activityDate = "最后活动"
    var id: String { rawValue }
}

struct ExportedTorrentFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

private func decodedTorrentFile(_ raw: Data) -> Data? {
    if raw.first == Character("d").asciiValue { return raw }
    guard let value = try? JSONSerialization.jsonObject(with: raw, options: [.fragmentsAllowed]) else { return nil }
    return decodedTorrentFile(value)
}

private func decodedTorrentFile(_ value: Any) -> Data? {
    if let data = value as? Data, data.first == Character("d").asciiValue { return data }
    if let bytes = value as? [NSNumber] {
        let data = Data(bytes.map { $0.uint8Value })
        return data.first == Character("d").asciiValue ? data : nil
    }
    if let text = value as? String {
        let payload = text.contains(",") ? String(text.split(separator: ",", maxSplits: 1).last ?? "") : text
        if let data = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters]), data.first == Character("d").asciiValue {
            return data
        }
        let data = Data(text.utf8)
        return data.first == Character("d").asciiValue ? data : nil
    }
    if let dictionary = value as? [String: Any] {
        for key in ["torrent", "torrent_file", "torrentFile", "content", "file", "base64", "data", "result"] {
            if let nested = dictionary[key], let data = decodedTorrentFile(nested) { return data }
        }
    }
    return nil
}

private func torrentFileName(_ preferred: String?, fallback: String) -> String {
    let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
    let source = (preferred?.isEmpty == false ? preferred! : fallback)
    var name = source.components(separatedBy: invalid).joined(separator: "_")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty { name = "torrent" }
    if !name.lowercased().hasSuffix(".torrent") { name += ".torrent" }
    return name
}

struct TorrentItem: Identifiable, @unchecked Sendable {
    let id: String
    var torrentHash: String
    var numericID: Int
    var name: String
    var subtitle: String
    var downloaderID: Int
    var downloaderCategory: String
    var status: String
    var progress: Double
    var size: Double
    var totalSize: Double
    var uploadSpeed: Double
    var downloadSpeed: Double
    var ratio: Double
    var downloaded: Double
    var uploaded: Double
    var sessionDownloaded: Double
    var sessionUploaded: Double
    var remaining: Double
    var downloadLimit: Double
    var uploadLimit: Double
    var ratioLimit: Double
    var queuePosition: Int
    var seedCount: Int
    var peerCount: Int
    var addedTimestamp: Double
    var completedTimestamp: Double
    var activityTimestamp: Double
    var lastSeenCompleteTimestamp: Double
    var category: String
    var tags: [String]
    var savePath: String
    var tracker: String
    var trackerURLs: [String]
    var siteHint: String
    var magnetLink: String
    var errorText: String
    var hasError: Bool
    var forceStart: Bool
    var autoManaged: Bool
    var superSeeding: Bool
    var raw: [String: Any]

    init(_ json: [String: Any]) {
        numericID = json.int("id", "torrent_id") ?? 0
        let resolvedName = json.string("name", "title") ?? "未命名任务"
        let resolvedDownloaderID = json.int("downloader_id", "downloader", "client_id") ?? 0
        if let hash = json.string("hashString", "hash_string", "hash", "infohash_v1", "torrent_hash") {
            torrentHash = hash
        } else if numericID > 0 {
            torrentHash = String(numericID)
        } else {
            let fallbackID = stableIdentifier(
                String(resolvedDownloaderID),
                resolvedName,
                json.string("save_path", "savePath", "downloadDir", "download_dir") ?? "",
                json.string("addedDate", "added_on", "added_at") ?? "",
                json.string("sizeWhenDone", "totalSize", "total_size", "size") ?? "",
                json.string("magnetLink", "magnet_link", "magnet_uri", "magnet") ?? ""
            )
            torrentHash = "fallback-\(fallbackID)"
        }
        name = resolvedName
        subtitle = json.string("subtitle", "sub_title", "description") ?? ""
        downloaderID = resolvedDownloaderID
        id = "\(downloaderID):\(torrentHash)"
        downloaderCategory = json.string("downloader_category", "client_type") ?? "Qb"
        status = torrentStatusLabel(json.string("state", "status") ?? "unknown", client: downloaderCategory)
        let rawProgress = json.double("percentDone", "percentComplete", "percent_done", "percent_complete", "progress") ?? 0
        progress = rawProgress > 1 ? rawProgress / 100 : rawProgress
        size = json.double("sizeWhenDone", "size", "total_size", "completed", "length", "selected_size") ?? 0
        totalSize = json.double("totalSize", "total_size", "size") ?? size
        uploadSpeed = json.double("rateUpload", "upspeed", "upload_speed", "rate_upload") ?? 0
        downloadSpeed = json.double("rateDownload", "dlspeed", "download_speed", "rate_download") ?? 0
        ratio = json.double("uploadRatio", "ratio", "upload_ratio") ?? 0
        downloaded = json.double("downloadedEver", "downloaded", "total_downloaded") ?? 0
        uploaded = json.double("uploadedEver", "uploaded", "total_uploaded") ?? 0
        sessionDownloaded = json.double("downloadedSession", "downloaded_session", "session_downloaded") ?? 0
        sessionUploaded = json.double("uploadedSession", "uploaded_session", "session_uploaded") ?? 0
        remaining = json.double("leftUntilDone", "amount_left", "remaining")
            ?? max(0, totalSize * (1 - min(1, max(0, progress))))
        downloadLimit = json.double("downloadLimit", "dl_limit", "download_limit") ?? 0
        uploadLimit = json.double("uploadLimit", "up_limit", "upload_limit") ?? 0
        ratioLimit = json.double("seedRatioLimit", "ratio_limit", "share_ratio_limit") ?? 0
        let trackerRows = json.rows("trackers", "trackerStats", "tracker_stats")
        queuePosition = json.int(
            "queuePosition", "queue_position", "queuePositionId", "queue_position_id", "queueId", "queue_id",
            "priority", "position"
        ) ?? 0
        let trackerSeedCount = trackerRows.compactMap {
            $0.int("seederCount", "seeder_count", "seeds", "num_seeds", "num_complete")
        }.max()
        seedCount = max(0, [
            json.int("num_complete", "numComplete", "seederCount", "seeder_count"),
            json.int("num_seeds", "numSeeds", "peersSendingToUs", "seeds", "seeders"),
            trackerSeedCount
        ].compactMap { $0 }.max() ?? 0)
        let trackerPeerCount = trackerRows.compactMap {
            $0.int("leecherCount", "leecher_count", "leeches", "num_leechs", "num_incomplete")
        }.max()
        peerCount = max(0, [
            json.int("num_incomplete", "numIncomplete", "leecherCount", "leecher_count"),
            json.int("num_leechs", "numLeechs", "num_leeches", "peersConnected", "peersGettingFromUs", "peers"),
            trackerPeerCount
        ].compactMap { $0 }.max() ?? 0)
        addedTimestamp = torrentTimestamp(json, keys: ["addedDate", "added_on", "added_at"])
        completedTimestamp = torrentTimestamp(json, keys: ["doneDate", "completion_on", "completed_at"])
        activityTimestamp = torrentTimestamp(json, keys: ["activityDate", "last_activity", "activity_at"])
        lastSeenCompleteTimestamp = torrentTimestamp(json, keys: ["lastSeenComplete", "last_seen_complete"])
        category = json.string("category", "label") ?? ""
        tags = json.strings("tags", "labels")
        if tags.isEmpty, let text = json.string("tags", "labels") {
            tags = text.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        savePath = json.string("save_path", "savePath", "downloadDir", "download_dir") ?? ""
        trackerURLs = trackerRows.compactMap { $0.string("announce", "url", "tracker", "host") }
        if let direct = json.string("tracker", "tracker_url", "trackerUrl", "announce"), !direct.isEmpty {
            trackerURLs.insert(direct, at: 0)
        }
        var seenTrackers: Set<String> = []
        trackerURLs = trackerURLs.filter { seenTrackers.insert($0).inserted }
        tracker = trackerURLs.first ?? ""
        siteHint = json.string("site", "site_name", "siteName")
            ?? trackerRows.compactMap { $0.string("sitename", "site_name", "siteName") }.first
            ?? ""
        magnetLink = json.string("magnetLink", "magnet_link", "magnet_uri", "magnet") ?? ""
        errorText = json.string("errorString", "error_string", "error_message") ?? ""
        if errorText.isEmpty {
            errorText = trackerRows.first(where: {
                $0.bool("lastAnnounceSucceeded", "last_announce_succeeded") == false
                    && !($0.string("lastAnnounceResult", "last_announce_result") ?? "").isEmpty
            })?.string("lastAnnounceResult", "last_announce_result") ?? ""
        }
        hasError = (json.int("error", "error_code") ?? 0) != 0
            || !errorText.isEmpty
            || (json.string("state") ?? "").lowercased().contains("error")
            || (json.string("state") ?? "").lowercased().contains("missing")
        forceStart = json.bool("force_start", "forceStart") ?? false
        autoManaged = json.bool("auto_tmm", "auto_managed", "autoManaged") ?? false
        superSeeding = json.bool("super_seeding", "superSeeding") ?? false
        raw = json
    }

    var copyMagnet: String {
        magnetLink.isEmpty ? "magnet:?xt=urn:btih:\(torrentHash)" : magnetLink
    }
}

private func torrentTimestamp(_ json: [String: Any], keys: [String]) -> Double {
    for key in keys {
        if let value = json.double(key), value > 0 { return value }
        if let value = json.string(key), let date = parseDate(value) { return date.timeIntervalSince1970 }
    }
    return 0
}

private func torrentPathCategories(_ path: String) -> [String] {
    let normalized = path.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "\\", with: "/")
    let parts = normalized.split(separator: "/").map(String.init).filter { !$0.isEmpty }
    guard !parts.isEmpty else { return [] }
    return parts.indices.map { parts.prefix($0 + 1).joined(separator: "/") }
}

private func torrentCategories(_ item: TorrentItem) -> [String] {
    item.category.isEmpty ? torrentPathCategories(item.savePath) : [item.category]
}

private func torrentMatchesCategory(_ item: TorrentItem, category: String) -> Bool {
    torrentCategories(item).contains(category)
}

private func torrentCategorySortText(_ item: TorrentItem) -> String {
    item.category.isEmpty ? item.savePath : item.category
}

private func torrentETA(_ item: TorrentItem) -> Double {
    guard item.remaining > 0 else { return 0 }
    guard item.downloadSpeed > 0 else { return Double.greatestFiniteMagnitude }
    let value = item.remaining / item.downloadSpeed
    return value.isFinite ? value : Double.greatestFiniteMagnitude
}

private func torrentSpeedLimitSortValue(_ item: TorrentItem) -> Double {
    let unlimited = Double(1 << 30)
    return (item.downloadLimit > 0 ? item.downloadLimit : unlimited)
        + (item.uploadLimit > 0 ? item.uploadLimit : unlimited)
}

private func torrentStatusCode(_ item: TorrentItem) -> Int {
    let source = item.raw.string("state", "status") ?? item.status
    if let code = Int(source.trimmingCharacters(in: .whitespacesAndNewlines)) { return code }
    switch source.lowercased() {
    case "metadl", "forcedmetadl", "downloading", "forceddl": return 4
    case "queueddl", "stalleddl": return 3
    case "uploading", "forcedup": return 6
    case "queuedup": return 5
    case "stalledup": return 6
    case "checkingdl", "checkingup", "checkingresumedata", "allocating", "moving": return 2
    case "queuedforchecking", "checking": return 1
    case "pauseddl", "pausedup", "stoppeddl", "stoppedup", "error", "missingfiles", "unknown": return 0
    default:
        let state = item.status.lowercased()
        if state.contains("等待下载") { return 3 }
        if state.contains("等待做种") { return 5 }
        if state.contains("download") || state.contains("下载中") { return 4 }
        if state.contains("seed") || state.contains("upload") || state.contains("做种") { return 6 }
        if state.contains("check") || state.contains("校验") { return 2 }
        return 0
    }
}

private func compareTorrentValues<T: Comparable>(_ left: T, _ right: T) -> Int {
    left == right ? 0 : (left < right ? -1 : 1)
}

private func torrentConfigStrings(_ value: Any?) -> [String] {
    if let text = value as? String {
        return text.split(whereSeparator: { $0.isWhitespace || ",;|".contains($0) }).map(String.init)
    }
    if let values = value as? [Any] { return values.compactMap { $0 as? String } }
    return []
}

private func torrentRowContainsAny(_ row: [String: Any], keys: [String]) -> Bool {
    keys.contains { row[$0] != nil }
}

private func torrentTrackerRowsContainAny(_ row: [String: Any], keys: [String]) -> Bool {
    row.rows("trackers", "trackerStats", "tracker_stats").contains {
        torrentRowContainsAny($0, keys: keys)
    }
}

private func mergingTorrentSnapshotMetrics(_ item: TorrentItem, previous: TorrentItem?) -> TorrentItem {
    guard let previous else { return item }
    var merged = item
    if !torrentRowContainsAny(
        item.raw,
        keys: [
            "queuePosition", "queue_position", "queuePositionId", "queue_position_id",
            "queueId", "queue_id", "priority", "position"
        ]
    ) {
        merged.queuePosition = previous.queuePosition
    }
    let hasSeedTotal = torrentRowContainsAny(
        item.raw,
        keys: ["num_complete", "numComplete", "seederCount", "seeder_count", "seeds", "seeders"]
    ) || torrentTrackerRowsContainAny(
        item.raw,
        keys: ["seederCount", "seeder_count", "seeds", "num_complete"]
    )
    if !hasSeedTotal, item.seedCount == 0 {
        merged.seedCount = previous.seedCount
    }
    let hasPeerTotal = torrentRowContainsAny(
        item.raw,
        keys: ["num_incomplete", "numIncomplete", "leecherCount", "leecher_count"]
    ) || torrentTrackerRowsContainAny(
        item.raw,
        keys: ["leecherCount", "leecher_count", "leeches", "num_incomplete"]
    )
    if !hasPeerTotal, item.peerCount == 0 {
        merged.peerCount = previous.peerCount
    }
    return merged
}

private func torrentHosts(from text: String) -> [String] {
    torrentConfigStrings(text).compactMap { rawValue in
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while value.hasPrefix("*.") { value.removeFirst(2) }
        if !value.contains("://") { value = "https://\(value)" }
        guard var host = URL(string: value)?.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}

private func decodeTorrentItems(
    from value: Any,
    downloaderID: Int,
    downloaderCategory: String
) -> [TorrentItem]? {
    let rows: [[String: Any]]
    if let reportedRows = downloaderTorrentRows(value) {
        rows = reportedRows
    } else {
        rows = jsonRows(value).filter {
            $0.string("name", "title") != nil || $0.int("id", "torrent_id") != nil
        }
        guard !rows.isEmpty else { return nil }
    }
    var items: [TorrentItem] = []
    items.reserveCapacity(rows.count)
    for source in rows {
        var row = source
        row["downloader_id"] = downloaderID
        row["downloader_category"] = downloaderCategory
        items.append(TorrentItem(row))
    }
    return items
}

private func torrentStatusLabel(_ value: String, client: String) -> String {
    let rawValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if client.lowercased().contains("tr"), let code = Int(rawValue) {
        switch code {
        case 0: return "已暂停"
        case 1, 2: return "校验中"
        case 3: return "等待下载"
        case 4: return "下载中"
        case 5: return "等待做种"
        case 6: return "做种中"
        default: return rawValue
        }
    }

    switch rawValue.lowercased() {
    case "error": return "错误"
    case "missingfiles": return "缺少文件"
    case "uploading": return "做种中"
    case "pausedup", "stoppedup": return "已暂停"
    case "queuedup": return "排队做种"
    case "stalledup": return "做种"
    case "checkingup": return "校验中"
    case "forcedup": return "强制做种"
    case "allocating": return "分配空间"
    case "downloading": return "下载中"
    case "metadl": return "获取元数据"
    case "pauseddl", "stoppeddl": return "已暂停"
    case "queueddl": return "排队下载"
    case "stalleddl": return "等待下载"
    case "checkingdl": return "校验中"
    case "forceddl": return "强制下载"
    case "checkingresumedata": return "校验恢复数据"
    case "moving": return "移动文件"
    case "unknown", "": return "未知"
    default: return rawValue
    }
}

private enum DownloaderRefreshDefaults {
    static let enabledKey = "downloads.refresh.enabled"
    static let intervalKey = "downloads.refresh.interval"
    static let durationKey = "downloads.refresh.duration"
    static let speedInterval = 2
    static let interval = 5
    static let duration = 5
    static let range = 1...60
}

private struct TorrentDerivedState {
    var filtered: [TorrentItem] = []
    var categories: [String] = []
    var tags: [String] = []
    var sites: [String] = []
    var siteLabels: [String: String] = [:]
}

private struct TorrentMetadataSnapshot: @unchecked Sendable {
    let items: [TorrentItem]
    let hostLabels: [(host: String, label: String)]
    let keyLabels: [(key: String, label: String)]
}

private struct TorrentMetadataResult: @unchecked Sendable {
    let categories: [String]
    let tags: [String]
    let sites: [String]
    let siteLabels: [String: String]
}

private struct DownloaderSpeedEventSnapshot: @unchecked Sendable {
    let event: [String: Any]?
}

struct DownloaderSpeedSample: Identifiable, Sendable {
    let id = UUID()
    let date: Date
    let download: Double
    let upload: Double
}

private struct TorrentFilterCriteria: @unchecked Sendable {
    let query: String
    let status: String
    let downloaderID: Int
    let category: String
    let tags: Set<String>
    let site: String
    let sortField: TorrentSortField
    let sortAscending: Bool
}

private struct TorrentFilterSnapshot: @unchecked Sendable {
    let items: [TorrentItem]
    let siteLabels: [String: String]
    let criteria: TorrentFilterCriteria
}

private struct FilteredTorrentSnapshot: @unchecked Sendable {
    let items: [TorrentItem]
}

private struct DecodedTorrentSnapshot: @unchecked Sendable {
    let items: [TorrentItem]
    let signature: Int
    let isComplete: Bool
}

private struct TorrentCacheRowsSnapshot: @unchecked Sendable {
    let rows: [[String: Any]]
    let focusedDownloaderID: Int?
}

private struct TorrentRawResponse: @unchecked Sendable {
    let value: Any
}

private func resolvedTorrentSiteLabel(
    for torrent: TorrentItem,
    hostLabels: [(host: String, label: String)],
    keyLabels: [(key: String, label: String)]
) -> String {
    if !torrent.siteHint.isEmpty { return torrent.siteHint }
    let trackerText = torrent.trackerURLs.joined(separator: " ").lowercased()
    for tracker in torrent.trackerURLs {
        guard var host = URL(string: tracker)?.host?.lowercased(), !host.isEmpty else { continue }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if let match = hostLabels.first(where: {
            host == $0.host || host.hasSuffix(".\($0.host)") || $0.host.hasSuffix(".\(host)")
        }) {
            return match.label
        }
    }
    if let match = keyLabels.first(where: { trackerText.contains($0.key) }) {
        return match.label
    }
    for tracker in torrent.trackerURLs {
        if let host = URL(string: tracker)?.host, !host.isEmpty { return host }
    }
    return ""
}

private func torrentMatchesStatus(_ item: TorrentItem, status: String) -> Bool {
    let code = torrentStatusCode(item)
    switch status {
    case "下载中": return code == 3 || code == 4
    case "做种中": return code == 5 || code == 6
    case "等待中": return code == 1 || code == 2
    case "已停止": return code == 0
    case "错误": return item.hasError
    default: return true
    }
}

private func filteredTorrents(_ snapshot: TorrentFilterSnapshot) -> [TorrentItem] {
    let criteria = snapshot.criteria
    let result = snapshot.items.filter { item in
        let queryMatch = criteria.query.isEmpty || item.name.localizedCaseInsensitiveContains(criteria.query)
        let downloaderMatch = criteria.downloaderID == 0 || item.downloaderID == criteria.downloaderID
        let categoryMatch = criteria.category.isEmpty || torrentMatchesCategory(item, category: criteria.category)
        let tagMatch = criteria.tags.isEmpty || item.tags.contains(where: criteria.tags.contains)
        let siteMatch = criteria.site.isEmpty || snapshot.siteLabels[item.id] == criteria.site
        return queryMatch
            && downloaderMatch
            && categoryMatch
            && tagMatch
            && siteMatch
            && torrentMatchesStatus(item, status: criteria.status)
    }
    func ordered<Key>(by key: (TorrentItem) -> Key, comparing compare: (Key, Key) -> Int) -> [TorrentItem] {
        result.map { (item: $0, key: key($0)) }.sorted { left, right in
            let comparison = compare(left.key, right.key)
            if comparison == 0 { return left.item.id < right.item.id }
            return criteria.sortAscending ? comparison < 0 : comparison > 0
        }.map { $0.item }
    }

    func compareText(_ left: String, _ right: String) -> Int {
        left.localizedCaseInsensitiveCompare(right).rawValue
    }

    switch criteria.sortField {
    case .queuePosition: return ordered(by: \.queuePosition, comparing: compareTorrentValues)
    case .name: return ordered(by: \.name, comparing: compareText)
    case .selectedSize: return ordered(by: \.size, comparing: compareTorrentValues)
    case .totalSize: return ordered(by: \.totalSize, comparing: compareTorrentValues)
    case .progress: return ordered(by: \.progress, comparing: compareTorrentValues)
    case .status: return ordered(by: torrentStatusCode, comparing: compareTorrentValues)
    case .seeds: return ordered(by: \.seedCount, comparing: compareTorrentValues)
    case .peers: return ordered(by: \.peerCount, comparing: compareTorrentValues)
    case .downloadSpeed: return ordered(by: \.downloadSpeed, comparing: compareTorrentValues)
    case .uploadSpeed: return ordered(by: \.uploadSpeed, comparing: compareTorrentValues)
    case .eta: return ordered(by: torrentETA, comparing: compareTorrentValues)
    case .ratio: return ordered(by: \.ratio, comparing: compareTorrentValues)
    case .category: return ordered(by: torrentCategorySortText, comparing: compareText)
    case .tags: return ordered(by: { $0.tags.joined(separator: ", ") }, comparing: compareText)
    case .addedDate: return ordered(by: \.addedTimestamp, comparing: compareTorrentValues)
    case .completedDate: return ordered(by: \.completedTimestamp, comparing: compareTorrentValues)
    case .tracker: return ordered(by: \.tracker, comparing: compareText)
    case .speedLimit: return ordered(by: torrentSpeedLimitSortValue, comparing: compareTorrentValues)
    case .downloaded: return ordered(by: \.downloaded, comparing: compareTorrentValues)
    case .uploaded: return ordered(by: \.uploaded, comparing: compareTorrentValues)
    case .sessionTransfer: return ordered(by: { $0.sessionDownloaded + $0.sessionUploaded }, comparing: compareTorrentValues)
    case .savePath: return ordered(by: \.savePath, comparing: compareText)
    case .ratioLimit: return ordered(by: \.ratioLimit, comparing: compareTorrentValues)
    case .lastSeenComplete: return ordered(by: \.lastSeenCompleteTimestamp, comparing: compareTorrentValues)
    case .activityDate: return ordered(by: \.activityTimestamp, comparing: compareTorrentValues)
    }
}

@MainActor
final class DownloadsViewModel: ObservableObject {
    private final class WeakReference {
        weak var value: DownloadsViewModel?
        init(_ value: DownloadsViewModel) { self.value = value }
    }

    @Published var downloaders: [DownloaderItem] = []
    private(set) var torrents: [TorrentItem] = [] {
        didSet {
            if canShowImmediateTorrentPreview {
                var next = derived
                next.filtered = torrents
                derived = next
            }
            scheduleFilteredTorrentRebuild()
            scheduleTorrentMetadataRebuild()
        }
    }
    private(set) var sites: [SiteItem] = [] {
        didSet {
            rebuildSiteIndex()
            scheduleTorrentMetadataRebuild()
        }
    }
    private var websiteConfigs: [[String: Any]] = [] {
        didSet {
            rebuildSiteIndex()
            scheduleTorrentMetadataRebuild()
        }
    }
    @Published var isLoading = true
    @Published private(set) var torrentLoadError: String?
    private var isFetchingDownloaders = false
    @Published var query = "" {
        didSet { if query != oldValue { filterInputsDidChange(debounced: true) } }
    }
    @Published var filter = "全部" {
        didSet { if filter != oldValue { filterInputsDidChange() } }
    }
    @Published var downloaderFilter = 0 {
        didSet { if downloaderFilter != oldValue { filterInputsDidChange() } }
    }
    @Published var categoryFilter = "" {
        didSet { if categoryFilter != oldValue { filterInputsDidChange() } }
    }
    @Published var tagFilters: Set<String> = [] {
        didSet { if tagFilters != oldValue { filterInputsDidChange() } }
    }
    @Published var siteFilter = "" {
        didSet { if siteFilter != oldValue { filterInputsDidChange() } }
    }
    @Published var sortField = TorrentSortField.queuePosition {
        didSet { if sortField != oldValue { filterInputsDidChange() } }
    }
    @Published var sortAscending = true {
        didSet { if sortAscending != oldValue { filterInputsDidChange() } }
    }
    @Published var socketConnections: Set<Int> = []
    @Published private(set) var refreshEnabled = true
    @Published private(set) var refreshPaused = false
    @Published private(set) var refreshInterval = DownloaderRefreshDefaults.interval
    @Published private(set) var refreshDuration = DownloaderRefreshDefaults.duration
    @Published private(set) var refreshDeadline: Date?
    @Published private(set) var cachedAt: Date?
    @Published private(set) var usingCachedData = false
    @Published private(set) var speedHistory: [DownloaderSpeedSample] = []
    @Published private var derived = TorrentDerivedState()
    private var speedWatchTask: Task<Void, Never>?
    private var speedFlushTask: Task<Void, Never>?
    private let speedClock = ContinuousClock()
    private var lastSpeedPublication: ContinuousClock.Instant?
    private var speedWatchTaskID: UUID?
    private var downloaderWatchTasks: [Int: Task<Void, Never>] = [:]
    private var downloaderWatchTokens: [Int: UUID] = [:]
    private var downloaderWatchSignatures: [Int: String] = [:]
    private var torrentSnapshotSignatures: [Int: Int] = [:]
    private var latestDownloaderSpeedValues: [String: [String: Any]] = [:]
    private var countdownTask: Task<Void, Never>?
    private var cacheWriteTask: Task<Void, Never>?
    private var statusBootstrapTask: Task<Void, Never>?
    private var statusBootstrapTaskID: UUID?
    private var countRefreshTask: Task<Void, Never>?
    private var countRefreshTaskID: UUID?
    private var lastCountRefreshAt: Date?
    private var lastSpeedSampleAt: Date?
    private var filterRebuildTask: Task<Void, Never>?
    private var metadataRebuildTask: Task<Void, Never>?
    private var filterRebuildGeneration = 0
    private var metadataRebuildGeneration = 0
    private var isBatchingFilterUpdates = false
    private var filterRebuildPending = false
    private var isViewActive = false
    private var isWatching = false
    private var restoredCache = false
    private var siteHostLabels: [(host: String, label: String)] = []
    private var siteKeyLabels: [(key: String, label: String)] = []
    private let sessionCacheKey: String
    private let fallbackSessionCacheKey: String?
    private let includesTorrentData: Bool
    private let focusedDownloaderID: Int?
    private let focusedDownloader: DownloaderItem?

    init(includesTorrentData: Bool = true, focusedDownloader: DownloaderItem? = nil) {
        self.includesTorrentData = includesTorrentData
        self.focusedDownloader = focusedDownloader
        self.focusedDownloaderID = focusedDownloader?.id
        let focusedDownloaderID = focusedDownloader?.id
        if includesTorrentData, let focusedDownloaderID {
            self.sessionCacheKey = "downloads.torrents.\(focusedDownloaderID).snapshot.v1"
            self.fallbackSessionCacheKey = "downloads.snapshot.v1"
        } else {
            self.sessionCacheKey = includesTorrentData
                ? "downloads.snapshot.v1"
                : "downloads.downloaders.snapshot.v1"
            self.fallbackSessionCacheKey = nil
        }
        if let focusedDownloader {
            self.downloaders = [focusedDownloader]
        }
    }

    deinit {
        speedWatchTask?.cancel()
        speedFlushTask?.cancel()
        downloaderWatchTasks.values.forEach { $0.cancel() }
        countdownTask?.cancel()
        cacheWriteTask?.cancel()
        statusBootstrapTask?.cancel()
        countRefreshTask?.cancel()
        filterRebuildTask?.cancel()
        metadataRebuildTask?.cancel()
    }

    let statusFilters = ["全部", "下载中", "做种中", "等待中", "已停止", "错误"]

    var availableCategories: [String] { derived.categories }

    var availableTags: [String] { derived.tags }

    var availableSites: [String] { derived.sites }

    var activeFilterCount: Int {
        (filter == "全部" ? 0 : 1)
            + (downloaderFilter == 0 ? 0 : 1)
            + (categoryFilter.isEmpty ? 0 : 1)
            + (tagFilters.isEmpty ? 0 : 1)
            + (siteFilter.isEmpty ? 0 : 1)
            + (sortField == .queuePosition && sortAscending ? 0 : 1)
    }

    var filtered: [TorrentItem] { derived.filtered }

    private var canShowImmediateTorrentPreview: Bool {
        query.isEmpty
            && filter == "全部"
            && categoryFilter.isEmpty
            && tagFilters.isEmpty
            && siteFilter.isEmpty
            && sortField == .queuePosition
            && sortAscending
            && (downloaderFilter == 0 || torrents.allSatisfy { $0.downloaderID == downloaderFilter })
    }

    private func filterInputsDidChange(debounced: Bool = false) {
        if isBatchingFilterUpdates {
            filterRebuildPending = true
            return
        }
        scheduleFilteredTorrentRebuild(debounced: debounced)
    }

    private func scheduleFilteredTorrentRebuild(debounced: Bool = false) {
        filterRebuildTask?.cancel()
        filterRebuildGeneration &+= 1
        let generation = filterRebuildGeneration
        let snapshot = TorrentFilterSnapshot(
            items: torrents,
            siteLabels: derived.siteLabels,
            criteria: TorrentFilterCriteria(
                query: query,
                status: filter,
                downloaderID: downloaderFilter,
                category: categoryFilter,
                tags: tagFilters,
                site: siteFilter,
                sortField: sortField,
                sortAscending: sortAscending
            )
        )
        let reference = WeakReference(self)
        filterRebuildTask = Task {
            if debounced {
                do { try await Task.sleep(for: .milliseconds(140)) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) {
                FilteredTorrentSnapshot(items: filteredTorrents(snapshot))
            }
            let result = await withTaskCancellationHandler(
                operation: { await worker.value },
                onCancel: { worker.cancel() }
            )
            guard !Task.isCancelled,
                  let model = reference.value,
                  model.filterRebuildGeneration == generation else { return }
            var next = model.derived
            next.filtered = result.items
            model.derived = next
            model.filterRebuildTask = nil
        }
    }

    private func scheduleTorrentMetadataRebuild() {
        metadataRebuildTask?.cancel()
        metadataRebuildGeneration &+= 1
        let generation = metadataRebuildGeneration
        let snapshot = TorrentMetadataSnapshot(
            items: torrents,
            hostLabels: siteHostLabels,
            keyLabels: siteKeyLabels
        )
        let reference = WeakReference(self)
        metadataRebuildTask = Task {
            let worker = Task.detached(priority: .utility) { () -> TorrentMetadataResult in
                var labels: [String: String] = [:]
                labels.reserveCapacity(snapshot.items.count)
                for torrent in snapshot.items {
                    if Task.isCancelled { break }
                    let label = resolvedTorrentSiteLabel(
                        for: torrent,
                        hostLabels: snapshot.hostLabels,
                        keyLabels: snapshot.keyLabels
                    )
                    if !label.isEmpty { labels[torrent.id] = label }
                }
                return TorrentMetadataResult(
                    categories: Array(Set(snapshot.items.flatMap(torrentCategories))).sorted(),
                    tags: Array(Set(snapshot.items.lazy.flatMap(\.tags))).sorted(),
                    sites: Array(Set(labels.values)).sorted(),
                    siteLabels: labels
                )
            }
            let result = await withTaskCancellationHandler(
                operation: { await worker.value },
                onCancel: { worker.cancel() }
            )
            guard !Task.isCancelled,
                  let model = reference.value,
                  model.metadataRebuildGeneration == generation else { return }
            var next = model.derived
            next.categories = result.categories
            next.tags = result.tags
            next.sites = result.sites
            next.siteLabels = result.siteLabels
            model.derived = next
            model.metadataRebuildTask = nil
            model.scheduleFilteredTorrentRebuild()
        }
    }

    private func rebuildSiteIndex() {
        var hostLabels: [(String, String)] = []
        var keyLabels: [(String, String)] = []
        for site in sites {
            for value in [site.url, site.torrentsURL, site.rss] {
                for host in torrentHosts(from: value) { hostLabels.append((host, site.name)) }
            }
            let key = site.siteKey.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty { keyLabels.append((key, site.name)) }
        }
        for config in websiteConfigs {
            let key = config.string("name", "site")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !key.isEmpty else { continue }
            let label = config.string("nickname")?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = label?.isEmpty == false ? label! : key
            let trackers = torrentConfigStrings(config["tracker"])
            let sourceValues = trackers.isEmpty ? torrentConfigStrings(config["url"]) : trackers
            for value in sourceValues {
                for host in torrentHosts(from: value) { hostLabels.append((host, displayName)) }
            }
            keyLabels.append((key.lowercased(), displayName))
        }
        var seenHosts = Set<String>()
        siteHostLabels = hostLabels
            .filter { seenHosts.insert("\($0.0)|\($0.1)").inserted }
            .sorted { $0.0.count > $1.0.count }
        var seenKeys = Set<String>()
        siteKeyLabels = keyLabels.filter { seenKeys.insert("\($0.0)|\($0.1)").inserted }
    }

    func resetFilters() {
        isBatchingFilterUpdates = true
        filter = "全部"
        downloaderFilter = 0
        categoryFilter = ""
        tagFilters = []
        siteFilter = ""
        sortField = .queuePosition
        sortAscending = true
        isBatchingFilterUpdates = false
        if filterRebuildPending {
            filterRebuildPending = false
            filterInputsDidChange()
        }
    }

    func prepareCachedData(_ appState: AppState) async {
        await restoreCacheIfNeeded(appState)
        applyLatestDownloaderSpeedValues(appState: appState)
    }

    func load(_ appState: AppState) async {
        guard !isFetchingDownloaders else { return }
        isFetchingDownloaders = true
        defer { isFetchingDownloaders = false }
        let session = appState.sessionID
        await prepareCachedData(appState)
        guard appState.sessionID == session, !Task.isCancelled else { return }
        torrentLoadError = nil
        isLoading = includesTorrentData ? torrents.isEmpty : downloaders.isEmpty
        defer {
            isLoading = false
            reconcileWatching(appState)
        }
        do {
            let previousDownloaders = downloaders
            if let focusedDownloader {
                downloaders = mergingDownloaderConfigurations(
                    [focusedDownloader],
                    previous: previousDownloaders
                )
            } else {
                let raw = try await appState.api(
                    APIPath.downloaders,
                    query: ["with_status": includesTorrentData],
                    timeoutInterval: includesTorrentData ? 15 : 10
                )
                downloaders = mergingDownloaderConfigurations(
                    jsonRows(raw).map(DownloaderItem.init),
                    previous: previousDownloaders
                )
            }
            applyLatestDownloaderSpeedValues(appState: appState)
            // The compact downloads screen only needs aggregate downloader status.
            guard includesTorrentData else {
                torrents = []
                sites = []
                scheduleCachePersistence(appState)
                if !isWatching { scheduleStatusBootstrap(appState) }
                scheduleCountRefresh(appState, force: true)
                return
            }
            let previousTorrents = torrents
            var collected: [TorrentItem] = []
            var successfulDownloaderLoads = 0
            var firstDownloaderError: String?
            let enabledDownloaders = downloaders.filter {
                $0.enabled && (focusedDownloaderID == nil || $0.id == focusedDownloaderID)
            }
            let loads = await withTaskGroup(of: (Int, [TorrentItem]?, String?).self) { group in
                for downloader in enabledDownloaders {
                    let downloaderID = downloader.id
                    let downloaderCategory = downloader.category
                    group.addTask {
                        do {
                            let main = try await appState.api(
                                "\(APIPath.downloaderMain)\(downloaderID)",
                                timeoutInterval: 15
                            )
                            let response = TorrentRawResponse(value: main)
                            let worker = Task.detached(priority: .userInitiated) {
                                decodeTorrentItems(
                                    from: response.value,
                                    downloaderID: downloaderID,
                                    downloaderCategory: downloaderCategory
                                )
                            }
                            let items = await withTaskCancellationHandler(
                                operation: { await worker.value },
                                onCancel: { worker.cancel() }
                            )
                            return (downloaderID, items, items == nil ? "下载器未返回有效的种子列表" : nil)
                        } catch {
                            return (downloaderID, nil, isRequestCancellation(error) ? nil : error.localizedDescription)
                        }
                    }
                }
                var values: [(Int, [TorrentItem]?, String?)] = []
                for await value in group { values.append(value) }
                return values
            }
            guard appState.sessionID == session, !Task.isCancelled else { return }
            for (downloaderID, items, errorMessage) in loads {
                if let items {
                    successfulDownloaderLoads += 1
                    collected.append(contentsOf: items)
                } else {
                    firstDownloaderError = firstDownloaderError ?? errorMessage
                    let current = torrents.filter { $0.downloaderID == downloaderID }
                    collected.append(contentsOf: current.isEmpty
                        ? previousTorrents.filter { $0.downloaderID == downloaderID } : current)
                }
            }
            if !torrents.elementsEqual(collected, by: { previous, incoming in
                previous.id == incoming.id && NSDictionary(dictionary: previous.raw).isEqual(to: incoming.raw)
            }) {
                torrents = collected
                for (downloaderID, items, _) in loads where items != nil {
                    torrentSnapshotSignatures.removeValue(forKey: downloaderID)
                }
            }
            if successfulDownloaderLoads == 0,
               !enabledDownloaders.isEmpty,
               let firstDownloaderError {
                torrentLoadError = firstDownloaderError
                if !torrents.isEmpty {
                    recordAppLog(.warning, "下载器实时数据不可用，继续显示现有任务：\(firstDownloaderError)")
                }
            }
            if sites.isEmpty {
                do {
                    let siteRaw = try await appState.api(
                        APIPath.sites,
                        query: appState.siteListQuery(cached: true),
                        timeoutInterval: 12
                    )
                    sites = jsonRows(siteRaw).map(SiteItem.init)
                } catch {
                    if !isRequestCancellation(error) {
                        recordAppLog(.warning, "下载页站点索引刷新失败：\(error.localizedDescription)")
                    }
                }
            }
            if websiteConfigs.isEmpty {
                do {
                    websiteConfigs = jsonRows(
                        try await appState.api(APIPath.websiteList, timeoutInterval: 12)
                    )
                } catch {
                    if !isRequestCancellation(error) {
                        recordAppLog(.warning, "下载页站点配置刷新失败：\(error.localizedDescription)")
                    }
                }
            }
            usingCachedData = successfulDownloaderLoads < enabledDownloaders.count
            if !usingCachedData { cachedAt = nil }
            if !usingCachedData { await persistCache(appState) }
        } catch {
            guard !isRequestCancellation(error) else { return }
            usingCachedData = !downloaders.isEmpty || !torrents.isEmpty
            if includesTorrentData { torrentLoadError = error.localizedDescription }
            if usingCachedData {
                recordAppLog(.warning, "下载页刷新失败，继续显示缓存：\(error.localizedDescription)")
            } else if !includesTorrentData {
                appState.presentedError = error.localizedDescription
            }
        }
    }

    private func mergingDownloaderConfigurations(
        _ configured: [DownloaderItem],
        previous: [DownloaderItem]
    ) -> [DownloaderItem] {
        let previousByID = Dictionary(
            previous.map { ($0.id, $0) },
            uniquingKeysWith: { current, _ in current }
        )
        return configured.map { item in
            let status = item.raw.dict("status") ?? [:]
            guard status.isEmpty,
                  let cached = previousByID[item.id],
                  let cachedStatus = cached.raw["status"] else { return item }
            var merged = item.raw
            merged["status"] = cachedStatus
            return DownloaderItem(merged)
        }
    }

    private func restoreCacheIfNeeded(_ appState: AppState) async {
        guard !restoredCache else { return }
        restoredCache = true
        var cached = await appState.readSessionCache(sessionCacheKey)
        var usedFallbackCache = false
        if cached == nil, let fallbackSessionCacheKey {
            cached = await appState.readSessionCache(fallbackSessionCacheKey)
            usedFallbackCache = cached != nil
        }
        guard let cached,
              let root = cached.value as? [String: Any] else { return }
        let cachedDownloaders = (root["downloaders"] as? [[String: Any]] ?? []).map(DownloaderItem.init)
        let cachedTorrentRows = root["torrents"] as? [[String: Any]] ?? []
        let cacheRows = TorrentCacheRowsSnapshot(
            rows: cachedTorrentRows,
            focusedDownloaderID: focusedDownloaderID
        )
        let cachedTorrents: [TorrentItem]
        if includesTorrentData {
            cachedTorrents = await Task.detached(priority: .userInitiated) {
                cacheRows.rows
                    .filter {
                        cacheRows.focusedDownloaderID == nil
                            || $0.int("downloader_id", "downloader") == cacheRows.focusedDownloaderID
                    }
                    .map(TorrentItem.init)
            }.value
        } else {
            cachedTorrents = []
        }
        let cachedSites: [SiteItem] = includesTorrentData
            ? (root["sites"] as? [[String: Any]] ?? []).map(SiteItem.init)
            : []
        let cachedWebsiteConfigs: [[String: Any]] = includesTorrentData
            ? root["website_configs"] as? [[String: Any]] ?? []
            : []
        guard !cachedDownloaders.isEmpty || !cachedTorrents.isEmpty else { return }
        if let focusedDownloader {
            downloaders = mergingDownloaderConfigurations(
                [focusedDownloader],
                previous: cachedDownloaders
            )
        } else {
            downloaders = cachedDownloaders
        }
        torrents = cachedTorrents
        sites = cachedSites
        websiteConfigs = cachedWebsiteConfigs
        cachedAt = cached.cachedAt
        usingCachedData = true
        isLoading = false
        if usedFallbackCache { await persistCache(appState) }
    }

    private func persistCache(_ appState: AppState) async {
        guard !downloaders.isEmpty || !torrents.isEmpty else { return }
        await appState.writeSessionCache(cacheSnapshot(), name: sessionCacheKey)
    }

    private func scheduleCachePersistence(_ appState: AppState) {
        guard cacheWriteTask == nil else { return }
        cacheWriteTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(15)) }
            catch { return }
            guard let self, !Task.isCancelled else { return }
            await self.persistCache(appState)
            self.cacheWriteTask = nil
        }
    }

    private func cacheSnapshot() -> [String: Any] {
        [
            "downloaders": downloaders.map(downloaderCacheRow),
            "torrents": torrents.map(torrentCacheRow),
            "sites": sites.map(siteCacheRow),
            "website_configs": websiteConfigs.map(websiteConfigCacheRow)
        ]
    }

    private func downloaderCacheRow(_ item: DownloaderItem) -> [String: Any] {
        [
            "id": item.id,
            "name": item.name,
            "category": item.category,
            "protocol": item.networkProtocol,
            "host": item.host,
            "external_host": item.externalHost,
            "port": item.port,
            "enable": item.enabled,
            "brush": item.brush,
            "sort_id": item.sortID,
            "main": item.main,
            "status": [
                "uploadSpeed": item.uploadSpeed,
                "downloadSpeed": item.downloadSpeed,
                "activeTorrentCount": item.activeTorrentCount,
                "pausedTorrentCount": item.pausedTorrentCount,
                "torrentCount": item.totalTorrentCount,
                "freeSpace": item.freeSpace,
                "uploadedSession": item.uploadedSession,
                "downloadedSession": item.downloadedSession,
                "uploadLimit": item.uploadLimit,
                "downloadLimit": item.downloadLimit,
                "alternativeSpeedEnabled": item.alternativeSpeedEnabled,
                "connectionStatus": item.connectionStatus,
                "version": item.version
            ]
        ]
    }

    private func torrentCacheRow(_ item: TorrentItem) -> [String: Any] {
        [
            "id": item.numericID,
            "hash": item.torrentHash,
            "name": item.name,
            "subtitle": item.subtitle,
            "downloader_id": item.downloaderID,
            "downloader_category": item.downloaderCategory,
            "state": item.status,
            "progress": item.progress,
            "size": item.size,
            "total_size": item.totalSize,
            "upload_speed": item.uploadSpeed,
            "download_speed": item.downloadSpeed,
            "ratio": item.ratio,
            "downloaded": item.downloaded,
            "uploaded": item.uploaded,
            "downloaded_session": item.sessionDownloaded,
            "uploaded_session": item.sessionUploaded,
            "amount_left": item.remaining,
            "download_limit": item.downloadLimit,
            "upload_limit": item.uploadLimit,
            "ratio_limit": item.ratioLimit,
            "queue_position": item.queuePosition,
            "num_seeds": item.seedCount,
            "num_leechs": item.peerCount,
            "added_on": item.addedTimestamp,
            "completion_on": item.completedTimestamp,
            "last_activity": item.activityTimestamp,
            "last_seen_complete": item.lastSeenCompleteTimestamp,
            "category": item.category,
            "tags": item.tags,
            "save_path": item.savePath,
            "trackers": item.trackerURLs.map { ["announce": $0] },
            "site": siteLabel(for: item),
            "error_string": item.errorText,
            "force_start": item.forceStart,
            "auto_tmm": item.autoManaged,
            "super_seeding": item.superSeeding
        ]
    }

    private func siteCacheRow(_ item: SiteItem) -> [String: Any] {
        [
            "id": item.id,
            "site": item.siteKey,
            "nickname": item.name,
            "mirror": item.url,
            "rss": item.rss,
            "torrents": item.torrentsURL,
            "icon": item.iconURL,
            "available": item.enabled
        ]
    }

    private func websiteConfigCacheRow(_ value: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for key in ["name", "site", "nickname", "tracker", "url"] where value[key] != nil {
            result[key] = value[key]
        }
        return result
    }

    func exportTorrent(_ appState: AppState, torrent: TorrentItem) async -> ExportedTorrentFile? {
        guard !torrent.downloaderCategory.lowercased().contains("tr") else {
            appState.presentedError = "Transmission 不支持导出 .torrent 文件"
            return nil
        }
        do {
            let response = try await appState.download(
                APIPath.downloaderControl + "\(torrent.downloaderID)",
                method: .post,
                body: ["command": "export", "torrent_hash": torrent.torrentHash]
            )
            guard let data = decodedTorrentFile(response.data) else {
                throw APIError(statusCode: 0, message: "服务端未返回有效的 .torrent 文件")
            }
            let name = torrentFileName(response.fileName, fallback: torrent.name)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: [.atomic])
            return ExportedTorrentFile(url: url)
        } catch {
            appState.presentedError = error.localizedDescription
            return nil
        }
    }

    func siteLabel(for torrent: TorrentItem) -> String {
        derived.siteLabels[torrent.id] ?? resolvedTorrentSiteLabel(
            for: torrent,
            hostLabels: siteHostLabels,
            keyLabels: siteKeyLabels
        )
    }

    func control(
        _ appState: AppState,
        torrent: TorrentItem,
        command: String,
        deleteFilesWhenUnpreserved: Bool = false
    ) async {
        if command == "delete" {
            await deleteTorrents(
                appState,
                torrents: [torrent],
                deleteFilesWhenUnpreserved: deleteFilesWhenUnpreserved
            )
            return
        }
        let trCommand = command == "resume" ? "start_torrent" : "stop_torrent"
        await execute(appState, torrents: [torrent], qbCommand: command, trCommand: trCommand)
    }

    @discardableResult
    func execute(
        _ appState: AppState,
        torrents selected: [TorrentItem],
        qbCommand: String,
        trCommand: String,
        qbExtra: [String: Any] = [:],
        trExtra: [String: Any] = [:],
        reload: Bool = true,
        showsFeedback: Bool = true
    ) async -> Bool {
        if showsFeedback {
            let labels = downloadCommandLabels(qbCommand: qbCommand, trCommand: trCommand)
            return await appState.runManualTask(title: labels.title, successMessage: labels.success) {
                await self.execute(
                    appState,
                    torrents: selected,
                    qbCommand: qbCommand,
                    trCommand: trCommand,
                    qbExtra: qbExtra,
                    trExtra: trExtra,
                    reload: reload,
                    showsFeedback: false
                )
            }
        }
        let grouped = Dictionary(grouping: selected) { $0.downloaderID }
        var succeeded = true
        for (downloaderID, items) in grouped where downloaderID > 0 {
            let isTransmission = items.first?.downloaderCategory.lowercased().contains("tr") == true
            let hashList = items.map(\.torrentHash)
            var body: [String: Any] = isTransmission
                ? ["command": trCommand, "ids": hashList, "hashes": hashList]
                : ["command": qbCommand, "torrent_hashes": hashList, "hashes": hashList]
            for (key, value) in (isTransmission ? trExtra : qbExtra) { body[key] = value }
            if isTransmission, let deleteData = trExtra["delete_data"] as? Bool, body["delete_files"] == nil {
                body["delete_files"] = deleteData
            }
            let ok = await appState.perform(
                APIPath.downloaderControl + "\(downloaderID)",
                method: .post,
                body: body,
                showsFeedback: false
            )
            succeeded = succeeded && ok
        }
        if succeeded && reload { await load(appState) }
        return succeeded && appState.presentedError == nil
    }

    func deleteTorrents(
        _ appState: AppState,
        torrents selected: [TorrentItem],
        deleteFilesWhenUnpreserved: Bool
    ) async {
        _ = await appState.runManualTask(
            title: "正在删除下载任务",
            successMessage: "下载任务已删除"
        ) {
            await self.deleteTorrents(
                appState,
                torrents: selected,
                deleteFilesWhenUnpreserved: deleteFilesWhenUnpreserved,
                showsFeedback: false
            )
        }
    }

    private func deleteTorrents(
        _ appState: AppState,
        torrents selected: [TorrentItem],
        deleteFilesWhenUnpreserved: Bool,
        showsFeedback _: Bool
    ) async -> Bool {
        let deletingIDs = Set(selected.map(\.id))
        let withFiles = selected.filter {
            deleteFilesWhenUnpreserved && !hasOtherPreservingSameContent($0, deletingIDs: deletingIDs)
        }
        let withFilesIDs = Set(withFiles.map(\.id))
        let metadataOnly = selected.filter { !withFilesIDs.contains($0.id) }
        var succeeded = true
        if !metadataOnly.isEmpty {
            let result = await execute(
                appState,
                torrents: metadataOnly,
                qbCommand: "delete",
                trCommand: "remove_torrent",
                qbExtra: ["delete_files": false],
                trExtra: ["delete_data": false],
                reload: false,
                showsFeedback: false
            )
            succeeded = succeeded && result
        }
        if !withFiles.isEmpty {
            let result = await execute(
                appState,
                torrents: withFiles,
                qbCommand: "delete",
                trCommand: "remove_torrent",
                qbExtra: ["delete_files": true],
                trExtra: ["delete_data": true],
                reload: false,
                showsFeedback: false
            )
            succeeded = succeeded && result
        }
        if succeeded { await load(appState) }
        return succeeded && appState.presentedError == nil
    }

    private func hasOtherPreservingSameContent(_ target: TorrentItem, deletingIDs: Set<String>) -> Bool {
        let targetKey = normalizedContentKey(target)
        guard !targetKey.isEmpty else { return false }
        return torrents.contains { candidate in
            guard !deletingIDs.contains(candidate.id), normalizedContentKey(candidate) == targetKey else { return false }
            let state = candidate.status.lowercased()
            return candidate.progress >= 0.999 || state.contains("seed") || state.contains("upload")
                || state.contains("complete") || state.contains("finish") || state.contains("做种")
        }
    }

    private func normalizedContentKey(_ torrent: TorrentItem) -> String {
        let direct = torrent.raw.string("content_path", "contentPath")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let value = direct.isEmpty ? "\(torrent.savePath)/\(torrent.name)" : direct
        var normalized = value.replacingOccurrences(of: "\\", with: "/").trimmingCharacters(in: .whitespacesAndNewlines)
        while normalized.count > 1 && normalized.hasSuffix("/") { normalized.removeLast() }
        return normalized.lowercased()
    }

    @discardableResult
    func replaceTrackers(
        _ appState: AppState,
        torrents selected: [TorrentItem],
        tracker: String,
        showsFeedback: Bool = true
    ) async -> Bool {
        if showsFeedback {
            return await appState.runManualTask(title: "正在替换 Tracker", successMessage: "Tracker 已替换") {
                await self.replaceTrackers(
                    appState,
                    torrents: selected,
                    tracker: tracker,
                    showsFeedback: false
                )
            }
        }
        let grouped = Dictionary(grouping: selected.filter { !$0.downloaderCategory.lowercased().contains("tr") }) { $0.downloaderID }
        var succeeded = true
        for (downloaderID, items) in grouped where downloaderID > 0 {
            let ok = await appState.perform(
                APIPath.downloaderReplaceTrackers + "\(downloaderID)",
                method: .put,
                body: ["torrent_hashes": items.map(\.torrentHash), "new_tracker": tracker],
                showsFeedback: false
            )
            succeeded = succeeded && ok
        }
        if succeeded { await load(appState) }
        return succeeded && appState.presentedError == nil
    }

    private func downloadCommandLabels(qbCommand: String, trCommand: String) -> (title: String, success: String) {
        let command = "\(qbCommand) \(trCommand)".lowercased()
        if qbCommand == "edit_tracker" { return ("正在修改 Tracker", "Tracker 已修改") }
        if command.contains("resume") || command.contains("start") { return ("正在开始下载任务", "下载任务已开始") }
        if command.contains("pause") || command.contains("stop") { return ("正在暂停下载任务", "下载任务已暂停") }
        if command.contains("delete") || command.contains("remove") { return ("正在删除下载任务", "下载任务已删除") }
        if command.contains("recheck") || command.contains("verify") { return ("正在校验下载任务", "校验任务已提交") }
        if command.contains("announce") || command.contains("reannounce") { return ("正在汇报 Tracker", "汇报任务已提交") }
        return ("正在执行下载任务", "下载任务已完成")
    }

    func toggle(_ appState: AppState, downloader: DownloaderItem) async {
        var body = downloader.raw
        body["is_active"] = !downloader.enabled
        if await appState.perform("\(APIPath.downloaders)/\(downloader.id)", method: .put, body: body) {
            await load(appState)
        }
    }

    func toggleBrush(_ appState: AppState, downloader: DownloaderItem) async {
        var body = downloader.raw
        body["brush"] = !downloader.brush
        if await appState.perform("\(APIPath.downloaders)/\(downloader.id)", method: .put, body: body) {
            await load(appState)
        }
    }

    func remove(_ appState: AppState, downloader: DownloaderItem) async {
        if await appState.perform("\(APIPath.downloaders)/\(downloader.id)", method: .delete) {
            downloaders.removeAll { $0.id == downloader.id }
            torrents.removeAll { $0.downloaderID == downloader.id }
            if downloaderFilter == downloader.id { downloaderFilter = 0 }
            reconcileWatching(appState)
            scheduleCachePersistence(appState)
        }
    }

    func repeatTorrents(_ appState: AppState, downloader: DownloaderItem) async {
        _ = await appState.perform("\(APIPath.downloaderRepeat)/\(downloader.id)", method: .get)
    }

    func startWatching(
        _ appState: AppState,
        enabled: Bool,
        interval: Int,
        duration: Int
    ) {
        isViewActive = true
        updateRefreshConfiguration(
            appState,
            enabled: enabled,
            interval: interval,
            duration: duration
        )
        if refreshEnabled && !refreshPaused && !isWatching {
            beginWatching(appState)
        }
        scheduleCountRefresh(appState, force: true)
    }

    func stopWatching() {
        isViewActive = false
        cancelStatusRefreshes()
        stopActiveWatching(clearRemaining: true)
    }

    func suspendDataUpdatesForBackground() {
        cancelStatusRefreshes()
        // Pause the active-page countdown too. Background time must not permanently pause refreshing.
        stopActiveWatching(clearRemaining: true)
        recordAppLog(.info, "下载器进入后台，已停止实时连接和刷新倒计时")
    }

    func resumeDataUpdates(_ appState: AppState) {
        guard isViewActive, UIApplication.shared.applicationState != .background else { return }
        if refreshEnabled && !refreshPaused {
            beginWatching(appState)
            scheduleCountRefresh(appState, force: true)
            recordAppLog(.info, "下载器返回前台，正在恢复实时数据连接")
        } else {
            recordAppLog(.info, "下载器返回前台，保留暂停或关闭自动刷新的设置")
        }
    }

    private func cancelStatusRefreshes() {
        statusBootstrapTask?.cancel()
        statusBootstrapTask = nil
        statusBootstrapTaskID = nil
        countRefreshTask?.cancel()
        countRefreshTask = nil
        countRefreshTaskID = nil
    }

    func updateRefreshConfiguration(
        _ appState: AppState,
        enabled: Bool,
        interval: Int,
        duration: Int
    ) {
        let normalizedInterval = min(max(interval, DownloaderRefreshDefaults.range.lowerBound), DownloaderRefreshDefaults.range.upperBound)
        let normalizedDuration = min(max(duration, DownloaderRefreshDefaults.range.lowerBound), DownloaderRefreshDefaults.range.upperBound)
        let changed = refreshEnabled != enabled
            || refreshInterval != normalizedInterval
            || refreshDuration != normalizedDuration

        refreshEnabled = enabled
        refreshInterval = normalizedInterval
        refreshDuration = normalizedDuration
        guard isViewActive, changed else { return }

        if enabled && !refreshPaused {
            beginWatching(appState)
        } else {
            stopActiveWatching(clearRemaining: true)
        }
    }

    func toggleRefreshPause(_ appState: AppState) {
        guard refreshEnabled, isViewActive else { return }
        refreshPaused.toggle()
        if refreshPaused {
            stopActiveWatching(clearRemaining: true)
        } else {
            beginWatching(appState)
        }
    }

    private func beginWatching(_ appState: AppState) {
        stopActiveWatching(clearRemaining: false)
        guard isViewActive, refreshEnabled, !refreshPaused,
              UIApplication.shared.applicationState != .background else { return }
        statusBootstrapTask?.cancel()
        statusBootstrapTask = nil
        statusBootstrapTaskID = nil
        isWatching = true
        refreshDeadline = Date().addingTimeInterval(TimeInterval(refreshDuration * 60))
        reconcileWatching(appState)
        let duration = refreshDuration
        let reference = WeakReference(self)
        countdownTask = Task {
            do { try await Task.sleep(for: .seconds(duration * 60)) }
            catch { return }
            guard !Task.isCancelled, let model = reference.value, model.isWatching else { return }
            model.refreshPaused = true
            model.stopActiveWatching(clearRemaining: true)
        }
    }

    private static func fetchHTTPDownloaderSpeedEvent(_ appState: AppState) async -> [String: Any]? {
        do {
            let raw = try await appState.api(APIPath.downloaderStatusAll, timeoutInterval: 10)
            let rows = jsonRows(raw)
            guard !rows.isEmpty else { return nil }
            var mapped: [String: Any] = [:]
            for row in rows {
                if let id = row.int("id", "downloader_id", "downloaderId"), id > 0 {
                    mapped[String(id)] = row
                } else if let name = row.string("name"), !name.isEmpty {
                    mapped[name.lowercased()] = row
                }
            }
            return mapped.isEmpty ? nil : ["data": mapped]
        } catch {
            return nil
        }
    }

    private func scheduleStatusBootstrap(_ appState: AppState) {
        guard statusBootstrapTask == nil, !isWatching,
              UIApplication.shared.applicationState != .background else { return }
        let baseURL = appState.baseURL
        let token = appState.accessToken
        let preferHTTP = appState.isNewPToolsBackend
        let reference = WeakReference(self)
        let taskID = UUID()
        statusBootstrapTaskID = taskID
        statusBootstrapTask = Task {
            defer {
                if reference.value?.statusBootstrapTaskID == taskID {
                    reference.value?.statusBootstrapTask = nil
                    reference.value?.statusBootstrapTaskID = nil
                }
            }
            var event: [String: Any]?
            if preferHTTP {
                event = await Self.fetchHTTPDownloaderSpeedEvent(appState)
            } else {
                event = await withTaskGroup(of: DownloaderSpeedEventSnapshot.self) { group in
                    group.addTask {
                        do {
                            let stream = APIClient.shared.streamWebSocket(
                                baseURL: baseURL,
                                path: APIPath.downloaderSpeed,
                                token: token,
                                subscription: ["interval": 1]
                            )
                            for try await item in stream {
                                return DownloaderSpeedEventSnapshot(event: item)
                            }
                        } catch {
                            if !isRequestCancellation(error) {
                                recordAppLog(.warning, "下载器首帧状态读取失败：\(error.localizedDescription)")
                            }
                        }
                        return DownloaderSpeedEventSnapshot(event: nil)
                    }
                    group.addTask {
                        do { try await Task.sleep(for: .seconds(8)) }
                        catch { return DownloaderSpeedEventSnapshot(event: nil) }
                        return DownloaderSpeedEventSnapshot(event: nil)
                    }
                    let first = await group.next()?.event
                    group.cancelAll()
                    return first
                }
                if event == nil, !Task.isCancelled {
                    event = await Self.fetchHTTPDownloaderSpeedEvent(appState)
                }
            }
            guard let model = reference.value, !Task.isCancelled else { return }
            if let event { model.applyDownloaderSpeedEvent(event, appState: appState) }
        }
    }

    private func scheduleCountRefresh(_ appState: AppState, force: Bool = false) {
        guard countRefreshTask == nil, UIApplication.shared.applicationState != .background else { return }
        if !force,
           let lastCountRefreshAt,
           Date().timeIntervalSince(lastCountRefreshAt) < TimeInterval(max(5, refreshInterval)) {
            return
        }
        let reference = WeakReference(self)
        let taskID = UUID()
        countRefreshTaskID = taskID
        countRefreshTask = Task {
            defer {
                if reference.value?.countRefreshTaskID == taskID {
                    reference.value?.countRefreshTask = nil
                    reference.value?.countRefreshTaskID = nil
                }
            }
            if force {
                do { try await Task.sleep(for: .milliseconds(350)) }
                catch { return }
            }
            guard let model = reference.value, !Task.isCancelled else { return }
            // Counts belong to the real-time speed stream. Query main.status
            // only when that stream does not expose the required fields.
            let candidates = model.downloaders.filter { downloader in
                guard downloader.enabled else { return false }
                guard model.focusedDownloaderID == nil
                        || downloader.id == model.focusedDownloaderID else { return false }
                guard let live = model.liveStatus(for: downloader) else { return true }
                let liveStatus = model.reportedDownloaderStatus(live) ?? live
                return downloaderActiveMetricInt(liveStatus, category: downloader.category) == nil
                    || downloaderTotalMetricInt(liveStatus, category: downloader.category) == nil
            }
            guard !candidates.isEmpty else {
                model.lastCountRefreshAt = Date()
                return
            }
            for candidate in candidates {
                guard !Task.isCancelled else { break }
                do {
                    let raw = try await appState.api(
                        "\(APIPath.downloaderMain)\(candidate.id)",
                        timeoutInterval: downloaderIsTransmission(candidate.category) ? 15 : 12
                    )
                    guard !Task.isCancelled else { break }
                    let response = DownloaderCountResponse(value: raw)
                    let snapshotCounts = await Task.detached(priority: .utility) {
                        downloaderSnapshotCounts(response.value)
                    }.value
                    guard !Task.isCancelled else { return }
                    let receivedCounts = model.applyReportedDownloaderStatus(
                        raw,
                        snapshotCounts: snapshotCounts,
                        downloaderID: candidate.id,
                        appState: appState
                    )
                    if force, !receivedCounts {
                        recordAppLog(
                            .warning,
                            "下载器 \(candidate.id) 状态响应未返回 activeTorrentCount/torrentCount"
                        )
                    }
                } catch {
                    if !isRequestCancellation(error) {
                        recordAppLog(.warning, "下载器 \(candidate.id) 实时计数同步失败：\(error.localizedDescription)")
                    }
                }
            }
            if !Task.isCancelled { model.lastCountRefreshAt = Date() }
        }
    }

    private func applyReportedDownloaderStatus(
        _ raw: Any,
        snapshotCounts: DownloaderSnapshotCounts?,
        downloaderID: Int,
        appState: AppState
    ) -> Bool {
        guard let index = downloaders.firstIndex(where: { $0.id == downloaderID }) else { return false }
        let status = reportedDownloaderStatus(raw) ?? [:]
        let category = downloaders[index].category
        var hasLiveActive = false
        var hasLivePaused = false
        var hasLiveTotal = false
        if let live = liveStatus(for: downloaders[index]) {
            let liveStatus = reportedDownloaderStatus(live) ?? live
            hasLiveActive = downloaderActiveMetricInt(liveStatus, category: category) != nil
            hasLivePaused = downloaderPausedMetricInt(liveStatus, category: category) != nil
            hasLiveTotal = downloaderTotalMetricInt(liveStatus, category: category) != nil
            if hasLiveActive, hasLiveTotal {
                // The WebSocket may have arrived while this slower fallback
                // request was running. Never overwrite its newer counters.
                return true
            }
        }
        let active: Int? = hasLiveActive
            ? nil
            : (downloaderActiveMetricInt(status, category: category) ?? snapshotCounts?.active)
        let paused: Int? = hasLivePaused
            ? nil
            : (downloaderPausedMetricInt(status, category: category) ?? snapshotCounts?.paused)
        let total: Int? = hasLiveTotal
            ? nil
            : (downloaderTotalMetricInt(status, category: category) ?? snapshotCounts?.total)
        guard active != nil || paused != nil || total != nil else { return false }
        let current = downloaders[index]
        var values: [String: Any] = [:]
        if let active { values["activeTorrentCount"] = max(0, active) }
        if let paused { values["pausedTorrentCount"] = max(0, paused) }
        if let total { values["torrentCount"] = max(0, total) }
        let next = DownloaderItem(mergingDownloaderStatus(values, into: current.raw))
        guard next.activeTorrentCount != current.activeTorrentCount
                || next.pausedTorrentCount != current.pausedTorrentCount
                || next.totalTorrentCount != current.totalTorrentCount else { return true }
        recordAppLog(
            .debug,
            "下载器 \(downloaderID) 计数更新：活跃 \(current.activeTorrentCount)→\(next.activeTorrentCount)，总数 \(current.totalTorrentCount)→\(next.totalTorrentCount)"
        )
        downloaders[index] = next
        usingCachedData = false
        cachedAt = nil
        scheduleCachePersistence(appState)
        return true
    }

    private func reportedDownloaderStatus(_ raw: Any) -> [String: Any]? {
        guard let root = jsonDictionary(raw) else { return nil }
        return downloaderMetricContainer(root)
    }

    private func downloaderMetricContainer(
        _ dictionary: [String: Any],
        depth: Int = 0
    ) -> [String: Any]? {
        guard depth < 8 else { return nil }
        if downloaderTotalMetricInt(dictionary, category: "") != nil
            || downloaderActiveMetricInt(dictionary, category: "") != nil
            || downloaderPausedMetricInt(dictionary, category: "") != nil {
            return dictionary
        }
        let preferredKeys = [
            "data", "result", "info", "status", "server_state", "serverState",
            "current-stats", "currentStats"
        ]
        for key in preferredKeys {
            guard let nested = dictionary.dict(key),
                  let result = downloaderMetricContainer(nested, depth: depth + 1) else { continue }
            return result
        }
        return nil
    }

    private func stopActiveWatching(clearRemaining: Bool) {
        isWatching = false
        countdownTask?.cancel()
        countdownTask = nil
        speedWatchTask?.cancel()
        speedWatchTask = nil
        speedFlushTask?.cancel()
        speedFlushTask = nil
        lastSpeedPublication = nil
        speedWatchTaskID = nil
        downloaderWatchTasks.values.forEach { $0.cancel() }
        downloaderWatchTasks = [:]
        downloaderWatchTokens = [:]
        downloaderWatchSignatures = [:]
        torrentSnapshotSignatures = [:]
        socketConnections = []
        if clearRemaining { refreshDeadline = nil }
    }

    private func reconcileWatching(_ appState: AppState) {
        guard isWatching, UIApplication.shared.applicationState != .background else { return }
        if speedWatchTask == nil || speedWatchTask?.isCancelled == true {
            let reference = WeakReference(self)
            let taskID = UUID()
            speedWatchTaskID = taskID
            speedWatchTask = Task {
                await Self.watchDownloaderSpeeds(reference, appState: appState)
                guard reference.value?.speedWatchTaskID == taskID else { return }
                reference.value?.speedWatchTask = nil
                reference.value?.speedWatchTaskID = nil
            }
        }

        guard includesTorrentData else {
            downloaderWatchTasks.values.forEach { $0.cancel() }
            downloaderWatchTasks = [:]
            downloaderWatchTokens = [:]
            downloaderWatchSignatures = [:]
            torrentSnapshotSignatures = [:]
            socketConnections = []
            return
        }

        let enabledDownloaders = downloaders.filter {
            $0.enabled && (focusedDownloaderID == nil || $0.id == focusedDownloaderID)
        }
        let enabledIDs = Set(enabledDownloaders.map(\.id))
        for id in Set(downloaderWatchTasks.keys).subtracting(enabledIDs) {
            downloaderWatchTasks[id]?.cancel()
            downloaderWatchTasks[id] = nil
            downloaderWatchTokens[id] = nil
            downloaderWatchSignatures[id] = nil
            socketConnections.remove(id)
        }

        for downloader in enabledDownloaders {
            let signature = "\(downloader.id)|\(downloader.category)"
            guard downloaderWatchTasks[downloader.id] == nil
                    || downloaderWatchTasks[downloader.id]?.isCancelled == true
                    || downloaderWatchSignatures[downloader.id] != signature else { continue }
            downloaderWatchTasks[downloader.id]?.cancel()
            socketConnections.remove(downloader.id)
            let token = UUID()
            downloaderWatchTokens[downloader.id] = token
            downloaderWatchSignatures[downloader.id] = signature
            let reference = WeakReference(self)
            downloaderWatchTasks[downloader.id] = Task {
                await Self.watchDownloader(reference, appState: appState, downloader: downloader, token: token)
            }
        }
    }

    private static func watchDownloaderSpeeds(_ reference: WeakReference, appState: AppState) async {
        var useHTTPPolling = appState.isNewPToolsBackend
        var reconnectAttempt = 0
        var lastErrorMessage = ""
        var lastReconnectDelay = 0
        while reference.value?.isWatching == true && !Task.isCancelled {
            if useHTTPPolling {
                if let event = await fetchHTTPDownloaderSpeedEvent(appState),
                   reference.value?.isWatching == true, !Task.isCancelled {
                    reference.value?.applyDownloaderSpeedEvent(event, appState: appState)
                }
                let interval = max(2, DownloaderRefreshDefaults.speedInterval)
                do { try await Task.sleep(for: .seconds(interval)) }
                catch { return }
                continue
            }
            var receivedFrame = false
            do {
                let stream = APIClient.shared.streamWebSocket(
                    baseURL: appState.baseURL,
                    path: APIPath.downloaderSpeed,
                    token: try await appState.realtimeAccessToken(),
                    subscription: ["interval": DownloaderRefreshDefaults.speedInterval]
                )
                for try await event in stream {
                    guard reference.value?.isWatching == true, !Task.isCancelled else { return }
                    receivedFrame = true
                    reconnectAttempt = 0
                    lastErrorMessage = ""
                    lastReconnectDelay = 0
                    reference.value?.applyDownloaderSpeedEvent(event, appState: appState)
                }
            } catch {
                guard reference.value?.isWatching == true, !Task.isCancelled else { return }
                if isTerminalWebSocketError(error) {
                    useHTTPPolling = true
                    continue
                }
                let message = error.localizedDescription
                if message != lastErrorMessage {
                    recordAppLog(.warning, "下载器速度连接中断：\(message)")
                    lastErrorMessage = message
                }
                if !receivedFrame, let fallback = await fetchHTTPDownloaderSpeedEvent(appState) {
                    reference.value?.applyDownloaderSpeedEvent(fallback, appState: appState)
                    useHTTPPolling = true
                    continue
                }
            }
            guard reference.value?.isWatching == true, !Task.isCancelled else { return }
            if receivedFrame { reconnectAttempt = 0 }
            reconnectAttempt = min(reconnectAttempt + 1, 6)
            let delay = min(60, 1 << reconnectAttempt)
            if delay != lastReconnectDelay {
                recordAppLog(.warning, "下载器速度将在 \(delay) 秒后重连")
                lastReconnectDelay = delay
            }
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
        }
    }

    private func applyDownloaderSpeedEvent(_ event: [String: Any], appState: AppState) {
        let data = (event["data"] as? [String: Any]) ?? jsonPayloadDictionary(event) ?? [:]
        guard !data.isEmpty else { return }
        var liveByKey: [String: [String: Any]] = [:]
        for (key, value) in data {
            guard let value = value as? [String: Any] else { continue }
            liveByKey[normalizedDownloaderLiveKey(key)] = value
            let payload = value.dict("data") ?? value
            if let id = payload.int("downloader_id", "downloaderId", "id"), id > 0 {
                liveByKey[String(id)] = value
            }
        }
        guard !liveByKey.isEmpty else { return }
        // A frame may contain only the downloaders that changed. Keep the
        // previous entries, matching the Flutter provider's state merge, so a
        // partial frame cannot make another card appear frozen or offline.
        latestDownloaderSpeedValues.merge(liveByKey) { _, incoming in incoming }
        let now = speedClock.now
        if let lastSpeedPublication {
            let deadline = lastSpeedPublication.advanced(by: .seconds(1))
            if now < deadline {
                guard speedFlushTask == nil else { return }
                speedFlushTask = Task { [weak self] in
                    do { try await Task.sleep(until: deadline, clock: ContinuousClock()) }
                    catch { return }
                    guard let self, self.isWatching, !Task.isCancelled else { return }
                    self.speedFlushTask = nil
                    self.publishSpeedValues(appState)
                }
                return
            }
        }
        speedFlushTask?.cancel()
        speedFlushTask = nil
        publishSpeedValues(appState)
    }

    private func publishSpeedValues(_ appState: AppState) {
        lastSpeedPublication = speedClock.now
        applyLatestDownloaderSpeedValues(appState: appState)
        scheduleCountRefresh(appState)
    }

    private func applyLatestDownloaderSpeedValues(appState: AppState) {
        guard !latestDownloaderSpeedValues.isEmpty, !downloaders.isEmpty else { return }
        var updated = downloaders
        var changed = false
        var matchedLiveStatus = false
        for index in updated.indices {
            let downloader = updated[index]
            guard let live = liveStatus(for: downloader) else { continue }
            matchedLiveStatus = true
            var merged = downloader.raw
            // Match Flutter: the speed WebSocket is authoritative for live
            // speeds and exact counters. Preserve only fields omitted by the
            // current frame, never overwrite counters that are present.
            merged["status"] = live
            let liveStatus = reportedDownloaderStatus(live) ?? live
            var preservedCounts: [String: Any] = [:]
            if downloaderActiveMetricInt(liveStatus, category: downloader.category) == nil {
                preservedCounts["activeTorrentCount"] = downloader.activeTorrentCount
            }
            if downloaderPausedMetricInt(liveStatus, category: downloader.category) == nil {
                preservedCounts["pausedTorrentCount"] = downloader.pausedTorrentCount
            }
            if downloaderTotalMetricInt(liveStatus, category: downloader.category) == nil {
                preservedCounts["torrentCount"] = downloader.totalTorrentCount
            }
            if !preservedCounts.isEmpty {
                merged = mergingDownloaderStatus(preservedCounts, into: merged)
            }
            let next = DownloaderItem(merged)
            if next.activeTorrentCount != downloader.activeTorrentCount
                || next.pausedTorrentCount != downloader.pausedTorrentCount
                || next.totalTorrentCount != downloader.totalTorrentCount {
                recordAppLog(
                    .debug,
                    "下载器 \(downloader.id) 实时计数更新：活跃 \(downloader.activeTorrentCount)→\(next.activeTorrentCount)，暂停 \(downloader.pausedTorrentCount)→\(next.pausedTorrentCount)，总数 \(downloader.totalTorrentCount)→\(next.totalTorrentCount)"
                )
            }
            guard downloaderLiveSignature(next) != downloaderLiveSignature(downloader) else { continue }
            updated[index] = next
            changed = true
        }
        if matchedLiveStatus, !includesTorrentData {
            if usingCachedData { usingCachedData = false }
            if cachedAt != nil { cachedAt = nil }
        }
        if matchedLiveStatus {
            appendSpeedSample(from: changed ? updated : downloaders)
        }
        guard changed else { return }
        downloaders = updated
        scheduleCachePersistence(appState)
    }

    private func liveStatus(for downloader: DownloaderItem) -> [String: Any]? {
        let categoryAliases = downloaderIsTransmission(downloader.category)
            ? [downloader.category, "Tr", "Transmission"]
            : [downloader.category, "Qb", "qBittorrent"]
        var keys = categoryAliases.map {
            normalizedDownloaderLiveKey("\(downloader.name)-\(downloader.id)-\($0)")
        }
        if let explicitKey = downloader.raw.string("wsKey", "ws_key", "websocketKey", "websocket_key") {
            keys.insert(normalizedDownloaderLiveKey(explicitKey), at: 0)
        }
        keys.append(String(downloader.id))
        for key in keys {
            if let value = latestDownloaderSpeedValues[key] { return value }
        }
        let idSegment = "-\(downloader.id)-"
        if let matched = latestDownloaderSpeedValues.first(where: { key, _ in
            key.contains(idSegment)
                || key.split(separator: "-").contains { String($0) == String(downloader.id) }
        }) {
            return matched.value
        }
        return nil
    }

    private func normalizedDownloaderLiveKey(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func decodeTorrentSnapshotOffMain(
        _ rawPayload: Any,
        downloaderID: Int,
        downloaderCategory: String
    ) async -> DecodedTorrentSnapshot? {
        let update = TorrentRawResponse(value: rawPayload)
        let worker = Task.detached(priority: .utility) { () -> DecodedTorrentSnapshot? in
            guard !Task.isCancelled,
                  let items = decodeTorrentItems(
                    from: update.value, downloaderID: downloaderID, downloaderCategory: downloaderCategory
                  ) else {
                return nil
            }
            let root = jsonDictionary(update.value) ?? [:]
            let declaredTotal = downloaderTotalMetricInt(root, category: downloaderCategory)
            let isComplete = declaredTotal.map { $0 > 0 && Set(items.map(\.id)).count == $0 } ?? false
            var hasher = Hasher()
            hasher.combine(items.count)
            hasher.combine(isComplete)
            for item in items {
                guard !Task.isCancelled else { return nil }
                hasher.combine(item.id)
                hasher.combine(item.name)
                hasher.combine(item.subtitle)
                hasher.combine(item.status)
                hasher.combine(item.progress)
                hasher.combine(item.uploadSpeed)
                hasher.combine(item.downloadSpeed)
                hasher.combine(item.ratio)
                hasher.combine(item.queuePosition)
                hasher.combine(item.seedCount)
                hasher.combine(item.peerCount)
                hasher.combine(item.remaining)
                hasher.combine(item.downloadLimit)
                hasher.combine(item.uploadLimit)
                hasher.combine(item.ratioLimit)
                hasher.combine(item.addedTimestamp)
                hasher.combine(item.completedTimestamp)
                hasher.combine(item.activityTimestamp)
                hasher.combine(item.lastSeenCompleteTimestamp)
                hasher.combine(item.category)
                hasher.combine(item.tags)
                hasher.combine(item.savePath)
                hasher.combine(item.trackerURLs)
                hasher.combine(item.downloaded)
                hasher.combine(item.uploaded)
                hasher.combine(item.errorText)
            }
            return DecodedTorrentSnapshot(items: items, signature: hasher.finalize(), isComplete: isComplete)
        }
        return await withTaskCancellationHandler(
            operation: { await worker.value },
            onCancel: { worker.cancel() }
        )
    }

    private static func watchDownloader(
        _ reference: WeakReference,
        appState: AppState,
        downloader: DownloaderItem,
        token: UUID
    ) async {
        defer {
            if reference.value?.downloaderWatchTokens[downloader.id] == token {
                reference.value?.downloaderWatchTasks[downloader.id] = nil
                reference.value?.downloaderWatchTokens[downloader.id] = nil
                reference.value?.downloaderWatchSignatures[downloader.id] = nil
                reference.value?.socketConnections.remove(downloader.id)
            }
        }
        var useHTTPPolling = appState.isNewPToolsBackend
        var reconnectAttempt = 0
        var lastErrorMessage = ""
        var lastReconnectDelay = 0
        while reference.value?.isCurrentWatch(downloader.id, token: token) == true && !Task.isCancelled {
            if useHTTPPolling {
                let pollInterval = max(3, reference.value?.refreshInterval ?? DownloaderRefreshDefaults.interval)
                do { try await Task.sleep(for: .seconds(pollInterval)) }
                catch { return }
                guard reference.value?.isCurrentWatch(downloader.id, token: token) == true,
                      !Task.isCancelled else { return }
                do {
                    let main = try await appState.api(
                        "\(APIPath.downloaderMain)\(downloader.id)",
                        timeoutInterval: 15
                    )
                    guard reference.value?.isCurrentWatch(downloader.id, token: token) == true,
                          !Task.isCancelled else { return }
                    if let snapshot = await decodeTorrentSnapshotOffMain(
                        main,
                        downloaderID: downloader.id,
                        downloaderCategory: downloader.category
                    ) {
                        guard reference.value?.isCurrentWatch(downloader.id, token: token) == true,
                              !Task.isCancelled else { return }
                        reference.value?.socketConnections.insert(downloader.id)
                        reference.value?.applyTorrentSnapshot(
                            snapshot,
                            downloaderID: downloader.id,
                            appState: appState
                        )
                    }
                } catch {
                    if !isRequestCancellation(error) {
                        reference.value?.socketConnections.remove(downloader.id)
                    }
                }
                continue
            }
            do {
                let stream = APIClient.shared.streamWebSocket(
                    baseURL: appState.baseURL,
                    path: APIPath.downloaderTorrents,
                    token: try await appState.realtimeAccessToken(),
                    subscription: [
                        "downloader_id": downloader.id,
                        "interval": reference.value?.refreshInterval ?? DownloaderRefreshDefaults.interval
                    ]
                )
                var receivedFrame = false
                for try await event in stream {
                    guard reference.value?.isCurrentWatch(downloader.id, token: token) == true,
                          !Task.isCancelled else { return }
                    if !receivedFrame {
                        receivedFrame = true
                        reconnectAttempt = 0
                        lastErrorMessage = ""
                        lastReconnectDelay = 0
                        reference.value?.socketConnections.insert(downloader.id)
                    }
                    let payload = jsonPayloadDictionary(event) ?? event
                    let snapshotKeys = ["torrents", "items", "list", "rows", "records", "data"]
                    let hasExplicitSnapshot = snapshotKeys.contains { payload[$0] != nil }
                    let directRows = payload.values.compactMap { $0 as? [String: Any] }
                    let looksLikeDirectSnapshot = !payload.isEmpty
                        && directRows.count == payload.count
                        && directRows.contains { row in
                            row["name"] != nil || row["hash"] != nil || row["state"] != nil
                        }
                    guard hasExplicitSnapshot || looksLikeDirectSnapshot else { continue }
                    let snapshot = await decodeTorrentSnapshotOffMain(
                        payload,
                        downloaderID: downloader.id,
                        downloaderCategory: downloader.category
                    )
                    guard !Task.isCancelled,
                          reference.value?.isCurrentWatch(downloader.id, token: token) == true else { return }
                    guard let snapshot else { continue }
                    reference.value?.applyTorrentSnapshot(
                        snapshot,
                        downloaderID: downloader.id,
                        appState: appState
                    )
                }
                if reference.value?.isCurrentWatch(downloader.id, token: token) == true {
                    reference.value?.socketConnections.remove(downloader.id)
                }
            } catch {
                guard !Task.isCancelled else { return }
                if isTerminalWebSocketError(error) {
                    useHTTPPolling = true
                    continue
                }
                if reference.value?.isCurrentWatch(downloader.id, token: token) == true {
                    reference.value?.socketConnections.remove(downloader.id)
                    let message = error.localizedDescription
                    if message != lastErrorMessage {
                        recordAppLog(.warning, "\(downloader.name) 实时任务连接中断：\(message)")
                        lastErrorMessage = message
                    }
                }
                if reconnectAttempt >= 1 {
                    useHTTPPolling = true
                    continue
                }
            }
            if reference.value?.isCurrentWatch(downloader.id, token: token) == true, !Task.isCancelled {
                reconnectAttempt = min(reconnectAttempt + 1, 6)
                let delay = min(60, 1 << reconnectAttempt)
                if delay != lastReconnectDelay {
                    recordAppLog(.warning, "\(downloader.name) 将在 \(delay) 秒后重连")
                    lastReconnectDelay = delay
                }
                do { try await Task.sleep(for: .seconds(delay)) }
                catch { return }
            }
        }
    }

    private func applyTorrentSnapshot(
        _ snapshot: DecodedTorrentSnapshot,
        downloaderID: Int,
        appState: AppState
    ) {
        guard !snapshot.items.isEmpty else { return }
        if torrentLoadError != nil { torrentLoadError = nil }
        guard torrentSnapshotSignatures[downloaderID] != snapshot.signature else { return }
        torrentSnapshotSignatures[downloaderID] = snapshot.signature
        let previousByID = Dictionary(
            torrents.lazy
                .filter { $0.downloaderID == downloaderID }
                .map { ($0.id, $0) },
            uniquingKeysWith: { current, _ in current }
        )
        var seen = Set<String>()
        let mergedIncoming = snapshot.items.compactMap { item -> TorrentItem? in
            guard seen.insert(item.id).inserted else { return nil }
            return mergingTorrentSnapshotMetrics(item, previous: previousByID[item.id])
        }
        var updated = torrents.filter { item in
            item.downloaderID != downloaderID || (!snapshot.isComplete && !seen.contains(item.id))
        }
        updated.append(contentsOf: mergedIncoming)
        torrents = updated
        scheduleCachePersistence(appState)
    }

    private func isCurrentWatch(_ downloaderID: Int, token: UUID) -> Bool {
        isWatching && downloaderWatchTokens[downloaderID] == token
    }

    private func downloaderLiveSignature(_ item: DownloaderItem) -> Int {
        var hasher = Hasher()
        hasher.combine(item.uploadSpeed)
        hasher.combine(item.downloadSpeed)
        hasher.combine(item.activeTorrentCount)
        hasher.combine(item.pausedTorrentCount)
        hasher.combine(item.totalTorrentCount)
        hasher.combine(item.freeSpace)
        hasher.combine(item.uploadedSession)
        hasher.combine(item.downloadedSession)
        hasher.combine(item.uploadLimit)
        hasher.combine(item.downloadLimit)
        hasher.combine(item.alternativeSpeedEnabled)
        hasher.combine(item.connectionStatus)
        hasher.combine(item.version)
        hasher.combine(item.hasLiveStatus)
        return hasher.finalize()
    }

    private func appendSpeedSample(from items: [DownloaderItem]) {
        let now = Date()
        if let lastSpeedSampleAt,
           now.timeIntervalSince(lastSpeedSampleAt) < TimeInterval(DownloaderRefreshDefaults.speedInterval) {
            return
        }
        let enabled = items.filter(\.enabled)
        speedHistory.append(DownloaderSpeedSample(
            date: now,
            download: enabled.reduce(0) { $0 + max(0, $1.downloadSpeed) },
            upload: enabled.reduce(0) { $0 + max(0, $1.uploadSpeed) }
        ))
        if speedHistory.count > 48 {
            speedHistory.removeFirst(speedHistory.count - 48)
        }
        lastSpeedSampleAt = now
    }

}

private enum DownloaderToolMode: String {
    case connection
    case categories
    case tags

    var title: String {
        switch self {
        case .connection: "连接检查"
        case .categories: "分类管理"
        case .tags: "标签管理"
        }
    }
}

private struct DownloaderToolPresentation: Identifiable {
    let downloader: DownloaderItem
    let mode: DownloaderToolMode
    var id: String { "\(downloader.id)-\(mode.rawValue)" }
}

private struct DownloaderFleetOverview: View {
    let downloaders: [DownloaderItem]
    let history: [DownloaderSpeedSample]

    private var enabled: [DownloaderItem] { downloaders.filter(\.enabled) }
    private var onlineCount: Int {
        enabled.filter { item in
            let state = item.connectionStatus.lowercased()
            return item.hasLiveStatus && !state.contains("disconnected") && !state.contains("offline")
        }.count
    }
    private var activeCount: Int { enabled.reduce(0) { $0 + $1.activeTorrentCount } }
    private var totalCount: Int { enabled.reduce(0) { $0 + $1.totalTorrentCount } }
    private var downloadSpeed: Double { enabled.reduce(0) { $0 + $1.downloadSpeed } }
    private var uploadSpeed: Double { enabled.reduce(0) { $0 + $1.uploadSpeed } }
    private var chartMaximum: Double {
        max(1, history.reduce(0) { max($0, max($1.download, $1.upload)) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text("传输中心")
                    .font(.subheadline.weight(.semibold))
                Text("\(onlineCount)/\(enabled.count) 在线")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    fleetSpeed("arrow.down", value: formatSpeed(downloadSpeed), color: HarvestTheme.blue)
                    fleetSpeed("arrow.up", value: formatSpeed(uploadSpeed), color: HarvestTheme.green)
                }
            }

            HStack(spacing: 5) {
                fleetMetric("在线", value: "\(onlineCount)", icon: "network", color: HarvestTheme.green)
                fleetMetric("活跃", value: "\(activeCount)", icon: "bolt.fill", color: HarvestTheme.amber)
                fleetMetric("任务", value: "\(totalCount)", icon: "square.stack.3d.up.fill", color: HarvestTheme.blue)
                fleetMetric("客户端", value: "\(downloaders.count)", icon: "externaldrive.fill", color: HarvestTheme.purple)
            }

            if history.count > 1 {
                Chart(history) { sample in
                    AreaMark(
                        x: .value("时间", sample.date),
                        y: .value("下载", sample.download)
                    )
                    .foregroundStyle(HarvestTheme.blue.opacity(0.10))
                    .interpolationMethod(.catmullRom)
                    LineMark(
                        x: .value("时间", sample.date),
                        y: .value("下载", sample.download),
                        series: .value("方向", "下载")
                    )
                    .foregroundStyle(HarvestTheme.blue)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.catmullRom)
                    LineMark(
                        x: .value("时间", sample.date),
                        y: .value("上传", sample.upload),
                        series: .value("方向", "上传")
                    )
                    .foregroundStyle(HarvestTheme.green)
                    .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.catmullRom)
                }
                .chartYScale(domain: 0...chartMaximum)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartLegend(.hidden)
                .frame(height: 34)
                .accessibilityLabel("下载器实时速度趋势")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 0.75)
        }
        .padding(.horizontal, 16)
    }

    private func fleetSpeed(_ icon: String, value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(value).monospacedDigit()
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }

    private func fleetMetric(_ label: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.caption.weight(.bold).monospacedDigit())
            Text(label)
                .font(.system(size: 8))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .center)
        .padding(.horizontal, 4)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct DownloadsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var model = DownloadsViewModel(includesTorrentData: false)
    @AppStorage(DownloaderRefreshDefaults.enabledKey) private var refreshEnabled = true
    @AppStorage(DownloaderRefreshDefaults.intervalKey) private var refreshInterval = DownloaderRefreshDefaults.interval
    @AppStorage(DownloaderRefreshDefaults.durationKey) private var refreshDuration = DownloaderRefreshDefaults.duration
    @State private var showAddTorrent = false
    @State private var addTorrentDownloaderID = 0
    @State private var showAddDownloader = false
    @State private var torrentListDownloader: DownloaderItem?
    @State private var editingDownloader: DownloaderItem?
    @State private var settingsDownloader: DownloaderItem?
    @State private var rssManagerDownloader: DownloaderItem?
    @State private var speedSettingsDownloader: DownloaderItem?
    @State private var toolPresentation: DownloaderToolPresentation?
    @State private var deletingDownloader: DownloaderItem?
    @State private var repeatingDownloader: DownloaderItem?
    @State private var showRefreshSettings = false
    @State private var showTrackerDomainReplacement = false

    var body: some View {
        ScrollView {
            if model.isLoading { LoadingState() }
            else {
                LazyVStack(spacing: 8) {
                    if !model.downloaders.isEmpty {
                        DownloaderFleetOverview(
                            downloaders: model.downloaders,
                            history: model.speedHistory
                        )
                    }
                    downloaderListHeader
                    if model.downloaders.isEmpty {
                        EmptyState(
                            icon: "externaldrive.badge.plus",
                            title: "暂无下载器",
                            detail: "添加下载器后，这里会显示连接状态、速度和空间信息。",
                            actionTitle: "添加下载器"
                        ) {
                            showAddDownloader = true
                        }
                        .frame(minHeight: 260)
                    } else {
                        LazyVStack(spacing: 6) {
                            ForEach(model.downloaders) { downloader in
                                DownloaderCard(
                                    item: downloader,
                                    onOpenTorrents: { torrentListDownloader = downloader },
                                    onAddTorrent: {
                                        addTorrentDownloaderID = downloader.id
                                        showAddTorrent = true
                                    },
                                    onEdit: { editingDownloader = downloader },
                                    onSettings: { settingsDownloader = downloader },
                                    onRSS: { rssManagerDownloader = downloader },
                                    onSpeedSettings: { speedSettingsDownloader = downloader },
                                    onConnection: {
                                        toolPresentation = DownloaderToolPresentation(downloader: downloader, mode: .connection)
                                    },
                                    onCategories: {
                                        toolPresentation = DownloaderToolPresentation(downloader: downloader, mode: .categories)
                                    },
                                    onTags: {
                                        toolPresentation = DownloaderToolPresentation(downloader: downloader, mode: .tags)
                                    },
                                    onToggle: { Task { await model.toggle(appState, downloader: downloader) } },
                                    onToggleBrush: { Task { await model.toggleBrush(appState, downloader: downloader) } },
                                    onRepeat: { repeatingDownloader = downloader },
                                    onDelete: { deletingDownloader = downloader }
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }.padding(.vertical, 6)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable { await model.load(appState) }
        .navigationTitle("下载")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { Task { await refreshDownloaders() } } label: {
                    Image(systemName: "arrow.clockwise")
                        .symbolRenderingMode(.hierarchical)
                }
                .accessibilityLabel("刷新下载器")
                .help("刷新下载器")
                Button { model.toggleRefreshPause(appState) } label: {
                    Image(systemName: model.refreshPaused ? "play.fill" : "pause.fill")
                        .symbolRenderingMode(.hierarchical)
                }
                .disabled(!model.refreshEnabled)
                .accessibilityLabel(model.refreshPaused ? "恢复自动刷新" : "暂停自动刷新")
                .help(model.refreshPaused ? "恢复自动刷新" : "暂停自动刷新")
                Menu {
                    Button { showRefreshSettings = true } label: { Label("刷新设置", systemImage: "gearshape") }
                    Button { showAddDownloader = true } label: { Label("添加下载器", systemImage: "externaldrive.badge.plus") }
                    Button { showTrackerDomainReplacement = true } label: {
                        Label("批量替换 Tracker 域名", systemImage: "arrow.left.arrow.right")
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("下载器操作")
            }
        }
        .task {
            if model.isLoading, appState.beginInitialPageLoad("downloads") {
                await model.load(appState)
                appState.finishInitialPageLoad("downloads", success: !Task.isCancelled)
            }
            guard !Task.isCancelled else { return }
            do { try await Task.sleep(for: .milliseconds(180)) }
            catch { return }
            model.startWatching(
                appState,
                enabled: refreshEnabled,
                interval: refreshInterval,
                duration: refreshDuration
            )
        }
        .onDisappear { model.stopWatching() }
        .recoverDataAfterBackground {
            model.suspendDataUpdatesForBackground()
        } onResume: { _ in
            model.resumeDataUpdates(appState)
        }
        .onChange(of: refreshEnabled) { _, _ in synchronizeRefreshSettings() }
        .onChange(of: refreshInterval) { _, _ in synchronizeRefreshSettings() }
        .onChange(of: refreshDuration) { _, _ in synchronizeRefreshSettings() }
        .sheet(isPresented: $showAddTorrent) {
            AddTorrentSheet(
                downloaders: model.downloaders,
                initialDownloaderID: addTorrentDownloaderID > 0 ? addTorrentDownloaderID : nil,
                onSaved: { await model.load(appState) }
            )
            .environmentObject(appState)
        }
        .sheet(isPresented: $showAddDownloader) {
            DownloaderEditorSheet { await model.load(appState) }
                .environmentObject(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $torrentListDownloader) { downloader in
            NavigationStack {
                TorrentListView(initialDownloader: downloader)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { torrentListDownloader = nil }
                        }
                    }
            }
            .environmentObject(appState)
        }
        .sheet(item: $editingDownloader) { downloader in
            DownloaderEditorSheet(downloader: downloader) { await model.load(appState) }
                .environmentObject(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $settingsDownloader) { downloader in
            DownloaderSettingsSheet(downloader: downloader)
                .environmentObject(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $rssManagerDownloader) { downloader in
            NavigationStack {
                QBRSSManagementView(initialDownloaderID: downloader.id)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { rssManagerDownloader = nil } } }
            }
            .environmentObject(appState)
            .presentationDetents([.large])
        }
        .sheet(item: $speedSettingsDownloader) { downloader in
            DownloaderSettingsSheet(
                downloader: downloader,
                initialSection: downloaderIsTransmission(downloader.category) ? "带宽设置" : "速度"
            )
            .environmentObject(appState)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $toolPresentation) { presentation in
            DownloaderToolsSheet(downloader: presentation.downloader, mode: presentation.mode)
                .environmentObject(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showRefreshSettings) {
            DownloaderRefreshSettingsSheet(
                enabled: $refreshEnabled,
                interval: $refreshInterval,
                duration: $refreshDuration
            )
        }
        .sheet(isPresented: $showTrackerDomainReplacement) {
            TrackerDomainReplaceSheet(downloaders: model.downloaders)
                .environmentObject(appState)
                .presentationDetents([.large])
        }
        .confirmationDialog(
            "确定删除下载器「\(deletingDownloader?.name ?? "")」？",
            isPresented: Binding(get: { deletingDownloader != nil }, set: { if !$0 { deletingDownloader = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除下载器", role: .destructive) {
                guard let downloader = deletingDownloader else { return }
                deletingDownloader = nil
                Task { await model.remove(appState, downloader: downloader) }
            }
            Button("取消", role: .cancel) { deletingDownloader = nil }
        } message: {
            Text("此操作不会删除下载器中的种子数据。")
        }
        .confirmationDialog(
            "确定让下载器「\(repeatingDownloader?.name ?? "")」执行辅种？",
            isPresented: Binding(get: { repeatingDownloader != nil }, set: { if !$0 { repeatingDownloader = nil } }),
            titleVisibility: .visible
        ) {
            Button("执行辅种") {
                guard let downloader = repeatingDownloader else { return }
                repeatingDownloader = nil
                Task { await model.repeatTorrents(appState, downloader: downloader) }
            }
            Button("取消", role: .cancel) { repeatingDownloader = nil }
        }
    }

    private var downloaderListHeader: some View {
        HStack(spacing: 6) {
            Label("下载器", systemImage: "externaldrive.fill")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Button { showAddDownloader = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HarvestTheme.blue)
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .overlay {
                Circle()
                    .stroke(Color.white.opacity(0.58), lineWidth: 0.8)
            }
            .shadow(color: Color.black.opacity(0.10), radius: 7, y: 2)
            .accessibilityLabel("增加下载器")
            .help("增加下载器")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 34)
    }

    private func synchronizeRefreshSettings() {
        model.updateRefreshConfiguration(
            appState,
            enabled: refreshEnabled,
            interval: refreshInterval,
            duration: refreshDuration
        )
    }

    @MainActor private func refreshDownloaders() async {
        await appState.runManualRefresh(title: "正在刷新下载器", successMessage: "下载器已更新") {
            await model.load(appState)
        }
    }
}

struct DownloaderRefreshSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var enabled: Bool
    @Binding var interval: Int
    @Binding var duration: Int

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("自动刷新数据", isOn: $enabled)
                } footer: {
                    Text("实时速度固定每 2 秒更新；关闭后停止下载器状态和速度连接。")
                }

                if enabled {
                    Section {
                        refreshSlider(value: $interval, unit: "秒")
                    } header: {
                        Text("种子列表刷新间隔")
                    } footer: {
                        Text("仅控制种子全量列表，默认 5 秒；实时速度始终每 2 秒更新。")
                    }
                    Section {
                        refreshSlider(value: $duration, unit: "分钟")
                    } header: {
                        Text("自动停止")
                    } footer: {
                        Text("到达设定时长后自动暂停，可在下载页手动恢复。")
                    }
                }
            }
            .navigationTitle("刷新设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private func refreshSlider(value: Binding<Int>, unit: String) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text("1 \(unit)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(value.wrappedValue) \(unit)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Spacer()
                Text("60 \(unit)").font(.caption).foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(
                    get: { Double(value.wrappedValue) },
                    set: { value.wrappedValue = Int($0.rounded()) }
                ),
                in: Double(DownloaderRefreshDefaults.range.lowerBound)...Double(DownloaderRefreshDefaults.range.upperBound),
                step: 1
            )
        }
        .padding(.vertical, 4)
    }
}

struct TorrentFilterSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: DownloadsViewModel
    var lockedDownloaderID: Int?

    private var activeUserFilterCount: Int {
        max(0, model.activeFilterCount - (model.downloaderFilter == lockedDownloaderID ? 1 : 0))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("范围") {
                    Picker("状态", selection: $model.filter) {
                        ForEach(model.statusFilters, id: \.self) { Text($0).tag($0) }
                    }
                    if lockedDownloaderID == nil {
                        Picker("下载器", selection: $model.downloaderFilter) {
                            Text("全部下载器").tag(0)
                            ForEach(model.downloaders) { Text($0.name).tag($0.id) }
                        }
                    }
                    if !model.availableCategories.isEmpty {
                        Picker("分类", selection: $model.categoryFilter) {
                            Text("全部分类").tag("")
                            ForEach(model.availableCategories, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    if !model.availableSites.isEmpty {
                        Picker("站点", selection: $model.siteFilter) {
                            Text("全部站点").tag("")
                            ForEach(model.availableSites, id: \.self) { site in
                                Text(privacyMaskedText(site, enabled: appState.privacyMode)).tag(site)
                            }
                        }
                    }
                }

                if !model.availableTags.isEmpty {
                    Section("标签") {
                        ForEach(model.availableTags, id: \.self) { tag in
                            Toggle(tag, isOn: Binding(
                                get: { model.tagFilters.contains(tag) },
                                set: { selected in
                                    if selected { model.tagFilters.insert(tag) }
                                    else { model.tagFilters.remove(tag) }
                                }
                            ))
                        }
                    }
                }

                Section("排序") {
                    Picker("字段", selection: $model.sortField) {
                        ForEach(TorrentSortField.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("方向", selection: $model.sortAscending) {
                        Text("升序").tag(true)
                        Text("降序").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("筛选与排序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("重置") {
                        model.resetFilters()
                        if let lockedDownloaderID {
                            model.downloaderFilter = lockedDownloaderID
                        }
                    }
                    .disabled(activeUserFilterCount == 0)
                }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }
}

struct CompactFlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .greatestFiniteMagnitude
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var contentWidth: CGFloat = 0
        var contentHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let nextWidth = rowWidth == 0 ? size.width : rowWidth + spacing + size.width
            if rowWidth > 0 && nextWidth > maxWidth {
                contentWidth = max(contentWidth, rowWidth)
                contentHeight += rowHeight + spacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = nextWidth
                rowHeight = max(rowHeight, size.height)
            }
        }
        contentWidth = max(contentWidth, rowWidth)
        contentHeight += rowHeight
        return CGSize(width: min(maxWidth, contentWidth), height: contentHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private struct DownloaderBrandIcon: View {
    let category: String
    let size: CGFloat

    private var assetName: String {
        downloaderIsTransmission(category) ? "DownloaderTransmission" : "DownloaderQB"
    }

    var body: some View {
        Image(assetName)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct DownloaderIdentityRow: View {
    let downloader: DownloaderItem
    var showsChevron = false
    var compact = false

    private var isTransmission: Bool { downloaderIsTransmission(downloader.category) }
    private var typeName: String { isTransmission ? "Transmission" : "qBittorrent" }
    private var detailText: String {
        let address = downloaderDisplayAddress(downloader)
        guard !address.isEmpty else { return typeName }
        return "\(typeName) · \(address)"
    }

    var body: some View {
        HStack(spacing: compact ? 9 : 12) {
            DownloaderBrandIcon(category: downloader.category, size: compact ? 36 : 44)
            VStack(alignment: .leading, spacing: compact ? 2 : 3) {
                HStack(spacing: 7) {
                    Text(downloader.name)
                        .font(compact ? Font.subheadline.weight(.semibold) : Font.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                    if downloader.main {
                        Text("主下载器")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(HarvestTheme.amber)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(HarvestTheme.amber.opacity(0.11), in: Capsule())
                    }
                }
                Text(detailText)
                    .font(compact ? .caption : .subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            Spacer(minLength: compact ? 4 : 8)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(minHeight: compact ? 38 : 44)
        .contentShape(Rectangle())
    }
}

struct DownloaderSelectionSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let onSelect: (DownloaderItem, [DownloaderItem]) -> Void
    @State private var downloaders: [DownloaderItem]
    @State private var isLoading: Bool
    @State private var loadError = ""

    init(
        downloaders: [DownloaderItem] = [],
        onSelect: @escaping (DownloaderItem, [DownloaderItem]) -> Void
    ) {
        let enabled = downloaders.filter(\.enabled)
        self.onSelect = onSelect
        _downloaders = State(initialValue: enabled)
        _isLoading = State(initialValue: enabled.isEmpty)
    }

    private var orderedDownloaders: [DownloaderItem] {
        downloaders.sorted { left, right in
            if left.main != right.main { return left.main }
            if left.sortID != right.sortID { return left.sortID < right.sortID }
            return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large).tint(HarvestTheme.blue)
                        Text("正在读取下载器")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if orderedDownloaders.isEmpty {
                    ContentUnavailableView {
                        Label("没有可用下载器", systemImage: "externaldrive.badge.xmark")
                    } description: {
                        Text(loadError.isEmpty ? "请先在下载页面添加并启用下载器" : loadError)
                    } actions: {
                        Button("重新加载") { Task { await loadDownloaders() } }
                            .buttonStyle(.borderedProminent)
                            .tint(HarvestTheme.blue)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(orderedDownloaders) { downloader in
                                Button {
                                    onSelect(downloader, orderedDownloaders)
                                    dismiss()
                                } label: {
                                    DownloaderIdentityRow(downloader: downloader, showsChevron: true, compact: true)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .background(
                                            Color(uiColor: .secondarySystemGroupedBackground),
                                            in: RoundedRectangle(cornerRadius: HarvestTheme.cardCornerRadius, style: .continuous)
                                        )
                                        .overlay {
                                            RoundedRectangle(cornerRadius: HarvestTheme.cardCornerRadius, style: .continuous)
                                                .stroke(Color.primary.opacity(0.07), lineWidth: 0.8)
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                    }
                    .background(Color(uiColor: .systemGroupedBackground))
                }
            }
            .navigationTitle("选择下载器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                if downloaders.isEmpty { await loadDownloaders() }
            }
        }
        .presentationDetents([.height(selectionSheetHeight), .large])
        .presentationDragIndicator(.visible)
    }

    private var selectionSheetHeight: CGFloat {
        guard !isLoading, !orderedDownloaders.isEmpty else { return 260 }
        let rowCount = CGFloat(orderedDownloaders.count)
        return min(480, max(190, 92 + rowCount * 52 + max(0, rowCount - 1) * 8))
    }

    @MainActor private func loadDownloaders() async {
        isLoading = true
        loadError = ""
        defer { isLoading = false }
        do {
            downloaders = jsonRows(try await appState.api(APIPath.downloaders, timeoutInterval: 10))
                .map(DownloaderItem.init)
                .filter(\.enabled)
        } catch {
            downloaders = []
            loadError = error.localizedDescription
        }
    }
}

struct DownloaderCard: View {
    @AppStorage(ManagementFeatureDefaults.rssKey) private var rssEnabled = false
    let item: DownloaderItem
    let onOpenTorrents: () -> Void
    let onAddTorrent: () -> Void
    let onEdit: () -> Void
    let onSettings: () -> Void
    let onRSS: () -> Void
    let onSpeedSettings: () -> Void
    let onConnection: () -> Void
    let onCategories: () -> Void
    let onTags: () -> Void
    let onToggle: () -> Void
    let onToggleBrush: () -> Void
    let onRepeat: () -> Void
    let onDelete: () -> Void

    private var isTransmission: Bool { downloaderIsTransmission(item.category) }
    private var accentColor: Color { isTransmission ? HarvestTheme.coral : HarvestTheme.blue }
    private var downloaderTypeName: String { isTransmission ? "Transmission" : "qBittorrent" }
    private var connected: Bool {
        let state = item.connectionStatus.lowercased()
        return item.hasLiveStatus && !state.contains("disconnected") && !state.contains("offline")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            downloaderHeader

            HStack(spacing: 6) {
                speedPanel(
                    "下载",
                    speed: item.downloadSpeed,
                    session: item.downloadedSession,
                    icon: "arrow.down",
                    color: HarvestTheme.blue
                )
                speedPanel(
                    "上传",
                    speed: item.uploadSpeed,
                    session: item.uploadedSession,
                    icon: "arrow.up",
                    color: HarvestTheme.green
                )
            }

            HStack(spacing: 4) {
                compactMetric("活跃", value: "\(item.activeTorrentCount)", color: HarvestTheme.green)
                compactMetric("暂停", value: "\(item.pausedTorrentCount)", color: HarvestTheme.amber)
                compactMetric("总数", value: "\(item.totalTorrentCount)", color: accentColor)
                compactMetric(
                    "可用空间",
                    value: item.freeSpace > 0 ? formatBytes(item.freeSpace) : "-",
                    color: HarvestTheme.purple
                )
            }

            HStack(spacing: 5) {
                quickAction("任务", icon: "list.bullet.rectangle", color: accentColor, action: onOpenTorrents)
                quickAction("添加", icon: "plus", color: HarvestTheme.green, action: onAddTorrent)
                quickAction("限速", icon: "gauge.with.dots.needle.67percent", color: HarvestTheme.amber, action: onSpeedSettings)
                quickAction("设置", icon: "slider.horizontal.3", color: HarvestTheme.purple, action: onSettings)
            }

            if item.uploadLimit > 0 || item.downloadLimit > 0 || item.alternativeSpeedEnabled {
                HStack(spacing: 6) {
                    Image(systemName: "gauge.with.dots.needle.33percent")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HarvestTheme.amber)
                        .frame(width: 20, height: 20)
                        .background(HarvestTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text(item.alternativeSpeedEnabled ? "备用限速" : "速度限制")
                        .font(.caption.weight(.semibold))
                    Spacer(minLength: 6)
                    HStack(spacing: 7) {
                        if item.downloadLimit > 0 {
                            limitValue("arrow.down", value: formatLimit(item.downloadLimit), color: HarvestTheme.blue)
                        }
                        if item.uploadLimit > 0 {
                            limitValue("arrow.up", value: formatLimit(item.uploadLimit), color: HarvestTheme.green)
                        }
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(HarvestTheme.amber.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(accentColor.opacity(connected ? 0.18 : 0.08), lineWidth: 0.8)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityAction(named: Text("打开种子列表")) { onOpenTorrents() }
    }

    private var downloaderHeader: some View {
        HStack(alignment: .center, spacing: 7) {
            DownloaderBrandIcon(category: item.category, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(downloaderTypeName)
                    if !item.version.isEmpty { Text(item.version).monospacedDigit() }
                    Circle()
                        .fill(connected ? HarvestTheme.green : HarvestTheme.coral)
                        .frame(width: 6, height: 6)
                    Text(connected ? "在线" : "离线")
                        .foregroundStyle(connected ? HarvestTheme.green : HarvestTheme.coral)
                    if item.main {
                        Image(systemName: "star.fill")
                            .foregroundStyle(HarvestTheme.amber)
                            .accessibilityLabel("主下载器")
                    }
                    if !item.enabled {
                        Text("已停用")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            Menu {
                Button(action: onOpenTorrents) { Label("种子列表", systemImage: "list.bullet.rectangle") }
                Button(action: onAddTorrent) { Label("添加种子", systemImage: "link.badge.plus") }
                Divider()
                Button(action: onEdit) { Label("编辑", systemImage: "pencil") }
                Button(action: onSettings) { Label("参数设置", systemImage: "slider.horizontal.3") }
                Button(action: onSpeedSettings) { Label("限速设置", systemImage: "gauge.with.dots.needle.67percent") }
                Button(action: onConnection) { Label("连接检查", systemImage: "network") }
                if !isTransmission {
                    if rssEnabled { Button(action: onRSS) { Label("RSS 管理", systemImage: "dot.radiowaves.left.and.right") } }
                    Button(action: onCategories) { Label("分类管理", systemImage: "tag.square") }
                    Button(action: onTags) { Label("标签管理", systemImage: "tag") }
                }
                if !item.brush {
                    Button(action: onRepeat) { Label("执行辅种", systemImage: "square.stack.3d.up") }
                }
                Button(action: onToggle) { Label(item.enabled ? "停用" : "启用", systemImage: item.enabled ? "pause" : "play") }
                Button(action: onToggleBrush) { Label(item.brush ? "开启辅种" : "关闭辅种", systemImage: "bolt.horizontal") }
                Button(role: .destructive, action: onDelete) { Label("删除", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.body)
                    .foregroundStyle(accentColor)
                    .frame(width: 26, height: 26)
            }
            .accessibilityLabel("下载器操作")
        }
    }

    private func speedPanel(_ label: String, speed: Double, session: Double, icon: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(formatBytes(session))
                    .font(.system(size: 7).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            Spacer(minLength: 3)
            Text(formatSpeed(speed))
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func compactMetric(_ label: String, value: String, color: Color) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.48)
            Text(label)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 24)
        .padding(.horizontal, 3)
        .background(color.opacity(0.055), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func quickAction(_ label: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
                Text(label)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func limitValue(_ icon: String, value: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold))
            Text(value).monospacedDigit()
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func formatLimit(_ value: Double) -> String {
        guard isTransmission else { return formatSpeed(value) }
        if value >= 1_000 {
            let megabytes = value / 1_000
            if megabytes.rounded() == megabytes { return "\(clampedInt(megabytes)) MB/s" }
            return String(format: "%.1f MB/s", megabytes)
        }
        return "\(clampedInt(value.rounded())) KB/s"
    }
}

private struct ManagedDownloaderCategory: Identifiable {
    let name: String
    let savePath: String
    var id: String { name }
}

struct TorrentListView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var model: DownloadsViewModel
    @AppStorage(DownloaderRefreshDefaults.enabledKey) private var refreshEnabled = true
    @AppStorage(DownloaderRefreshDefaults.intervalKey) private var refreshInterval = DownloaderRefreshDefaults.interval
    @AppStorage(DownloaderRefreshDefaults.durationKey) private var refreshDuration = DownloaderRefreshDefaults.duration
    let initialDownloader: DownloaderItem
    @State private var selectedTorrent: TorrentItem?
    @State private var selectedIDs: Set<String> = []
    @State private var advancedTorrents: [TorrentItem] = []
    @State private var showAdvancedActions = false
    @State private var showFilters = false
    @State private var showTrackerDomainReplacement = false
    @State private var showAddTorrent = false
    @State private var exportedTorrent: ExportedTorrentFile?

    init(initialDownloader: DownloaderItem) {
        self.initialDownloader = initialDownloader
        _model = StateObject(wrappedValue: DownloadsViewModel(
            includesTorrentData: true,
            focusedDownloader: initialDownloader
        ))
    }

    private var selectedTorrents: [TorrentItem] {
        model.filtered.filter { selectedIDs.contains($0.id) }
    }

    private var selectionMode: Bool { !selectedIDs.isEmpty }

    private var activeUserFilterCount: Int {
        max(0, model.activeFilterCount - (model.downloaderFilter == initialDownloader.id ? 1 : 0))
    }

    private var downloaderTorrents: [TorrentItem] {
        model.torrents.filter { $0.downloaderID == initialDownloader.id }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 7) {
                torrentSummary
                torrentStatusStrip
                if model.isLoading && model.filtered.isEmpty {
                    LoadingState()
                } else if model.torrents.isEmpty, let error = model.torrentLoadError {
                    EmptyState(icon: "exclamationmark.triangle", title: "种子列表加载失败", detail: error, actionTitle: "重试") {
                        Task { await refreshTorrents() }
                    }
                    .frame(minHeight: 280)
                } else if model.filtered.isEmpty {
                    EmptyState(
                        icon: "tray",
                        title: model.query.isEmpty && activeUserFilterCount == 0 ? "暂无种子" : "没有匹配的种子",
                        detail: model.query.isEmpty && activeUserFilterCount == 0
                            ? "当前下载器还没有种子任务"
                            : "调整搜索、筛选或排序条件后再试",
                        actionTitle: model.query.isEmpty && activeUserFilterCount == 0 ? "添加种子" : "清除筛选"
                    ) {
                        if model.query.isEmpty && activeUserFilterCount == 0 {
                            showAddTorrent = true
                        } else {
                            model.query = ""
                            model.resetFilters()
                            model.downloaderFilter = initialDownloader.id
                        }
                    }
                    .frame(minHeight: 280)
                } else {
                    ForEach(model.filtered) { torrent in
                        TorrentRow(
                            item: torrent,
                            model: model,
                            isSelecting: selectionMode,
                            isSelected: selectedIDs.contains(torrent.id),
                            onSelect: {
                                if selectionMode { toggleSelection(torrent) }
                                else { selectedTorrent = torrent }
                            },
                            onToggleSelection: { toggleSelection(torrent) },
                            onAdvanced: { presentAdvancedActions([torrent]) },
                            onExport: { Task { exportedTorrent = await model.exportTorrent(appState, torrent: torrent) } }
                        )
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(initialDownloader.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $model.query, prompt: "搜索种子")
        .refreshable { await model.load(appState) }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if selectionMode {
                    Button { presentAdvancedActions(selectedTorrents) } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .disabled(selectedTorrents.isEmpty)
                    .accessibilityLabel("批量高级操作")
                    Button("完成") { selectedIDs = [] }
                } else {
                    Button { showFilters = true } label: {
                        Image(systemName: activeUserFilterCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("筛选与排序")
                    Button { Task { await refreshTorrents() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新种子列表")
                    Menu {
                        Button { showAddTorrent = true } label: { Label("添加种子", systemImage: "link.badge.plus") }
                        Button { showTrackerDomainReplacement = true } label: {
                            Label("批量替换 Tracker 域名", systemImage: "arrow.left.arrow.right")
                        }
                        Button { model.toggleRefreshPause(appState) } label: {
                            Label(model.refreshPaused ? "恢复实时刷新" : "暂停实时刷新", systemImage: model.refreshPaused ? "play.fill" : "pause.fill")
                        }
                        .disabled(!model.refreshEnabled)
                        Button { selectAllVisible() } label: { Label("选择当前结果", systemImage: "checkmark.circle") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("种子列表操作")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selectionMode {
                HStack(spacing: HarvestDesignSystem.Spacing.sm) {
                    Label("\(selectedTorrents.count)", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(HarvestTheme.green)
                    Spacer()
                    Button {
                        if selectedIDs.count == model.filtered.count { selectedIDs = [] }
                        else { selectAllVisible() }
                    } label: {
                        Label(
                            selectedIDs.count == model.filtered.count ? "取消全选" : "全选",
                            systemImage: selectedIDs.count == model.filtered.count ? "circle" : "checkmark.circle"
                        )
                    }
                    .buttonStyle(.bordered)
                    Button { presentAdvancedActions(selectedTorrents) } label: {
                        Label("批量操作", systemImage: "slider.horizontal.3")
                    }
                        .buttonStyle(.borderedProminent)
                        .tint(HarvestTheme.green)
                }
                .padding(.horizontal, HarvestDesignSystem.Spacing.md)
                .padding(.vertical, HarvestDesignSystem.Spacing.sm)
                .background(.regularMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(Color.white.opacity(0.42), lineWidth: HarvestDesignSystem.Layout.hairline)
                }
                .shadow(color: Color.black.opacity(0.14), radius: 12, y: 5)
                .padding(.horizontal, HarvestDesignSystem.Layout.pageInset)
                .padding(.bottom, HarvestDesignSystem.Spacing.xs)
            }
        }
        .task {
            model.downloaderFilter = initialDownloader.id
            await model.prepareCachedData(appState)
            guard !Task.isCancelled else { return }
            model.startWatching(
                appState,
                enabled: refreshEnabled,
                interval: refreshInterval,
                duration: refreshDuration
            )
            await model.load(appState)
        }
        .onDisappear { model.stopWatching() }
        .recoverDataAfterBackground {
            model.suspendDataUpdatesForBackground()
        } onResume: { _ in
            model.resumeDataUpdates(appState)
        }
        .onChange(of: refreshEnabled) { _, _ in synchronizeRefreshSettings() }
        .onChange(of: refreshInterval) { _, _ in synchronizeRefreshSettings() }
        .onChange(of: refreshDuration) { _, _ in synchronizeRefreshSettings() }
        .onChange(of: model.filtered.map(\.id)) { _, visibleIDs in
            selectedIDs.formIntersection(Set(visibleIDs))
        }
        .sheet(isPresented: $showFilters) {
            TorrentFilterSheet(model: model, lockedDownloaderID: initialDownloader.id)
        }
        .sheet(isPresented: $showTrackerDomainReplacement) {
            TrackerDomainReplaceSheet(downloaders: [initialDownloader], fixedDownloader: true)
                .environmentObject(appState)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showAddTorrent) {
            AddTorrentSheet(
                downloaders: model.downloaders,
                initialDownloaderID: initialDownloader.id,
                onSaved: { await model.load(appState) }
            )
            .environmentObject(appState)
        }
        .sheet(item: $selectedTorrent) { torrent in
            TorrentDetailSheet(item: torrent, model: model).environmentObject(appState)
        }
        .sheet(isPresented: $showAdvancedActions) {
            TorrentAdvancedActionsSheet(torrents: advancedTorrents, model: model) {
                selectedIDs = []
            }
            .environmentObject(appState)
        }
        .sheet(item: $exportedTorrent) { file in
            ActivityShareSheet(items: [file.url])
        }
    }

    @MainActor private func refreshTorrents() async {
        await appState.runManualRefresh(title: "正在刷新种子列表", successMessage: "种子列表已更新") {
            await model.load(appState)
            if let error = model.torrentLoadError { appState.presentedError = error }
        }
    }

    private var torrentSummary: some View {
        let active = model.downloaders.first { $0.id == initialDownloader.id && $0.hasLiveStatus }
        let download = active?.downloadSpeed ?? downloaderTorrents.reduce(0) { $0 + $1.downloadSpeed }
        let upload = active?.uploadSpeed ?? downloaderTorrents.reduce(0) { $0 + $1.uploadSpeed }
        return torrentSummary(download: download, upload: upload)
    }

    private func torrentSummary(download: Double, upload: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("任务概览")
                        .font(.system(size: 15, weight: .semibold))
                    Text("当前显示 \(model.filtered.count) / \(downloaderTorrents.count)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                HStack(spacing: 10) {
                    Label(formatSpeed(download), systemImage: "arrow.down")
                        .foregroundStyle(HarvestTheme.blue)
                    Label(formatSpeed(upload), systemImage: "arrow.up")
                        .foregroundStyle(HarvestTheme.green)
                }
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
            }
            if model.speedHistory.count > 1 {
                TorrentSpeedTrend(samples: model.speedHistory)
                    .equatable()
            }
            HStack(spacing: 5) {
                summaryMetric("下载中", value: "\(downloaderTorrents.filter { $0.downloadSpeed > 0 }.count)", color: HarvestTheme.blue)
                summaryMetric("做种中", value: "\(downloaderTorrents.filter { $0.progress >= 0.999 || $0.uploadSpeed > 0 }.count)", color: HarvestTheme.green)
                summaryMetric("已暂停", value: "\(downloaderTorrents.filter { torrentStatusCode($0) == 0 }.count)", color: HarvestTheme.amber)
                summaryMetric("错误", value: "\(downloaderTorrents.filter(\.hasError).count)", color: HarvestTheme.coral)
            }
        }
        .padding(9)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 0.75)
        }
    }

    private func summaryMetric(_ label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 13, weight: .bold).monospacedDigit())
                .foregroundStyle(color)
            Text(label)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var torrentStatusStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(model.statusFilters, id: \.self) { status in
                    Button {
                        model.filter = status
                    } label: {
                        Text(status)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(model.filter == status ? Color.white : Color.secondary)
                            .padding(.horizontal, 10)
                            .frame(height: 27)
                            .background(
                                model.filter == status ? HarvestTheme.blue : Color.primary.opacity(0.055),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .accessibilityLabel("种子状态筛选")
    }

    private func toggleSelection(_ torrent: TorrentItem) {
        if selectedIDs.contains(torrent.id) { selectedIDs.remove(torrent.id) }
        else { selectedIDs.insert(torrent.id) }
    }

    private func selectAllVisible() {
        selectedIDs = Set(model.filtered.map(\.id))
    }

    private func presentAdvancedActions(_ torrents: [TorrentItem]) {
        guard !torrents.isEmpty else { return }
        advancedTorrents = torrents
        showAdvancedActions = true
    }

    private func synchronizeRefreshSettings() {
        model.updateRefreshConfiguration(
            appState,
            enabled: refreshEnabled,
            interval: refreshInterval,
            duration: refreshDuration
        )
    }
}

private struct TorrentSpeedTrend: View, Equatable {
    let samples: [DownloaderSpeedSample]

    static func == (left: Self, right: Self) -> Bool {
        left.samples.last?.id == right.samples.last?.id
    }

    var body: some View {
        Chart(samples) { sample in
            LineMark(x: .value("时间", sample.date), y: .value("速度", sample.download), series: .value("线路", "下载"))
                .foregroundStyle(HarvestTheme.blue)
            LineMark(x: .value("时间", sample.date), y: .value("速度", sample.upload), series: .value("线路", "上传"))
                .foregroundStyle(HarvestTheme.green)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 26)
        .accessibilityLabel("下载与上传速度趋势")
    }
}

private struct DownloaderToolsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let downloader: DownloaderItem
    let mode: DownloaderToolMode
    @State private var tags: [String] = []
    @State private var categories: [ManagedDownloaderCategory] = []
    @State private var newTag = ""
    @State private var categoryName = ""
    @State private var categoryPath = ""
    @State private var editingCategory: String?
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var testResult = ""
    @State private var deletingTag: String?
    @State private var deletingCategory: String?

    var body: some View {
        NavigationStack {
            Form {
                if mode == .connection {
                    Section("连接") {
                        LabeledContent("下载器", value: downloader.name)
                        LabeledContent("类型", value: downloaderIsTransmission(downloader.category) ? "Transmission" : "qBittorrent")
                        LabeledContent("地址", value: downloaderDisplayAddress(downloader))
                    }
                    Section {
                        Button { Task { await testConnection() } } label: {
                            Label("测试下载器连接", systemImage: "network")
                        }
                        if !testResult.isEmpty {
                            Label(
                                testResult,
                                systemImage: testResult.contains("失败") ? "xmark.circle.fill" : "checkmark.circle.fill"
                            )
                            .font(.caption)
                            .foregroundStyle(testResult.contains("失败") ? HarvestTheme.coral : HarvestTheme.green)
                        }
                    }
                }

                if mode == .tags {
                    Section("标签") {
                        if tags.isEmpty {
                            Text("暂无标签")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(tags, id: \.self) { tag in
                            HStack { Label(tag, systemImage: "tag"); Spacer(); Button(role: .destructive) { deletingTag = tag } label: { Image(systemName: "trash") }.buttonStyle(.plain) }
                        }
                        HStack {
                            TextField("新标签", text: $newTag)
                            Button { Task { await addTag() } } label: { Image(systemName: "plus.circle.fill") }
                                .disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }

                if mode == .categories {
                    Section("分类") {
                        if categories.isEmpty {
                            Text("暂无分类")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(categories) { category in
                            Button {
                                editingCategory = category.name
                                categoryName = category.name
                                categoryPath = category.savePath
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(category.name).foregroundStyle(.primary)
                                        if !category.savePath.isEmpty { Text(category.savePath).font(.caption).foregroundStyle(.secondary) }
                                    }
                                    Spacer()
                                    Image(systemName: "pencil").foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) { deletingCategory = category.name } label: { Label("删除", systemImage: "trash") }
                            }
                        }
                        TextField("分类名称", text: $categoryName)
                        TextField("保存路径（可选）", text: $categoryPath)
                        HStack {
                            if editingCategory != nil {
                                Button("取消编辑") { editingCategory = nil; categoryName = ""; categoryPath = "" }
                            }
                            Spacer()
                            Button(editingCategory == nil ? "添加分类" : "保存分类") { Task { await saveCategory() } }
                                .disabled(categoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
            .disabled(isWorking)
            .overlay { if isLoading || isWorking { ProgressView().controlSize(.large) } }
            .navigationTitle("\(downloader.name) · \(mode.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() }.disabled(isWorking) } }
            .task { await load() }
            .confirmationDialog(
                "确定删除标签「\(deletingTag ?? "")」？",
                isPresented: Binding(get: { deletingTag != nil }, set: { if !$0 { deletingTag = nil } }),
                titleVisibility: .visible
            ) {
                Button("删除标签", role: .destructive) {
                    guard let tag = deletingTag else { return }
                    deletingTag = nil
                    Task { await deleteTag(tag) }
                }
                Button("取消", role: .cancel) { deletingTag = nil }
            }
            .confirmationDialog(
                "确定删除分类「\(deletingCategory ?? "")」？",
                isPresented: Binding(get: { deletingCategory != nil }, set: { if !$0 { deletingCategory = nil } }),
                titleVisibility: .visible
            ) {
                Button("删除分类", role: .destructive) {
                    guard let category = deletingCategory else { return }
                    deletingCategory = nil
                    Task { await deleteCategory(category) }
                }
                Button("取消", role: .cancel) { deletingCategory = nil }
            } message: {
                Text("不会删除分类中的种子文件。")
            }
        }
    }

    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        switch mode {
        case .connection:
            return
        case .tags:
            let result = await loadToolValue(APIPath.downloaderTags + "\(downloader.id)", label: "标签")
            if let value = result.value { tags = normalizedTags(value) }
            if let errorMessage = result.errorMessage { appState.presentedError = errorMessage }
        case .categories:
            let result = await loadToolValue(APIPath.downloaderCategories + "\(downloader.id)", label: "分类")
            if let value = result.value { categories = normalizedCategories(value) }
            if let errorMessage = result.errorMessage { appState.presentedError = errorMessage }
        }
    }

    @MainActor private func testConnection() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let raw = try await appState.api(APIPath.downloaderTest + "\(downloader.id)")
            testResult = jsonMessage(raw) ?? "连接成功"
        } catch {
            testResult = "连接失败：\(error.localizedDescription)"
        }
    }

    @MainActor private func addTag() async {
        let value = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        if await appState.perform(APIPath.downloaderTags + "\(downloader.id)", body: ["tag": value]) {
            newTag = ""
            await reloadLists()
        }
    }

    @MainActor private func deleteTag(_ tag: String) async {
        isWorking = true
        defer { isWorking = false }
        if await appState.perform(APIPath.downloaderTags + "\(downloader.id)", method: .delete, body: ["tag": tag]) { await reloadLists() }
    }

    @MainActor private func saveCategory() async {
        let value = categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        let method: HTTPMethod = editingCategory == nil ? .post : .put
        if await appState.perform(
            APIPath.downloaderCategories + "\(downloader.id)",
            method: method,
            body: ["category": value, "save_path": categoryPath.trimmingCharacters(in: .whitespacesAndNewlines)]
        ) {
            editingCategory = nil
            categoryName = ""
            categoryPath = ""
            await reloadLists()
        }
    }

    @MainActor private func deleteCategory(_ category: String) async {
        isWorking = true
        defer { isWorking = false }
        if await appState.perform(APIPath.downloaderCategories + "\(downloader.id)", method: .delete, body: ["category": category]) { await reloadLists() }
    }

    @MainActor private func reloadLists() async {
        await load()
    }

    @MainActor private func loadToolValue(
        _ path: String,
        query: [String: Any] = [:],
        label: String
    ) async -> (value: Any?, errorMessage: String?) {
        do { return (try await appState.api(path, query: query), nil) }
        catch { return (nil, "\(label)：\(error.localizedDescription)") }
    }

    private func normalizedTags(_ raw: Any) -> [String] {
        let strings = jsonStrings(raw)
        if !strings.isEmpty { return Array(Set(strings)).sorted() }
        return Array(Set(jsonRows(raw).compactMap { $0.string("name", "tag", "label") })).sorted()
    }

    private func normalizedCategories(_ raw: Any) -> [ManagedDownloaderCategory] {
        let rows = jsonRows(raw)
        if !rows.isEmpty {
            return rows.compactMap { row in
                guard let name = row.string("name", "category", "hash"), !name.isEmpty else { return nil }
                return ManagedDownloaderCategory(name: name, savePath: row.string("savePath", "save_path", "path") ?? "")
            }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return jsonStrings(raw).map { ManagedDownloaderCategory(name: $0, savePath: "") }.sorted { $0.name < $1.name }
    }
}

struct TorrentRow: View {
    @EnvironmentObject private var appState: AppState
    let item: TorrentItem
    @ObservedObject var model: DownloadsViewModel
    let isSelecting: Bool
    let isSelected: Bool
    let onSelect: () -> Void
    let onToggleSelection: () -> Void
    let onAdvanced: () -> Void
    let onExport: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            torrentHeader
            TorrentStateProgressBar(progress: safeProgress, colors: progressGradientColors, height: 5)
            transferSummary
            torrentFacts
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(isSelected ? HarvestTheme.green.opacity(0.42) : Color.primary.opacity(0.065), lineWidth: 0.75)
        }
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onTapGesture(perform: onSelect)
        .onLongPressGesture(perform: onToggleSelection)
        .confirmationDialog("确定删除种子「\(item.name)」？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("仅删除种子", role: .destructive) {
                Task { await model.control(appState, torrent: item, command: "delete") }
            }
            Button("删除种子及未被保留的文件", role: .destructive) {
                Task { await model.control(appState, torrent: item, command: "delete", deleteFilesWhenUnpreserved: true) }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("若相同内容路径仍有其他做种任务，数据文件会自动保留。")
        }
    }

    private var safeProgress: Double { normalizedProgress(item.progress) }

    private var torrentHeader: some View {
        HStack(alignment: .top, spacing: 8) {
            if isSelecting {
                Button(action: onToggleSelection) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.body)
                        .foregroundStyle(isSelected ? HarvestTheme.green : Color.secondary)
                }
                .buttonStyle(.plain)
            } else {
                SymbolBadge(icon: statusIcon, color: progressColor, size: 28)
            }
            torrentTitleBlock
            torrentActionsMenu
        }
    }

    private var torrentTitleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
            if !item.subtitle.isEmpty, item.subtitle != item.name {
                Text(item.subtitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            metadataView
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var torrentActionsMenu: some View {
        Menu {
            Button { Task { await model.control(appState, torrent: item, command: "resume") } } label: {
                Label("开始", systemImage: "play")
            }
            Button { Task { await model.control(appState, torrent: item, command: "pause") } } label: {
                Label("暂停", systemImage: "pause")
            }
            Button {
                Task { _ = await model.execute(appState, torrents: [item], qbCommand: "recheck", trCommand: "verify_torrent") }
            } label: {
                Label("重新校验", systemImage: "checkmark.shield")
            }
            Button {
                Task { _ = await model.execute(appState, torrents: [item], qbCommand: "reannounce", trCommand: "reannounce_torrent") }
            } label: {
                Label("重新汇报", systemImage: "megaphone")
            }
            Button(action: onAdvanced) { Label("高级操作", systemImage: "slider.horizontal.3") }
            Menu {
                copyButton("名称", value: item.name, icon: "textformat")
                copyButton("Hash", value: item.torrentHash, icon: "number")
                copyButton("磁力链接", value: item.copyMagnet, icon: "link")
                copyButton("Tracker", value: item.trackerURLs.joined(separator: "\n"), icon: "network")
                copyButton("保存路径", value: item.savePath, icon: "folder")
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            if !item.downloaderCategory.lowercased().contains("tr") {
                Button(action: onExport) { Label("导出 .torrent", systemImage: "square.and.arrow.up") }
            }
            Button(role: .destructive) { confirmDelete = true } label: {
                Label("删除", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 24, height: 24)
        }
    }

    private var transferSummary: some View {
        HStack(spacing: 6) {
            Text("\(clampedInt(safeProgress * 100))%").fontWeight(.semibold)
            Text(formatBytes(item.size))
            Spacer()
            Label(formatSpeed(item.downloadSpeed), systemImage: "arrow.down")
                .foregroundStyle(HarvestTheme.blue)
            Label(formatSpeed(item.uploadSpeed), systemImage: "arrow.up")
                .foregroundStyle(HarvestTheme.green)
        }
        .font(.system(size: 9, weight: .medium).monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private var torrentFacts: some View {
        HStack(spacing: 4) {
            torrentFact("队列", value: queueText)
            torrentFact("种子", value: "\(item.seedCount)")
            torrentFact("用户", value: "\(item.peerCount)")
            torrentFact("分享率", value: String(format: "%.2f", item.ratio))
            torrentFact("剩余", value: etaText)
        }
    }

    private var progressColor: Color {
        item.hasError ? HarvestTheme.coral : item.progress >= 1 ? HarvestTheme.green : item.downloadSpeed > 0 ? HarvestTheme.blue : HarvestTheme.amber
    }

    private var progressGradientColors: [Color] {
        if item.hasError { return [Color(red: 1.0, green: 0.45, blue: 0.38), HarvestTheme.coral] }
        if item.progress >= 1 || item.uploadSpeed > 0 { return [HarvestTheme.teal, HarvestTheme.green] }
        if item.downloadSpeed > 0 { return [Color.cyan, HarvestTheme.blue] }
        return [Color.secondary.opacity(0.45), Color.secondary.opacity(0.72)]
    }

    private var statusIcon: String {
        if item.hasError { return "exclamationmark.triangle.fill" }
        if item.progress >= 1 { return "checkmark.circle.fill" }
        if item.downloadSpeed > 0 { return "arrow.down.circle.fill" }
        if item.uploadSpeed > 0 { return "arrow.up.circle.fill" }
        return "pause.circle.fill"
    }

    private var metadataView: some View {
        HStack(spacing: 3) {
            Text(item.status)
                .foregroundStyle(progressColor)
            let site = model.siteLabel(for: item)
            if !site.isEmpty {
                Text("·").foregroundStyle(.tertiary)
                Text(site)
                    .layoutPriority(2)
            }
            if !item.category.isEmpty {
                Text("·").foregroundStyle(.tertiary)
                Text(item.category)
            }
            if !item.tags.isEmpty {
                Text("·").foregroundStyle(.tertiary)
                Text(item.tags.prefix(2).joined(separator: ", "))
                    .layoutPriority(-1)
            }
        }
        .font(.system(size: 9, weight: .medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.68)
        .allowsTightening(true)
    }

    private var etaText: String {
        let seconds = torrentETA(item)
        guard seconds > 0, seconds < Double.greatestFiniteMagnitude else {
            return item.remaining <= 0 ? "完成" : "∞"
        }
        let total = max(0, clampedInt(seconds))
        if total < 60 { return "<1分" }
        if total < 3_600 { return "\(total / 60)分" }
        if total < 86_400 { return "\(total / 3_600)时" }
        return "\(total / 86_400)天"
    }

    private var queueText: String {
        let hasQueuePosition = torrentRowContainsAny(
            item.raw,
            keys: [
                "queuePosition", "queue_position", "queuePositionId", "queue_position_id",
                "queueId", "queue_id", "priority", "position"
            ]
        )
        if downloaderIsTransmission(item.downloaderCategory), hasQueuePosition {
            return "#\(max(0, item.queuePosition))"
        }
        return item.queuePosition > 0 ? "#\(item.queuePosition)" : "-"
    }

    private func torrentFact(_ label: String, value: String) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(size: 9, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            Text(label)
                .font(.system(size: 7))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 22)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func copyButton(_ title: String, value: String, icon: String) -> some View {
        Button {
            copyPrivateText(value)
        } label: {
            Label(title, systemImage: icon)
        }
        .disabled(value.isEmpty)
    }
}

private struct TorrentStateProgressBar: View {
    let progress: Double
    let colors: [Color]
    var height: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double { min(max(progress, 0), 1) }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: colors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: proxy.size.width * fraction)
            }
        }
        .frame(height: height)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: HarvestDesignSystem.Motion.standard),
            value: fraction
        )
        .accessibilityElement()
        .accessibilityLabel("任务进度")
        .accessibilityValue("\(Int((fraction * 100).rounded()))%")
    }
}

struct TorrentAdvancedActionsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let torrents: [TorrentItem]
    @ObservedObject var model: DownloadsViewModel
    let onComplete: () -> Void
    @State private var savePath: String
    @State private var category: String
    @State private var tags: String
    @State private var tracker: String
    @State private var uploadLimitKB = ""
    @State private var ratioLimit = ""
    @State private var seedingHours = ""
    @State private var forceStart: Bool
    @State private var autoManagement: Bool
    @State private var superSeeding: Bool
    @AppStorage("torrent.deleteFilesWhenUnpreserved") private var deleteFiles = true
    @State private var isWorking = false
    @State private var confirmDelete = false

    init(torrents: [TorrentItem], model: DownloadsViewModel, onComplete: @escaping () -> Void) {
        self.torrents = torrents
        self.model = model
        self.onComplete = onComplete
        let first = torrents.first
        _savePath = State(initialValue: first?.savePath ?? "")
        _category = State(initialValue: first?.category ?? "")
        _tags = State(initialValue: first?.tags.joined(separator: ", ") ?? "")
        _tracker = State(initialValue: first?.tracker ?? "")
        _forceStart = State(initialValue: first?.forceStart ?? false)
        _autoManagement = State(initialValue: first?.autoManaged ?? false)
        _superSeeding = State(initialValue: first?.superSeeding ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("已选择 \(torrents.count) 个任务") {
                    Button { run(qb: "resume", tr: "start_torrent") } label: { Label("开始", systemImage: "play.fill") }
                    Button { run(qb: "pause", tr: "stop_torrent") } label: { Label("暂停", systemImage: "pause.fill") }
                    if hasTransmission {
                        Button { runTR("start_torrent", extra: ["bypass_queue": true]) } label: {
                            Label("Transmission 强制开始", systemImage: "forward.fill")
                        }
                    }
                    Button { run(qb: "recheck", tr: "verify_torrent") } label: { Label("重新校验", systemImage: "checkmark.shield") }
                    Button { run(qb: "reannounce", tr: "reannounce_torrent") } label: { Label("重新汇报", systemImage: "megaphone") }
                }

                Section("队列优先级") {
                    HStack {
                        actionIcon("队列顶部", icon: "arrow.up.to.line") { run(qb: "top_priority", tr: "queue_top") }
                        Spacer()
                        actionIcon("上移", icon: "arrow.up") { run(qb: "increase_priority", tr: "queue_up") }
                        Spacer()
                        actionIcon("下移", icon: "arrow.down") { run(qb: "decrease_priority", tr: "queue_down") }
                        Spacer()
                        actionIcon("队列底部", icon: "arrow.down.to.line") { run(qb: "bottom_priority", tr: "queue_bottom") }
                    }
                }

                Section("位置与归类") {
                    TextField("保存路径", text: $savePath)
                    Button("更改保存位置") {
                        run(
                            qb: "set_location",
                            tr: "move_torrent_data",
                            qbExtra: ["location": savePath],
                            trExtra: ["location": savePath, "move": true]
                        )
                    }.disabled(savePath.isEmpty)
                    TextField("分类 / Transmission 标签", text: $category)
                    Button("应用分类") {
                        run(qb: "set_category", tr: "change_torrent", qbExtra: ["category": category], trExtra: ["labels": category.isEmpty ? [] : [category]])
                    }
                    TextField("标签，使用逗号分隔", text: $tags)
                    Button("应用标签") {
                        let values = splitValues(tags)
                        run(qb: "add_tags", tr: "change_torrent", qbExtra: ["tags": values], trExtra: ["labels": values])
                    }
                }

                Section("Tracker") {
                    TextField("Tracker 地址，每行一个", text: $tracker, axis: .vertical).lineLimit(3...7).textInputAutocapitalization(.never)
                    Button("替换 Tracker") { Task { await replaceTrackers() } }.disabled(tracker.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if hasQBittorrent {
                    Section("qBittorrent 高级设置") {
                        Toggle("强制启动", isOn: $forceStart)
                        Button("应用强制启动") { runQB("set_force_start", extra: ["enable": forceStart]) }
                        Toggle("自动管理", isOn: $autoManagement)
                        Button("应用自动管理") { runQB("set_auto_management", extra: ["enable": autoManagement]) }
                        Toggle("超级做种", isOn: $superSeeding)
                        Button("应用超级做种") { runQB("set_super_seeding", extra: ["enable": superSeeding]) }
                        TextField("上传限制（KB/s，0 为不限速）", text: $uploadLimitKB).keyboardType(.numberPad)
                        Button("设置上传限制") {
                            let kilobytes = max(0, Int(uploadLimitKB.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
                            let bytes = kilobytes.multipliedReportingOverflow(by: 1024)
                            let safeBytes = bytes.overflow ? Int.max : bytes.partialValue
                            runQB("set_upload_limit", extra: ["limit": safeBytes])
                        }
                        TextField("分享率限制（如 2.0，-1 不限制）", text: $ratioLimit).keyboardType(.decimalPad)
                        TextField("做种时间限制（小时）", text: $seedingHours).keyboardType(.decimalPad)
                        Button("设置分享限制") {
                            let ratio = Double(ratioLimit) ?? -2
                            let hours = max(0, Double(seedingHours) ?? 0)
                            let seconds = hours.isFinite
                                ? min(hours * 3600, Double(Int.max))
                                : 0
                            runQB("set_share_limits", extra: ["ratio_limit": ratio, "seeding_time_limit": seconds])
                        }
                    }
                }

                Section {
                    Toggle("无其他同路径做种时删除文件", isOn: $deleteFiles)
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: { Label("删除所选任务", systemImage: "trash") }
                }
            }
            .disabled(isWorking || torrents.isEmpty)
            .overlay { if isWorking { ProgressView().controlSize(.large) } }
            .navigationTitle("种子高级操作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() }.disabled(isWorking) } }
            .confirmationDialog("确定删除所选的 \(torrents.count) 个种子？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) { Task { await deleteSelected() } }
                Button("取消", role: .cancel) { }
            } message: {
                Text(deleteFiles ? "相同内容路径仍有其他做种任务时只删除种子，否则同时删除文件。" : "只删除下载器中的种子任务，保留数据文件。")
            }
        }
    }

    private var hasQBittorrent: Bool { torrents.contains { !$0.downloaderCategory.lowercased().contains("tr") } }
    private var hasTransmission: Bool { torrents.contains { $0.downloaderCategory.lowercased().contains("tr") } }

    private func actionIcon(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 34, height: 34) }
            .buttonStyle(.bordered)
            .accessibilityLabel(title)
    }

    private func splitValues(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func run(qb: String, tr: String, qbExtra: [String: Any] = [:], trExtra: [String: Any] = [:]) {
        Task { await perform(qb: qb, tr: tr, qbExtra: qbExtra, trExtra: trExtra) }
    }

    private func runQB(_ command: String, extra: [String: Any]) {
        let selected = torrents.filter { !$0.downloaderCategory.lowercased().contains("tr") }
        Task {
            isWorking = true
            await model.execute(appState, torrents: selected, qbCommand: command, trCommand: command, qbExtra: extra)
            isWorking = false
        }
    }

    private func runTR(_ command: String, extra: [String: Any]) {
        let selected = torrents.filter { $0.downloaderCategory.lowercased().contains("tr") }
        Task {
            isWorking = true
            await model.execute(appState, torrents: selected, qbCommand: command, trCommand: command, trExtra: extra)
            isWorking = false
        }
    }

    @MainActor private func perform(qb: String, tr: String, qbExtra: [String: Any] = [:], trExtra: [String: Any] = [:]) async {
        isWorking = true
        await model.execute(appState, torrents: torrents, qbCommand: qb, trCommand: tr, qbExtra: qbExtra, trExtra: trExtra)
        isWorking = false
    }

    @MainActor private func deleteSelected() async {
        isWorking = true
        await model.deleteTorrents(appState, torrents: torrents, deleteFilesWhenUnpreserved: deleteFiles)
        isWorking = false
        onComplete()
        dismiss()
    }

    @MainActor private func replaceTrackers() async {
        let values = splitValues(tracker)
        guard let primary = values.first else { return }
        isWorking = true
        defer { isWorking = false }
        let qbItems = torrents.filter { !$0.downloaderCategory.lowercased().contains("tr") }
        let trItems = torrents.filter { $0.downloaderCategory.lowercased().contains("tr") }
        _ = await appState.runManualTask(title: "正在替换 Tracker", successMessage: "Tracker 已替换") {
            if !qbItems.isEmpty {
                guard await model.replaceTrackers(
                    appState,
                    torrents: qbItems,
                    tracker: primary,
                    showsFeedback: false
                ) else { return false }
            }
            if !trItems.isEmpty {
                guard await model.execute(
                    appState,
                    torrents: trItems,
                    qbCommand: "set_tracker",
                    trCommand: "change_torrent",
                    trExtra: ["tracker_list": values],
                    showsFeedback: false
                ) else { return false }
            }
            return true
        }
    }
}

private enum TorrentDetailTab: String, CaseIterable, Identifiable {
    case overview = "概览"
    case trackers = "Tracker"
    case files = "文件"
    case peers = "Peer"

    var id: String { rawValue }
}

struct TorrentDetailSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let item: TorrentItem
    @ObservedObject var model: DownloadsViewModel
    @State private var detail: [String: Any]?
    @State private var isLoading = false
    @State private var loadError = ""
    @State private var selectedTab = TorrentDetailTab.overview
    @State private var showsTrackerEditor = false
    @State private var originalTracker = ""
    @State private var editedTracker = ""
    @State private var isEditingTracker = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                detailHeader
                Picker("详情分类", selection: $selectedTab) {
                    ForEach(TorrentDetailTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                detailContent
                    .refreshable { await load() }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("种子详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { Task { await refreshDetail() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(isLoading)
                        .accessibilityLabel("刷新种子详情")
                }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) { actionBar }
            .alert("修改 Tracker", isPresented: $showsTrackerEditor) {
                TextField("完整 Tracker 地址", text: $editedTracker)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("保存") {
                    let original = originalTracker
                    let updated = editedTracker.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task { await saveTracker(from: original, to: updated) }
                }
                .disabled(!isTorrentTrackerAddress(editedTracker) || editedTracker == originalTracker)
                Button("取消", role: .cancel) {}
            }
            .task { await load() }
            .overlay {
                if isLoading && detail == nil {
                    ProgressView()
                        .controlSize(.large)
                        .padding(22)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(item.name)
                .font(.headline.weight(.semibold))
                .lineLimit(2)
            if !loadError.isEmpty {
                Label(loadError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(HarvestTheme.coral)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedTab {
        case .overview:
            overviewList
        case .trackers:
            trackerList
        case .files:
            fileList
        case .peers:
            peerList
        }
    }

    private var overviewList: some View {
        List {
            Section("任务") {
                LabeledContent("状态", value: item.status)
                LabeledContent("进度", value: "\(clampedInt(normalizedProgress(item.progress) * 100))%")
                LabeledContent("大小", value: formatBytes(item.size))
                if let totalSize, totalSize > 0 { LabeledContent("总大小", value: formatBytes(totalSize)) }
                LabeledContent("种子 / 用户", value: "\(item.seedCount) / \(item.peerCount)")
                LabeledContent("队列位置", value: item.queuePosition > 0 ? "#\(item.queuePosition)" : "-")
            }
            Section("传输") {
                LabeledContent("下载速度", value: formatSpeed(item.downloadSpeed))
                LabeledContent("上传速度", value: formatSpeed(item.uploadSpeed))
                LabeledContent("分享率", value: String(format: "%.2f", item.ratio))
            }
            Section("存储与归类") {
                if !item.siteHint.isEmpty {
                    LabeledContent("站点", value: privacyMaskedText(item.siteHint, enabled: appState.privacyMode))
                }
                LabeledContent("分类", value: item.category.isEmpty ? "未分类" : item.category)
                LabeledContent("标签", value: item.tags.isEmpty ? "无" : item.tags.joined(separator: "、"))
                if !savePath.isEmpty { LabeledContent("保存路径", value: savePath) }
                if !contentPath.isEmpty { LabeledContent("内容路径", value: contentPath) }
            }
            Section("时间") {
                if !addedAt.isEmpty { LabeledContent("添加时间", value: addedAt) }
                if !activityAt.isEmpty { LabeledContent("最后活动", value: activityAt) }
                if addedAt.isEmpty && activityAt.isEmpty { Text("暂无时间信息").foregroundStyle(.secondary) }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var trackerList: some View {
        List {
            if trackers.isEmpty {
                ContentUnavailableView("暂无 Tracker", systemImage: "network")
            } else {
                ForEach(Array(trackers.enumerated()), id: \.offset) { _, tracker in
                    trackerRow(tracker)
                }
            }
        }
        .listStyle(.plain)
    }

    private func trackerRow(_ tracker: [String: Any]) -> some View {
        let url = tracker.string("announce", "url", "tracker", "host") ?? "未知 Tracker"
        let host = tracker.string("host") ?? URL(string: url)?.host ?? url
        let seeds = tracker.int("seeds", "seederCount", "num_seeds") ?? 0
        let leeches = tracker.int("leeches", "leecherCount", "num_leeches") ?? 0
        let status = tracker.string("status") ?? ""
        let message = tracker.string("msg", "message", "lastAnnounceResult", "last_announce_result") ?? ""
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Image(systemName: message.lowercased().contains("error") ? "exclamationmark.triangle.fill" : "antenna.radiowaves.left.and.right")
                    .foregroundStyle(message.lowercased().contains("error") ? HarvestTheme.coral : HarvestTheme.green)
                Text(host).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer()
                if !status.isEmpty { Text(status).font(.caption2).foregroundStyle(.secondary) }
                if let address = tracker.string("announce", "url", "tracker"), isTorrentTrackerAddress(address),
                   tracker.bool("isBackup", "is_backup") != true {
                    Button {
                        originalTracker = address.trimmingCharacters(in: .whitespacesAndNewlines)
                        editedTracker = originalTracker
                        showsTrackerEditor = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.subheadline)
                            .frame(width: 34, height: 30)
                    }
                    .buttonStyle(.borderless)
                    .disabled(isEditingTracker)
                    .accessibilityLabel("修改 Tracker")
                }
            }
            Text(url).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(2)
            HStack(spacing: 14) {
                Label("\(seeds)", systemImage: "arrow.up.circle")
                Label("\(leeches)", systemImage: "arrow.down.circle")
                if !message.isEmpty { Text(message).lineLimit(1) }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 5)
        .textSelection(.enabled)
    }

    private var fileList: some View {
        List {
            if files.isEmpty {
                ContentUnavailableView("暂无文件信息", systemImage: "doc")
            } else {
                OutlineGroup(fileTree, children: \.outlineChildren) { node in
                    TorrentFileTreeLabel(node: node)
                }
            }
        }
        .listStyle(.plain)
    }

    private var peerList: some View {
        List {
            if peers.isEmpty {
                ContentUnavailableView("暂无 Peer 信息", systemImage: "person.2")
            } else {
                ForEach(Array(peers.enumerated()), id: \.offset) { _, peer in
                    peerRow(peer)
                }
            }
        }
        .listStyle(.plain)
    }

    private func peerRow(_ peer: [String: Any]) -> some View {
        let address = peer.string("ip", "address", "host") ?? "未知地址"
        let port = peer.int("port")
        let client = peer.string("client", "clientName", "client_name") ?? "未知客户端"
        let rawProgress = peer.double("progress", "percentDone", "percent_done") ?? 0
        let progress = rawProgress > 1 ? rawProgress / 100 : rawProgress
        let download = peer.double("dl_speed", "downloadSpeed", "rateToClient", "rate_to_client") ?? 0
        let upload = peer.double("up_speed", "uploadSpeed", "rateToPeer", "rate_to_peer") ?? 0
        return HStack(spacing: 10) {
            ZStack {
                Circle().fill(HarvestTheme.blue.opacity(0.10))
                Image(systemName: "person.fill").foregroundStyle(HarvestTheme.blue)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(port.map { "\(address):\($0)" } ?? address)
                    .font(.subheadline.weight(.semibold).monospaced())
                    .lineLimit(1)
                Text(client).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                ProgressView(value: min(max(progress, 0), 1)).tint(HarvestTheme.blue)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                Label(formatSpeed(download), systemImage: "arrow.down")
                    .foregroundStyle(HarvestTheme.blue)
                Label(formatSpeed(upload), systemImage: "arrow.up")
                    .foregroundStyle(HarvestTheme.green)
            }
            .font(.caption2.monospacedDigit())
        }
        .padding(.vertical, 4)
    }

    private var actionBar: some View {
        HStack(spacing: 9) {
            detailAction("开始", icon: "play.fill", color: HarvestTheme.green) {
                await model.control(appState, torrent: item, command: "resume")
            }
            detailAction("暂停", icon: "pause.fill", color: HarvestTheme.amber) {
                await model.control(appState, torrent: item, command: "pause")
            }
            detailAction("校验", icon: "checkmark.shield.fill", color: HarvestTheme.blue) {
                _ = await model.execute(appState, torrents: [item], qbCommand: "recheck", trCommand: "verify_torrent")
            }
            detailAction("汇报", icon: "megaphone.fill", color: HarvestTheme.purple) {
                _ = await model.execute(appState, torrents: [item], qbCommand: "reannounce", trCommand: "reannounce_torrent")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private func detailAction(
        _ label: String,
        icon: String,
        color: Color,
        action: @escaping () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).foregroundStyle(color)
                Text(label).font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 38)
        }
        .buttonStyle(.plain)
    }

    private var resolved: [String: Any] { detail ?? item.raw }
    private var properties: [String: Any] { resolved.dict("properties", "props") ?? [:] }
    private var files: [[String: Any]] { resolved.rows("files", "contents", "fileStats") }
    private var fileTree: [TorrentFileNode] { buildTorrentFileTree(files) }
    private var peers: [[String: Any]] {
        resolved.rows("peers", "peerStats", "peer_stats", "torrentPeers", "torrent_peers")
    }
    private var trackers: [[String: Any]] {
        let values = resolved.rows("trackers", "trackerStats", "tracker_stats")
        let candidates: [[String: Any]]
        if !values.isEmpty {
            candidates = values
        } else if !item.trackerURLs.isEmpty {
            candidates = item.trackerURLs.map { ["announce": $0] }
        } else if let value = resolved.string("tracker", "tracker_url", "announce"), !value.isEmpty {
            candidates = [["announce": value]]
        } else {
            candidates = []
        }
        return candidates.filter { !isVirtualTorrentTracker($0) }
    }
    private var savePath: String { resolved.string("save_path", "savePath", "downloadDir", "download_dir") ?? item.savePath }
    private var contentPath: String { resolved.string("content_path", "contentPath") ?? properties.string("content_path", "contentPath") ?? "" }
    private var addedAt: String { resolved.string("added_on", "addedDate", "added_date", "added_at") ?? properties.string("added_on", "addedDate", "added_date", "added_at") ?? "" }
    private var activityAt: String { resolved.string("last_activity", "activityDate", "activity_date", "last_activity_at") ?? properties.string("last_activity", "activityDate", "activity_date", "last_activity_at") ?? "" }
    private var totalSize: Double? { properties.double("total_size", "totalSize", "total_size_bytes") ?? resolved.double("total_size", "totalSize") }

    @MainActor
    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        loadError = ""
        defer { isLoading = false }
        guard item.downloaderID > 0 else { return }
        do {
            let raw = try await appState.api(
                "\(APIPath.downloaderTorrentDetail)\(item.downloaderID)",
                query: ["torrent_hash": item.torrentHash]
            )
            guard let updated = jsonPayloadDictionary(raw), !updated.isEmpty else {
                loadError = "种子详情返回空数据"
                return
            }
            detail = updated
        } catch {
            guard !isRequestCancellation(error) else { return }
            if let apiError = error as? APIError, apiError.statusCode == 404 {
                return
            }
            loadError = "加载详情失败：\(error.localizedDescription)"
        }
    }

    @MainActor private func saveTracker(from original: String, to updated: String) async {
        guard !isEditingTracker, original != updated,
              isTorrentTrackerAddress(original), isTorrentTrackerAddress(updated) else { return }
        var transmissionOptions: [String: Any] = [:]
        if downloaderIsTransmission(item.downloaderCategory) {
            let addresses = trackers.compactMap { row in
                row.string("announce", "url", "tracker")?.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter(isTorrentTrackerAddress)
            guard addresses.contains(original) else { return }
            transmissionOptions["tracker_list"] = addresses.map { $0 == original ? updated : $0 }
        }
        isEditingTracker = true
        defer { isEditingTracker = false }
        if await model.execute(
            appState,
            torrents: [item],
            qbCommand: "edit_tracker",
            trCommand: "change_torrent",
            qbExtra: ["origUrl": original, "newUrl": updated],
            trExtra: transmissionOptions
        ) {
            await load()
        }
    }

    @MainActor private func refreshDetail() async {
        await appState.runManualRefresh(title: "正在刷新种子详情", successMessage: "种子详情已更新") {
            await load()
            if !loadError.isEmpty { appState.presentedError = loadError }
        }
    }
}

private struct TorrentFileNode: Identifiable {
    let id: String
    let name: String
    let size: Double
    let progress: Double
    let priority: Int?
    let wanted: Bool?
    let children: [TorrentFileNode]

    var outlineChildren: [TorrentFileNode]? { children.isEmpty ? nil : children }
    var isFolder: Bool { !children.isEmpty }
}

private final class TorrentFileTreeBuilder {
    let name: String
    let path: String
    var folders: [String: TorrentFileTreeBuilder] = [:]
    var files: [TorrentFileNode] = []

    init(name: String, path: String) {
        self.name = name
        self.path = path
    }

    func insert(
        parts: ArraySlice<String>,
        size: Double,
        progress: Double,
        priority: Int?,
        wanted: Bool?,
        index: Int
    ) {
        guard let part = parts.first else { return }
        if parts.count == 1 {
            let filePath = path.isEmpty ? part : "\(path)/\(part)"
            files.append(TorrentFileNode(
                id: "\(filePath)#\(index)",
                name: part,
                size: size,
                progress: progress,
                priority: priority,
                wanted: wanted,
                children: []
            ))
            return
        }
        let folderPath = path.isEmpty ? part : "\(path)/\(part)"
        let folder = folders[part] ?? TorrentFileTreeBuilder(name: part, path: folderPath)
        folders[part] = folder
        folder.insert(
            parts: parts.dropFirst(),
            size: size,
            progress: progress,
            priority: priority,
            wanted: wanted,
            index: index
        )
    }

    func frozenChildren() -> [TorrentFileNode] {
        let folderNodes = folders.values.map { folder -> TorrentFileNode in
            let children = folder.frozenChildren()
            let totalSize = children.reduce(0) { $0 + $1.size }
            let progress: Double
            if totalSize > 0 {
                progress = children.reduce(0) { $0 + ($1.size * $1.progress) } / totalSize
            } else if children.isEmpty {
                progress = 0
            } else {
                progress = children.reduce(0) { $0 + $1.progress } / Double(children.count)
            }
            return TorrentFileNode(
                id: folder.path,
                name: folder.name,
                size: totalSize,
                progress: progress,
                priority: nil,
                wanted: nil,
                children: children
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let fileNodes = files.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return folderNodes + fileNodes
    }
}

private func buildTorrentFileTree(_ files: [[String: Any]]) -> [TorrentFileNode] {
    let root = TorrentFileTreeBuilder(name: "", path: "")
    for (index, file) in files.enumerated() {
        let rawPath = file.string("name", "path")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = rawPath.split(whereSeparator: { $0 == "/" || $0 == "\\" }).map(String.init)
        let normalizedParts = parts.isEmpty ? ["未命名文件"] : parts
        let size = max(0, file.double("length", "size") ?? 0)
        let progress: Double
        if let rawProgress = file.double("progress", "availability", "percentDone", "percent_done") {
            progress = min(1, max(0, rawProgress > 1 ? rawProgress / 100 : rawProgress))
        } else if size > 0,
                  let bytesCompleted = file.double(
                      "bytesCompleted", "bytes_completed", "completedBytes", "completed_bytes", "downloaded"
                  ) {
            progress = min(1, max(0, bytesCompleted / size))
        } else {
            progress = 0
        }
        let priority = file.int("priority", "download_priority")
        let wanted = file.bool("wanted", "is_wanted")
        root.insert(
            parts: normalizedParts[...],
            size: size,
            progress: progress,
            priority: priority,
            wanted: wanted,
            index: index
        )
    }
    return root.frozenChildren()
}

private struct TorrentFileTreeLabel: View {
    let node: TorrentFileNode

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: node.isFolder ? "folder.fill" : "doc")
                    .foregroundStyle(node.isFolder ? HarvestTheme.amber : .secondary)
                Text(node.name).font(.caption).lineLimit(2)
                Spacer(minLength: 8)
                if node.isFolder {
                    Text("\(node.children.count) 项").font(.caption2).foregroundStyle(.secondary)
                } else if let priorityText = filePriorityText {
                    Text(priorityText)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(filePriorityColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(filePriorityColor.opacity(0.08), in: Capsule())
                }
            }
            HStack {
                Text(node.size > 0 ? formatBytes(node.size) : "未知大小")
                Spacer()
                Text("\(clampedInt(normalizedProgress(node.progress) * 100))%")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            ProgressView(value: normalizedProgress(node.progress))
                .tint(node.progress >= 1 ? HarvestTheme.green : HarvestTheme.blue)
        }
        .padding(.vertical, 2)
    }

    private var filePriorityText: String? {
        if node.wanted == false || node.priority == 0 { return "不下载" }
        switch node.priority {
        case 1: return "普通"
        case 6: return "高"
        case 7: return "最高"
        case -1: return "低"
        default: return node.wanted == true ? "已选择" : nil
        }
    }

    private var filePriorityColor: Color {
        if node.wanted == false || node.priority == 0 { return .secondary }
        if node.priority == 6 || node.priority == 7 { return HarvestTheme.coral }
        return HarvestTheme.blue
    }
}

private func isVirtualTorrentTracker(_ tracker: [String: Any]) -> Bool {
    let values = [
        tracker.string("announce", "url", "tracker"),
        tracker.string("host"),
        tracker.string("name", "sitename", "site_name")
    ]
    return values.compactMap { $0 }.contains { value in
        let lowered = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowered.hasPrefix("dht") || lowered.hasPrefix("pex") || lowered.hasPrefix("lsd") { return true }
        let normalized = lowered.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return normalized == "dht" || normalized == "pex" || normalized == "lsd"
    }
}

private func isTorrentTrackerAddress(_ value: String) -> Bool {
    let address = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !address.contains(where: \.isWhitespace),
          let url = URLComponents(string: address), let host = url.host, !host.isEmpty,
          let scheme = url.scheme?.lowercased() else { return false }
    return ["http", "https", "udp", "ws", "wss"].contains(scheme)
}

private struct AddTorrentCategoryOption: Identifiable {
    let name: String
    let savePath: String
    var id: String { name }
}

struct AddTorrentSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let downloaders: [DownloaderItem]
    let initialSiteID: Int?
    let locksDownloader: Bool
    let onSaved: () async -> Void
    @State private var input: String
    @State private var downloaderID: Int
    @State private var category = ""
    @State private var savePath = ""
    @State private var suggestedPaths: [String] = []
    @State private var availableCategories: [AddTorrentCategoryOption] = []
    @State private var defaultSavePath = ""
    @State private var isLoadingDownloaderOptions = false
    @State private var sites: [SiteItem] = []
    @State private var siteIdentifier: String
    @State private var cookie: String
    @State private var generateTorrentURL: Bool
    @State private var tags = ""
    @State private var paused = false
    @State private var skipChecking = false
    @State private var showAdvanced = false
    @State private var rename = ""
    @State private var uploadLimit = ""
    @State private var downloadLimit = ""
    @State private var ratioLimit = ""
    @State private var seedingTimeLimit = ""
    @State private var autoManagement = false
    @State private var createSubfolder = false
    @State private var sequentialDownload = false
    @State private var firstLastPiecePriority = false
    @State private var addToTop = false
    @State private var forced = false
    @State private var contentLayout = "Original"
    @State private var stopCondition = ""
    @State private var shareLimitAction = ""
    @State private var isSaving = false

    init(
        downloaders: [DownloaderItem],
        initialInput: String = "",
        initialCookie: String = "",
        initialSiteID: Int? = nil,
        initialSiteKey: String? = nil,
        initialDownloaderID: Int? = nil,
        locksDownloader: Bool = false,
        onSaved: @escaping () async -> Void
    ) {
        self.downloaders = downloaders
        self.initialSiteID = initialSiteID
        self.locksDownloader = locksDownloader
        self.onSaved = onSaved
        _input = State(initialValue: initialInput)
        _downloaderID = State(initialValue: initialDownloaderID ?? 0)
        _siteIdentifier = State(initialValue: initialSiteKey ?? initialSiteID.map { String($0) } ?? "")
        _cookie = State(initialValue: initialCookie)
        let normalizedSite = (initialSiteKey ?? "")
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
        _generateTorrentURL = State(initialValue: normalizedSite == "mteam")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("种子来源") { TextField("磁力链接、种子 URL 或站点种子 ID", text: $input, axis: .vertical).lineLimit(4...8) }
                Section("下载设置") {
                    if locksDownloader, let selectedDownloader {
                        DownloaderIdentityRow(downloader: selectedDownloader)
                    } else {
                        Picker("下载器", selection: $downloaderID) { ForEach(downloaders) { Text($0.name).tag($0.id) } }
                    }
                    TextField("标签，使用逗号分隔", text: $tags)
                    Toggle("添加后暂停", isOn: $paused)
                    Toggle("跳过文件校验", isOn: $skipChecking)
                    Toggle("高级设置", isOn: $showAdvanced)
                }
                Section("下载器分类") {
                    VStack(alignment: .leading, spacing: 9) {
                        if isLoadingDownloaderOptions {
                            HStack(spacing: 9) {
                                ProgressView()
                                Text("正在读取分类与目录")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else if availableCategories.isEmpty {
                            Text("暂无下载器分类")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            CompactFlowLayout(spacing: 8) {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        category = ""
                                        savePath = ""
                                    }
                                } label: {
                                    addTorrentCategoryLabel("不指定", selected: category.isEmpty)
                                }
                                .buttonStyle(.plain)
                                ForEach(availableCategories) { item in
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            category = item.name
                                            savePath = ""
                                        }
                                    } label: {
                                        addTorrentCategoryLabel(item.name, selected: category == item.name)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Label("目录地址", systemImage: "folder")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text(selectedCategoryPath.isEmpty ? "使用下载器默认保存路径" : selectedCategoryPath)
                                .font(.subheadline.monospaced())
                                .foregroundStyle(selectedCategoryPath.isEmpty ? Color.secondary : Color.primary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.72)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(
                                    Color(uiColor: .systemBackground),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
                                }
                        }
                    }
                }
                if showAdvanced {
                    Section("保存路径") {
                        if !suggestedPaths.isEmpty {
                            Picker("常用路径", selection: $savePath) {
                                Text("跟随下载器分类").tag("")
                                ForEach(suggestedPaths, id: \.self) { Text($0).tag($0) }
                            }
                        }
                        TextField("自定义保存路径（可选）", text: $savePath)
                        Text("留空时使用上方分类对应目录；未选择分类时使用下载器默认目录。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Section("下载链接") {
                        Toggle(
                            "自动生成下载链接",
                            isOn: Binding(
                                get: { effectiveGenerateTorrentURL },
                                set: { if !mustGenerateTorrentURL { generateTorrentURL = $0 } }
                            )
                        )
                        .disabled(mustGenerateTorrentURL)
                        TextField("站点标识（批量推送必填）", text: $siteIdentifier)
                            .textInputAutocapitalization(.never)
                        if !sites.isEmpty {
                            Menu("从站点选择") {
                                ForEach(sites) { site in
                                    Button(privacyMaskedText(site.name, enabled: appState.privacyMode)) {
                                        siteIdentifier = site.siteKey.isEmpty ? String(site.id) : site.siteKey
                                        if cookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            cookie = site.cookie
                                        }
                                    }
                                }
                            }
                        }
                        TextField("Cookie（可选）", text: $cookie, axis: .vertical)
                            .lineLimit(2...5)
                            .textInputAutocapitalization(.never)
                    }
                    Section("高级推送") {
                        TextField("任务名称（可选）", text: $rename)
                        TextField("上传限制（KB/s）", text: $uploadLimit).keyboardType(.numberPad)
                        TextField("下载限制（KB/s）", text: $downloadLimit).keyboardType(.numberPad)
                        TextField("分享率限制", text: $ratioLimit).keyboardType(.decimalPad)
                        TextField("做种时间限制（分钟）", text: $seedingTimeLimit).keyboardType(.numberPad)
                        if isQBittorrent {
                            Picker("内容布局", selection: $contentLayout) {
                                Text("原始").tag("Original")
                                Text("不创建子文件夹").tag("NoSubfolder")
                                Text("创建子文件夹").tag("Subfolder")
                            }
                            Picker("停止条件", selection: $stopCondition) {
                                Text("不自动停止").tag("")
                                Text("收到元数据后停止").tag("MetadataReceived")
                                Text("文件校验后停止").tag("FilesChecked")
                            }
                            Picker("分享限制动作", selection: $shareLimitAction) {
                                Text("使用默认").tag("")
                                Text("停止做种").tag("Stop")
                                Text("移除任务").tag("Remove")
                                Text("移除并删除内容").tag("RemoveWithContent")
                                Text("启用超级做种").tag("EnableSuperSeeding")
                            }
                            Toggle("自动种子管理", isOn: $autoManagement)
                            Toggle("创建根目录", isOn: $createSubfolder)
                            Toggle("顺序下载", isOn: $sequentialDownload)
                            Toggle("优先首尾块", isOn: $firstLastPiecePriority)
                            Toggle("添加到队列顶部", isOn: $addToTop)
                            Toggle("强制启动", isOn: $forced)
                        }
                    }
                }
            }
            .navigationTitle("添加种子").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("下载") { Task { await push() } }
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || downloaderID == 0 || isSaving)
                }
            }
            .onAppear {
                if !downloaders.contains(where: { $0.id == downloaderID }) {
                    downloaderID = downloaders.first?.id ?? 0
                }
            }
            .onChange(of: downloaders.map(\.id)) { _, _ in
                if !downloaders.contains(where: { $0.id == downloaderID }) { downloaderID = downloaders.first?.id ?? 0 }
            }
            .task(id: downloaderID) {
                await loadDownloaderOptions()
            }
            .task {
                do {
                    sites = jsonRows(
                        try await appState.api(APIPath.sites, timeoutInterval: 10)
                    ).map(SiteItem.init)
                    if let initialSiteID,
                       let initialSite = sites.first(where: { $0.id == initialSiteID }) {
                        siteIdentifier = initialSite.siteKey.isEmpty ? String(initialSite.id) : initialSite.siteKey
                        if cookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            cookie = initialSite.cookie
                        }
                    }
                } catch {
                    sites = []
                }
            }
            .overlay { if isSaving { ProgressView().controlSize(.large) } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var selectedDownloader: DownloaderItem? {
        downloaders.first { $0.id == downloaderID }
    }

    private var selectedCategoryPath: String {
        let manualPath = savePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !manualPath.isEmpty { return manualPath }
        guard !category.isEmpty else { return defaultSavePath }
        let categoryPath = availableCategories.first {
            $0.name.caseInsensitiveCompare(category) == .orderedSame
        }?.savePath.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return categoryPath.isEmpty ? defaultSavePath : categoryPath
    }

    private func addTorrentCategoryLabel(_ title: String, selected: Bool) -> some View {
        Text(title)
            .font(.caption.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? HarvestTheme.blue : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                selected ? HarvestTheme.blue.opacity(0.11) : Color.primary.opacity(0.045),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(selected ? HarvestTheme.blue.opacity(0.35) : Color.primary.opacity(0.07))
            }
    }

    @MainActor private func loadDownloaderOptions() async {
        guard downloaderID > 0 else {
            availableCategories = []
            defaultSavePath = ""
            suggestedPaths = []
            category = ""
            savePath = ""
            return
        }
        let requestedDownloaderID = downloaderID
        isLoadingDownloaderOptions = true
        defer {
            if downloaderID == requestedDownloaderID {
                isLoadingDownloaderOptions = false
            }
        }
        availableCategories = []
        defaultSavePath = ""
        suggestedPaths = []
        category = ""
        savePath = ""
        async let categoriesValue = optionalAddTorrentAPIValue(
            appState,
            path: APIPath.downloaderCategories + "\(requestedDownloaderID)",
            label: "下载器分类"
        )
        async let preferencesValue = optionalAddTorrentAPIValue(
            appState,
            path: APIPath.downloaderPreferences + "\(requestedDownloaderID)",
            label: "下载器默认目录",
            timeoutInterval: 8
        )
        async let pathsValue = optionalAddTorrentAPIValue(appState, path: APIPath.downloaderPaths, label: "常用路径")
        let values = await (categoriesValue, preferencesValue, pathsValue)
        guard !Task.isCancelled, downloaderID == requestedDownloaderID else { return }
        availableCategories = values.0.map(normalizedAddTorrentCategories) ?? []
        defaultSavePath = values.1.map { downloaderDefaultSavePath(from: $0) } ?? ""
        suggestedPaths = values.2.map(jsonPathStrings) ?? []
        if !category.isEmpty,
           !availableCategories.contains(where: { $0.name.caseInsensitiveCompare(category) == .orderedSame }) {
            category = ""
        }
    }

    private func normalizedAddTorrentCategories(_ raw: Any) -> [AddTorrentCategoryOption] {
        let payload: Any = jsonPayloadDictionary(raw) ?? raw
        let rows = jsonRows(payload)
        if !rows.isEmpty {
            var seen = Set<String>()
            return rows.compactMap { row -> AddTorrentCategoryOption? in
                guard let name = normalizedAddTorrentCategoryName(row.string("name", "category", "hash") ?? ""),
                      seen.insert(name.lowercased()).inserted else { return nil }
                return AddTorrentCategoryOption(
                    name: name,
                    savePath: row.string("savePath", "save_path", "path", "downloadDir", "download_dir") ?? ""
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        if let dictionary = payload as? [String: Any] {
            var seen = Set<String>()
            let values = dictionary.compactMap { key, value -> AddTorrentCategoryOption? in
                let nested = value as? [String: Any]
                guard let name = normalizedAddTorrentCategoryName(nested?.string("name", "category") ?? key),
                      seen.insert(name.lowercased()).inserted else { return nil }
                let path = nested?.string("savePath", "save_path", "path", "downloadDir", "download_dir")
                    ?? (value as? String)
                    ?? ""
                return AddTorrentCategoryOption(name: name, savePath: path)
            }
            if !values.isEmpty {
                return values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            }
        }
        var seen = Set<String>()
        return jsonStrings(payload).compactMap(normalizedAddTorrentCategoryName)
            .filter { seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { AddTorrentCategoryOption(name: $0, savePath: "") }
    }

    private func normalizedAddTorrentCategoryName(_ value: String) -> String? {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return String(name.prefix(128))
    }

    private var isQBittorrent: Bool {
        guard let selectedDownloader else { return false }
        let value = selectedDownloader.category.lowercased()
        return !value.contains("tr") && !value.contains("transmission")
    }

    private var mustGenerateTorrentURL: Bool {
        siteRequiresGeneratedTorrentURL(siteIdentifier, sites: sites)
    }

    private var effectiveGenerateTorrentURL: Bool {
        generateTorrentURL || mustGenerateTorrentURL
    }

    @MainActor private func push() async {
        let urls = parsedTorrentInputs(input)
        guard !urls.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }

        var body: [String: Any] = [
            "is_paused": paused,
            "is_skip_checking": skipChecking
        ]
        if urls.count == 1 { body["urls"] = urls[0] }
        else { body["urls"] = urls }
        let trimmedPath = savePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        let tagValues = tags.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !trimmedPath.isEmpty { body["save_path"] = trimmedPath }
        if !trimmedCategory.isEmpty { body["category"] = trimmedCategory }
        let trimmedSiteIdentifier = siteIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCookie = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        if effectiveGenerateTorrentURL && !trimmedSiteIdentifier.isEmpty { body["site_id"] = trimmedSiteIdentifier }
        if !trimmedCookie.isEmpty { body["cookie"] = trimmedCookie }
        if !tagValues.isEmpty { body["tags"] = tagValues }
        if !rename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { body["rename"] = rename.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let value = Int(uploadLimit), value > 0 { body["upload_limit"] = value }
        if let value = Int(downloadLimit), value > 0 { body["download_limit"] = value }
        if let value = Double(ratioLimit) { body["ratio_limit"] = value }
        if let value = Int(seedingTimeLimit) { body["seeding_time_limit"] = value }
        let torrentIDs = urls.compactMap(torrentIDFromInput).uniqued()
        if torrentIDs.count == 1 {
            body["ids"] = torrentIDs[0]
            body["tid"] = torrentIDs[0]
        }
        else if !torrentIDs.isEmpty { body["ids"] = torrentIDs }

        if isQBittorrent {
            body["use_auto_torrent_management"] = autoManagement
            body["is_root_folder"] = createSubfolder
            body["is_sequential_download"] = sequentialDownload
            body["is_first_last_piece_priority"] = firstLastPiecePriority
            body["add_to_top_of_queue"] = addToTop
            body["content_layout"] = contentLayout
            body["forced"] = forced
            if !stopCondition.isEmpty { body["stop_condition"] = stopCondition }
            if !shareLimitAction.isEmpty { body["share_limit_action"] = shareLimitAction }
        }

        if appState.isNewPToolsBackend {
            var goBody: [String: Any] = [
                "urls": urls,
                "paused": paused,
                "skip_checking": skipChecking
            ]
            if urls.count == 1 { goBody["url"] = urls[0] }
            if !trimmedPath.isEmpty { goBody["save_path"] = trimmedPath }
            if !trimmedCategory.isEmpty { goBody["category"] = trimmedCategory }
            if !trimmedCookie.isEmpty { goBody["cookie"] = trimmedCookie }
            if !tagValues.isEmpty { goBody["tags"] = tagValues.joined(separator: ",") }
            if await appState.perform("\(APIPath.pushTorrent)/\(downloaderID)", method: .post, body: goBody) {
                await onSaved()
                dismiss()
            }
            return
        }

        if urls.count > 1 {
            let selectedSite = sites.first {
                String($0.id) == trimmedSiteIdentifier
                    || $0.siteKey.caseInsensitiveCompare(trimmedSiteIdentifier) == .orderedSame
                    || $0.name.caseInsensitiveCompare(trimmedSiteIdentifier) == .orderedSame
            }
            guard let batchSiteID = selectedSite?.id ?? Int(trimmedSiteIdentifier), batchSiteID > 0 else {
                appState.presentedError = "批量推送需要可识别的站点 ID"
                return
            }
            guard !torrentIDs.isEmpty else {
                appState.presentedError = "批量推送未解析到种子 ID，请输入种子 ID 或详情链接"
                return
            }
            if let data = try? JSONSerialization.data(withJSONObject: tagValues),
               let encoded = String(data: data, encoding: .utf8) { body["tags"] = encoded }
            if await appState.perform("\(APIPath.pushTorrentMonkey)\(downloaderID)/\(batchSiteID)", method: .post, body: body) {
                await onSaved()
                dismiss()
            }
        } else if await appState.perform("\(APIPath.pushTorrent)/\(downloaderID)", method: .post, body: body) {
            await onSaved()
            dismiss()
        }
    }

    private func parsedTorrentInputs(_ value: String) -> [String] {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;，；"))
        return value.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .uniqued()
    }

    private func torrentIDFromInput(_ value: String) -> String? {
        let raw = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty, raw.allSatisfy(\.isNumber) { return raw }
        if let components = URLComponents(string: raw) {
            for key in ["tid", "id", "torrentid", "topicid"] {
                if let item = components.queryItems?.first(where: { $0.name.lowercased() == key }),
                   let value = item.value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty { return value }
            }
            for segment in components.path.split(separator: "/").reversed() {
                let value = String(segment)
                if value.allSatisfy(\.isNumber) { return value }
            }
        }
        guard let expression = try? NSRegularExpression(pattern: #"[?&](?:tid|id|torrentid|topicid)=([^&#]+)"#, options: .caseInsensitive),
              let match = expression.firstMatch(in: raw, range: NSRange(raw.startIndex..<raw.endIndex, in: raw)),
              let range = Range(match.range(at: 1), in: raw) else { return nil }
        return String(raw[range]).removingPercentEncoding ?? String(raw[range])
    }
}

private extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

struct DownloaderEditorSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let downloader: DownloaderItem?
    let onSaved: () async -> Void
    @State private var name: String
    @State private var type: String
    @State private var networkProtocol: String
    @State private var host: String
    @State private var externalHost: String
    @State private var port: String
    @State private var username: String
    @State private var password: String
    @State private var enabled: Bool
    @State private var brush: Bool
    @State private var sortID: String
    @State private var torrentPath: String
    @State private var suggestedPaths: [String] = []
    @State private var isLoadingPaths = false
    @State private var isSaving = false
    @State private var validationError: String?

    init(downloader: DownloaderItem? = nil, onSaved: @escaping () async -> Void) {
        self.downloader = downloader
        self.onSaved = onSaved
        _name = State(initialValue: downloader?.name ?? "")
        _type = State(initialValue: downloader?.category ?? "Qb")
        _networkProtocol = State(initialValue: downloader?.networkProtocol ?? "http")
        _host = State(initialValue: downloader?.host ?? "")
        _externalHost = State(initialValue: downloader?.externalHost ?? "")
        _port = State(initialValue: downloader.map { String($0.port) } ?? "8080")
        _username = State(initialValue: downloader?.username ?? "")
        _password = State(initialValue: downloader?.password ?? "")
        _enabled = State(initialValue: downloader?.enabled ?? true)
        _brush = State(initialValue: downloader?.brush ?? false)
        _sortID = State(initialValue: downloader.map { String($0.sortID) } ?? "0")
        _torrentPath = State(initialValue: downloader?.torrentPath ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("下载器") {
                    TextField("名称", text: $name)
                    Picker("类型", selection: $type) { Text("qBittorrent").tag("Qb"); Text("Transmission").tag("Tr") }
                    Picker("协议", selection: $networkProtocol) { Text("HTTP").tag("http"); Text("HTTPS").tag("https") }
                    TextField("主机地址", text: $host).textInputAutocapitalization(.never).keyboardType(.URL)
                    TextField("端口", text: $port).keyboardType(.numberPad)
                    TextField("外部访问地址（可选）", text: $externalHost).textInputAutocapitalization(.never).keyboardType(.URL)
                }
                Section("认证") { TextField("账号", text: $username); SecureField("密码", text: $password) }
                Section("任务") {
                    Toggle("启用下载器", isOn: $enabled)
                    Toggle("参与辅种", isOn: Binding(get: { !brush }, set: { brush = !$0 }))
                    if isLoadingPaths { HStack { ProgressView(); Text("正在读取种子目录").foregroundStyle(.secondary) } }
                    if !suggestedPaths.isEmpty {
                        Picker("种子文件目录", selection: $torrentPath) {
                            Text("请选择").tag("")
                            ForEach(suggestedPaths, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    TextField("种子文件目录", text: $torrentPath)
                }
                if let validationError {
                    Section { Label(validationError, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(HarvestTheme.coral) }
                }
            }
            .navigationTitle(downloader == nil ? "添加下载器" : "编辑下载器").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await save() } }
                        .disabled(name.isEmpty || host.isEmpty || isSaving)
                }
            }
            .overlay { if isSaving { ProgressView().controlSize(.large) } }
            .task { await loadSuggestedPaths() }
        }
    }

    @MainActor private func loadSuggestedPaths() async {
        isLoadingPaths = true
        defer { isLoadingPaths = false }
        do {
            suggestedPaths = jsonPathStrings(try await appState.api(APIPath.downloaderPaths))
            if !torrentPath.isEmpty, !suggestedPaths.contains(torrentPath) { suggestedPaths.insert(torrentPath, at: 0) }
            if torrentPath.isEmpty { torrentPath = suggestedPaths.first ?? "" }
        } catch {
            if !torrentPath.isEmpty { suggestedPaths = [torrentPath] }
        }
    }

    @MainActor private func save() async {
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPath = torrentPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty else { validationError = "请输入下载器名称"; return }
        guard !normalizedHost.isEmpty else { validationError = "请输入主机地址"; return }
        guard let portValue = Int(port.trimmingCharacters(in: .whitespacesAndNewlines)), (1...65_535).contains(portValue) else {
            validationError = "端口必须在 1 到 65535 之间"
            return
        }
        guard !normalizedUsername.isEmpty else { validationError = "请输入下载器账号"; return }
        guard !password.isEmpty else { validationError = "请输入下载器密码"; return }
        guard !normalizedPath.isEmpty else { validationError = "请选择种子文件目录"; return }

        validationError = nil
        isSaving = true
        defer { isSaving = false }
        var body = downloader?.raw ?? [:]
        body["name"] = normalizedName
        body["category"] = type
        body["protocol"] = networkProtocol
        body["host"] = normalizedHost
        let normalizedExternalHost = externalHost.trimmingCharacters(in: .whitespacesAndNewlines)
        body["external_host"] = normalizedExternalHost.isEmpty
            ? "\(networkProtocol)://\(normalizedHost):\(portValue)"
            : normalizedExternalHost
        body["port"] = portValue
        body["username"] = normalizedUsername
        body["password"] = password
        body["is_active"] = enabled
        body["brush"] = brush
        body["sort_id"] = Int(sortID) ?? downloader?.sortID ?? 0
        body["torrent_path"] = normalizedPath
        let path = downloader.map { "\(APIPath.downloaders)/\($0.id)" } ?? APIPath.downloaders
        let method: HTTPMethod = downloader == nil ? .post : .put
        if await appState.perform(path, method: method, body: body) {
            await onSaved()
            dismiss()
        }
    }
}

private enum DownloaderPreferenceKind: Equatable {
    case boolean
    case integer
    case decimal
    case text
    case json
}

private struct DownloaderPreferenceDraft: Identifiable {
    let key: String
    let section: String
    let kind: DownloaderPreferenceKind
    var text: String
    var boolValue: Bool
    var id: String { key }

    init(key: String, value: Any, section: String) {
        self.key = key
        self.section = section
        if let bool = value as? Bool {
            kind = .boolean
            boolValue = bool
            text = ""
        } else if let integer = value as? Int {
            kind = .integer
            boolValue = false
            text = String(integer)
        } else if let number = value as? NSNumber {
            kind = .decimal
            boolValue = false
            text = number.stringValue
        } else if value is [Any] || value is [String: Any] {
            kind = .json
            boolValue = false
            text = prettyJSON(value)
        } else {
            kind = .text
            boolValue = false
            text = value is NSNull ? "" : String(describing: value)
        }
    }

    func resolvedValue() throws -> Any {
        switch kind {
        case .boolean:
            return boolValue
        case .integer:
            guard let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw APIError(statusCode: 0, message: "\(preferenceLabel(key)) 必须是整数")
            }
            return value
        case .decimal:
            guard let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw APIError(statusCode: 0, message: "\(preferenceLabel(key)) 必须是数字")
            }
            return value
        case .text:
            return text
        case .json:
            guard let data = text.data(using: .utf8) else { return [] }
            return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        }
    }
}

private struct DownloaderPreferenceChoice: Identifiable {
    let value: String
    let title: String
    var id: String { value }
}

private let transmissionWritablePreferenceKeys: Set<String> = [
    "download-dir", "incomplete-dir", "incomplete-dir-enabled", "rename-partial-files",
    "speed-limit-down", "speed-limit-up", "speed-limit-down-enabled", "speed-limit-up-enabled",
    "alt-speed-down", "alt-speed-up", "alt-speed-enabled", "alt-speed-time-enabled",
    "alt-speed-time-begin", "alt-speed-time-end", "alt-speed-time-day",
    "peer-limit-global", "peer-limit-per-torrent", "peer-port", "port-forwarding-enabled",
    "peer-port-random-on-start", "tcp-enabled", "download-queue-enabled", "download-queue-size",
    "seed-queue-enabled", "seed-queue-size", "queue-stalled-enabled", "queue-stalled-minutes",
    "seedRatioLimited", "seedRatioLimit", "idle-seeding-limit-enabled", "idle-seeding-limit",
    "dht-enabled", "pex-enabled", "lpd-enabled", "utp-enabled", "encryption",
    "blocklist-enabled", "blocklist-url", "start-added-torrents", "trash-original-torrent-files",
    "cache-size-mb"
]

struct DownloaderSettingsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let downloader: DownloaderItem
    let initialSection: String?
    @State private var drafts: [DownloaderPreferenceDraft] = []
    @State private var selectedSection = ""
    @State private var query = ""
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var parseError: String?

    init(downloader: DownloaderItem, initialSection: String? = nil) {
        self.downloader = downloader
        self.initialSection = initialSection
    }

    private var isTransmission: Bool { downloader.category.lowercased().contains("tr") || downloader.category.lowercased().contains("trans") }
    private var sections: [String] {
        let preferred = isTransmission
            ? ["下载设置", "带宽设置", "网络设置", "队列设置", "高级"]
            : ["行为", "下载", "连接", "速度", "协议与队列", "订阅", "远程管理", "高级"]
        return preferred.filter { section in drafts.contains { $0.section == section } }
    }
    private var visibleDrafts: [DownloaderPreferenceDraft] {
        drafts.filter { draft in
            (selectedSection.isEmpty || draft.section == selectedSection)
                && (query.isEmpty || preferenceLabel(draft.key).localizedCaseInsensitiveContains(query) || draft.key.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if isLoading {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                } else {
                    if initialSection == nil {
                        Section {
                            Picker("设置分组", selection: $selectedSection) {
                                ForEach(sections, id: \.self) { Text($0).tag($0) }
                            }
                        }
                    }
                    Section(selectedSection) {
                        ForEach(visibleDrafts) { draft in preferenceControl(draft) }
                    }
                    if visibleDrafts.isEmpty {
                        Section { Text("没有匹配的设置项").foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                    }
                }
                if let parseError {
                    Section { Label(parseError, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(HarvestTheme.coral) }
                }
            }
            .searchable(text: $query, prompt: "搜索设置")
            .navigationTitle("\(downloader.name) · \(initialSection == nil ? "参数设置" : "限速设置")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await save() } }.disabled(isLoading || isSaving || drafts.isEmpty)
                }
            }
            .overlay { if isSaving { ProgressView().controlSize(.large) } }
            .task { await load() }
        }
    }

    @ViewBuilder private func preferenceControl(_ draft: DownloaderPreferenceDraft) -> some View {
        let choices = preferenceChoices(draft.key, transmission: isTransmission)
        if isTransmission && draft.key == "alt-speed-time-day" {
            TransmissionWeekdaySelector(selection: textBinding(draft.key))
        } else if !choices.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Picker(preferenceLabel(draft.key), selection: textBinding(draft.key)) {
                    if !choices.contains(where: { $0.value == draft.text }) {
                        Text("当前值：\(draft.text)").tag(draft.text)
                    }
                    ForEach(choices) { choice in Text(choice.title).tag(choice.value) }
                }
            }
        } else {
            switch draft.kind {
            case .boolean:
                Toggle(preferenceLabel(draft.key), isOn: boolBinding(draft.key))
            case .integer, .decimal:
                TextField(preferenceLabel(draft.key), text: textBinding(draft.key))
                    .keyboardType(draft.kind == .integer ? .numbersAndPunctuation : .decimalPad)
            case .text:
                if draft.key.lowercased().contains("password") {
                    SecureField(preferenceLabel(draft.key), text: textBinding(draft.key))
                } else {
                    TextField(preferenceLabel(draft.key), text: textBinding(draft.key), axis: .vertical).lineLimit(1...5)
                }
            case .json:
                VStack(alignment: .leading, spacing: 5) {
                    Text(preferenceLabel(draft.key)).font(.subheadline)
                    TextEditor(text: textBinding(draft.key)).font(.caption.monospaced()).frame(minHeight: 100)
                }
            }
        }
    }

    private func boolBinding(_ key: String) -> Binding<Bool> {
        Binding(
            get: { drafts.first(where: { $0.key == key })?.boolValue ?? false },
            set: { value in
                guard let index = drafts.firstIndex(where: { $0.key == key }) else { return }
                drafts[index].boolValue = value
            }
        )
    }

    private func textBinding(_ key: String) -> Binding<String> {
        Binding(
            get: { drafts.first(where: { $0.key == key })?.text ?? "" },
            set: { value in
                guard let index = drafts.firstIndex(where: { $0.key == key }) else { return }
                drafts[index].text = value
            }
        )
    }

    @MainActor private func load() async {
        defer { isLoading = false }
        do {
            let raw = try await appState.api(
                "\(APIPath.downloaderPreferences)\(downloader.id)",
                query: ["with_status": true]
            )
            let root = jsonPayloadDictionary(raw) ?? jsonDictionary(raw) ?? [:]
            let preferences = root.dict("prefs", "preferences") ?? root
            let editableKeys = preferences.keys.filter { key in
                !isTransmission || transmissionWritablePreferenceKeys.contains(key)
            }
            drafts = editableKeys.sorted().compactMap { key in
                guard let value = preferences[key] else { return nil }
                return DownloaderPreferenceDraft(key: key, value: value, section: preferenceSection(key, transmission: isTransmission))
            }
            selectedSection = initialSection.flatMap { requested in
                sections.first(where: { $0 == requested })
            } ?? sections.first ?? ""
        } catch { appState.presentedError = error.localizedDescription }
    }

    @MainActor private func save() async {
        do {
            var value: [String: Any] = [:]
            for draft in drafts { value[draft.key] = try draft.resolvedValue() }
            parseError = nil
            isSaving = true
            defer { isSaving = false }
            if await appState.perform(
                "\(APIPath.downloaderPreferences)\(downloader.id)",
                method: .put,
                body: value
            ) { dismiss() }
        } catch { parseError = error.localizedDescription }
    }
}

private struct TransmissionWeekdaySelector: View {
    @Binding var selection: String

    private let days: [(bit: Int, label: String)] = [
        (2, "周一"), (4, "周二"), (8, "周三"), (16, "周四"),
        (32, "周五"), (64, "周六"), (1, "周日")
    ]

    private var value: Int { Int(selection) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("备用限速生效日期").font(.subheadline)
            HStack(spacing: 8) {
                presetButton("每天", value: 127)
                presetButton("工作日", value: 62)
                presetButton("周末", value: 65)
            }
            CompactFlowLayout(spacing: 7) {
                ForEach(days, id: \.bit) { day in
                    let selected = value & day.bit != 0
                    Button { toggle(day.bit) } label: {
                        Text(day.label)
                            .font(.caption.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? HarvestTheme.blue : Color.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                selected ? HarvestTheme.blue.opacity(0.11) : Color.primary.opacity(0.045),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(selected ? HarvestTheme.blue.opacity(0.35) : Color.primary.opacity(0.07))
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("可多选星期；“每天、工作日、周末”可快速设置。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func presetButton(_ title: String, value preset: Int) -> some View {
        Button {
            selection = String(preset)
        } label: {
            HStack(spacing: 5) {
                if value == preset { Image(systemName: "checkmark") }
                Text(title)
            }
            .font(.caption.weight(.medium))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(value == preset ? HarvestTheme.blue : Color.secondary)
    }

    private func toggle(_ bit: Int) {
        let next = (value & bit) == 0 ? (value | bit) : (value & ~bit)
        selection = String(next)
    }
}

private func preferenceChoices(_ key: String, transmission: Bool) -> [DownloaderPreferenceChoice] {
    func choices(_ values: [(String, String)]) -> [DownloaderPreferenceChoice] {
        values.map { DownloaderPreferenceChoice(value: $0.0, title: $0.1) }
    }
    if transmission {
        guard key == "encryption" else { return [] }
        return choices([
            ("tolerated", "允许明文"), ("preferred", "优先加密"), ("required", "强制加密")
        ])
    }
    switch key {
    case "locale":
        return choices([("zh_CN", "简体中文"), ("en", "英语"), ("ja", "日语"), ("ko", "韩语")])
    case "torrent_content_layout":
        return choices([("Original", "原始"), ("Subfolder", "子文件夹"), ("NoSubfolder", "无子文件夹")])
    case "torrent_stop_condition":
        return choices([("None", "无"), ("MetadataReceived", "获取元数据后"), ("FilesChecked", "文件校验后")])
    case "bittorrent_protocol":
        return choices([("0", "TCP 与 µTP"), ("1", "仅 TCP"), ("2", "仅 µTP")])
    case "proxy_type":
        return choices([("None", "无"), ("SOCKS4", "SOCKS4"), ("SOCKS5", "SOCKS5"), ("HTTP", "HTTP")])
    case "resume_data_storage_type":
        return choices([("Legacy", "传统模式"), ("SQLite", "SQLite")])
    case "torrent_content_remove_option":
        return choices([("Delete", "删除"), ("MoveToTrash", "移动到回收站")])
    case "file_log_age_type":
        return choices([("0", "天"), ("1", "月"), ("2", "年")])
    case "scheduler_days":
        return choices([("0", "每天"), ("62", "工作日"), ("65", "周末")])
    case "encryption":
        return choices([("0", "允许加密"), ("1", "强制加密"), ("2", "禁用加密")])
    case "max_ratio_act":
        return choices([("0", "暂停任务"), ("1", "删除任务")])
    case "dyndns_service":
        return choices([("0", "DynDNS"), ("1", "NoIP")])
    case "disk_io_type":
        return choices([("0", "默认"), ("1", "mmap")])
    case "disk_io_read_mode", "disk_io_write_mode":
        return choices([("0", "禁用 OS 缓存"), ("1", "启用 OS 缓存")])
    case "utp_tcp_mixed_mode":
        return choices([("0", "优先使用 TCP"), ("1", "优先使用 µTP"), ("2", "仅 TCP")])
    case "upload_choking_algorithm":
        return choices([("0", "轮询"), ("1", "最快上传"), ("2", "反吸血")])
    case "upload_slots_behavior":
        return choices([("0", "固定上传槽位"), ("1", "根据上传速度调整")])
    case "auto_delete_mode":
        return choices([("0", "不自动删除"), ("1", "删除原始 .torrent 文件")])
    default:
        return []
    }
}

private func preferenceSection(_ key: String, transmission: Bool) -> String {
    let value = key.lowercased()
    if transmission {
        if hasAnyPrefix(value, ["speed-limit", "alt-speed"]) { return "带宽设置" }
        if hasAnyPrefix(value, ["peer-", "dht-", "pex-", "lpd-", "utp-", "blocklist-"])
            || containsAny(value, ["port-forward"])
            || equalsAny(value, ["tcp-enabled", "encryption"]) {
            return "网络设置"
        }
        if value.contains("queue") { return "队列设置" }
        if containsAny(value, [
            "download-dir", "incomplete", "partial", "seedratio", "seeding-limit",
            "start-added", "trash-original", "cache-size"
        ]) {
            return "下载设置"
        }
        return "高级"
    }
    if value.hasPrefix("rss_") { return "订阅" }
    if hasAnyPrefix(value, ["web_ui", "bypass_", "alternative_webui", "dyndns_"])
        || value == "use_https" {
        return "远程管理"
    }
    if hasAnyPrefix(value, [
        "dl_limit", "up_limit", "alt_dl", "alt_up", "scheduler", "schedule_", "limit_"
    ]) {
        return "速度"
    }
    if hasAnyPrefix(value, ["listen_", "max_connec", "max_uploads", "proxy_"])
        || value == "upnp"
        || value.contains("port") {
        return "连接"
    }
    if equalsAny(value, ["dht", "pex", "lsd"])
        || containsAny(value, ["encryption", "anonymous", "queueing"])
        || hasAnyPrefix(value, [
            "max_active", "slow_torrent", "max_ratio", "max_seeding", "add_trackers", "embedded_tracker"
        ]) {
        return "协议与队列"
    }
    if containsAny(value, [
        "save_path", "temp_path", "incomplete", "category_changed", "torrent_changed",
        "preallocate", "unwanted"
    ]) || hasAnyPrefix(value, [
        "export_", "auto_tmm", "mail_notification", "autorun", "add_to_top", "add_stopped"
    ]) {
        return "下载"
    }
    if hasAnyPrefix(value, ["confirm_", "file_log"])
        || containsAny(value, ["performance_warning", "status_bar", "torrent_content_layout"]) {
        return "行为"
    }
    return "高级"
}

private func hasAnyPrefix(_ value: String, _ prefixes: [String]) -> Bool {
    prefixes.contains { value.hasPrefix($0) }
}

private func containsAny(_ value: String, _ fragments: [String]) -> Bool {
    fragments.contains { value.contains($0) }
}

private func equalsAny(_ value: String, _ candidates: [String]) -> Bool {
    candidates.contains(value)
}

private let downloaderDownloadPreferenceLabels: [String: String] = [
    // 下载与文件
    "save_path": "默认保存路径", "download-dir": "默认保存目录", "temp_path": "临时目录",
    "temp_path_enabled": "启用临时目录", "incomplete-dir": "未完成目录", "incomplete-dir-enabled": "启用未完成目录",
    "incomplete_files_ext": "未完成文件添加扩展名", "rename-partial-files": "重命名未完成文件",
    "preallocate_all": "预分配所有文件", "use_unwanted_folder": "使用不需要文件目录",
    "use_category_paths_in_manual_mode": "手动模式使用分类路径", "use_subcategories": "启用子分类",
    "torrent_content_layout": "种子内容布局", "torrent_content_remove_option": "删除内容处理方式",
    "torrent_file_size_limit": "种子文件大小上限", "torrent_stop_condition": "种子自动停止条件",
    "delete_torrent_content_files": "删除任务时删除内容文件", "add_stopped_enabled": "添加种子时保持停止",
    "add_to_top_of_queue": "新种子加入队列顶部", "auto_tmm_enabled": "启用自动种子管理",
    "category_changed_tmm_enabled": "分类变化时自动管理", "torrent_changed_tmm_enabled": "保存路径变化时自动管理",
    "save_path_changed_tmm_enabled": "默认路径变化时自动管理", "export_dir": "复制 .torrent 文件到目录",
    "export_dir_fin": "完成后复制 .torrent 文件到目录", "start-added-torrents": "自动启动新种子",
    "trash-original-torrent-files": "删除原始种子文件", "scan_dirs": "自动监控目录",
    "excluded_file_names": "排除的文件名", "excluded_file_names_enabled": "启用文件名排除规则",
]

private let downloaderSpeedPreferenceLabels: [String: String] = [
    "dl_limit": "下载速度限制", "up_limit": "上传速度限制", "alt_dl_limit": "备用下载速度",
    "alt_up_limit": "备用上传速度", "speed-limit-down": "最大下载速度", "speed-limit-up": "最大上传速度",
    "speed-limit-down-enabled": "启用下载限速", "speed-limit-up-enabled": "启用上传限速",
    "alt-speed-down": "备用下载速度", "alt-speed-up": "备用上传速度", "alt-speed-enabled": "启用备用限速",
    "alt-speed-time-enabled": "启用定时备用限速", "alt-speed-time-begin": "备用限速开始时间",
    "alt-speed-time-end": "备用限速结束时间", "alt-speed-time-day": "备用限速生效日期",
    "scheduler_enabled": "启用限速计划", "scheduler_days": "限速计划生效日期",
    "schedule_from_hour": "限速开始小时", "schedule_from_min": "限速开始分钟",
    "schedule_to_hour": "限速结束小时", "schedule_to_min": "限速结束分钟",
    "limit_lan_peers": "限速也应用于局域网 Peer", "limit_tcp_overhead": "限速包含 TCP 开销",
    "limit_utp_rate": "限速应用于 µTP", "connection_speed": "连接速度上限",
]

private let downloaderConnectionPreferenceLabels: [String: String] = [
    "listen_port": "传入连接端口", "peer-port": "连接端口", "random_port": "使用随机端口",
    "peer-port-random-on-start": "启动时随机连接端口", "max_connec": "全局最大连接数",
    "max_connec_per_torrent": "单种最大连接数", "max_uploads": "全局上传槽位数",
    "max_uploads_per_torrent": "单种上传槽位数", "peer-limit-global": "全局连接用户上限",
    "peer-limit-per-torrent": "单种连接用户上限", "upnp": "启用自动端口映射（UPnP / NAT-PMP）",
    "upnp_lease_duration": "UPnP 租约时长", "port-forwarding-enabled": "启用端口自动映射",
    "tcp-enabled": "启用 TCP", "dht": "启用分布式哈希表（DHT）", "dht-enabled": "启用分布式哈希表（DHT）",
    "dht_bootstrap_nodes": "DHT 引导节点", "pex": "启用用户交换（PEX）", "pex-enabled": "启用用户交换（PEX）",
    "lsd": "启用本地用户发现", "lpd-enabled": "启用本地用户发现", "utp-enabled": "启用 µTP 带宽管理",
    "encryption": "连接加密模式", "anonymous_mode": "启用匿名模式", "bittorrent_protocol": "BitTorrent 传输协议",
    "current_network_interface": "绑定网络接口", "current_interface_name": "当前网络接口名称",
    "current_interface_address": "当前网络接口地址", "outgoing_ports_min": "出站端口范围起始",
    "outgoing_ports_max": "出站端口范围结束", "ip_filter_enabled": "启用 IP 过滤器",
    "ip_filter_path": "IP 过滤器文件", "ip_filter_trackers": "过滤追踪器地址",
    "banned_IPs": "已封禁 IP 列表", "block_peers_on_privileged_ports": "阻止使用特权端口的连接用户",
    "resolve_peer_countries": "解析连接用户所在国家或地区", "reannounce_when_address_changed": "IP 变化后重新汇报",
    "validate_https_tracker_certificate": "验证 HTTPS 追踪器证书", "announce_ip": "向追踪器汇报的 IP",
    "announce_port": "向追踪器汇报的端口", "announce_to_all_tiers": "向所有追踪器层级汇报",
    "announce_to_all_trackers": "向所有追踪器汇报", "merge_trackers": "合并相同追踪器",
    "max_concurrent_http_announces": "最大并发 HTTP 汇报数", "stop_tracker_timeout": "停止追踪器超时",
    "peer_tos": "连接用户流量服务类型", "peer_turnover": "连接用户轮换比例",
    "peer_turnover_cutoff": "连接用户轮换阈值", "peer_turnover_interval": "连接用户轮换间隔",
    "upload_choking_algorithm": "上传阻塞算法", "upload_slots_behavior": "上传槽位调整方式",
    "utp_tcp_mixed_mode": "TCP 与 µTP 混合模式",
]

private let downloaderProxyPreferenceLabels: [String: String] = [
    "proxy_type": "代理类型", "proxy_ip": "代理地址", "proxy_port": "代理端口",
    "proxy_username": "代理用户名", "proxy_password": "代理密码", "proxy_auth_enabled": "启用代理认证",
    "proxy_bittorrent": "种子协议连接使用代理", "proxy_peer_connections": "连接用户使用代理",
    "proxy_hostname_lookup": "通过代理解析主机名", "proxy_rss": "RSS 使用代理", "proxy_misc": "其他请求使用代理",
    "i2p_enabled": "启用 I2P", "i2p_address": "I2P 地址", "i2p_port": "I2P 端口",
    "i2p_mixed_mode": "启用 I2P 混合模式", "i2p_inbound_length": "I2P 入站隧道长度",
    "i2p_inbound_quantity": "I2P 入站隧道数量", "i2p_outbound_length": "I2P 出站隧道长度",
    "i2p_outbound_quantity": "I2P 出站隧道数量",
]

private let downloaderQueuePreferenceLabels: [String: String] = [
    "queueing_enabled": "启用队列管理", "download-queue-enabled": "启用下载队列",
    "download-queue-size": "最大同时下载数", "seed-queue-enabled": "启用上传队列",
    "seed-queue-size": "最大同时上传数", "queue-stalled-enabled": "停滞任务占用队列位置",
    "queue-stalled-minutes": "判定停滞的分钟数", "max_active_checking_torrents": "最大同时校验数",
    "max_active_downloads": "最大活动下载数", "max_active_uploads": "最大活动上传数",
    "max_active_torrents": "最大活动种子数", "dont_count_slow_torrents": "慢速种子不计入活动限制",
    "slow_torrent_dl_rate_threshold": "慢速下载判定速度", "slow_torrent_ul_rate_threshold": "慢速上传判定速度",
    "slow_torrent_inactive_timer": "慢速种子无活动时间", "max_ratio_enabled": "启用分享率限制",
    "max_ratio": "默认分享率上限", "max_ratio_act": "达到分享率后的操作",
    "max_seeding_time_enabled": "启用做种时间限制", "max_seeding_time": "最大做种时间",
    "max_inactive_seeding_time_enabled": "启用无活动做种限制", "max_inactive_seeding_time": "最大无活动做种时间",
    "seedRatioLimited": "启用做种分享率限制", "seedRatioLimit": "默认分享率上限",
    "idle-seeding-limit-enabled": "启用无流量做种限制", "idle-seeding-limit": "无流量做种停止时间",
    "add_trackers_enabled": "自动添加追踪器", "add_trackers": "自动添加的追踪器列表",
    "add_trackers_from_url_enabled": "从网址自动获取追踪器", "add_trackers_url": "追踪器列表网址",
    "add_trackers_url_list": "追踪器列表网址集合", "enable_embedded_tracker": "启用内置追踪器",
    "embedded_tracker_port": "内置追踪器端口", "embedded_tracker_port_forwarding": "自动映射内置追踪器端口",
]

private let downloaderAutomationPreferenceLabels: [String: String] = [
    "rss_processing_enabled": "启用 RSS", "rss_auto_downloading_enabled": "启用 RSS 自动下载",
    "rss_refresh_interval": "RSS 刷新间隔", "rss_fetch_delay": "RSS 请求间隔",
    "rss_max_articles_per_feed": "每个订阅最大文章数", "rss_smart_episode_filters": "RSS 智能剧集过滤器",
    "rss_download_repack_proper_episodes": "RSS 下载 REPACK / PROPER 剧集",
    "mail_notification_enabled": "启用邮件通知", "mail_notification_sender": "发件人地址",
    "mail_notification_email": "收件人地址", "mail_notification_smtp": "SMTP 服务器",
    "mail_notification_ssl_enabled": "SMTP 使用 SSL", "mail_notification_auth_enabled": "SMTP 启用认证",
    "mail_notification_username": "SMTP 用户名", "mail_notification_password": "SMTP 密码",
    "autorun_enabled": "完成后运行外部程序", "autorun_program": "完成后运行的程序",
    "autorun_on_torrent_added_enabled": "添加种子后运行外部程序", "autorun_on_torrent_added_program": "添加种子后运行的程序",
    "python_executable_path": "Python 可执行文件路径",
]

private let downloaderWebPreferenceLabels: [String: String] = [
    "web_ui_address": "网页管理界面监听地址", "web_ui_port": "网页管理界面端口", "web_ui_username": "网页管理界面用户名",
    "web_ui_password": "网页管理界面密码", "use_https": "网页管理界面使用 HTTPS", "ssl_enabled": "启用 SSL",
    "ssl_listen_port": "SSL 监听端口", "web_ui_https_cert_path": "网页管理界面 HTTPS 证书路径",
    "web_ui_https_key_path": "网页管理界面 HTTPS 私钥路径", "web_ui_session_timeout": "网页管理界面会话超时",
    "web_ui_max_auth_fail_count": "网页管理界面最大登录失败次数", "web_ui_ban_duration": "网页管理界面登录封禁时长",
    "web_ui_csrf_protection_enabled": "启用跨站请求伪造防护", "web_ui_clickjacking_protection_enabled": "启用防点击劫持",
    "web_ui_host_header_validation_enabled": "验证网页管理界面主机请求头", "web_ui_domain_list": "允许访问网页管理界面的域名",
    "web_ui_secure_cookie_enabled": "网页管理界面使用安全 Cookie", "web_ui_upnp": "自动映射网页管理界面端口",
    "web_ui_reverse_proxy_enabled": "启用网页管理界面反向代理", "web_ui_reverse_proxies_list": "可信反向代理列表",
    "web_ui_use_custom_http_headers_enabled": "启用自定义 HTTP 请求头", "web_ui_custom_http_headers": "自定义 HTTP 请求头",
    "alternative_webui_enabled": "启用替代网页管理界面", "alternative_webui_path": "替代网页管理界面路径",
    "bypass_local_auth": "本机访问跳过认证", "bypass_auth_subnet_whitelist_enabled": "启用免认证网段",
    "bypass_auth_subnet_whitelist": "免认证网段列表", "dyndns_enabled": "启用动态 DNS",
    "dyndns_service": "动态 DNS 服务商", "dyndns_domain": "动态 DNS 域名",
    "dyndns_username": "动态 DNS 用户名", "dyndns_password": "动态 DNS 密码",
    "ssrf_mitigation": "启用 SSRF 防护", "idn_support_enabled": "启用国际化域名支持",
]

private let downloaderAdvancedPreferenceLabels: [String: String] = [
    "cache-size-mb": "磁盘缓存大小（MB）", "disk_cache": "磁盘缓存大小", "disk_cache_ttl": "磁盘缓存保留时间",
    "disk_io_type": "磁盘 I/O 类型", "disk_io_read_mode": "磁盘读取缓存模式", "disk_io_write_mode": "磁盘写入缓存模式",
    "disk_queue_size": "磁盘队列大小", "async_io_threads": "异步 I/O 线程数", "hashing_threads": "哈希计算线程数",
    "file_pool_size": "文件句柄池大小", "checking_memory_use": "校验内存使用量",
    "memory_working_set_limit": "内存工作集上限", "enable_coalesce_read_write": "合并磁盘读写",
    "enable_piece_extent_affinity": "启用分片范围亲和性", "enable_upload_suggestions": "启用上传分片建议",
    "send_buffer_low_watermark": "发送缓冲区低水位", "send_buffer_watermark": "发送缓冲区高水位",
    "send_buffer_watermark_factor": "发送缓冲区水位系数", "socket_backlog_size": "Socket 等待队列大小",
    "socket_receive_buffer_size": "Socket 接收缓冲区", "socket_send_buffer_size": "Socket 发送缓冲区",
    "request_queue_size": "请求队列大小", "bdecode_depth_limit": "Bencode 最大嵌套深度",
    "bdecode_token_limit": "Bencode 最大标记数", "resume_data_storage_type": "恢复数据存储方式",
    "save_resume_data_interval": "保存恢复数据间隔", "save_statistics_interval": "保存统计数据间隔",
    "refresh_interval": "界面刷新间隔", "performance_warning": "显示性能警告",
    "recheck_completed_torrents": "完成后重新校验种子", "ignore_ssl_errors": "忽略 SSL 错误",
    "mark_of_the_web": "为下载文件添加网络来源标记", "locale": "界面语言",
    "app_instance_name": "应用实例名称", "auto_delete_mode": "自动删除 .torrent 文件模式",
    "file_log_enabled": "启用文件日志", "file_log_path": "日志文件路径", "file_log_max_size": "日志文件大小上限",
    "file_log_age": "日志保留时间", "file_log_age_type": "日志保留时间单位",
    "file_log_backup_enabled": "启用日志备份", "file_log_delete_old": "自动删除旧日志",
    "confirm_torrent_deletion": "删除种子前确认", "confirm_torrent_recheck": "重新校验前确认",
    "status_bar_external_ip": "状态栏显示外网 IP", "blocklist-enabled": "启用 IP 黑名单",
    "blocklist-url": "IP 黑名单网址"
]

private let downloaderPreferenceLabels: [String: String] = {
    let groups: [[String: String]] = [
        downloaderDownloadPreferenceLabels,
        downloaderSpeedPreferenceLabels,
        downloaderConnectionPreferenceLabels,
        downloaderProxyPreferenceLabels,
        downloaderQueuePreferenceLabels,
        downloaderAutomationPreferenceLabels,
        downloaderWebPreferenceLabels,
        downloaderAdvancedPreferenceLabels
    ]
    var labels: [String: String] = [:]
    for group in groups {
        labels.merge(group) { _, latest in latest }
    }
    return labels
}()

private let downloaderPreferenceTokenLabels: [String: String] = [
    "enabled": "启用", "disabled": "禁用", "download": "下载", "down": "下载", "upload": "上传", "up": "上传",
    "speed": "速度", "limit": "限制", "limits": "限制", "path": "路径", "dir": "目录", "file": "文件",
    "files": "文件", "torrent": "种子", "torrents": "种子", "peer": "Peer", "peers": "Peer",
    "tracker": "Tracker", "trackers": "Tracker", "queue": "队列", "port": "端口", "proxy": "代理",
    "address": "地址", "username": "用户名", "password": "密码", "auth": "认证", "network": "网络",
    "connection": "连接", "max": "最大", "min": "最小", "global": "全局", "default": "默认",
    "interval": "间隔", "timeout": "超时", "time": "时间", "day": "日期", "days": "日期",
    "hour": "小时", "hours": "小时", "minute": "分钟", "minutes": "分钟", "cache": "缓存",
    "memory": "内存", "disk": "磁盘", "log": "日志", "logging": "日志", "web": "网页",
    "ui": "界面", "rss": "RSS", "ssl": "SSL", "https": "HTTPS", "http": "HTTP", "tcp": "TCP",
    "utp": "µTP", "dht": "DHT", "pex": "PEX", "lpd": "本地发现", "lsd": "本地发现",
    "ratio": "分享率", "seeding": "做种", "seed": "做种", "active": "活动", "checking": "校验",
    "confirm": "确认", "delete": "删除", "remove": "移除", "start": "启动", "stop": "停止",
    "added": "新增", "alternative": "备用", "schedule": "计划", "scheduler": "计划", "from": "开始",
    "to": "结束", "random": "随机", "interface": "接口", "name": "名称", "type": "类型",
    "size": "大小", "count": "数量", "country": "国家或地区", "resolve": "解析", "validate": "验证",
    "ignore": "忽略", "use": "使用", "auto": "自动", "automatic": "自动", "anonymous": "匿名",
    "encryption": "加密", "notification": "通知", "mail": "邮件", "sender": "发件人", "email": "邮箱",
    "custom": "自定义", "headers": "请求头", "reverse": "反向", "session": "会话", "secure": "安全",
    "advanced": "高级", "performance": "性能", "warning": "警告", "storage": "存储", "resume": "恢复数据"
]

private func preferenceLabel(_ key: String) -> String {
    if let label = downloaderPreferenceLabels[key] { return label }
    let normalized = key
        .replacingOccurrences(of: #"([a-z0-9])([A-Z])"#, with: "$1_$2", options: .regularExpression)
        .replacingOccurrences(of: "-", with: "_")
        .lowercased()
    let tokens = normalized.split(separator: "_").map(String.init).filter { !$0.isEmpty }
    guard !tokens.isEmpty else { return "高级设置" }
    let translated = tokens.compactMap { downloaderPreferenceTokenLabels[$0] }
    guard !translated.isEmpty else { return "其他高级设置" }
    return translated.joined(separator: "") + (translated.count == tokens.count ? "" : "相关设置")
}
