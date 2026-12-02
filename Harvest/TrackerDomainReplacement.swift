import Foundation

struct TrackerDomainReplacement {
    let oldDomain: String
    let newDomain: String
    let downloaderIDs: [Int]

    init?(oldDomain: String, newDomain: String, downloaderIDs: Set<Int>) {
        let old = oldDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = newDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isDomain(old), Self.isDomain(new),
              old.caseInsensitiveCompare(new) != .orderedSame,
              !downloaderIDs.isEmpty, downloaderIDs.allSatisfy({ $0 > 0 }) else { return nil }
        self.oldDomain = old
        self.newDomain = new
        self.downloaderIDs = downloaderIDs.sorted()
    }

    var body: [String: Any] {
        // Omitting downloader_ids would apply the replacement to every downloader on the server.
        ["old_domain": oldDomain, "new_domain": newDomain, "downloader_ids": downloaderIDs]
    }

    private static func isDomain(_ value: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        return value.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            !label.isEmpty && label.first != "-" && label.last != "-"
                && label.unicodeScalars.allSatisfy { allowed.contains($0) }
        } && !value.isEmpty
    }
}
