import SwiftUI
import WidgetKit

enum LayoutSize { case small, medium, large }

extension LayoutSize {
    /// Розміри системних віджетів macOS у pt (small / medium / large).
    var points: CGSize {
        switch self {
        case .small: return CGSize(width: 170, height: 170)
        case .medium: return CGSize(width: 364, height: 170)
        case .large: return CGSize(width: 364, height: 382)
        }
    }
}

// MARK: - Style

/// Сталі кольори вікна застосунку: плитки в налаштуваннях і сповіщеннях, попередження, тло іконки.
/// Кольори станів на картках віджета й у «герої» дає тема — `WidgetTheme` (Shared/WidgetTheme.swift).
enum Palette {
    static let on = Color(red: 0.33, green: 0.80, blue: 0.45)
    static let off = Color(red: 0.97, green: 0.42, blue: 0.36)
    static let maybe = Color(red: 1.0, green: 0.71, blue: 0.25)
    static let none = Color.gray

    /// Тло іконки: графіт → північний бірюзовий (#15181F → #0E2A33).
    static let graphite = Color(red: 0.082, green: 0.094, blue: 0.122)
    static let teal = Color(red: 0.055, green: 0.165, blue: 0.200)
    /// Бурштинове світіння блискавки.
    static let amber = Color(red: 1.0, green: 0.74, blue: 0.33)

    static func color(_ s: SlotState?) -> Color {
        switch s {
        case .on: return on
        case .off: return off
        case .maybe: return maybe
        case nil: return none
        }
    }

    /// Темніші відтінки для тексту на світлому тлі.
    static func textOnLight(_ s: SlotState?) -> Color {
        switch s {
        case .on: return Color(red: 0.08, green: 0.50, blue: 0.25)
        case .off: return Color(red: 0.80, green: 0.21, blue: 0.16)
        case .maybe: return Color(red: 0.67, green: 0.40, blue: 0.0)
        case nil: return .primary
        }
    }
}

/// Кольори з урахуванням теми й того, як система показує віджет.
/// У `.vibrant` / `.accented` колір зникає, тож стан передають форма, значок і щільність, а не відтінок.
struct Ink {
    let mono: Bool
    /// Темна картка: береться з оточення, яке `ScheduleView` виставляє за тлом теми.
    let dark: Bool
    var theme: WidgetTheme = .lamp

    /// Картка сама залита кольором стану («Градієнт» у «Власній» темі): колір на кольорі не читається,
    /// тож усе, що зазвичай несе колір стану, стає білим і різниться щільністю — як у моно-режимах.
    private var plain: Bool { mono || theme.backdrop == .gradient }

    /// Колір стану для дрібного тексту й значків.
    func text(_ s: SlotState?) -> Color {
        if plain || s == nil { return .primary }
        return theme.text(s, dark: dark)
    }

    /// Заголовок: колір стану лише в темах, де так задумано; інакше — білий / чорний.
    func title(_ s: SlotState?) -> Color {
        theme.colorTitle ? text(s) : .primary
    }

    /// Суцільна заливка стану: бейдж, заповнена частина прогресу, блоки відключень.
    func fill(_ s: SlotState?) -> Color {
        if plain { return .primary }
        return theme.fill(s, dark: dark)
    }

    /// Заповнена частина смуги: у темах зі світінням кінець смуги світліший, як розжарена нитка.
    func bar(_ s: SlotState?) -> LinearGradient {
        let base = fill(s)
        guard glow(s) != nil, let t = theme.tone(s) else {
            return LinearGradient(colors: [base, base], startPoint: .leading, endPoint: .trailing)
        }
        let c = dark ? t.dark : t.lightFill
        return LinearGradient(colors: [Color(c), Color(c.mix(.white, dark ? 0.38 : 0.22))], startPoint: .leading, endPoint: .trailing)
    }

    /// Рейка під прогресом і порожні ділянки.
    func track(_ s: SlotState?) -> Color {
        if plain { return Color.primary.opacity(0.2) }
        if s == nil { return Color.primary.opacity(0.1) }
        if theme.backdrop == .sky { return Color.white.opacity(0.22) }
        return theme.fill(s, dark: dark).opacity(dark ? 0.22 : 0.2)
    }

    /// Сегмент добової стрічки.
    func timeline(_ s: SlotState?) -> Color {
        switch s {
        case .off: return plain ? .primary : fill(.off)
        case .maybe: return plain ? Color.primary.opacity(0.55) : fill(.maybe)
        case .on:
            // На небі жовта рейка поверх фіолету стає бурою, тому там вона біла.
            if plain || theme.backdrop == .sky { return Color.primary.opacity(0.45) }
            return fill(.on).opacity(dark ? 0.75 : 0.85)
        case nil: return Color.primary.opacity(0.12)
        }
    }

    /// Світіння довкола значка, смуги й заголовка: лампа, що горить, і неонові трубки.
    func glow(_ s: SlotState?) -> Color? {
        if mono || s == nil { return nil }
        switch theme.backdrop {
        case .lamp: return s == .off ? nil : fill(s)
        case .neon: return fill(s)
        case .sky: return s == .on ? fill(s) : nil
        case .flat, .gradient: return nil
        }
    }
}

struct WithInk<Content: View>: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetTheme) private var theme
    @ViewBuilder let content: (Ink) -> Content

    var body: some View {
        content(Ink(mono: mode != .fullColor, dark: scheme == .dark, theme: theme))
    }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

extension SlotState {
    var title: String {
        switch self {
        case .on: return "Світло є"
        case .off: return "Світла немає"
        case .maybe: return "Перемикання"
        }
    }
    var symbol: String {
        switch self {
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        case .maybe: return "arrow.triangle.2.circlepath"
        }
    }
}

// MARK: - Copy

extension QueueStatus {
    /// Кінець відомих даних: далі не зміна стану, а невідомість.
    var openEnded: Bool { current != nil && next == nil }

    var title: String { current?.state.title ?? (isEmergency ? DaySchedule.emergencyTitle : "Немає графіка") }

    /// «до 19:30», «увімкнуть 22:00–22:30», «світло до 17:00», «до кінця доби».
    var untilText: String? {
        guard let cur = current else { return nil }
        if next == nil { return "до кінця доби" }
        switch cur.state {
        case .on:
            return "до \(Kyiv.hmEnd(cur.end))"
        case .off:
            if let n = next, n.state == .maybe { return "увімкнуть \(Fmt.range(n))" }
            return "до \(Kyiv.hmEnd(cur.end))"
        case .maybe:
            return "світло до \(Kyiv.hmEnd(cur.end))"
        }
    }

    /// «ще 2 год 4 хв»; nil, коли кінець періоду невідомий — фальшивого відліку не показуємо.
    var remainingText: String? {
        guard let cur = current, next != nil else { return nil }
        return "ще \(Fmt.duration(cur.end.timeIntervalSince(now)))"
    }

    var openEndNote: String { todayNoOutages ? "відключень не прогнозується" : "далі графіка ще немає" }

    var periodStartText: String? { current.map { Kyiv.hm(currentBegan ?? $0.start) } }
    var periodEndText: String? { current.map { Kyiv.hmEnd($0.end) } }

    var upcomingOutage: Segment? {
        guard let o = nextOutage, o.start > now else { return nil }
        return o
    }

    /// «17:31» або «23:40 18.11», якщо перевіряли не сьогодні.
    var updatedStamp: String? {
        guard let f = fetchedAt else { return nil }
        return "\(Kyiv.hm(f))\(Kyiv.key(f) == todayKey ? "" : " \(Fmt.dayTitle(Kyiv.key(f)))")"
    }

    var updatedText: String { updatedStamp.map { "перевірено \($0)" } ?? "ще не оновлювалось" }
}

func nowFraction(_ now: Date) -> Double {
    now.timeIntervalSince(Kyiv.startOfDay(now)) / 86400
}

// MARK: - Root

struct ScheduleView: View {
    let status: QueueStatus
    let size: LayoutSize
    @Environment(\.widgetTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let state = status.current?.state
        // Тло теми може бути темним у світлій темі системи (ніч у «Лампі», «Неон», «Світанок»):
        // текст має йти за тлом, а не за системою. У моно-режимах тло малює система — там нічого не чіпаємо.
        let dark = theme.surfaceIsDark(state, systemDark: scheme == .dark)
        Group {
            switch size {
            case .small: SmallView(status: status)
            case .medium: MediumView(status: status)
            case .large: LargeView(status: status)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.colorScheme, mode == .fullColor ? (dark ? .dark : .light) : scheme)
        // Між записами таймлайна WidgetKit анімує різницю: цифри відліку, смугу, значок і заголовок.
        .animation(.smooth(duration: 0.6), value: state)
    }
}

// MARK: - Pieces

extension WidgetTheme {
    /// Значок стану всередині кружка.
    func symbol(_ s: SlotState?) -> String {
        switch (glyphs, s) {
        case (_, nil): return "questionmark"
        case (_, .maybe): return "arrow.triangle.2.circlepath"
        case (.bulb, .on): return "lightbulb.fill"
        case (.bulb, .off): return "lightbulb.slash.fill"
        case (.bolt, .on): return "bolt.fill"
        case (.bolt, .off): return "bolt.slash.fill"
        case (.sky, .on): return "sun.max.fill"
        case (.sky, .off): return "moon.stars.fill"
        }
    }

    /// Без кольору: «світло є» — суцільний диск із вирізаним значком, решта станів — порожнє кільце.
    /// `ring` — готового символу з кільцем немає, кільце домальовуємо самі.
    func monoSymbol(_ s: SlotState?) -> (name: String, ring: Bool) {
        switch (glyphs, s) {
        case (_, nil): return ("questionmark.circle", false)
        case (_, .maybe): return ("arrow.triangle.2.circlepath.circle", false)
        case (.bulb, .on): return ("lightbulb.circle.fill", false)
        case (.bulb, .off): return ("lightbulb.slash", true)
        case (.bolt, .on): return ("bolt.circle.fill", false)
        case (.bolt, .off): return ("bolt.slash.circle", false)
        case (.sky, .on): return ("sun.max.circle.fill", false)
        case (.sky, .off): return ("moon.circle", false)
        }
    }
}

/// Кружок зі значком стану: головний сигнал, який не залежить від кольору.
/// У «Лампі» це сама лампа: горить, ледь жевріє під час перемикання, згасла вночі.
struct StateBadge: View {
    let state: SlotState?
    var size: CGFloat = 26

    var body: some View {
        WithInk { ink in
            Group {
                if ink.mono {
                    mono(ink.theme.monoSymbol(state))
                } else {
                    colored(ink)
                }
            }
            .frame(width: size, height: size)
            .widgetAccentable()
        }
    }

    @ViewBuilder private func mono(_ m: (name: String, ring: Bool)) -> some View {
        if m.ring {
            ZStack {
                Circle().strokeBorder(Color.primary, lineWidth: max(1.4, size * 0.068))
                Image(systemName: m.name).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(Color.primary)
            }
        } else {
            Image(systemName: m.name).resizable().scaledToFit()
                .fontWeight(.medium)
                .foregroundStyle(Color.primary)
                .contentTransition(.symbolEffect(.replace))
        }
    }

    private func glyph(_ ink: Ink, _ color: Color, scale: CGFloat = 0.5) -> some View {
        Image(systemName: ink.theme.symbol(state))
            .font(.system(size: size * scale, weight: .bold))
            .foregroundStyle(color)
            .contentTransition(.symbolEffect(.replace))
    }

    @ViewBuilder private func colored(_ ink: Ink) -> some View {
        let tone = ink.theme.tone(state)
        switch ink.theme.backdrop {
        case .lamp:
            if let tone, state != .off {
                // Лампа горить: світле ядро, бурштиновий край, ореол.
                let c = ink.dark ? tone.dark : tone.lightFill
                let lit = state == .on
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color(c.mix(.white, lit ? 0.62 : 0.35)), Color(c), Color(c.mix(.black, 0.10))],
                                                 center: UnitPoint(x: 0.42, y: 0.36), startRadius: 0, endRadius: size * 0.62))
                    glyph(ink, c.prefersDarkInk ? Color(RGB(0x2A1B00), opacity: 0.84) : .white, scale: 0.52)
                }
                .shadow(color: Color(c, opacity: lit ? (ink.dark ? 0.85 : 0.6) : 0.4), radius: size * (lit ? 0.34 : 0.2))
            } else if state == .off {
                // Згасла лампа: темне скло з тонким обідком.
                ZStack {
                    Circle().fill(Color.white.opacity(0.08))
                    Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
                    glyph(ink, ink.fill(.off), scale: 0.5)
                }
            } else {
                neutral(ink)
            }
        case .flat:
            if let tone {
                let c = ink.dark ? tone.dark : tone.lightFill
                ZStack {
                    Circle().fill(Color(c))
                    glyph(ink, c.prefersDarkInk ? Color.black.opacity(0.86) : .white)
                }
            } else {
                neutral(ink)
            }
        case .neon:
            if tone != nil {
                let c = ink.fill(state)
                ZStack {
                    Circle().strokeBorder(c, lineWidth: max(1.6, size * 0.07))
                    glyph(ink, c, scale: 0.46)
                }
                .shadow(color: c.opacity(0.9), radius: size * 0.2)
            } else {
                neutral(ink)
            }
        case .sky, .gradient:
            if tone != nil {
                ZStack {
                    Circle().fill(Color.white.opacity(0.18))
                    Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    glyph(ink, ink.theme.backdrop == .sky ? ink.fill(state) : .white, scale: 0.54)
                }
                .shadow(color: (ink.glow(state) ?? .clear).opacity(0.7), radius: size * 0.3)
            } else {
                neutral(ink)
            }
        }
    }

    private func neutral(_ ink: Ink) -> some View {
        ZStack {
            Circle().fill(Color.primary.opacity(ink.dark ? 0.16 : 0.12))
            glyph(ink, Color.primary.opacity(0.8))
        }
    }
}

struct QueueLabel: View {
    let queue: String
    var body: some View {
        Text(queue)
            .font(.ui(10.5, .semibold).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

struct StateTitle: View {
    let status: QueueStatus
    var size: CGFloat = 20

    var body: some View {
        WithInk { ink in
            let state = status.current?.state
            Text(status.title)
                .font(ink.theme.titleFont(size))
                .foregroundStyle(ink.title(state))
                // «Екстрені відключення» у вузький віджет одним рядком не вміщається.
                .lineLimit(status.isEmergency ? 2 : 1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                // Неон: заголовок світиться, як трубка.
                .shadow(color: ink.theme.backdrop == .neon ? (ink.glow(state) ?? .clear).opacity(0.75) : .clear, radius: 6)
                .widgetAccentable()
                // Зміна стану: старий заголовок розмивається, новий проступає.
                .id(status.title)
                .transition(.blurReplace)
        }
    }
}

extension EnvironmentValues {
    @Entry var widgetCountdown = false
}

enum LiveCountdown {
    /// За скільки до зміни стану відлік стає посекундним.
    static let window: TimeInterval = 10 * 60
}

/// «ще 1 год 34 хв»; в останні хвилини перед зміною стану — живий відлік «ще 7:12», який система веде сама.
/// nil-стан і кінець відомих даних сюди не доходять: відліку до невідомого не буває.
struct RemainingLabel: View {
    let status: QueueStatus
    /// Рядок притиснутий до правого краю (шапка великої картки).
    var trailing = false
    @Environment(\.timersPaused) private var paused
    @Environment(\.widgetCountdown) private var widgetCountdown

    var body: some View {
        if let cur = status.current, status.next != nil {
            let left = cur.end.timeIntervalSince(status.now)
            if left > 0, widgetCountdown || left <= LiveCountdown.window {
                Group {
                    if paused {
                        // Рендер-тести: той самий відлік, але застиглий — щоб аркуш не залежав від годинника машини.
                        let base = Date()
                        Text("ще \(Text(timerInterval: base...base.addingTimeInterval(left), pauseTime: base, countsDown: true))")
                    } else {
                        HStack(spacing: 4) {
                            Text("ще")
                            if widgetCountdown {
                                Text(timerInterval: status.now...cur.end, countsDown: true)
                                    .monospacedDigit()
                                    .multilineTextAlignment(.leading)
                            } else {
                                WindowCountdown(from: left, to: cur.end)
                            }
                        }
                        .frame(maxWidth: left >= 3600 ? 96 : 74)
                    }
                }
                // У віджеті текст-таймер може зайняти всю запропоновану ширину: тримаємо його у своєму краї
                // і не даємо відібрати місце в заголовка.
                .multilineTextAlignment(trailing ? .trailing : .leading)
                .frame(maxWidth: trailing ? 100 : .infinity, alignment: trailing ? .trailing : .leading)
            } else {
                Text(status.remainingText ?? "")
                    .contentTransition(.numericText(countsDown: true))
            }
        }
    }
}

/// Посекундний відлік у вікні програми: на вигляд такий самий, як системний `Text(timerInterval:)` у віджеті.
/// Системний щосекунди змушує перемірювати все довкола. Тут місце під цифри відведено раз, і міняються лише вони.
private struct WindowCountdown: View {
    /// Скільки лишалося, коли відлік почався: за цим текстом і відведено місце.
    let from: TimeInterval
    let to: Date

    var body: some View {
        Text(Self.text(from)).hidden().overlay(alignment: .leading) {
            TimelineView(.periodic(from: to.addingTimeInterval(-LiveCountdown.window), by: 1)) { second in
                Text(Self.text(to.timeIntervalSince(second.date)))
            }
        }
        .monospacedDigit()
    }

    /// «7:12». Незавершена секунда рахується за цілу, як у системному відліку.
    private static func text(_ left: TimeInterval) -> String {
        let seconds = max(0, Int((left - 0.01).rounded(.up)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Прогрес поточного періоду: від початку до кінця, з часом з обох боків.
struct PeriodProgress: View {
    let status: QueueStatus
    var height: CGFloat = 8

    var body: some View {
        if let cur = status.current, let p = status.currentProgress {
            WithInk { ink in
                VStack(spacing: 3) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(ink.track(cur.state))
                                .mask(LinearGradient(stops: [.init(color: .black, location: status.openEnded ? 0.55 : 1),
                                                             .init(color: .black.opacity(status.openEnded ? 0.15 : 1), location: 1)],
                                                     startPoint: .leading, endPoint: .trailing))
                            Capsule().fill(ink.bar(cur.state))
                                .frame(width: max(height, geo.size.width * p))
                                .shadow(color: (ink.glow(cur.state) ?? .clear).opacity(ink.dark ? 0.75 : 0.5), radius: height * 0.6)
                                .widgetAccentable()
                                .animation(.smooth(duration: 0.8), value: p)
                        }
                    }
                    .frame(height: height)
                    .accessibilityElement()
                    .accessibilityLabel("Минуло \(Int((p * 100).rounded())) % періоду")
                    HStack(spacing: 4) {
                        Text(status.periodStartText ?? "")
                        Spacer(minLength: 0)
                        Text(status.periodEndText ?? "")
                            .fontWeight(.semibold)
                            .foregroundStyle(status.openEnded ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    }
                    .font(.ui(10, .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Що далі: найближче відключення або коли ввімкнуть.
struct NextLine: View {
    let status: QueueStatus

    var body: some View {
        WithInk { ink in
            if let cur = status.current {
                if status.openEnded {
                    note(status.openEndNote)
                } else if cur.state == .off {
                    if let n = status.next, n.state == .maybe {
                        fitted(symbol: "bolt.fill", tint: ink.text(.on), label: "увімкнуть", value: Fmt.range(n), extra: nil)
                    } else {
                        fitted(symbol: "bolt.fill", tint: ink.text(.on), label: "світло з", value: Kyiv.hmEnd(cur.end), extra: nil)
                    }
                } else if let o = status.upcomingOutage {
                    fitted(symbol: "bolt.slash.fill", tint: ink.text(.off), label: nil, value: Fmt.range(o),
                           extra: Fmt.duration(o.end.timeIntervalSince(o.start)))
                } else {
                    note(status.tomorrowSlots == nil ? "сьогодні відключень більше немає" : "відключень далі немає")
                }
            }
        }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(.ui(10.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
    }

    /// Найповніший варіант, який влазить у ширину.
    private func fitted(symbol: String, tint: Color, label: String?, value: String, extra: String?) -> some View {
        ViewThatFits(in: .horizontal) {
            if extra != nil { row(symbol: symbol, tint: tint, label: label, value: value, extra: extra) }
            row(symbol: symbol, tint: tint, label: label, value: value, extra: nil)
            row(symbol: nil, tint: tint, label: label, value: value, extra: nil)
            row(symbol: symbol, tint: tint, label: nil, value: value, extra: nil)
        }
    }

    private func row(symbol: String?, tint: Color, label: String?, value: String, extra: String?) -> some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(tint).frame(width: 11)
            }
            if let label { Text(label).font(.ui(11)).foregroundStyle(.secondary) }
            Text(value).font(.ui(11.5, .semibold).monospacedDigit())
            if let extra { Text(extra).font(.ui(10.5).monospacedDigit()).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// «перевірено 17:31»; коли тісно — значок і час.
struct UpdatedLine: View {
    let status: QueueStatus

    var body: some View {
        WithInk { ink in
            ViewThatFits(in: .horizontal) {
                line(status.updatedText, clock: false, ink)
                line(status.updatedStamp ?? "не оновлено", clock: true, ink)
            }
            .font(.ui(10).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private func line(_ text: String, clock: Bool, _ ink: Ink) -> some View {
        HStack(spacing: 3) {
            if status.lastAttemptFailed {
                Image(systemName: "wifi.exclamationmark").foregroundStyle(ink.text(.maybe))
            } else if clock {
                Image(systemName: "checkmark.circle")
            }
            Text(text)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// Добова стрічка: рейка «світло є», на ній високі блоки відключень; минуле приглушене, є позначка «зараз».
struct DayTimeline: View {
    let slots: [SlotState]?
    var nowFraction: Double? = nil
    var height: CGFloat = 16
    var showHours = true

    private struct Run: Identifiable {
        let id: Int
        let start: Int
        let end: Int
        let state: SlotState?
    }

    private var runs: [Run] {
        guard let slots, slots.count == 48 else { return [Run(id: 0, start: 0, end: 48, state: nil)] }
        var out: [Run] = []
        var from = 0
        for i in 1...48 where i == 48 || slots[i] != slots[from] {
            out.append(Run(id: from, start: from, end: i, state: slots[from]))
            from = i
        }
        return out
    }

    var body: some View {
        WithInk { ink in
            VStack(spacing: 3) {
                GeometryReader { geo in
                    let w = geo.size.width
                    let unit = w / 48
                    let gap: CGFloat = unit > 5 ? 2 : 1.5
                    ZStack(alignment: .leading) {
                        ZStack(alignment: .leading) {
                            ForEach(runs) { r in
                                let rw = max(1.5, CGFloat(r.end - r.start) * unit - gap)
                                let rh = r.state == .on || r.state == nil ? max(4, height * 0.36) : height
                                RoundedRectangle(cornerRadius: min(3.5, rw / 2, rh / 2), style: .continuous)
                                    .fill(ink.timeline(r.state))
                                    .frame(width: rw, height: rh)
                                    .offset(x: CGFloat(r.start) * unit + gap / 2)
                            }
                        }
                        .frame(width: w, height: height, alignment: .leading)
                        .mask(alignment: .leading) { pastMask(w) }
                        .widgetAccentable()

                        if let f = nowFraction {
                            Capsule().fill(Color.primary)
                                .frame(width: 2, height: height + 6)
                                .offset(x: min(w - 2, max(0, w * f - 1)))
                        }
                    }
                    .frame(width: w, height: height, alignment: .leading)
                }
                .frame(height: height)
                if showHours { HourScale() }
            }
            .accessibilityHidden(true)
        }
    }

    /// Минуле приглушене, навколо позначки «зараз» — проріз.
    @ViewBuilder private func pastMask(_ w: CGFloat) -> some View {
        if let f = nowFraction {
            let x = w * f
            HStack(spacing: 0) {
                Rectangle().opacity(0.38).frame(width: max(0, x - 2.5))
                Color.clear.frame(width: 5)
                Rectangle()
            }
        } else {
            Rectangle()
        }
    }
}

/// Підписи годин під стрічкою, вирівняні по позначках 0, 6, 12, 18, 24.
struct HourScale: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach([0, 6, 12, 18, 24], id: \.self) { h in
                Text("\(h)").fixedSize()
                    .frame(width: 0, alignment: h == 0 ? .leading : h == 24 ? .trailing : .center)
                if h != 24 { Spacer(minLength: 0) }
            }
        }
        .font(.ui(9, .medium).monospacedDigit())
        .foregroundStyle(.tertiary)
        .frame(height: 10)
    }
}

struct OutageRow: View {
    let outage: Segment
    let now: Date
    var tag: String? = nil
    /// На всю ширину, праворуч — «минуло» / «зараз» / «через 1 год 34 хв».
    var detailed = false
    /// Кінець цього відключення — це кінець відомого графіка: відліку «ще …» не показуємо.
    var endUnknown = false

    private var past: Bool { outage.end <= now }
    private var active: Bool { outage.start <= now && now < outage.end }

    var body: some View {
        WithInk { ink in
            Group {
                if detailed {
                    HStack(spacing: 5) {
                        lead(ink, duration: true)
                        Spacer(minLength: 4)
                        if active {
                            Text(endUnknown ? "зараз" : "зараз · ще \(Fmt.duration(outage.end.timeIntervalSince(now)))")
                                .font(.ui(10.5, .semibold).monospacedDigit()).foregroundStyle(ink.text(.off))
                        } else {
                            Text(past ? "минуло" : "через \(Fmt.duration(outage.start.timeIntervalSince(now)))")
                                .font(.ui(10.5).monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    // Найповніший варіант, який влазить: з тривалістю, без неї, лише час.
                    ViewThatFits(in: .horizontal) {
                        compact(ink, duration: true, mark: true)
                        compact(ink, duration: false, mark: true)
                        compact(ink, duration: false, mark: false)
                    }
                }
            }
            .lineLimit(1)
            .opacity(past ? 0.45 : 1)
        }
    }

    @ViewBuilder private func lead(_ ink: Ink, duration: Bool) -> some View {
        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(ink.fill(.off))
            .frame(width: 3, height: 11)
            .widgetAccentable()
        Text(Fmt.range(outage))
            .font(.ui(11.5, active ? .bold : .medium).monospacedDigit())
        if duration {
            Text(Fmt.duration(outage.end.timeIntervalSince(outage.start)))
                .font(.ui(10.5).monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private func compact(_ ink: Ink, duration: Bool, mark: Bool) -> some View {
        HStack(spacing: 5) {
            lead(ink, duration: duration)
            if mark, active {
                Text("зараз").font(.ui(10, .bold)).foregroundStyle(ink.text(.off))
            } else if mark, let tag {
                Text(tag).font(.ui(10)).foregroundStyle(.tertiary)
            }
        }
        .fixedSize()
    }
}

/// Список відключень у дві колонки (спочатку ліва зверху вниз).
struct OutageGrid: View {
    let outages: [Segment]
    let now: Date

    var body: some View {
        let half = (outages.count + 1) / 2
        HStack(alignment: .top, spacing: 8) {
            column(Array(outages.prefix(half)))
            column(Array(outages.dropFirst(half)))
        }
    }

    private func column(_ items: [Segment]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, o in OutageRow(outage: o, now: now) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DayHeader: View {
    let title: String
    let key: String
    let outages: [Segment]

    var body: some View {
        let total = Fmt.duration(outages.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) })
        ViewThatFits(in: .horizontal) {
            row { Text("без світла \(total)") }
            row { Label(total, systemImage: "bolt.slash.fill").labelStyle(TightLabel()) }
            row { EmptyView() }
        }
    }

    private func row<T: View>(@ViewBuilder trailing: () -> T) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title).font(.ui(11.5, .semibold))
            Text(Fmt.dayTitle(key)).font(.ui(11).monospacedDigit()).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            if !outages.isEmpty {
                trailing().font(.ui(10.5).monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 8.5, weight: .bold))
            configuration.title
        }
    }
}

struct Legend: View {
    var body: some View {
        WithInk { ink in
            HStack(spacing: 8) {
                item(ink.timeline(.on), "є", h: 4)
                item(ink.timeline(.off), "немає", h: 9)
                item(ink.timeline(.maybe), "перемикання", h: 9)
            }
            .font(.ui(10)).foregroundStyle(.secondary)
        }
    }
    private func item(_ c: Color, _ t: String, h: CGFloat) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(c).frame(width: 9, height: h)
            Text(t)
        }
    }
}

struct NoDataNote: View {
    let status: QueueStatus
    var lines = 4
    var body: some View {
        if let note = status.todayNote, !note.isEmpty {
            Text(note).font(.ui(10.5)).foregroundStyle(.secondary).lineLimit(lines)
        } else {
            Text("Обленерго ще не опублікувало графік").font(.ui(10.5)).foregroundStyle(.secondary).lineLimit(lines)
        }
    }
}

// MARK: - Sizes
//
// Точні розміри й поля віджета на macOS Apple не публікує, тож кожен розмір має запасний,
// щільніший варіант: ViewThatFits бере перший, що влазить по висоті.

struct SmallView: View {
    let status: QueueStatus

    var body: some View {
        ViewThatFits(in: .vertical) {
            layout(showNext: true)
            layout(showNext: false)
        }
    }

    private func layout(showNext: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                StateBadge(state: status.current?.state)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 1) {
                    QueueLabel(queue: status.label)
                    UpdatedLine(status: status)
                }
            }
            StateTitle(status: status).padding(.top, 7)
            if status.current != nil {
                HeroLine(status: status)
                PeriodProgress(status: status).padding(.top, 7)
                Spacer(minLength: 3)
                if showNext { NextLine(status: status) }
            } else {
                NoDataNote(status: status, lines: 5).padding(.top, 2)
                Spacer(minLength: 0)
            }
        }
    }
}

/// «ще 1 год 34 хв» під заголовком; коли кінець невідомий — «до кінця доби».
struct HeroLine: View {
    let status: QueueStatus
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        Group {
            if status.remainingText != nil {
                RemainingLabel(status: status)
            } else {
                Text(status.untilText ?? "")
            }
        }
        .font(theme.titleFont(14.5, .semibold).monospacedDigit())
        .lineLimit(1).minimumScaleFactor(0.8)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct MediumView: View {
    let status: QueueStatus

    private var nothingAhead: Bool {
        status.todayOutages.allSatisfy { $0.end <= status.now } && status.tomorrowOutages.isEmpty
    }

    /// Спершу поточне й майбутні, далі завтрашні; решту місця займають уже минулі.
    private func rows(_ limit: Int) -> [(outage: Segment, tag: String?)] {
        let today = status.todayOutages
        let future = today.filter { $0.end > status.now }.prefix(limit).map { (outage: $0, tag: String?.none) }
        let tomorrow = status.tomorrowOutages.prefix(max(0, limit - future.count)).map { (outage: $0, tag: String?.some("завтра")) }
        let past = today.filter { $0.end <= status.now }.suffix(max(0, limit - future.count - tomorrow.count))
            .map { (outage: $0, tag: String?.none) }
        return past + future + tomorrow
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    StateBadge(state: status.current?.state)
                    Spacer(minLength: 4)
                    QueueLabel(queue: status.label)
                }
                StateTitle(status: status).padding(.top, 9)
                if status.current != nil {
                    HeroLine(status: status)
                    PeriodProgress(status: status).padding(.top, 8)
                }
                Spacer(minLength: 4)
                UpdatedLine(status: status)
            }
            .frame(width: 132, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                DayHeader(title: "Сьогодні", key: status.todayKey, outages: status.todayOutages)
                if status.todaySlots != nil {
                    DayTimeline(slots: status.todaySlots, nowFraction: nowFraction(status.now))
                    if status.todayOutages.isEmpty && status.tomorrowOutages.isEmpty {
                        Text(status.todayNoOutages ? "Відключень не прогнозується" : "Відключень за графіком немає")
                            .font(.ui(10.5)).foregroundStyle(.secondary)
                    } else {
                        ViewThatFits(in: .vertical) {
                            list(4)
                            list(3)
                            list(2)
                            list(1)
                        }
                    }
                } else {
                    NoDataNote(status: status, lines: 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func list(_ lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rows(nothingAhead ? lines - 1 : lines).enumerated()), id: \.offset) { _, r in
                OutageRow(outage: r.outage, now: status.now, tag: r.tag)
            }
            if nothingAhead {
                Text(status.tomorrowSlots == nil ? "Сьогодні відключень більше немає" : "Відключень далі немає")
                    .font(.ui(10.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            }
        }
    }
}

/// Проміжок між секціями: трохи розтягується, решта вільного місця йде вниз, до підпису.
struct SectionGap: View {
    var body: some View { Spacer(minLength: 12).frame(maxHeight: 20) }
}

struct LargeView: View {
    let status: QueueStatus
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        // Докладний список на всю ширину — коли вистачає висоти; інакше дві колонки.
        ViewThatFits(in: .vertical) {
            layout(detailed: true, published: true)
            layout(detailed: false, published: true)
            layout(detailed: false, published: false)
        }
    }

    private func layout(detailed: Bool, published: Bool) -> some View {
        let today = Array(status.todayOutages.prefix(6))
        let tomorrow = Array(status.tomorrowOutages.prefix(6))

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                StateBadge(state: status.current?.state, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    StateTitle(status: status, size: 22)
                    if let u = status.untilText {
                        Text(u).font(.ui(12, .medium).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    QueueLabel(queue: status.label)
                    if status.remainingText != nil {
                        RemainingLabel(status: status, trailing: true).font(theme.titleFont(15, .semibold).monospacedDigit()).lineLimit(1)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if status.current != nil {
                PeriodProgress(status: status).padding(.top, 10)
            }

            SectionGap()

            VStack(alignment: .leading, spacing: 6) {
                DayHeader(title: "Сьогодні", key: status.todayKey, outages: status.todayOutages)
                if status.todaySlots != nil {
                    DayTimeline(slots: status.todaySlots, nowFraction: nowFraction(status.now), height: 20)
                    if today.isEmpty {
                        Text(status.todayNoOutages ? "Відключень не прогнозується" : "Відключень за графіком немає")
                            .font(.ui(10.5)).foregroundStyle(.secondary)
                    } else if detailed {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(today.enumerated()), id: \.offset) { _, o in
                                OutageRow(outage: o, now: status.now, detailed: true,
                                          endUnknown: status.openEnded && o.end == status.current?.end)
                            }
                        }
                    } else {
                        OutageGrid(outages: today, now: status.now)
                    }
                } else {
                    NoDataNote(status: status, lines: 5).fixedSize(horizontal: false, vertical: true)
                }
            }

            SectionGap()

            VStack(alignment: .leading, spacing: 6) {
                DayHeader(title: "Завтра", key: status.tomorrowKey, outages: status.tomorrowOutages)
                if status.tomorrowSlots != nil {
                    DayTimeline(slots: status.tomorrowSlots, height: 12, showHours: false)
                    if tomorrow.isEmpty {
                        Text("Відключень за графіком немає").font(.ui(10.5)).foregroundStyle(.secondary)
                    } else {
                        OutageGrid(outages: tomorrow, now: status.now)
                    }
                } else {
                    Text("Графік на завтра ще не опубліковано").font(.ui(10.5)).foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 10)

            if published, let p = status.todayPublished {
                Text("Графік обленерго від \(Fmt.isoStamp(p))").font(.ui(10).monospacedDigit()).foregroundStyle(.secondary).opacity(0.75)
                    .lineLimit(1).padding(.bottom, 4)
            }
            HStack {
                if status.todaySlots != nil || status.tomorrowSlots != nil { Legend() }
                Spacer(minLength: 4)
                UpdatedLine(status: status)
            }
        }
    }
}
