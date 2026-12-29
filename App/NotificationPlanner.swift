import Foundation
import OSLog
import UserNotifications

/// Сповіщення про світло: нагадування, поставлені наперед за опублікованим графіком (спрацьовують і без інтернету), і новини про зміну графіка.
/// Власник черги сповіщень — лише застосунок (віджет їх не чіпає).
enum NotificationPlanner {
    static let prefix = "svitlo."
    static let budget = 60

    /// Чи дозволені сповіщення зараз: nil — користувач ще не відповідав.
    static func authorization() async -> Bool? {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return nil
        }
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    struct Planned {
        let id: String
        let placeId: UUID
        let fire: Date
        let title: String
        let body: String
    }

    /// Чиста функція: які нагадування мають стояти зараз. Рахує за «сирим» графіком (перемикання — окремий стан),
    /// тож приховане налаштуванням «можливо» не породжує хибного «світло повернулось».
    static func plan(places: [Place], stores: [String: ScheduleStore], now: Date) -> [Planned] {
        var perPlace: [[Planned]] = []
        for p in places where p.notificationsOn {
            guard let store = stores[p.regionId] else { continue }
            let todayStart = Kyiv.startOfDay(now)
            let tomorrowStart = Kyiv.calendar.date(byAdding: .day, value: 1, to: todayStart)!
            var all = segments(for: store.days[Kyiv.key(todayStart)]?.queues[p.queue], dayStart: todayStart)
            for seg in segments(for: store.days[Kyiv.key(tomorrowStart)]?.queues[p.queue], dayStart: tomorrowStart) {
                if var last = all.last, last.state == seg.state, last.end == seg.start {
                    last.end = seg.end; all[all.count - 1] = last
                } else { all.append(seg) }
            }
            var list: [Planned] = []
            for (i, seg) in all.enumerated() where seg.state == .off {
                let range = Fmt.range(seg)
                if let w = p.warnBefore {
                    let fire = seg.start.addingTimeInterval(-Double(w) * 60)
                    if fire > now {
                        list.append(Planned(
                            id: "\(prefix)\(p.id.uuidString).off\(w).\(Int(seg.start.timeIntervalSince1970))",
                            placeId: p.id, fire: fire,
                            title: "\(p.name): світло вимкнуть о \(Kyiv.hm(seg.start))",
                            body: "За графіком (черга \(p.queue)) відключення \(range) — через \(Fmt.duration(Double(w) * 60))."))
                    }
                }
                // «Світло повертається» — лише якщо перехід відомий, а не просто закінчились опубліковані дані.
                if p.notifyOn, i + 1 < all.count {
                    let next = all[i + 1]
                    let lead = max(0, p.returnLead ?? 0)
                    let fire = seg.end.addingTimeInterval(-Double(lead) * 60)
                    if fire > now {
                        let when = next.state == .maybe
                            ? "між \(Kyiv.hm(next.start)) і \(Kyiv.hmEnd(next.end))"
                            : "о \(Kyiv.hm(seg.end))"
                        let title = lead == 0 ? "\(p.name): світло має повернутися" : "\(p.name): світло повернеться о \(Kyiv.hm(seg.end))"
                        let body = lead == 0
                            ? "За графіком світло з’являється \(when)."
                            : "За графіком світло з’явиться \(when) — через \(Fmt.duration(Double(lead) * 60))."
                        list.append(Planned(
                            id: "\(prefix)\(p.id.uuidString).on\(lead).\(Int(seg.end.timeIntervalSince1970))",
                            placeId: p.id, fire: fire, title: title, body: body))
                    }
                }
            }
            perPlace.append(list.sorted { $0.fire < $1.fire })
        }
        // Бюджет: спершу найближча подія кожного місця, решта — за часом.
        var result = perPlace.compactMap(\.first)
        let rest = perPlace.flatMap { $0.dropFirst() }.sorted { $0.fire < $1.fire }
        result += rest.prefix(max(0, budget - result.count))
        return result.sorted { $0.fire < $1.fire }
    }

    static func reschedule(places: [Place], stores: [String: ScheduleStore], now: Date) async {
        let center = UNUserNotificationCenter.current()
        let planned = plan(places: places, stores: stores, now: now)
        let wanted = Set(planned.map(\.id))
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }
        let stale = pending.map(\.identifier).filter { !wanted.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }

        // Відключення могли продовжити: початок той самий, а в тексті нагадування старий кінець. Такі ставимо наново.
        let have = Dictionary(pending.map { ($0.identifier, $0.content.title + $0.content.body) }, uniquingKeysWith: { $1 })
        for p in planned where have[p.id] != p.title + p.body {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: p.fire)
            await add(p.id, p.placeId, p.title, p.body, UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        }
    }

    /// Графік змінили: кажемо зараз. Свіжіша новина про ту саму добу заступає попередню.
    static func tell(_ change: ScheduleChange, _ place: Place) async {
        await add("change.\(place.id.uuidString).\(change.day)", place.id, change.title, "\(place.name) · \(change.body)", nil)
    }

    private static func add(_ id: String, _ placeId: UUID, _ title: String, _ body: String, _ trigger: UNNotificationTrigger?) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = placeId.uuidString
        do { try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) } catch {
            Logger().error("Сповіщення не поставлено: \(error.localizedDescription, privacy: .public)")
        }
    }
}
