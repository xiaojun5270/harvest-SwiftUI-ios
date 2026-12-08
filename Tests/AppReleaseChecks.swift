import Foundation

@main
struct AppReleaseChecks {
    static func main() throws {
        let older = AppReleaseVersion("2026.1205.01+304")!
        let rebuilt = AppReleaseVersion("2026.1205.01+305")!
        precondition(rebuilt > older)
        precondition(AppReleaseVersion("2026.1205.1+305") == rebuilt)
        precondition(AppReleaseVersion("2026.1205.01-beta+305") == nil)

        let hash = String(repeating: "a", count: 64)
        let published = try fixture(hash: hash)
        guard let release = AppRelease(published) else { preconditionFailure("Expected a release") }
        precondition(release.version == rebuilt)
        precondition(release.notes == "- 更新说明")
        let checksum = try release.validatedDigest(.init(
            version: rebuilt.version, build: rebuilt.build, file: AppRelease.packageName, sha256: hash
        ))
        precondition(checksum == hash)
        let wrongChecksum = try? release.validatedDigest(.init(
            version: rebuilt.version, build: rebuilt.build, file: AppRelease.packageName,
            sha256: String(repeating: "b", count: 64)
        ))
        precondition(wrongChecksum == nil)
        let wrongBuild = try? release.validatedDigest(.init(
            version: rebuilt.version, build: older.build, file: AppRelease.packageName, sha256: hash
        ))
        precondition(wrongBuild == nil)

        let rejected = [
            try fixture(hash: hash, repository: "someone/other-app"),
            try fixture(hash: hash, prerelease: true),
            try fixture(hash: hash, files: [AppRelease.packageName, "update.json"]),
            try fixture(hash: hash, tag: "v2026.1205.01+304"),
        ]
        precondition(rejected.allSatisfy { AppRelease($0) == nil })
        let tagged = try fixture(hash: hash, tag: "v2026.1205.01+305")
        precondition(AppRelease(tagged)?.version == rebuilt)
        let padded = AppReleaseVersion("2026.1208.01+001")!
        precondition(padded > rebuilt && padded.build == 1 && padded.label == "2026.1208.01+001")
        let paddedRelease = try fixture(hash: hash, tag: "v2026.1208.01+001", build: "001")
        precondition(AppRelease(paddedRelease)?.version == padded)
        print("App update version, service metadata, and checksum checks passed")
    }

    private static func fixture(
        hash: String,
        repository: String = AppRelease.repository,
        prerelease: Bool = false,
        files: [String] = [AppRelease.packageName, AppRelease.packageName + ".sha256", "update.json"],
        tag: String = "v2026.1205.01",
        build: String = "305"
    ) throws -> AppRelease.GitHubRelease {
        let tagPath = tag.replacingOccurrences(of: "+", with: "%2B")
        let value: [String: Any] = [
            "tag_name": tag, "draft": false, "prerelease": prerelease,
            "published_at": "2026-12-06T08:00:00Z",
            "body": "<!-- harvest-ios-build: \(build) -->\n\n- 更新说明",
            "assets": files.map { file in
                ["name": file, "browser_download_url": "https://github.com/\(repository)/releases/download/\(tagPath)/\(file)",
                 "digest": "sha256:" + hash]
            },
        ]
        let data = try JSONSerialization.data(withJSONObject: value)
        return try JSONDecoder().decode(AppRelease.GitHubRelease.self, from: data)
    }
}
