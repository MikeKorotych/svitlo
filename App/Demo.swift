import Foundation

/// Вигадані місця й графіки на 19 листопада 2026 року: для знімків у README і для роликів.
/// `Svitlo --demo [18:14] [--panel] [--settings]`. Мережі, збережених місць і нагадувань такий запуск не торкається.
struct Demo {
    let places: [Place]
    let stores: [String: ScheduleStore]
    let now: Date

    init?(arguments: [String]) {
        guard let flag = arguments.firstIndex(of: "--demo") else { return nil }
        let time = (arguments.dropFirst(flag + 1).first ?? "").split(separator: ":").compactMap { Int($0) }
        let day = Kyiv.calendar.date(from: DateComponents(year: 2026, month: 11, day: 19))!
        let now = Kyiv.calendar.date(bySettingHour: time.count == 2 ? time[0] : 18, minute: time.count == 2 ? time[1] : 14, second: 0, of: day)!
        self.now = now

        var home = Place(name: "Дім", symbol: "house.fill", regionId: "lviv", queue: "3.1")
        (home.warnBefore, home.notifyOn, home.returnLead) = (10, true, 10)
        places = [home, Place(name: "Батьки", symbol: "heart.fill", regionId: "cherkasy", queue: "5.2"),
                  Place(name: "Дача", symbol: "tree.fill", regionId: "kyiv-oblast", queue: "2.1")]

        func store(_ queue: String, _ today: [(Double, Double)], _ tomorrow: [(Double, Double)]) -> ScheduleStore {
            var store = ScheduleStore()
            for (key, outages) in [("2026-11-19", today), ("2026-11-20", tomorrow)] {
                let slots = (0..<48).map { slot in outages.contains { Double(slot) / 2 >= $0.0 && Double(slot) / 2 < $0.1 } ? SlotState.off : .on }
                store.days[key] = DaySchedule(date: key, queues: [queue: slots], note: "", published: "19.11.2026 06:03")
            }
            store.fetchedAt = now.addingTimeInterval(-9 * 60)
            store.sourceName = "OE_OUTAGE_DATA (GitHub)"
            store.sourceUpdated = "19.11.2026 06:03"
            return store
        }
        stores = [
            "lviv": store("3.1", [(0.5, 3.5), (7.5, 11.5), (13.5, 16.5), (19.5, 22)], [(0, 2), (6.5, 8.5), (12.5, 15.5), (18.5, 21)]),
            "cherkasy": store("5.2", [(2, 5), (9, 12), (20, 23)], [(3, 6), (10, 13), (17, 20)]),
            "kyiv-oblast": store("2.1", [(4, 7), (11, 14), (17, 21)], [(1, 4), (8, 11), (15, 18)]),
        ]
    }
}
