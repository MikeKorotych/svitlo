import Foundation

// Живий прогін усіх регіонів: ./Tests/run-live-sources.sh
@main struct LiveSources {
    static func main() async {
        let now = Date()
        let today = Kyiv.key(now)
        for r in Regions.all {
            var line = "\(r.id.padding(toLength: 16, withPad: " ", startingAt: 0))"
            for s in r.sources {
                do {
                    let res = try await SourceFetcher.fetch(s, now: now)
                    let t = res.days.first { $0.date == today }
                    line += " | \(s.label): днів \(res.days.count), сьогодні \(t.map { "\($0.queues.count) черг" } ?? "—"), оновл. \(res.updated ?? "?")"
                } catch {
                    line += " | \(s.label): ПОМИЛКА \(error.localizedDescription)"
                }
            }
            print(line)
        }
    }
}
