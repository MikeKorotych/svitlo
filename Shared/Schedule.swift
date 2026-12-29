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
}

struct ScheduleStore: Codable, Sendable {
    var days: [String: DaySchedule] = [:]
    var fetchedAt: Date?             // останнє успішне оновлення
    var lastAttemptFailed = false
    var sourceName: String? = nil    // звідки взято останній графік («yasno.ua», «poe.pl.ua»…)
    var sourceUpdated: String? = nil // коли джерело оновило графік, як його подає джерело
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

enum ScheduleParser {
    /// Розбирає HTML з /customs/newgpv-info.php.
    /// - Returns: nil, якщо відповідь порожня (графік на дату ще не опубліковано).
    static func parse(html: String, dateKey: String) throws -> DaySchedule? {
        let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }

        let note = extractNote(trimmed)
        let published = trimmed.range(of: "Оновлено:\\s*[^<]+", options: .regularExpression).map {
            String(trimmed[$0]).replacingOccurrences(of: "Оновлено:", with: "").trimmingCharacters(in: .whitespaces)
        }

        // Відповідь без таблиці — лише текст.
        guard trimmed.contains("gpv-table") else {
            // Сторінка техробіт, помилка проксі тощо — не повідомлення обленерго: кеш не чіпаємо.
            guard trimmed.contains("gpvinfodetail") else {
                throw ParseError.unexpectedLayout("немає ні таблиці, ні повідомлення обленерго")
            }
            // «…застосування графіка погодинного відключення … не прогнозується» — світло весь день.
            if note.contains("не прогнозується") {
                let allOn = Dictionary(uniqueKeysWithValues: allQueues.map { ($0, Array(repeating: SlotState.on, count: 48)) })
                return DaySchedule(date: dateKey, queues: allOn, note: note, published: published, noOutages: true)
            }
            return DaySchedule(date: dateKey, queues: [:], note: note, published: published)
        }

        let boxes = trimmed.components(separatedBy: "class=\"gpv-box\"").count - 1
        guard boxes == 1 else { throw ParseError.unexpectedLayout("блоків графіка: \(boxes)") }

        // <td class="gpv-c gpv-s2 gpv-h gpv-past" title="1.1: 00:00–00:30 — ...">
        let pattern = #"class="gpv-c ([^"]*)" title="(\d\.\d): (\d\d):(\d\d)–"#
        let re = try NSRegularExpression(pattern: pattern)
        let ns = trimmed as NSString
        var queues: [String: [SlotState?]] = [:]
        for m in re.matches(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
            let cls = ns.substring(with: m.range(at: 1))
            let q = ns.substring(with: m.range(at: 2))
            guard let h = Int(ns.substring(with: m.range(at: 3))),
                  let mm = Int(ns.substring(with: m.range(at: 4))) else { continue }
            let idx = h * 2 + mm / 30
            guard (0..<48).contains(idx) else { continue }
            let state: SlotState
            if cls.contains("gpv-s2") { state = .off }
            else if cls.contains("gpv-s3") { state = .maybe }
            else if cls.contains("gpv-s1") { state = .on }
            else { continue }
            var row = queues[q] ?? Array(repeating: nil, count: 48)
            // Таблиця дублюється (горизонтальний і вертикальний вигляд) — беремо перше значення.
            if row[idx] == nil { row[idx] = state }
            queues[q] = row
        }
        guard !queues.isEmpty else { throw ParseError.unexpectedLayout("немає клітинок") }
        var result: [String: [SlotState]] = [:]
        for (q, row) in queues {
            let filled = row.compactMap { $0 }
            guard filled.count == 48 else {
                throw ParseError.unexpectedLayout("черга \(q): \(filled.count) слотів із 48")
            }
            result[q] = filled
        }
        return DaySchedule(date: dateKey, queues: result, note: note, published: published)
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

    /// Графік Полтаваобленерго на дату; nil — ще не опубліковано.
    static func fetchPoeDay(_ date: Date) async throws -> DaySchedule? {
        var req = URLRequest(url: endpoint, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        let payload = "{\"date_in\":\"\(Kyiv.requestDate(date))\"}"
        var comps = URLComponents()
        comps.queryItems = [URLQueryItem(name: "seldate", value: payload)]
        let body = comps.percentEncodedQuery!
            .replacingOccurrences(of: "+", with: "%2B")
        req.httpBody = body.data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        let html = String(decoding: data, as: UTF8.self)
        return try ScheduleParser.parse(html: html, dateKey: Kyiv.key(date))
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

        return QueueStatus(queue: queue, now: now, current: current, next: next, nextOutage: nextOutage,
                           todaySlots: today, tomorrowSlots: tomorrow,
                           todayNote: days[tk]?.note ?? staleNote(tk), tomorrowNote: days[nk]?.note,
                           todayPublished: days[tk]?.published, todayNoOutages: days[tk]?.noOutages == true,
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

    /// ISO-час («2026-11-18T20:30:01+00:00») → «18.11 22:30» за Києвом.
    static func isoStamp(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        guard let d = f.date(from: iso) else { return iso }
        return "\(dayTitle(Kyiv.key(d))) \(Kyiv.hm(d))"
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
