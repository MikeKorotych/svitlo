import Foundation

// Декодери сторонніх форматів у нашу модель: DaySchedule з 48 півгодинними слотами на чергу.

// MARK: - DTEK-JSON (GitHub-набори uapowerguardkit/outage-data-ua, yaroslav2901/OE_OUTAGE_DATA, gpv-voe-vinnytsia)

/// {"fact":{"today":<unix опівночі за Києвом>,"update":"dd.MM.yyyy HH:mm",
///          "data":{"<unix дня>":{"GPV1.1":{"1":"yes",…,"24":"no"}}}}}
/// Значення години: yes / no / first / second (світла немає перші / другі 30 хв)
/// та maybe / mfirst / msecond (можливо не буде — уся година / перші / другі 30 хв).
enum DtekJSON {
    private struct Root: Decodable { let fact: Fact }
    private struct Fact: Decodable {
        let today: Int?
        let update: String?
        let data: [String: [String: [String: String]]]
    }

    /// - Parameter isPoeCopy: набір переписано з таблиць Полтаваобленерго, де перемикання буває лише після відключення.
    static func parse(_ data: Data, isPoeCopy: Bool = false) throws -> [DaySchedule] {
        let root: Root
        do { root = try JSONDecoder().decode(Root.self, from: data) } catch {
            throw ParseError.unexpectedLayout("DTEK JSON: \(error.localizedDescription)")
        }
        var days: [DaySchedule] = []
        for (dayKey, groups) in root.fact.data {
            guard let ts = Double(dayKey) else { continue }
            // Ключ — опівніч за Києвом; +12 год страхує від зсуву DST при переведенні в дату.
            let date = Kyiv.key(Date(timeIntervalSince1970: ts + 12 * 3600))
            var queues: [String: [SlotState]] = [:]
            for (group, hours) in groups {
                let q = group.hasPrefix("GPV") ? String(group.dropFirst(3)) : group
                var row: [SlotState] = []
                row.reserveCapacity(48)
                for h in 1...24 {
                    guard let v = hours[String(h)] else { break }
                    var pair = halves(v)
                    // Набори-конвертори (OE_OUTAGE_DATA) пишуть «вимкнено, потім перемикання» в одній годині
                    // як msecond. Буквально це «світло є, потім можливо», але відключення почалося раніше
                    // або, в копії Полтаваобленерго, тривало саме ці пів години.
                    let isWholeOutage = isPoeCopy && hours[String(h + 1)].map { halves($0)[0] } == .on
                    if v == "msecond", row.last == .off || isWholeOutage { pair[0] = .off }
                    row += pair
                }
                guard row.count == 48 else {
                    throw ParseError.unexpectedLayout("DTEK JSON: черга \(q) має \(row.count) слотів")
                }
                queues[q] = row
            }
            guard !queues.isEmpty else { continue }
            days.append(DaySchedule(date: date, queues: queues, note: "", published: root.fact.update))
        }
        return days
    }

    static func halves(_ v: String) -> [SlotState] {
        switch v {
        case "yes": return [.on, .on]
        case "no": return [.off, .off]
        case "first": return [.off, .on]
        case "second": return [.on, .off]
        case "maybe": return [.maybe, .maybe]
        case "mfirst": return [.maybe, .on]
        case "msecond": return [.on, .maybe]
        default: return [.maybe, .maybe] // невідоме значення — чесніше показати «можливо»
        }
    }
}

// MARK: - YASNO (офіційний API для Києва й Дніпра)

/// {"1.1":{"today":{"slots":[{"start":0,"end":450,"type":"NotPlanned"}],"date":"2026-11-19T00:00:00+02:00",
///          "status":"ScheduleApplies"},"tomorrow":{…,"status":"WaitingForSchedule"},"updatedOn":"…"}}
enum YasnoJSON {
    private struct Group: Decodable {
        let today: Day?
        let tomorrow: Day?
        let updatedOn: String?
    }
    private struct Day: Decodable {
        let slots: [Slot]?
        let date: String
        let status: String?
    }
    private struct Slot: Decodable {
        let start: Int
        let end: Int
        let type: String
    }

    static func parse(_ data: Data) throws -> [DaySchedule] {
        let groups: [String: Group]
        do { groups = try JSONDecoder().decode([String: Group].self, from: data) } catch {
            throw ParseError.unexpectedLayout("YASNO: \(error.localizedDescription)")
        }
        // Порожня відповідь — збій, а не «графіка немає»: інакше вона знімала б екстрені відключення.
        guard !groups.isEmpty else { throw ParseError.unexpectedLayout("YASNO: немає черг") }
        var byDate: [String: DaySchedule] = [:]
        for (q, g) in groups.sorted(by: { $0.key < $1.key }) {
            let days = [g.today, g.tomorrow].compactMap { $0 }
            guard !days.isEmpty else { throw ParseError.unexpectedLayout("YASNO: черга \(q) без днів") }
            for day in days {
                // Графіка ще немає — день не створюємо.
                if day.status == "WaitingForSchedule" { continue }
                let key = String(day.date.prefix(10))
                guard key.count == 10 else { continue }
                var d = byDate[key] ?? DaySchedule(date: key, queues: [:], note: "", published: g.updatedOn)
                defer { byDate[key] = d }
                // Слоти порожні, бо графік не діє. Без цієї позначки порожнє читалося як «світло весь день».
                if day.status == "EmergencyShutdowns" {
                    d.emergency = (d.emergency ?? []) + [q]
                    continue
                }
                // Незнайомий статус без слотів теж не означає «світло весь день».
                guard let slots = day.slots, !slots.isEmpty || day.status == nil || day.status == "ScheduleApplies" else {
                    throw ParseError.unexpectedLayout("YASNO: черга \(q), статус \(day.status ?? "")")
                }
                var row = [SlotState](repeating: .on, count: 48)
                for s in slots {
                    let state: SlotState
                    switch s.type {
                    case "NotPlanned": continue
                    case "Definite": state = .off
                    default: state = .maybe // Possible, Probable та невідомі
                    }
                    let a = max(0, s.start / 30), b = min(48, (s.end + 29) / 30)
                    if a < b { for i in a..<b { row[i] = state } }
                }
                d.queues[q] = row
            }
        }
        return byDate.values.sorted { $0.date < $1.date }
    }
}
