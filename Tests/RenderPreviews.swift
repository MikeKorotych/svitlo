import AppKit
import SwiftUI
import WidgetKit

// Рендерить усі розміри віджета в PNG без встановлення застосунку.
// Запуск: ./Tests/render-previews.sh <N>  →  design/iteration-N/*.png

/// Як система показує віджет.
enum Mode: String, CaseIterable {
    case light, dark
    /// Наближення: робочий стіл перекрито вікнами — вміст знебарвлено, фон напівпрозорий.
    case vibrant
    /// Найгірший випадок: колір повністю замінено одним тоном, лишається тільки альфа.
    case accented
}

struct Scenario {
    let id: String
    let title: String
    let status: QueueStatus
}

// MARK: - Scenarios

enum Fixtures {
    static func day(_ dir: URL, file: String, key: String) throws -> DaySchedule {
        let html = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
        var d = try ScheduleParser.parse(html: html, dateKey: key)!
        d.date = key
        return d
    }

    static func at(_ day: Int, _ h: Int, _ m: Int, month: Int = 11) -> Date {
        Kyiv.calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: h, minute: m))!
    }

    static func scenarios(_ dir: URL) throws -> [Scenario] {
        let d19 = try day(dir, file: "2026-11-19.html", key: "2026-11-19")
        // Учорашній реальний графік у ролі «завтра», щоб мати справжні дані.
        var d20 = try day(dir, file: "2026-11-18.html", key: "2026-11-20")
        d20.published = "19 листопада 2026 21:10"
        let quiet = try day(dir, file: "2026-06-01-no-outages.html", key: "2026-06-01")

        func store(_ days: [DaySchedule], fetched: Date?, failed: Bool = false) -> ScheduleStore {
            var s = ScheduleStore()
            for d in days { s.days[d.date] = d }
            s.fetchedAt = fetched
            s.lastAttemptFailed = failed
            return s
        }
        func st(_ s: ScheduleStore, _ now: Date, queue: String = "1.2") -> QueueStatus {
            s.status(queue: queue, at: now, switchingAsOn: false)
        }

        var out: [Scenario] = []
        // (a) світло є, попереду відключення сьогодні
        var now = at(19, 17, 56)
        out.append(Scenario(id: "a", title: "a · світло є, 17:56", status: st(store([d19], fetched: at(19, 17, 31)), now)))
        // (b) світла немає, далі перемикання
        now = at(19, 20, 48)
        out.append(Scenario(id: "b", title: "b · немає, далі перемикання, 20:48", status: st(store([d19], fetched: at(19, 20, 33)), now)))
        // (c) зараз перемикання
        now = at(19, 16, 42)
        out.append(Scenario(id: "c", title: "c · перемикання, 16:42", status: st(store([d19], fetched: at(19, 16, 30)), now)))
        // (d) пізній вечір, завтра не опубліковано (next == nil)
        now = at(19, 23, 10)
        out.append(Scenario(id: "d", title: "d · 23:10, завтра немає", status: st(store([d19], fetched: at(19, 23, 1)), now)))
        // (e) завтра опубліковано
        now = at(19, 12, 25)
        out.append(Scenario(id: "e", title: "e · завтра є, 12:25", status: st(store([d19, d20], fetched: at(19, 12, 2)), now)))
        // (f) немає даних, тільки текст обленерго
        let textOnly = DaySchedule(date: "2026-11-19", queues: [:],
                                   note: "Графік погодинних відключень на 19 листопада уточнюється. Ліміти від НЕК «Укренерго» ще не доведено, слідкуйте за оновленнями.",
                                   published: nil)
        now = at(19, 6, 15)
        out.append(Scenario(id: "f", title: "f · немає даних, 06:15", status: st(store([textOnly], fetched: at(19, 6, 3)), now)))
        // (g) останнє оновлення не вдалося, штамп учорашній
        now = at(19, 5, 10)
        out.append(Scenario(id: "g", title: "g · збій оновлення, 05:10", status: st(store([d19], fetched: at(18, 23, 40), failed: true), now)))
        // (h) день без відключень, завтра невідоме
        now = at(1, 14, 20, month: 6)
        out.append(Scenario(id: "h", title: "h · не прогнозується, 14:20", status: st(store([quiet], fetched: at(1, 14, 2, month: 6)), now)))
        // (i) кеш порожній, ще не оновлювалось
        now = at(19, 9, 0)
        out.append(Scenario(id: "i", title: "i · порожній кеш", status: st(store([], fetched: nil, failed: true), now)))
        // (j) світла немає до кінця відомих даних
        var darkEvening = d19
        darkEvening.queues["1.2"] = Array(d19.queues["1.2"]!.prefix(42)) + Array(repeating: SlotState.off, count: 6)
        now = at(19, 22, 15)
        out.append(Scenario(id: "j", title: "j · немає до кінця доби, 22:15", status: st(store([darkEvening], fetched: at(19, 22, 1)), now)))
        // (k) одразу після півночі: період почався ще вчора (22:30), сьогодні триває до 00:30
        var d19asToday = d19
        d19asToday.date = "2026-11-20"
        now = at(20, 0, 12)
        out.append(Scenario(id: "k", title: "k · після півночі, 00:12", status: st(store([d19, d19asToday], fetched: at(20, 0, 3)), now)))
        // (l) за шість хвилин до вимкнення: посекундний відлік замість «ще 6 хв»
        now = at(19, 19, 24)
        out.append(Scenario(id: "l", title: "l · живий відлік, 19:24", status: st(store([d19], fetched: at(19, 19, 11)), now)))
        // (m) екстрені відключення: графік не діє, слотів немає
        var emergency = DaySchedule(date: "2026-11-19", queues: ["2.1": d19.queues["1.2"]!], note: "", published: nil)
        emergency.emergency = ["1.2"]
        now = at(19, 8, 40)
        out.append(Scenario(id: "m", title: "m · екстрені, 08:40", status: st(store([emergency], fetched: at(19, 8, 39)), now)))
        return out
    }
}

// MARK: - Tile

struct Wallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.25, blue: 0.52), Color(red: 0.55, green: 0.27, blue: 0.55),
                                    Color(red: 0.93, green: 0.55, blue: 0.33)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Color.black.opacity(0.42)
        }
    }
}

struct Tile: View {
    let status: QueueStatus
    let size: LayoutSize
    let mode: Mode
    /// Менше полотно для перевірки запасу (віджет на меншому екрані / інший масштаб).
    var shrink: CGFloat = 0
    var theme: WidgetTheme = .lamp
    /// Системні поля вмісту віджета. Apple не публікує число для macOS; 16 pt — стандартне значення,
    /// на робочому столі поля можуть бути меншими, тож 16 — найтісніший випадок.
    static let margin: CGFloat = 16

    var body: some View {
        let dims = CGSize(width: size.points.width - shrink * (size == .small ? 1 : 2.1), height: size.points.height - shrink * (size == .large ? 2.3 : 1))
        let content = ScheduleView(status: status, size: size)
            .frame(width: dims.width - 2 * Self.margin, height: dims.height - 2 * Self.margin)
            .padding(Self.margin)
        Group {
            switch mode {
            case .light, .dark:
                content
                    .background(WidgetBackground(state: status.current?.state))
                    .environment(\.colorScheme, mode == .light ? .light : .dark)
            case .vibrant:
                content
                    .environment(\.widgetRenderingMode, .vibrant)
                    .environment(\.colorScheme, .dark)
                    .grayscale(1)
                    .background(Wallpaper())
            case .accented:
                Color.white
                    .mask(content.environment(\.widgetRenderingMode, .accented).environment(\.colorScheme, .dark))
                    .frame(width: dims.width, height: dims.height)
                    .background(Wallpaper())
            }
        }
        .frame(width: dims.width, height: dims.height)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.widgetTheme, theme)
        // Живий відлік стоїть на часі сценарію, а не йде за годинником машини.
        .environment(\.timersPaused, true)
    }
}

/// Груба копія малого віджета системного Календаря — лише щоб порівняти щільність, контраст і чистоту тла.
struct CalendarReference: View {
    let dark: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ЧЕТВЕР").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.27, blue: 0.23))
            Text("19").font(.system(size: 32, weight: .regular)).foregroundStyle(dark ? Color.white : Color.black)
                .padding(.top, -2)
            Spacer(minLength: 4)
            event("Стендап", "10:00–10:30", Color(red: 0.2, green: 0.6, blue: 1))
            event("Обід із Мариною", "13:00–14:00", Color(red: 0.3, green: 0.8, blue: 0.4)).padding(.top, 6)
            Spacer(minLength: 0)
        }
        .frame(width: 170 - 32, height: 170 - 32, alignment: .topLeading)
        .padding(16)
        .background(dark ? Color(red: 0.11, green: 0.11, blue: 0.118) : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func event(_ title: String, _ time: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(color).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(dark ? Color.white : Color.black)
                Text(time).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(dark ? Color(white: 0.62) : Color(white: 0.45))
            }
            .lineLimit(1)
        }
    }
}

struct Labeled<V: View>: View {
    let label: String
    let content: V
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(Color(white: 0.45)).lineLimit(1)
            content
        }
    }
}

struct Sheet: View {
    let title: String
    let rows: [[AnyView]]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 12, weight: .bold)).foregroundStyle(Color(white: 0.3))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, v in v }
                }
            }
        }
        .padding(14)
        .background(backdrop)
    }
    /// Тло аркуша: сіре за замовчуванням; темне — щоб побачити темні картки так, як на темних шпалерах.
    var backdrop = Color(white: 0.78)
}

// MARK: - Main

@MainActor
@main struct RenderPreviews {
    static func tile(_ s: Scenario, _ size: LayoutSize, _ mode: Mode, theme: WidgetTheme = .lamp, label: String? = nil) -> AnyView {
        AnyView(Labeled(label: label ?? "\(s.title) · \(mode.rawValue)", content: Tile(status: s.status, size: size, mode: mode, theme: theme))
            .frame(width: size.points.width, alignment: .leading))
    }

    /// Теми для аркушів: усі готові та три зразки «Власної» (по одному на кожен тип тла).
    static let customGradient: WidgetTheme = {
        var c = CustomTheme()
        c.on = RGB(0x2EC4B6); c.off = RGB(0x9B5DE5); c.maybe = RGB(0xF15BB5); c.backdrop = .gradient
        return .custom(c)
    }()
    static let customGlow: WidgetTheme = {
        var c = CustomTheme()
        c.on = RGB(0x7CFF6B); c.off = RGB(0xFF7A59); c.maybe = RGB(0x59C3FF); c.backdrop = .glow; c.colorTitle = true
        return .custom(c)
    }()
    static let customFlat: WidgetTheme = {
        var c = CustomTheme()
        c.on = RGB(0x0A84FF); c.off = RGB(0x1C2A6B); c.maybe = RGB(0xFFF06B); c.backdrop = .flat; c.colorTitle = true
        return .custom(c)
    }()
    static let themes: [(id: String, theme: WidgetTheme)] = [
        ("lamp", .lamp), ("graphite", .graphite), ("classic", .classic), ("neon", .neon), ("dawn", .dawn), ("custom", customGradient),
    ]

    /// Аркуші теми: чотири стани (є / немає / перемикання / немає даних) × розміри × світла, темна, vibrant, accented.
    static func themeSheets(_ sc: [Scenario], _ id: String, _ theme: WidgetTheme, _ out: URL) throws {
        func pick(_ ids: [String]) -> [Scenario] { ids.compactMap { i in sc.first { $0.id == i } } }
        let states = pick(["a", "b", "c", "f"])
        let edge = pick(["d", "j", "g", "l"])
        func row(_ list: [Scenario], _ size: LayoutSize, _ mode: Mode) -> [AnyView] { list.map { tile($0, size, mode, theme: theme) } }

        try save(Sheet(title: "\(id) · small · стани × світла / темна / vibrant / accented, далі крайні випадки",
                       rows: [row(states, .small, .light), row(states, .small, .dark), row(states, .small, .vibrant), row(states, .small, .accented),
                              row(edge, .small, .light), row(edge, .small, .dark)]),
                 out.appendingPathComponent("\(id)-small.png"))
        try save(Sheet(title: "\(id) · medium",
                       rows: chunk(row(states, .medium, .light), 2) + chunk(row(states, .medium, .dark), 2)
                           + [row(pick(["a", "b"]), .medium, .vibrant), row(pick(["e", "l"]), .medium, .dark)]),
                 out.appendingPathComponent("\(id)-medium.png"))
        for mode in [Mode.light, .dark] {
            try save(Sheet(title: "\(id) · large · \(mode.rawValue)", rows: chunk(row(states, .large, mode), 2)),
                     out.appendingPathComponent("\(id)-large-\(mode.rawValue).png"))
        }
        try save(Sheet(title: "\(id) · large · vibrant / завтра є", rows: [row(pick(["b"]), .large, .vibrant) + row(pick(["e"]), .large, .dark)]),
                 out.appendingPathComponent("\(id)-large-extra.png"))
    }

    static func chunk<T>(_ a: [T], _ n: Int) -> [[T]] {
        stride(from: 0, to: a.count, by: n).map { Array(a[$0..<min($0 + n, a.count)]) }
    }

    static func save<V: View>(_ view: V, _ url: URL, scale: CGFloat = 2) throws {
        let r = ImageRenderer(content: view)
        r.scale = scale
        guard let cg = r.cgImage else { throw NSError(domain: "render", code: 1, userInfo: [NSLocalizedDescriptionKey: "no image for \(url.lastPathComponent)"]) }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw NSError(domain: "render", code: 2) }
        try data.write(to: url)
        print("wrote \(url.lastPathComponent) \(cg.width)x\(cg.height)")
    }

    static func main() throws {
        _ = NSApplication.shared
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[1])
        let out = URL(fileURLWithPath: CommandLine.arguments[2])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let sc = try Fixtures.scenarios(fixtures)

        // Теми: по набору аркушів на кожну.
        for t in themes { try themeSheets(sc, t.id, t.theme, out) }

        // Огляд: усі теми × чотири стани, малий розмір.
        let states = ["a", "b", "c", "f"].compactMap { i in sc.first { $0.id == i } }
        for mode in [Mode.dark, .light] {
            let rows = themes.map { t in states.map { tile($0, .small, mode, theme: t.theme, label: "\(t.theme.id.title) · \($0.id)") } }
            try save(Sheet(title: "усі теми · small · \(mode.rawValue)", rows: rows,
                           backdrop: mode == .dark ? Color(white: 0.16) : Color(white: 0.86)),
                     out.appendingPathComponent("overview-small-\(mode.rawValue).png"))
        }
        // «Власна»: три типи тла з навмисно незручними кольорами.
        let customs: [(String, WidgetTheme)] = [("градієнт", customGradient), ("світіння", customGlow), ("рівне", customFlat)]
        try save(Sheet(title: "власна · три типи тла · темна, далі світла",
                       rows: [Mode.dark, .light].flatMap { mode in
                           customs.map { c in states.map { tile($0, .small, mode, theme: c.1, label: "\(c.0) · \($0.id) · \(mode.rawValue)") } }
                       }),
                 out.appendingPathComponent("custom-variants.png"))

        // Екстрені відключення поруч із «немає даних»: довгий заголовок і пояснення мають уміщатися всюди.
        let blank = ["f", "m"].compactMap { i in sc.first { $0.id == i } }
        try save(Sheet(title: "немає даних і екстрені відключення · усі розміри · світла, далі темна",
                       rows: [Mode.light, .dark].flatMap { mode in
                           [blank.map { tile($0, .small, mode) } + blank.map { tile($0, .medium, mode) }, blank.map { tile($0, .large, mode) }]
                       }),
                 out.appendingPathComponent("emergency.png"))

        // Поруч із Календарем: наш малий віджет і груба копія системного.
        func compare(_ dark: Bool) -> [[AnyView]] {
            let mode: Mode = dark ? .dark : .light
            let ref = AnyView(Labeled(label: "Календар (копія)", content: CalendarReference(dark: dark)))
            return [themes[0], themes[1], themes[2]].map { t in
                [ref] + ["b", "a", "c"].compactMap { i in sc.first { $0.id == i } }
                    .map { tile($0, .small, mode, theme: t.theme, label: "\(t.theme.id.title) · \($0.id)") }
            }
        }
        try save(Sheet(title: "поруч із Календарем · темна", rows: compare(true), backdrop: Color(red: 0.13, green: 0.17, blue: 0.24)),
                 out.appendingPathComponent("calendar-compare-dark.png"))
        try save(Sheet(title: "поруч із Календарем · світла", rows: compare(false), backdrop: Color(red: 0.72, green: 0.78, blue: 0.84)),
                 out.appendingPathComponent("calendar-compare-light.png"))

        // Малий: 5 у ряд.
        for mode in Mode.allCases {
            let tiles = sc.map { tile($0, .small, mode) }
            try save(Sheet(title: "small · \(mode.rawValue)", rows: chunk(tiles, 5)), out.appendingPathComponent("small-\(mode.rawValue).png"))
        }
        // Середній: 2 у ряд.
        for mode in Mode.allCases {
            let tiles = sc.map { tile($0, .medium, mode) }
            let parts = chunk(tiles, 6)
            for (i, p) in parts.enumerated() {
                try save(Sheet(title: "medium · \(mode.rawValue) · \(i + 1)/\(parts.count)", rows: chunk(p, 2)),
                         out.appendingPathComponent("medium-\(mode.rawValue)-\(i + 1).png"))
            }
        }
        // Великий: 2 у ряд, 2 ряди на аркуш (кольорові), для моно — вибірка.
        for mode in [Mode.light, .dark] {
            let tiles = sc.map { tile($0, .large, mode) }
            let parts = chunk(tiles, 4)
            for (i, p) in parts.enumerated() {
                try save(Sheet(title: "large · \(mode.rawValue) · \(i + 1)/\(parts.count)", rows: chunk(p, 2)),
                         out.appendingPathComponent("large-\(mode.rawValue)-\(i + 1).png"))
            }
        }
        let monoPick = sc.filter { ["a", "b", "e", "f"].contains($0.id) }
        for mode in [Mode.vibrant, .accented] {
            try save(Sheet(title: "large · \(mode.rawValue)", rows: chunk(monoPick.map { tile($0, .large, mode) }, 2)),
                     out.appendingPathComponent("large-\(mode.rawValue).png"))
        }

        // Запас: менше полотно (158×158 / 338×158 / 338×354, як на iPhone 390 pt) — нічого не має обрізатись.
        let stressPick = sc.filter { ["a", "b", "e", "g"].contains($0.id) }
        func stress(_ s: Scenario, _ size: LayoutSize, _ mode: Mode) -> AnyView {
            AnyView(Labeled(label: "\(s.title) · \(mode.rawValue) · −12 pt", content: Tile(status: s.status, size: size, mode: mode, shrink: 12)))
        }
        try save(Sheet(title: "stress · менше полотно",
                       rows: [stressPick.map { stress($0, .small, .dark) },
                              Array(stressPick.prefix(2)).map { stress($0, .medium, .light) },
                              Array(stressPick.suffix(2)).map { stress($0, .medium, .dark) }]),
                 out.appendingPathComponent("stress-small-medium.png"))
        try save(Sheet(title: "stress · менше полотно · large",
                       rows: [Array(stressPick.suffix(2)).map { stress($0, .large, .dark) }]),
                 out.appendingPathComponent("stress-large.png"))

        // Зведений аркуш: сценарій × (малий, середній, великий) × (світла, темна).
        let all: [[AnyView]] = sc.map { s in
            [tile(s, .small, .light), tile(s, .small, .dark), tile(s, .medium, .light), tile(s, .medium, .dark),
             tile(s, .large, .light), tile(s, .large, .dark)]
        }
        try save(Sheet(title: "contact sheet · усі розміри × сценарії × світла/темна", rows: all),
                 out.appendingPathComponent("contact-sheet.png"), scale: 1.5)
        let mono: [[AnyView]] = sc.map { s in
            [tile(s, .small, .vibrant), tile(s, .small, .accented), tile(s, .medium, .vibrant), tile(s, .medium, .accented),
             tile(s, .large, .vibrant), tile(s, .large, .accented)]
        }
        try save(Sheet(title: "contact sheet · vibrant / accented (наближення)", rows: mono),
                 out.appendingPathComponent("contact-sheet-mono.png"), scale: 1.5)
    }
}
