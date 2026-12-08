import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct AppReleaseVersion: Comparable, Sendable {
    let version: String
    let build: Int
    let buildLabel: String
    private let components: [Int]

    init?(version: String, build: Int, buildLabel: String? = nil) {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let components = parts.compactMap(Self.decimal)
        guard parts.count == 3, components.count == 3, build > 0 else { return nil }
        self.version = version
        self.build = build
        self.buildLabel = buildLabel ?? String(build)
        self.components = components
    }

    init?(_ label: String) {
        let parts = label.split(separator: "+", omittingEmptySubsequences: false)
        guard parts.count == 2, let build = Self.decimal(parts[1]) else { return nil }
        self.init(version: String(parts[0]), build: build, buildLabel: String(parts[1]))
    }

    var label: String { "\(version)+\(buildLabel)" }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.components == rhs.components && lhs.build == rhs.build
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.components != rhs.components {
            return lhs.components.lexicographicallyPrecedes(rhs.components)
        }
        return lhs.build < rhs.build
    }

    private static func decimal(_ text: Substring) -> Int? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(text)
    }
}

struct AppRelease: Identifiable, Sendable {
    static let repository = "xiaojun5270/harvest-SwiftUI-ios"
    static let releasesPage = URL(string: "https://github.com/\(repository)/releases")!
    static let packageName = "Harvest-unsigned.ipa"

    struct GitHubRelease: Decodable, Sendable {
        struct Asset: Decodable, Sendable {
            let name: String
            let browser_download_url: URL
            let digest: String?
        }

        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let published_at: String?
        let body: String?
        let assets: [Asset]
    }

    struct Manifest: Decodable, Sendable {
        let version: String
        let build: Int
        let file: String
        let sha256: String
    }

    let tag: String
    let version: AppReleaseVersion
    let publishedAt: String
    let notes: String
    let packageURL: URL
    let manifestURL: URL
    let githubDigest: String?
    var id: String { tag }

    init?(_ release: GitHubRelease) {
        guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v") else { return nil }
        let tagLabel = String(release.tag_name.dropFirst())
        let body = release.body ?? ""
        let lines = body.split(whereSeparator: \.isNewline)
        let buildMarker = "<!-- harvest-ios-build: "
        let buildRaw = lines.first { $0.hasPrefix(buildMarker) && $0.hasSuffix(" -->") }
            .map { String($0.dropFirst(buildMarker.count).dropLast(4)).trimmingCharacters(in: .whitespacesAndNewlines) }
        let build = buildRaw.flatMap { Int($0) }
        let parsed = AppReleaseVersion(tagLabel) ?? build.flatMap { AppReleaseVersion(version: tagLabel, build: $0, buildLabel: buildRaw) }
        guard let version = parsed, build.map({ $0 == version.build }) ?? true,
              let package = Self.asset(Self.packageName, in: release),
              Self.asset(Self.packageName + ".sha256", in: release) != nil,
              let manifest = Self.asset("update.json", in: release) else { return nil }

        tag = release.tag_name
        self.version = version
        publishedAt = String((release.published_at ?? "").prefix(10))
        notes = lines.filter { !$0.hasPrefix(buildMarker) }.joined(separator: "\n")
        packageURL = package.browser_download_url
        manifestURL = manifest.browser_download_url
        githubDigest = package.digest
    }

    func validatedDigest(_ manifest: Manifest) throws -> String {
        let hash = manifest.sha256.lowercased()
        guard manifest.version == version.version, manifest.build == version.build,
              manifest.file == Self.packageName,
              hash.utf8.count == 64,
              hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              githubDigest.map({ $0.lowercased() == "sha256:" + hash }) ?? true else {
            throw AppReleaseError.invalidManifest
        }
        return hash
    }

    private static func asset(_ name: String, in release: GitHubRelease) -> GitHubRelease.Asset? {
        let path = "/\(repository)/releases/download/\(release.tag_name)/\(name)"
        return release.assets.first { asset in
            let url = asset.browser_download_url
            let decodedPath = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .percentEncodedPath.removingPercentEncoding
            return asset.name == name && url.scheme == "https" && url.host?.lowercased() == "github.com"
                && url.port == nil && url.user == nil && url.password == nil
                && decodedPath == path && url.query == nil && url.fragment == nil
        }
    }
}

enum AppReleaseError: LocalizedError {
    case requestFailed(Int)
    case invalidManifest

    var errorDescription: String? {
        switch self {
        case .requestFailed(403), .requestFailed(429): "GitHub 请求频率受限，请稍后再试"
        case let .requestFailed(code): "GitHub 发布服务暂时不可用（\(code)）"
        case .invalidManifest: "版本信息或 SHA-256 校验值无效"
        }
    }
}

actor AppReleaseFeed {
    static let shared = AppReleaseFeed()
    private let endpoint = URL(string: "https://api.github.com/repos/\(AppRelease.repository)/releases?per_page=20")!
    private var cached: (releases: [AppRelease], date: Date)?
    private var inFlight: Task<[AppRelease], Error>?

    func releases(force: Bool = false) async throws -> [AppRelease] {
        if let inFlight { return try await inFlight.value }
        if !force, let cached, Date().timeIntervalSince(cached.date) < 6 * 60 * 60 {
            return cached.releases
        }
        let url = endpoint
        let task = Task {
            let data = try await Self.fetch(url, accept: "application/vnd.github+json")
            return try JSONDecoder().decode([AppRelease.GitHubRelease].self, from: data)
                .compactMap(AppRelease.init)
                .sorted { $0.version > $1.version }
        }
        inFlight = task
        defer { inFlight = nil }
        let releases = try await task.value
        cached = (releases, Date())
        return releases
    }

    func checksum(for release: AppRelease) async throws -> String {
        let data = try await Self.fetch(release.manifestURL, accept: "application/json")
        guard let manifest = try? JSONDecoder().decode(AppRelease.Manifest.self, from: data) else {
            throw AppReleaseError.invalidManifest
        }
        return try release.validatedDigest(manifest)
    }

    private static func fetch(_ url: URL, accept: String) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw AppReleaseError.requestFailed(0) }
        guard (200..<300).contains(response.statusCode) else { throw AppReleaseError.requestFailed(response.statusCode) }
        let host = response.url?.host?.lowercased() ?? ""
        guard response.url?.scheme == "https",
              host == "github.com" || host == "api.github.com" || host.hasSuffix(".githubusercontent.com") else {
            throw AppReleaseError.invalidManifest
        }
        return data
    }
}
