import Foundation

// MARK: - Каталог регіонів

/// Звідки брати графік. Регіон має впорядкований список джерел: перше, що відповіло валідно, перемагає.
enum Source: Hashable, Sendable {
    case poe                          // Полтаваобленерго, прямий HTML-ендпоінт
    case dtek(String)                 // DTEK-JSON з GitHub-набору (URL)
    case yasno(region: Int, dso: Int) // офіційний API YASNO

    var label: String {
        switch self {
        case .poe: return "poe.pl.ua"
        case .yasno: return "yasno.ua"
        case .dtek(let url):
            if url.contains("outage-data-ua") { return "outage-data-ua (GitHub)" }
            if url.contains("OE_OUTAGE_DATA") { return "OE_OUTAGE_DATA (GitHub)" }
            return "GitHub"
        }
    }
}

struct Region: Identifiable, Hashable, Sendable {
    let id: String
    let name: String      // «Полтавська область», «Київ»
    let sources: [Source]
    let groupCount: Int   // 12 (1.1…6.2) або 60 (Київ: 1.1…60.1)

    /// Запасне джерело переписує сторінку основного, тож пізніша позначка в нього — справді новіший графік.
    /// Запасне для Києва рахує черги по-своєму, і порівнювати їх не можна.
    var isMirrored: Bool { sources.first == .poe }

    /// Черги до першого завантаження; після нього — реальні ключі з кешу.
    var defaultQueues: [String] {
        groupCount == 60 ? (1...60).map { "\($0).1" } : allQueues
    }
}

private let bask = "https://raw.githubusercontent.com/uapowerguardkit/outage-data-ua/main/data/"
private let oe = "https://raw.githubusercontent.com/yaroslav2901/OE_OUTAGE_DATA/main/data/"
/// Копія сторінки Полтаваобленерго.
private let poeCopy = oe + "Poltavaoblenergo.json"

enum Regions {
    static let all: [Region] = [
        Region(id: "kyiv", name: "Київ", sources: [.yasno(region: 25, dso: 902), .dtek(bask + "kyiv.json")], groupCount: 60),
        Region(id: "kyiv-oblast", name: "Київська область", sources: [.dtek(bask + "kyiv-region.json")], groupCount: 12),
        Region(id: "dnipro-dnem", name: "Дніпро (ДнЕМ)", sources: [.yasno(region: 3, dso: 301)], groupCount: 12),
        Region(id: "dnipro-cek", name: "Дніпро (ЦЕК)", sources: [.yasno(region: 3, dso: 303)], groupCount: 12),
        Region(id: "dnipro-oblast", name: "Дніпропетровська область", sources: [.dtek(bask + "dnipro.json")], groupCount: 12),
        Region(id: "odesa", name: "Одеська область", sources: [.dtek(bask + "odesa.json")], groupCount: 12),
        Region(id: "poltava", name: "Полтавська область", sources: [.poe, .dtek(poeCopy)], groupCount: 12),
        Region(id: "vinnytsia", name: "Вінницька область",
               sources: [.dtek("https://raw.githubusercontent.com/vn-progr/gpv-voe-vinnytsia/main/data/Vinnytsiaoblenerho.json")],
               groupCount: 12),
        Region(id: "zhytomyr", name: "Житомирська область", sources: [.dtek(oe + "Zhytomyroblenergo.json")], groupCount: 12),
        Region(id: "zakarpattia", name: "Закарпатська область", sources: [.dtek(oe + "Zakarpattiaoblenerho.json")], groupCount: 12),
        Region(id: "zaporizhzhia", name: "Запорізька область", sources: [.dtek(oe + "Zaporizhzhiaoblenergo.json")], groupCount: 12),
        Region(id: "ivano-frankivsk", name: "Івано-Франківська область", sources: [.dtek(oe + "Prykarpattiaoblenerho.json")], groupCount: 12),
        Region(id: "lviv", name: "Львівська область", sources: [.dtek(oe + "Lvivoblenerho.json")], groupCount: 12),
        Region(id: "rivne", name: "Рівненська область", sources: [.dtek(oe + "Rivneoblenergo.json")], groupCount: 12),
        Region(id: "ternopil", name: "Тернопільська область", sources: [.dtek(oe + "Ternopiloblenerho.json")], groupCount: 12),
        Region(id: "kharkiv", name: "Харківська область", sources: [.dtek(oe + "Kharkivoblenerho.json")], groupCount: 12),
        Region(id: "khmelnytskyi", name: "Хмельницька область", sources: [.dtek(oe + "Khmelnytskoblenerho.json")], groupCount: 12),
        Region(id: "cherkasy", name: "Черкаська область", sources: [.dtek(oe + "Cherkasyoblenergo.json")], groupCount: 12),
        Region(id: "chernihiv", name: "Чернігівська область", sources: [.dtek(oe + "Chernihivoblenergo.json")], groupCount: 12),
    ]

    static func byId(_ id: String?) -> Region? { all.first { $0.id == id } }
}

/// Сортування черг «1.1, 1.2, 2.1 … 60.1» за числами, а не як рядки.
func queueSort(_ a: String, _ b: String) -> Bool {
    let pa = a.split(separator: ".").compactMap { Int($0) }, pb = b.split(separator: ".").compactMap { Int($0) }
    return pa.lexicographicallyPrecedes(pb)
}

// MARK: - Завантаження

enum SourceFetcher {
    /// Дні, які джерело знає зараз. Порожній список — теж відповідь: графіка немає.
    typealias Answer = (days: [DaySchedule], updated: String?)

    /// Відповіді щохвилини нові, тож диску вони не потрібні.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    static func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
        return data
    }

    static func get(_ url: URL) async throws -> Data { try await data(for: URLRequest(url: url, timeoutInterval: 20)) }

    /// Сьогоднішній і завтрашній графіки з одного джерела.
    static func fetch(_ source: Source, now: Date) async throws -> Answer {
        let today = Kyiv.startOfDay(now)
        let tomorrow = Kyiv.calendar.date(byAdding: .day, value: 1, to: today)!
        var days: [DaySchedule]
        let updated: String?
        switch source {
        case .poe:
            days = try await ScheduleService.fetchPoe(today)
            // Увечері завтрашня таблиця приходить разом із сьогоднішньою, але буває й окремо.
            if !days.contains(where: { $0.date == Kyiv.key(tomorrow) }) { days += (try? await ScheduleService.fetchPoe(tomorrow)) ?? [] }
            updated = days.first { $0.date == Kyiv.key(today) }?.published
        case .dtek(let url):
            days = try await GitHubFiles.shared.days(URL(string: url)!)
            updated = days.first?.published
        case .yasno(let region, let dso):
            let url = URL(string: "https://app.yasno.ua/api/blackout-service/public/shutdowns/regions/\(region)/dsos/\(dso)/planned-outages")!
            // Перший запит без cookie YASNO відхиляє, другий уже проходить.
            do { days = try YasnoJSON.parse(await get(url)) } catch let e as URLError where e.code == .badServerResponse { days = try YasnoJSON.parse(await get(url)) }
            updated = days.first?.published.map(Fmt.isoStamp)
        }
        return (days.filter { [Kyiv.key(today), Kyiv.key(tomorrow)].contains($0.date) }, updated)
    }
}

/// Набори на GitHub. Файл гілки GitHub віддає з кешу віком до п’яти хвилин, а файл коміту — одразу.
/// Тому питаємо номер останнього коміту (пів кілобайта) й качаємо файл, лише коли коміт новий.
private actor GitHubFiles {
    static let shared = GitHubFiles()
    private var known: [URL: (commit: String, days: [DaySchedule])] = [:]

    func days(_ url: URL) async throws -> [DaySchedule] {
        let path = url.pathComponents // «/», власник, набір, «main», …
        let refs = URL(string: "https://github.com/\(path[1])/\(path[2])/info/refs?service=git-upload-pack")!
        let heads = (try? await SourceFetcher.get(refs)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        guard let commit = heads.range(of: "[0-9a-f]{40}(?= HEAD)", options: .regularExpression).map({ String(heads[$0]) }) else {
            return try parse(await SourceFetcher.get(url), of: url)
        }
        if let known = known[url], known.commit == commit { return known.days }
        let fresh = URL(string: url.absoluteString.replacingOccurrences(of: "/main/", with: "/\(commit)/"))!
        // Щойно зробленого коміту сервер файлів може ще не знати.
        guard let data = try? await SourceFetcher.get(fresh) else { return try parse(await SourceFetcher.get(url), of: url) }
        let days = try parse(data, of: url)
        known[url] = (commit, days)
        return days
    }

    private func parse(_ data: Data, of url: URL) throws -> [DaySchedule] {
        try DtekJSON.parse(data, isPoeCopy: url.absoluteString == poeCopy)
    }
}
