import Foundation

// MARK: - Model

/// Стан півгодинного слота за графіком Полтаваобленерго.
enum SlotState: Int, Codable, Sendable {
    case on = 1      // «Увімкнено», електроенергія наявна
    case off = 2     // «Вимкнено», електроенергія відсутня
    case maybe = 3   // Час на перемикання, світла може не бути
}

/// Черги Полтавщини: 1.1 … 6.2.
let allQueues: [String] = (1...6).flatMap { q in ["\(q).1", "\(q).2"] }

/// Графік на одну добу: 48 слотів по 30 хв для кожної черги.
struct DaySchedule: Codable, Sendable, Equatable {
    var date: String                 // yyyy-MM-dd, Київ
    var queues: [String: [SlotState]] // "1.2" -> 48 станів; порожньо, якщо обленерго дало лише незрозумілий текст
    var note: String                 // текст обленерго над таблицею
    var published: String? = nil     // «19 листопада 2026 06:03» — коли обленерго оновило графік
    var noOutages: Bool? = nil       // «…відключення не прогнозується»
    var emergency: [String]? = nil   // черги, для яких графік не діє: екстрені відключення
    var source: String? = nil        // звідки цей день

    static let emergencyTitle = "Екстрені відключення"
    static let emergencyNote = "Графік зараз не діє: світло можуть вимкнути будь-коли."

    func isEmergency(_ queue: String) -> Bool { emergency?.contains(queue) == true }

    /// Усі черги доби: і ті, для яких графік зараз не діє.
    var queueNames: [String] { Set(queues.keys).union(emergency ?? []).sorted(by: queueSort) }
}

struct ScheduleStore: Codable, Sendable, Equatable {
    var days: [String: DaySchedule] = [:]
    var fetchedAt: Date?             // останнє успішне оновлення
    var lastAttemptFailed = false
    var sourceName: String? = nil    // звідки взято останній графік («yasno.ua», «poe.pl.ua»…)
    var sourceUpdated: String? = nil // коли джерело оновило графік, як його подає джерело

    /// Без позначок часу: від них не залежать ні значок, ні віджети, ні нагадування.
    var unstamped: ScheduleStore {
        var store = self
        (store.fetchedAt, store.sourceUpdated) = (nil, nil)
        store.days = days.mapValues {
            var day = $0
            day.published = nil
            return day
        }
        return store
    }
}

// MARK: - Calendar (Europe/Kyiv)

enum Kyiv {
    static let timeZone = TimeZone(identifier: "Europe/Kyiv")!
    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = Locale(identifier: "uk_UA")
        return c
    }()

    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Формат, який чекає poe.pl.ua: dd-MM-yyyy.
    static func requestDate(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%02d-%02d-%04d", c.day!, c.month!, c.year!)
    }

    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    /// Початок півгодинного слота `i` (0…48) доби за київським часом.
    static func slotStart(_ dayStart: Date, _ i: Int) -> Date {
        if i >= 48 { return calendar.date(byAdding: .day, value: 1, to: dayStart)! }
        return calendar.date(bySettingHour: i / 2, minute: (i % 2) * 30, second: 0, of: dayStart) ?? dayStart
    }

    static func hm(_ date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour!, c.minute!)
    }

    /// "24:00" для кінця доби замість "00:00".
    static func hmEnd(_ date: Date) -> String {
        let s = hm(date)
        return s == "00:00" ? "24:00" : s
    }
}

// MARK: - Parser

enum ParseError: Error, LocalizedError {
    case unexpectedLayout(String)
    var errorDescription: String? {
        switch self { case .unexpectedLayout(let m): return "Невідомий формат графіка: \(m)" }
    }
}

/// Сторінка обленерго важить 180 КБ, а програма питає її щохвилини. Тому велике переглядаємо байтами, а рядками стають лише короткі шматки:
/// регулярний вираз на всю сторінку брав у десятки разів більше процесора.
enum ScheduleParser {
    /// Відповідь /customs/newgpv-info.php. Увечері в ній дві таблиці: сьогоднішня й завтрашня, і дату кожної названо в тексті над нею.
    /// - Returns: порожньо, якщо графік на цю дату ще не опубліковано.
    static func parseAll(html: String, requested: String) throws -> [DaySchedule] {
        var html = html
        return try html.withUTF8 { page in
            let starts = places(of: "<div class=\"gpvinfodetail\">", in: page)
            guard starts.count > 1 else { return try parse(page, dateKey: requested).map { [$0] } ?? [] }
            var days: [DaySchedule] = []
            for (start, end) in zip(starts, starts.dropFirst() + [page.count]) {
                guard var day = try parse(UnsafeBufferPointer(rebasing: page[start..<end]), dateKey: requested), let date = date(in: day.note),
                      !days.contains(where: { $0.date == date }) else { throw ParseError.unexpectedLayout("кілька таблиць без своїх дат") }
                day.date = date
                days.append(day)
            }
            guard days.contains(where: { $0.date == requested }) else { throw ParseError.unexpectedLayout("немає таблиці на \(requested)") }
            return days
        }
    }

    /// Одна таблиця або повідомлення обленерго.
    /// - Returns: nil, якщо відповідь порожня (графік на дату ще не опубліковано).
    static func parse(html: String, dateKey: String) throws -> DaySchedule? {
        var html = html
        return try html.withUTF8 { try parse($0, dateKey: dateKey) }
    }

    private static func parse(_ page: UnsafeBufferPointer<UInt8>, dateKey: String) throws -> DaySchedule? {
        guard page.contains(where: { !" \n\r\t".utf8.contains($0) }) else { return nil }

        let boxes = places(of: "class=\"gpv-box\"", in: page)
        let note = extractNote(String(decoding: page[..<(boxes.first ?? page.count)], as: UTF8.self))
        let published = place(of: "Оновлено:", in: page).map { at in
            String(decoding: page[(at + "Оновлено:".utf8.count)...].prefix { $0 != UInt8(ascii: "<") }, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Відповідь без таблиці — лише текст.
        guard place(of: "gpv-table", in: page) != nil else {
            // Сторінка техробіт, помилка проксі тощо — не повідомлення обленерго: кеш не чіпаємо.
            guard place(of: "gpvinfodetail", in: page) != nil else {
                throw ParseError.unexpectedLayout("немає ні таблиці, ні повідомлення обленерго")
            }
            // «…застосування графіка погодинного відключення … не прогнозується» — світло весь день.
            if note.contains("не прогнозується") {
                let allOn = Dictionary(uniqueKeysWithValues: allQueues.map { ($0, Array(repeating: SlotState.on, count: 48)) })
                return DaySchedule(date: dateKey, queues: allOn, note: note, published: published, noOutages: true)
            }
            return DaySchedule(date: dateKey, queues: [:], note: note, published: published)
        }

        guard boxes.count == 1 else { throw ParseError.unexpectedLayout("блоків графіка: \(boxes.count)") }
        let queues = cells(page)
        guard !queues.isEmpty else { throw ParseError.unexpectedLayout("немає клітинок") }
        return DaySchedule(date: dateKey, queues: try queues.mapValues { row in
            let filled = row.compactMap { $0 }
            guard filled.count == 48 else { throw ParseError.unexpectedLayout("у черги \(filled.count) слотів із 48") }
            return filled
        }, note: note, published: published)
    }

    /// `<td class="gpv-c gpv-s2 gpv-h gpv-past" title="1.1: 00:00–00:30 — …">`
    private static func cells(_ page: UnsafeBufferPointer<UInt8>) -> [String: [SlotState?]] {
        func digit(_ i: Int) -> Int? { i < page.count && (48...57).contains(page[i]) ? Int(page[i]) - 48 : nil }
        func has(_ text: String, at i: Int) -> Bool { i + text.utf8.count <= page.count && page[i...].starts(with: text.utf8) }
        let opening = "class=\"gpv-c "
        var queues: [String: [SlotState?]] = [:]
        var at = 0
        while let found = place(of: opening, in: page, from: at) {
            at = found + opening.utf8.count
            guard let quote = page[at...].firstIndex(of: UInt8(ascii: "\"")), has("\" title=\"", at: quote) else { continue }
            let q = quote + "\" title=\"".utf8.count // «1.1: 00:00–»
            guard digit(q) != nil, has(".", at: q + 1), digit(q + 2) != nil, has(": ", at: q + 3), has(":", at: q + 7), has("–", at: q + 10),
                  let h1 = digit(q + 5), let h2 = digit(q + 6), let m1 = digit(q + 8), let m2 = digit(q + 9),
                  let kind = place(of: "gpv-s", in: page, from: at), kind + 5 < quote, let state = digit(kind + 5) else { continue }
            let slot = (h1 * 10 + h2) * 2 + (m1 * 10 + m2) / 30
            guard (0..<48).contains(slot), let state = SlotState(rawValue: state) else { continue }
            let queue = String(decoding: page[q..<(q + 3)], as: UTF8.self)
            // Таблиця дублюється (горизонтальний і вертикальний вигляд) — беремо перше значення.
            if queues[queue, default: Array(repeating: nil, count: 48)][slot] == nil { queues[queue, default: Array(repeating: nil, count: 48)][slot] = state }
        }
        return queues
    }

    private static func place(of text: String, in page: UnsafeBufferPointer<UInt8>, from: Int = 0) -> Int? {
        guard from < page.count, let start = page.baseAddress else { return nil }
        var text = text
        return text.withUTF8 { memmem(start + from, page.count - from, $0.baseAddress!, $0.count) }.map { UnsafeRawPointer($0) - UnsafeRawPointer(start) }
    }

    private static func places(of text: String, in page: UnsafeBufferPointer<UInt8>) -> [Int] {
        var all: [Int] = []
        while let next = place(of: text, in: page, from: all.last.map { $0 + 1 } ?? 0) { all.append(next) }
        return all
    }

    /// «…в Полтавській області 15 грудня 2026 року…» → 2026-12-15
    private static func date(in note: String) -> String? {
        guard let text = note.range(of: #"\d{1,2} \S+ \d{4}(?= року)"#, options: .regularExpression) else { return nil }
        return Fmt.stamp("\(note[text]) 00:00").map(Kyiv.key)
    }

    /// Текст над таблицею: «…застосовується ГПВ в обсязі 3 черги…».
    static func extractNote(_ html: String) -> String {
        var s = html
        if let r = s.range(of: "<style[\\s\\S]*?</style>", options: .regularExpression) { s.removeSubrange(r) }
        if let cut = s.range(of: "Порядок відключення черг") { s = String(s[..<cut.lowerBound]) }
        if let cut = s.range(of: "class=\"gpv-box\"") { s = String(s[..<cut.lowerBound]) }
        if let cut = s.range(of: "Оновлено:") { s = String(s[..<cut.lowerBound]) }
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
        s = s.replacingOccurrences(of: "&#8217;", with: "’")
        let lines = s.components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Network + cache

enum ScheduleService {
    static let endpoint = URL(string: "https://www.poe.pl.ua/customs/newgpv-info.php")!

    /// Графіки Полтаваобленерго з відповіді на цю дату; порожньо — ще не опубліковано.
    static func fetchPoe(_ date: Date) async throws -> [DaySchedule] {
        var req = URLRequest(url: endpoint, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        let payload = "{\"date_in\":\"\(Kyiv.requestDate(date))\"}"
        var comps = URLComponents()
        comps.queryItems = [URLQueryItem(name: "seldate", value: payload)]
        let body = comps.percentEncodedQuery!
            .replacingOccurrences(of: "+", with: "%2B")
        req.httpBody = body.data(using: .utf8)
        return try ScheduleParser.parseAll(html: String(decoding: await SourceFetcher.data(for: req), as: UTF8.self), requested: Kyiv.key(date))
    }
}

// MARK: - Timeline maths

struct Segment: Sendable, Equatable {
    var start: Date
    var end: Date
    var state: SlotState
}

struct QueueStatus: Sendable {
    var queue: String
    var now: Date
    var current: Segment?            // nil — немає даних на зараз
    var next: Segment?               // наступний сегмент після поточного
    var nextOutage: Segment?         // найближче (майбутнє або поточне) «немає світла»
    var todaySlots: [SlotState]?
    var tomorrowSlots: [SlotState]?
    var todayNote: String?
    var tomorrowNote: String?
    var todayPublished: String?
    var todayNoOutages: Bool
    var isEmergency = false          // графік на сьогодні не діє: екстрені відключення
    var todayKey: String
    var tomorrowKey: String
    var fetchedAt: Date?
    var lastAttemptFailed: Bool
    /// Справжній початок поточного періоду: може бути вчора, якщо стан не мінявся через північ.
    var currentBegan: Date? = nil
    var placeName: String? = nil     // назва місця («Дім»)
    var regionName: String? = nil
    var sourceName: String? = nil
    var sourceUpdated: String? = nil
    var message: String? = nil       // замість графіка: «Місце видалено — оберіть інше»

    /// Підпис картки: «Дім · 1.2» або «Черга 1.2».
    var label: String { placeName.map { "\($0) · \(queue)" } ?? "Черга \(queue)" }

    /// Частка поточного періоду, що вже минула (0…1); nil — немає даних на зараз.
    var currentProgress: Double? {
        guard let c = current else { return nil }
        let start = currentBegan ?? c.start
        let total = c.end.timeIntervalSince(start)
        guard total > 0 else { return nil }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }

    /// Відключення на сьогодні (злиті «вимкнено» + перемикання поруч не рахуються).
    var todayOutages: [Segment] { segments(for: todaySlots, dayStart: Kyiv.startOfDay(now)).filter { $0.state == .off } }
    var tomorrowOutages: [Segment] {
        let start = Kyiv.calendar.date(byAdding: .day, value: 1, to: Kyiv.startOfDay(now))!
        return segments(for: tomorrowSlots, dayStart: start).filter { $0.state == .off }
    }
}

func segments(for slots: [SlotState]?, dayStart: Date) -> [Segment] {
    guard let slots else { return [] }
    // У дні переходу на літній/зимовий час доба має 23 або 25 годин, тож межі півгодин шукає календар.
    // У звичайну добу вистачає додавання: межі ті самі, а календар тут коштував третину кожного малювання.
    let isPlainDay = Kyiv.slotStart(dayStart, 48).timeIntervalSince(dayStart) == 24 * 3600
    func start(_ i: Int) -> Date { isPlainDay ? dayStart.addingTimeInterval(Double(i) * 1800) : Kyiv.slotStart(dayStart, i) }
    var out: [Segment] = []
    for (i, s) in slots.enumerated() {
        let a = start(i), b = start(i + 1)
        guard a < b else { continue }
        if var last = out.last, last.state == s, last.end == a {
            last.end = b
            out[out.count - 1] = last
        } else {
            out.append(Segment(start: a, end: b, state: s))
        }
    }
    return out
}

extension ScheduleStore {
    /// Джерело відповідає, але сьогоднішнього дня в ньому немає (набір застарів або графік скасовано).
    func staleNote(_ dayKey: String) -> String? {
        guard fetchedAt != nil, let src = sourceUpdated else { return nil }
        return "На \(Fmt.dayTitle(dayKey)) графіка немає. Джерело оновлено \(src)."
    }

    /// - Parameter switchingAsOn: true — рахувати перемикання як «є світло» (як energy-ua.info).
    func status(queue: String, at now: Date, switchingAsOn: Bool) -> QueueStatus {
        let todayStart = Kyiv.startOfDay(now)
        let tomorrowStart = Kyiv.calendar.date(byAdding: .day, value: 1, to: todayStart)!
        let tk = Kyiv.key(todayStart), nk = Kyiv.key(tomorrowStart)

        func map(_ s: [SlotState]?) -> [SlotState]? {
            guard let s else { return nil }
            return switchingAsOn ? s.map { $0 == .maybe ? .on : $0 } : s
        }
        let today = map(days[tk]?.queues[queue])
        let tomorrow = map(days[nk]?.queues[queue])

        // Безперервна стрічка сьогодні + завтра (якщо є).
        var all = segments(for: today, dayStart: todayStart)
        for seg in segments(for: tomorrow, dayStart: tomorrowStart) {
            if var last = all.last, last.state == seg.state, last.end == seg.start {
                last.end = seg.end
                all[all.count - 1] = last
            } else { all.append(seg) }
        }
        let idx = all.firstIndex { $0.start <= now && now < $0.end }
        let current = idx.map { all[$0] }
        let next = idx.flatMap { $0 + 1 < all.count ? all[$0 + 1] : nil }
        let nextOutage = all.first { $0.state == .off && $0.end > now }

        // Період, що триває з учора: початок беремо з учорашнього графіка, щоб прогрес не починався з 00:00.
        var began = current?.start
        if let c = current, c.start == todayStart {
            let yStart = Kyiv.calendar.date(byAdding: .day, value: -1, to: todayStart)!
            if let last = segments(for: map(days[Kyiv.key(yStart)]?.queues[queue]), dayStart: yStart).last,
               last.state == c.state, last.end == c.start {
                began = last.start
            }
        }

        let isEmergency = days[tk]?.isEmergency(queue) == true
        return QueueStatus(queue: queue, now: now, current: current, next: next, nextOutage: nextOutage,
                           todaySlots: today, tomorrowSlots: tomorrow,
                           todayNote: isEmergency ? DaySchedule.emergencyNote : days[tk]?.note ?? staleNote(tk), tomorrowNote: days[nk]?.note,
                           todayPublished: days[tk]?.published, todayNoOutages: days[tk]?.noOutages == true, isEmergency: isEmergency,
                           todayKey: tk, tomorrowKey: nk,
                           fetchedAt: fetchedAt, lastAttemptFailed: lastAttemptFailed, currentBegan: began,
                           sourceName: sourceName, sourceUpdated: sourceUpdated)
    }
}

// MARK: - Formatting

enum Fmt {
    /// «2 год 10 хв», «45 хв», «менше хвилини».
    static func duration(_ seconds: TimeInterval) -> String {
        let mins = Int((seconds / 60).rounded(.up))
        if mins < 1 { return "менше хвилини" }
        let h = mins / 60, m = mins % 60
        if h == 0 { return "\(m) хв" }
        if m == 0 { return "\(h) год" }
        return "\(h) год \(m) хв"
    }

    static func range(_ s: Segment) -> String { "\(Kyiv.hm(s.start))–\(Kyiv.hmEnd(s.end))" }

    /// 1 відключення, 3 відключення, 5 відключень.
    static func outages(_ n: Int) -> String {
        let d = n % 10, h = n % 100
        return "\(n) \(d >= 1 && d <= 4 && !(11...14).contains(h) ? "відключення" : "відключень")"
    }

    static func total(_ outages: [Segment]) -> String { duration(outages.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }) }

    /// ISO-час («2026-11-18T20:30:01+00:00») → «18.11 22:30» за Києвом.
    static func isoStamp(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        guard let d = f.date(from: iso) else { return iso }
        return "\(dayTitle(Kyiv.key(d))) \(Kyiv.hm(d))"
    }

    private static let months = ["січня", "лютого", "березня", "квітня", "травня", "червня", "липня", "серпня", "вересня", "жовтня", "листопада", "грудня"]

    /// Коли джерело оновило графік. Кожне пише по-своєму: «29 грудня 2026 05:04», «29.12.2026 05:04» або ISO.
    static func stamp(_ text: String?) -> Date? {
        guard let text else { return nil }
        let parts = text.split { " .:".contains($0) }.map(String.init)
        guard parts.count == 5, let month = Int(parts[1]) ?? months.firstIndex(of: parts[1]).map({ $0 + 1 }),
              let day = Int(parts[0]), let year = Int(parts[2]), let hour = Int(parts[3]), let minute = Int(parts[4]) else { return ISO8601DateFormatter().date(from: text) }
        return Kyiv.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
    }

    static func dayTitle(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 3 else { return key }
        return "\(parts[2]).\(parts[1])"
    }
}

/// WidgetKit архівує готове представлення кожного запису. На насичену добу
/// архів зі 120+ записів перевищував 11 МБ і chronod відкидав його цілком.
enum WidgetTimeline {
    static let budget = 32

    static func dates(now: Date, periodEnd: (Date) -> Date?) -> [Date] {
        let horizon = now.addingTimeInterval(24 * 3600)
        let midnight = Kyiv.calendar.date(byAdding: .day, value: 1, to: Kyiv.startOfDay(now))!
        var dates: Set<Date> = [now, midnight]
        // Спершу межі періодів. Опівночі може з’явитися графік, навіть якщо сьогодні його немає.
        var cursor = now
        while dates.count < budget {
            let end = periodEnd(cursor) ?? horizon
            let next = cursor < midnight ? min(end, midnight) : end
            guard next > cursor, next < horizon else { break }
            dates.insert(next)
            cursor = next
        }
        // Стрічка доби й прогрес. Сам відлік веде системний таймер SwiftUI.
        let minute = Kyiv.calendar.dateInterval(of: .minute, for: now)!.start
        for offset in [5, 10, 15, 20, 25, 30, 40, 50, 60, 90, 120, 180, 240, 300, 360] where dates.count < budget {
            dates.insert(minute.addingTimeInterval(Double(offset) * 60))
        }
        return dates.sorted()
    }
}
