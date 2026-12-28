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

    /// Черги до першого завантаження; після нього — реальні ключі з кешу.
    var defaultQueues: [String] {
        groupCount == 60 ? (1...60).map { "\($0).1" } : allQueues
    }
}

private let bask = "https://raw.githubusercontent.com/uapowerguardkit/outage-data-ua/main/data/"
private let oe = "https://raw.githubusercontent.com/yaroslav2901/OE_OUTAGE_DATA/main/data/"

enum Regions {
    static let all: [Region] = [
        Region(id: "kyiv", name: "Київ", sources: [.yasno(region: 25, dso: 902), .dtek(bask + "kyiv.json")], groupCount: 60),
        Region(id: "kyiv-oblast", name: "Київська область", sources: [.dtek(bask + "kyiv-region.json")], groupCount: 12),
        Region(id: "dnipro-dnem", name: "Дніпро (ДнЕМ)", sources: [.yasno(region: 3, dso: 301)], groupCount: 12),
        Region(id: "dnipro-cek", name: "Дніпро (ЦЕК)", sources: [.yasno(region: 3, dso: 303)], groupCount: 12),
        Region(id: "dnipro-oblast", name: "Дніпропетровська область", sources: [.dtek(bask + "dnipro.json")], groupCount: 12),
        Region(id: "odesa", name: "Одеська область", sources: [.dtek(bask + "odesa.json")], groupCount: 12),
        Region(id: "poltava", name: "Полтавська область", sources: [.poe, .dtek(oe + "Poltavaoblenergo.json")], groupCount: 12),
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
    static func get(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
        return data
    }

    /// Дні (сьогодні/завтра), які джерело знає зараз. Порожній масив — валідна відповідь без графіка.
    static func fetch(_ source: Source, now: Date) async throws -> (days: [DaySchedule], updated: String?) {
        let today = Kyiv.startOfDay(now)
        let tomorrow = Kyiv.calendar.date(byAdding: .day, value: 1, to: today)!
        let wanted: Set<String> = [Kyiv.key(today), Kyiv.key(tomorrow)]
        switch source {
        case .poe:
            async let t = ScheduleService.fetchPoeDay(today)
            async let n = ScheduleService.fetchPoeDay(tomorrow)
            let (dt, dn) = try await (t, n)
            let days = [dt, dn].compactMap { $0 }
            return (days, days.first { $0.date == Kyiv.key(today) }?.published)
        case .dtek(let s):
            let days = try DtekJSON.parse(try await get(URL(string: s)!))
            return (days.filter { wanted.contains($0.date) }, days.first?.published)
        case .yasno(let r, let d):
            let url = URL(string: "https://app.yasno.ua/api/blackout-service/public/shutdowns/regions/\(r)/dsos/\(d)/planned-outages")!
            let days = try YasnoJSON.parse(try await get(url))
            return (days.filter { wanted.contains($0.date) }, days.compactMap(\.published).first.map(Fmt.isoStamp))
        }
    }
}
