import Foundation

@main
struct TrackerDomainReplacementChecks {
    static func main() {
        let scoped = TrackerDomainReplacement(
            oldDomain: " tracker.old.example ",
            newDomain: "tracker.new.example",
            downloaderIDs: [9, 2]
        )
        precondition(scoped?.body["old_domain"] as? String == "tracker.old.example")
        precondition(scoped?.body["new_domain"] as? String == "tracker.new.example")
        precondition(scoped?.body["downloader_ids"] as? [Int] == [2, 9])

        let fixed = TrackerDomainReplacement(
            oldDomain: "tracker.old.example",
            newDomain: "tracker.new.example",
            downloaderIDs: [9]
        )
        precondition(fixed?.body["downloader_ids"] as? [Int] == [9])
        precondition(TrackerDomainReplacement(oldDomain: "old.example", newDomain: "new.example", downloaderIDs: []) == nil)
        precondition(TrackerDomainReplacement(oldDomain: "old.example", newDomain: "new.example", downloaderIDs: [0, 9]) == nil)
        precondition(TrackerDomainReplacement(oldDomain: "old.example", newDomain: "OLD.EXAMPLE", downloaderIDs: [9]) == nil)
        precondition(TrackerDomainReplacement(oldDomain: "https://old.example/announce", newDomain: "new.example", downloaderIDs: [9]) == nil)
        print("Tracker 域名与下载器范围检查通过")
    }
}
