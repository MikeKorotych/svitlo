import SwiftUI
import WidgetKit

// MARK: - Тема: кольори станів, тло й значки
//
// `ThemeID` і `CustomTheme` (Shared/ThemeModel.swift) — це те, що лежить у settings.json.
// `WidgetTheme` — уже зібраний вигляд: його беруть картки віджета, вікно застосунку й рендер-тести.
// Тема потрапляє у view через оточення (`\.widgetTheme`); типова — «Лампа».

extension Color {
    init(_ c: RGB, opacity: Double = 1) {
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: opacity)
    }
}

/// Колір стану в трьох ролях: на темній картці, заливка на світлій, текст на світлій.
struct Tone: Equatable, Sendable {
    var dark: RGB
    var lightFill: RGB
    var lightText: RGB

    /// Світлі варіанти, яких не задано, виводяться з основного кольору за контрастом із білим.
    init(_ dark: RGB, lightFill: RGB? = nil, lightText: RGB? = nil) {
        self.dark = dark.readable(on: RGB(0x15171C), contrast: 3.2)
        self.lightFill = lightFill ?? dark.readable(on: .white, contrast: 2.0)
        self.lightText = lightText ?? dark.readable(on: .white, contrast: 4.4)
    }
}

struct WidgetTheme: Equatable, Sendable {
    /// Як намальоване тло картки.
    enum Backdrop: Sendable {
        /// Темна картка, лампа світить із кута; без світла — ніч. У світлій темі «світло є» — тепла світла картка.
        case lamp
        /// Рівне системне тло.
        case flat
        /// Чорне тло, світіння трубок; завжди темне.
        case neon
        /// Небо: світанок, ніч, сутінки; завжди з білим текстом.
        case sky
        /// Градієнт із кольору стану («Власна» тема); завжди з білим текстом.
        case gradient
    }

    /// Який набір значків несе стан.
    enum Glyphs: Sendable { case bulb, bolt, sky }

    var id: ThemeID
    var on: Tone
    var off: Tone
    var maybe: Tone
    var backdrop: Backdrop
    var glyphs: Glyphs = .bolt
    /// Заголовок кольором стану; інакше — білий / чорний, а колір несуть значок і смуга.
    var colorTitle = false
    /// Округлий шрифт заголовків; інакше — звичайний SF, як у системних віджетах.
    var rounded = true

    func tone(_ s: SlotState?) -> Tone? {
        switch s {
        case .on: return on
        case .off: return off
        case .maybe: return maybe
        case nil: return nil
        }
    }

    /// Чи темна картка в цьому стані: від цього залежить колір тексту на ній.
    func surfaceIsDark(_ s: SlotState?, systemDark: Bool) -> Bool {
        switch backdrop {
        case .lamp: return systemDark || s == .off
        case .flat: return systemDark
        case .neon, .sky, .gradient: return true
        }
    }

    /// Колір стану для заливок: значок, смуга, блоки відключень.
    func fill(_ s: SlotState?, dark: Bool) -> Color {
        guard let t = tone(s) else { return Color.gray.opacity(0.6) }
        return Color(dark ? t.dark : t.lightFill)
    }

    /// Колір стану для тексту й дрібних значків.
    func text(_ s: SlotState?, dark: Bool) -> Color {
        guard let t = tone(s) else { return .primary }
        return Color(dark ? t.dark : t.lightText)
    }

    /// Колір тексту й значків поверх заливки кольором стану.
    func onFill(_ s: SlotState?, dark: Bool) -> Color {
        guard let t = tone(s) else { return .white }
        return (dark ? t.dark : t.lightFill).prefersDarkInk ? Color(RGB(0x15181F), opacity: 0.88) : .white
    }

    func titleFont(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: rounded ? .rounded : .default)
    }
}

// MARK: - Готові теми

extension WidgetTheme {
    /// «Лампа»: бурштин іконки, коли світло є; місячний синій уночі; жарівка замість блискавки.
    static let lamp = WidgetTheme(
        id: .lamp,
        on: Tone(RGB(0xFFC24A), lightFill: RGB(0xF2A31C), lightText: RGB(0xA86400)),
        off: Tone(RGB(0x9DB0FF), lightFill: RGB(0x6E7FE6), lightText: RGB(0x4354C4)),
        maybe: Tone(RGB(0xFF9550), lightFill: RGB(0xEE7A2B), lightText: RGB(0xB8500C)),
        backdrop: .lamp, glyphs: .bulb)

    /// «Графіт»: як системний Календар — чорно-біла картка, червоний лише там, де світла немає.
    static let graphite = WidgetTheme(
        id: .graphite,
        on: Tone(RGB(0xFFFFFF), lightFill: RGB(0x1C1C1E), lightText: RGB(0x1C1C1E)),
        off: Tone(RGB(0xFF453A), lightFill: RGB(0xFF3B30), lightText: RGB(0xD92B20)),
        maybe: Tone(RGB(0xAEAEB2), lightFill: RGB(0x8E8E93), lightText: RGB(0x636366)),
        backdrop: .flat, rounded: false)

    /// «Класика»: зелений / червоний / жовтий, заголовок кольором стану, рівне тло.
    static let classic = WidgetTheme(
        id: .classic,
        on: Tone(RGB(0x32D74B), lightFill: RGB(0x30B94F), lightText: RGB(0x12802F)),
        off: Tone(RGB(0xFF5247), lightFill: RGB(0xFF3B30), lightText: RGB(0xD42A1F)),
        maybe: Tone(RGB(0xFFB02E), lightFill: RGB(0xF59A0B), lightText: RGB(0xA85F00)),
        backdrop: .flat, colorTitle: true)

    /// «Неон»: м’ятний, рожевий і жовтий на чорному.
    static let neon = WidgetTheme(
        id: .neon,
        on: Tone(RGB(0x4DFFB8)),
        off: Tone(RGB(0xFF5C9D)),
        maybe: Tone(RGB(0xFFE45C)),
        backdrop: .neon, colorTitle: true)

    /// «Світанок»: сонце, місяць і сутінки на небі.
    static let dawn = WidgetTheme(
        id: .dawn,
        on: Tone(RGB(0xFFD586)),
        off: Tone(RGB(0xB4C0FF)),
        maybe: Tone(RGB(0xFFB5DC)),
        backdrop: .sky, glyphs: .sky)

    static func custom(_ c: CustomTheme) -> WidgetTheme {
        let backdrop: Backdrop
        switch c.backdrop {
        case .glow: backdrop = .lamp
        case .flat: backdrop = .flat
        case .gradient: backdrop = .gradient
        }
        return WidgetTheme(id: .custom, on: Tone(c.on), off: Tone(c.off), maybe: Tone(c.maybe),
                           backdrop: backdrop, colorTitle: c.colorTitle)
    }

    static func preset(_ id: ThemeID, custom c: CustomTheme = CustomTheme()) -> WidgetTheme {
        switch id {
        case .lamp: return .lamp
        case .graphite: return .graphite
        case .classic: return .classic
        case .neon: return .neon
        case .dawn: return .dawn
        case .custom: return .custom(c)
        }
    }

    /// Тема з налаштувань застосунку; `override` — вибір у налаштуваннях окремого віджета.
    static func resolve(_ settings: AppSettings, override: ThemeID? = nil) -> WidgetTheme {
        preset(override ?? settings.theme, custom: settings.custom)
    }

    /// Кольори готової теми як заготовка для «Власної».
    var asCustom: CustomTheme {
        var c = CustomTheme()
        c.on = on.dark == .white ? RGB(0xF2F2F7) : on.dark
        c.off = off.dark
        c.maybe = maybe.dark
        c.colorTitle = colorTitle
        switch backdrop {
        case .lamp, .neon: c.backdrop = .glow
        case .flat: c.backdrop = .flat
        case .sky, .gradient: c.backdrop = .gradient
        }
        return c
    }
}

// MARK: - Оточення

private struct WidgetThemeKey: EnvironmentKey {
    static let defaultValue = WidgetTheme.lamp
}

private struct TimersPausedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var widgetTheme: WidgetTheme {
        get { self[WidgetThemeKey.self] }
        set { self[WidgetThemeKey.self] = newValue }
    }

    /// Рендер-тести: живий відлік стоїть на `status.now`, а не йде за годинником машини.
    var timersPaused: Bool {
        get { self[TimersPausedKey.self] }
        set { self[TimersPausedKey.self] = newValue }
    }
}

// MARK: - Тло

/// Фон картки: спільний для віджета, застосунку й рендер-тестів.
struct WidgetBackground: View {
    let state: SlotState?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        ThemeBackdropView(theme: theme, state: state, systemDark: scheme == .dark)
            // Зміна стану між записами таймлайна: одне тло плавно проступає крізь інше.
            .id(state?.rawValue ?? 0)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.5), value: state)
    }
}

struct ThemeBackdropView: View {
    let theme: WidgetTheme
    let state: SlotState?
    let systemDark: Bool
    /// Центр значка стану, з якого розходиться світло: у віджеті поля 16 pt і кружок 26 pt.
    var anchor = CGPoint(x: 29, y: 29)
    /// У скільки разів більші плями світла: для великих карток у вікні застосунку.
    var reach: CGFloat = 1
    /// Зірки розставлені під розкладку віджета; на інших картках їх не малюємо.
    var stars = true

    private static let graphite = RGB(0x15181F)
    private static let teal = RGB(0x0E2A33)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                switch theme.backdrop {
                case .lamp: lamp(geo.size)
                case .flat: flat
                case .neon: neon(geo.size)
                case .sky: sky(geo.size)
                case .gradient: gradient(geo.size)
                }
            }
        }
    }

    private func badgeCenter(_ size: CGSize) -> UnitPoint {
        UnitPoint(x: anchor.x / max(size.width, 1), y: anchor.y / max(size.height, 1))
    }

    // MARK: Лампа

    @ViewBuilder private func lamp(_ size: CGSize) -> some View {
        switch state {
        case .off:
            night(size, top: RGB(0x0D1018), bottom: RGB(0x080B16), moon: theme.off.dark)
        case .on:
            lit(size, accent: theme.on, strength: 1, radius: 180)
        case .maybe:
            lit(size, accent: theme.maybe, strength: 0.66, radius: 120)
        case nil:
            if systemDark {
                LinearGradient(colors: [Color(Self.graphite), Color(RGB(0x10212A))], startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                LinearGradient(colors: [Color(RGB(0xFCFBF8)), Color(RGB(0xF1F2F2))], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    /// Лампа світить: тло іконки (графіт → північна бірюза) і тепла пляма світла довкола значка.
    @ViewBuilder private func lit(_ size: CGSize, accent: Tone, strength: Double, radius: CGFloat) -> some View {
        if systemDark {
            // Тепле світло на бірюзовому дає оливкову каламуть, тож під плямою світла тло нейтральне,
            // а бірюза іконки лишається тільки в протилежному куті.
            LinearGradient(colors: [Color(RGB(0x19191D)), Color(RGB(0x101216))], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(Self.teal, opacity: 0.95), Color(Self.teal, opacity: 0)],
                           center: UnitPoint(x: 1, y: 1), startRadius: 0, endRadius: max(size.width, size.height) * 0.8)
            let core = accent.dark.mix(.white, 0.25)
            RadialGradient(stops: [.init(color: Color(core, opacity: 0.52 * strength), location: 0),
                                   .init(color: Color(accent.dark, opacity: 0.24 * strength), location: 0.2),
                                   .init(color: Color(accent.dark, opacity: 0.08 * strength), location: 0.5),
                                   .init(color: Color(accent.dark, opacity: 0), location: 1)],
                           center: badgeCenter(size), startRadius: 0, endRadius: radius * reach)
        } else {
            LinearGradient(colors: [Color(RGB(0xFFFDF8)), Color(RGB(0xFBF5E8))], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(stops: [.init(color: Color(accent.dark, opacity: 0.62 * strength), location: 0),
                                   .init(color: Color(accent.dark, opacity: 0.26 * strength), location: 0.30),
                                   .init(color: Color(accent.dark, opacity: 0.07 * strength), location: 0.65),
                                   .init(color: Color(accent.dark, opacity: 0), location: 1)],
                           center: badgeCenter(size), startRadius: 0, endRadius: radius * 1.1 * reach)
        }
    }

    /// Ніч: майже чорне небо, холодне місячне сяйво з правого верхнього кута, кілька зірок.
    @ViewBuilder private func night(_ size: CGSize, top: RGB, bottom: RGB, moon: RGB) -> some View {
        LinearGradient(colors: [Color(top), Color(bottom)], startPoint: .top, endPoint: .bottom)
        RadialGradient(colors: [Color(moon, opacity: 0.20), Color(moon, opacity: 0.05), Color(moon, opacity: 0)],
                       center: UnitPoint(x: 1, y: 0), startRadius: 0, endRadius: 190 * reach)
        if stars { Stars(size: size) }
    }

    // MARK: Рівне

    @ViewBuilder private var flat: some View {
        if systemDark {
            LinearGradient(colors: [Color(RGB(0x1D1D20)), Color(RGB(0x151517))], startPoint: .top, endPoint: .bottom)
        } else {
            LinearGradient(colors: [Color.white, Color(RGB(0xF6F6F8))], startPoint: .top, endPoint: .bottom)
        }
    }

    // MARK: Неон

    @ViewBuilder private func neon(_ size: CGSize) -> some View {
        LinearGradient(colors: [Color(RGB(0x0B0B13)), Color(RGB(0x050508))], startPoint: .top, endPoint: .bottom)
        if let t = theme.tone(state) {
            RadialGradient(colors: [Color(t.dark, opacity: 0.20), Color(t.dark, opacity: 0.05), Color(t.dark, opacity: 0)],
                           center: badgeCenter(size), startRadius: 0, endRadius: 110 * reach)
            RadialGradient(colors: [Color(t.dark, opacity: 0.10), Color(t.dark, opacity: 0)],
                           center: UnitPoint(x: 1, y: 1.05), startRadius: 0, endRadius: 150 * reach)
        }
    }

    // MARK: Небо

    @ViewBuilder private func sky(_ size: CGSize) -> some View {
        switch state {
        case .on:
            // Світанок: фіолет угорі, рожевий до низу, сонце сходить у правому нижньому куті.
            LinearGradient(stops: [.init(color: Color(RGB(0x2A2C78)), location: 0),
                                   .init(color: Color(RGB(0x5B3F8E)), location: 0.5),
                                   .init(color: Color(RGB(0xA9507F)), location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(stops: [.init(color: Color(RGB(0xFFD98A), opacity: 0.95), location: 0),
                                   .init(color: Color(RGB(0xFF9E6B), opacity: 0.55), location: 0.3),
                                   .init(color: Color(RGB(0xF0766A), opacity: 0.18), location: 0.65),
                                   .init(color: Color(RGB(0xF0766A), opacity: 0), location: 1)],
                           center: UnitPoint(x: 1, y: 1.08), startRadius: 0, endRadius: 190 * reach)
        case .off:
            night(size, top: RGB(0x0A0D24), bottom: RGB(0x191C49), moon: theme.off.dark)
        case .maybe:
            LinearGradient(stops: [.init(color: Color(RGB(0x2B2560)), location: 0),
                                   .init(color: Color(RGB(0x5C3A82)), location: 0.6),
                                   .init(color: Color(RGB(0x8C4A8C)), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        case nil:
            LinearGradient(colors: [Color(RGB(0x3A4050)), Color(RGB(0x22252E))], startPoint: .top, endPoint: .bottom)
        }
    }

    // MARK: Градієнт «Власної» теми

    @ViewBuilder private func gradient(_ size: CGSize) -> some View {
        if let t = theme.tone(state) {
            let c = t.dark.hsb
            // Достатньо темний, щоб білий текст читався, хоч який колір обрано.
            let top = RGB(h: c.h, s: min(0.85, max(0.5, c.s)), b: 0.66).readable(on: .white, contrast: 3.6)
            let th = top.hsb
            let bottom = RGB(h: th.h + 0.045, s: min(1, th.s + 0.08), b: th.b * 0.46)
            LinearGradient(colors: [Color(top), Color(bottom)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0)],
                           center: badgeCenter(size), startRadius: 0, endRadius: 150 * reach)
        } else {
            LinearGradient(colors: [Color(RGB(0x3A4050)), Color(RGB(0x22252E))], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// Кілька зірок у порожніх місцях картки. Координати — у pt від лівого верхнього кута й прив’язані до шапки,
/// яка не рухається, коли картка стає нижчою чи вужчою: між значком і підписом черги, а у великій —
/// праворуч від заголовка й посередині рядка «Сьогодні». Поруч із рядком тексту зірка читається як крапка,
/// тому біля заголовка, відліку й нижнього рядка їх немає. Завжди ті самі, щоб картка не «миготіла».
private struct Stars: View {
    let size: CGSize

    private typealias Star = (x: Double, y: Double, r: Double, a: Double)

    /// Мала й середня: розкладка лівої колонки однакова.
    private static let compact: [Star] = [(56, 14, 1.0, 0.85), (66, 28, 0.55, 0.42), (84, 10, 0.5, 0.38)]
    private static let large: [Star] = [(243, 21, 1.0, 0.80), (190, 89, 0.85, 0.55), (132, 95, 0.55, 0.38)]

    var body: some View {
        let stars = size.height > 250 ? Self.large : Self.compact
        ZStack(alignment: .topLeading) {
            ForEach(Array(stars.enumerated()), id: \.offset) { _, p in
                Circle().fill(Color.white.opacity(p.a))
                    .frame(width: p.r * 2, height: p.r * 2)
                    .offset(x: p.x - p.r, y: p.y - p.r)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

// MARK: - Приклад графіка

/// Вигаданий день для прев’ю тем і галереї віджетів: потрібний стан «зараз» без справжніх даних.
enum SampleSchedule {
    /// 3 год без світла, 30 хв перемикання, 4,5 год зі світлом — і так по колу.
    private static let pattern: [SlotState] = Array(repeating: .off, count: 6) + [.maybe] + Array(repeating: .on, count: 9)

    /// Доба з тим самим малюнком, зсунутим на `shift` півгодин.
    private static func slots(shift: Int) -> [SlotState] {
        (0..<48).map { pattern[(($0 - shift) % pattern.count + pattern.count) % pattern.count] }
    }

    static let slots: [SlotState] = slots(shift: 0)

    static func day(_ key: String, shift: Int = 0) -> DaySchedule {
        let s = slots(shift: shift)
        return DaySchedule(date: key, queues: Dictionary(uniqueKeysWithValues: allQueues.map { ($0, s) }), note: "Приклад графіка")
    }

    /// Стан картки для обраного стану «зараз»; nil — «немає графіка».
    /// Час завжди той самий (13:54, перевірено о 13:40), а графік зсувається так, щоб на цю мить припав потрібний стан:
    /// коли прев’ю перемикається між станами, на картці міняється тільки те, що залежить від стану.
    static func status(_ state: SlotState?, label: String? = nil, day: Date = Date()) -> QueueStatus {
        let now = Kyiv.startOfDay(day).addingTimeInterval(13.9 * 3600)
        var store = ScheduleStore()
        let shift: Int?
        switch state {
        case .on: shift = 0        // світло 11:30–16:00
        case .off: shift = 24      // без світла 12:00–15:00
        case .maybe: shift = 21    // перемикання 13:30–14:00
        case nil: shift = nil
        }
        if let shift { store.days[Kyiv.key(day)] = self.day(Kyiv.key(day), shift: shift) }
        store.fetchedAt = now.addingTimeInterval(-14 * 60)
        var st = store.status(queue: "3.1", at: now, switchingAsOn: false)
        st.placeName = label
        return st
    }
}
