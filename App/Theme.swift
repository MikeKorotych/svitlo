import AppKit
import SwiftUI

// MARK: - Палітра застосунку
//
// Іконка — бурштинова блискавка на графітово-бірюзовому тлі. Бурштин тут акцент (кнопки, вибране, перемикачі),
// тло «героя» й карток огляду малює тема (`WidgetTheme`, Shared/WidgetTheme.swift), звідти ж кольори станів.
// `Palette` — сталі кольори для плиток у налаштуваннях і попереджень, від теми вони не залежать.

/// Акцент застосунку йде за обраною темою: колір стану «світло є» (у «Лампі» — бурштин іконки).
/// `AppModel` оновлює `Brand.theme` при зміні налаштувань; вигляди, що спостерігають модель, перемальовуються.
enum Brand {
    nonisolated(unsafe) static var theme: WidgetTheme = .lamp

    private static func dynamic(dark: RGB, light: RGB) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
        })
    }

    /// Текст на заливці: темний графіт на світлих кольорах, білий на темних.
    private static func ink(on c: RGB) -> RGB { c.luminance > 0.42 ? RGB(0x16181D) : RGB(0xFFFFFF) }

    /// Акцент для тексту й значків: світлий варіант у темній темі, темніший у світлій, щоб читався на білому.
    static func accent(_ t: WidgetTheme) -> Color { dynamic(dark: t.on.dark, light: t.on.lightText) }
    /// Перемикачі: під білим повзунком колір може бути яскравішим, ніж для тексту.
    static func toggle(_ t: WidgetTheme) -> Color { dynamic(dark: t.on.dark, light: t.on.lightFill) }
    /// Заливка «головної» кнопки й вибраного чипа: як світіння блискавки.
    static func glow(_ t: WidgetTheme) -> LinearGradient {
        if t.id == .lamp {
            return LinearGradient(colors: [Color(red: 1.0, green: 0.82, blue: 0.47), Color(red: 0.98, green: 0.68, blue: 0.24)],
                                  startPoint: .top, endPoint: .bottom)
        }
        let d = t.on.dark, l = t.on.lightFill
        return LinearGradient(colors: [dynamic(dark: d.mix(.white, 0.22), light: l.mix(.white, 0.18)), dynamic(dark: d, light: l)],
                              startPoint: .top, endPoint: .bottom)
    }
    /// Текст поверх заливки `glow`.
    static func onGlow(_ t: WidgetTheme) -> Color {
        t.id == .lamp ? Palette.graphite : dynamic(dark: ink(on: t.on.dark), light: ink(on: t.on.lightFill))
    }

    // Скорочення для поточної теми застосунку. У виглядах, що мають перемальовуватись при зміні теми без
    // спостереження за моделлю, беріть тему з `@Environment(\.widgetTheme)` і функції вище.
    static var accent: Color { accent(theme) }
    static var toggle: Color { toggle(theme) }
    static var glow: LinearGradient { glow(theme) }
    static var onGlow: Color { onGlow(theme) }

    /// Тло вікна в гамі теми: у темному режимі — глибокий тон тла віджета, у світлому — тонований майже білий.
    static func paneColors(_ t: WidgetTheme, dark: Bool) -> [Color] {
        func c(_ x: RGB) -> Color { Color(red: x.r, green: x.g, blue: x.b) }
        if dark {
            switch t.id {
            case .lamp: return [c(RGB(0x17191F)), c(RGB(0x0F1D24))]          // графіт → опівнічна бірюза, як іконка
            case .graphite: return [c(RGB(0x161618)), c(RGB(0x0F0F11))]      // нейтральний чорний, як системні віджети
            case .classic: return [c(RGB(0x16191A)), c(RGB(0x101413))]
            case .neon: return [c(RGB(0x0B0A10)), c(RGB(0x050508))]
            case .dawn: return [c(RGB(0x1E1B3A)), c(RGB(0x121630))]          // нічне небо «Світанку»
            case .custom:
                return [c(RGB(0x16171C).mix(t.off.dark, 0.18)), c(RGB(0x101116).mix(t.on.dark, 0.12))]
            }
        } else {
            switch t.id {
            case .lamp: return [c(RGB(0xF8F5EE)), c(RGB(0xF1EEE6))]
            case .graphite: return [c(RGB(0xF5F5F7)), c(RGB(0xEEEEF1))]
            case .classic: return [c(RGB(0xF4F7F4)), c(RGB(0xEDF1EE))]
            case .neon: return [c(RGB(0xF4F2F8)), c(RGB(0xEDEAF3))]
            case .dawn: return [c(RGB(0xF6F0F8)), c(RGB(0xEDEBF8))]
            case .custom:
                return [c(RGB(0xF7F6F3).mix(t.on.lightFill, 0.08)), c(RGB(0xF0EFEC).mix(t.off.lightFill, 0.10))]
            }
        }
    }
}

/// Тло вікна: темне чи світле залежно від системи, з відтінком обраної теми.
struct PaneBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetTheme) private var theme
    var body: some View {
        LinearGradient(colors: Brand.paneColors(theme, dark: scheme == .dark), startPoint: .top, endPoint: .bottom)
            .animation(.easeInOut(duration: 0.35), value: theme)
    }
}

/// Тло бічної панелі: системний матеріал із тонким відтінком теми, щоб панель і вікно були однієї гами.
struct SidebarBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetTheme) private var theme
    var body: some View {
        ZStack {
            VisualEffectBlur()
            LinearGradient(colors: Brand.paneColors(theme, dark: scheme == .dark), startPoint: .top, endPoint: .bottom)
                .opacity(0.55)
        }
    }
}

/// Системний «сайдбарний» матеріал (NSVisualEffectView).
struct VisualEffectBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Тло «героя»: те саме тло теми, що й у віджета, тільки з більшою плямою світла й без зірок.
/// «Герой» завжди темний, тож береться темний варіант теми.
struct HeroBackground: View {
    let state: SlotState?
    /// Центр значка стану на картці.
    var anchor = CGPoint(x: 51, y: 51)
    var reach: CGFloat = 2.4
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        ThemeBackdropView(theme: theme, state: state, systemDark: true, anchor: anchor, reach: reach, stars: false)
    }
}

// MARK: - Дрібні цеглинки

/// Картка-група, як у Системних параметрах.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(scheme == .dark ? Color.white.opacity(0.055) : Color.white))
            .overlay(shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.09 : 0.07)))
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.04), radius: 6, y: 2)
    }
}

/// Заголовок секції над карткою.
struct SectionTitle: View {
    let title: String
    var detail: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.title3.weight(.semibold))
            if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
    }
}

/// Кольорова плитка із символом — як у рядках Системних параметрів.
struct SymbolTile: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    let symbol: String
    /// nil — акцент поточної теми.
    var color: Color? = nil
    var size: CGFloat = 26
    var foreground: Color = .white

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill((color ?? Brand.accent(brandTheme)).gradient)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(foreground)
            )
    }
}

/// Плитка місця: символ місця на кольорі поточного стану.
struct PlaceTile: View {
    let symbol: String
    let state: SlotState?
    var size: CGFloat = 30
    @Environment(\.widgetTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        SymbolTile(symbol: symbol, color: state == nil ? Color.gray : theme.fill(state, dark: dark), size: size,
                   foreground: state == nil ? .white : theme.onFill(state, dark: dark))
    }
}

/// Головна кнопка: бурштин із графітовим текстом.
struct GlowButtonStyle: ButtonStyle {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Brand.onGlow(brandTheme))
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Brand.glow(brandTheme)))
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// Рядок налаштування: плитка, назва, пояснення, елемент керування праворуч.
struct SettingRow<Trailing: View>: View {
    let symbol: String
    let color: Color
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SymbolTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Тексти для вікна

enum DayText {
    private static let long: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "uk_UA")
        f.timeZone = Kyiv.timeZone
        f.dateFormat = "EEEE, d MMMM"
        return f
    }()

    /// «четвер, 19 листопада»
    static func long(_ date: Date) -> String { long.string(from: date) }

    /// 1 відключення, 3 відключення, 5 відключень.
    static func outages(_ n: Int) -> String {
        let d = n % 10, h = n % 100
        return "\(n) \(d >= 1 && d <= 4 && !(11...14).contains(h) ? "відключення" : "відключень")"
    }

    static func total(_ outages: [Segment]) -> String {
        Fmt.duration(outages.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) })
    }
}

/// Що буде далі — для «героя», огляду й рядка меню.
struct NextInfo {
    let label: String
    let value: String
    let detail: String?
    let state: SlotState?
}

extension QueueStatus {
    var state: SlotState? { current?.state }

    /// «Світло є · до 19:30» — рядок під назвою місця.
    var shortLine: String? {
        guard current != nil else { return nil }
        return [title, untilText].compactMap { $0 }.joined(separator: " · ")
    }

    /// «45 хв» — скільки лишилось до зміни стану; nil, коли кінець невідомий.
    var remainingShort: String? {
        guard let cur = current, next != nil else { return nil }
        return Fmt.duration(cur.end.timeIntervalSince(now))
    }

    var nextInfo: NextInfo? {
        guard let cur = current else { return nil }
        if openEnded {
            return NextInfo(label: "Далі", value: todayNoOutages ? "Без відключень" : "Невідомо", detail: openEndNote, state: nil)
        }
        if cur.state == .off {
            if let n = next, n.state == .maybe {
                return NextInfo(label: "Увімкнуть", value: Fmt.range(n), detail: "півгодини на перемикання", state: .on)
            }
            return NextInfo(label: "Світло з", value: Kyiv.hmEnd(cur.end),
                            detail: "через \(Fmt.duration(cur.end.timeIntervalSince(now)))", state: .on)
        }
        if let o = upcomingOutage {
            return NextInfo(label: "Наступне відключення", value: Fmt.range(o),
                            detail: "\(Fmt.duration(o.end.timeIntervalSince(o.start))) · через \(Fmt.duration(o.start.timeIntervalSince(now)))",
                            state: .off)
        }
        return NextInfo(label: "Далі", value: "Без відключень",
                        detail: tomorrowSlots == nil ? "сьогодні більше немає" : "до кінця графіка", state: .on)
    }
}

extension Place {
    /// «Львівська область · черга 3.1»
    var locationLine: String { "\(region?.name ?? "Невідомий регіон") · черга \(queue)" }

    /// «за 15 хв до вимкнення · коли світло повернеться»
    var notificationSummary: String? {
        var parts: [String] = []
        if let w = warnBefore { parts.append("за \(w) хв до вимкнення") }
        if notifyOn { parts.append("коли світло повертається") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
