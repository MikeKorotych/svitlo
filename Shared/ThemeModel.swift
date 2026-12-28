import Foundation

// MARK: - Тема оформлення: те, що зберігається в settings.json
//
// Тут лише Foundation: файл входить і в перевірку парсера, де SwiftUI не потрібен.
// Кольори, тло й значки з цих даних збирає `WidgetTheme` (Shared/WidgetTheme.swift).

/// Готові теми плюс «Власна».
enum ThemeID: String, Codable, CaseIterable, Identifiable, Sendable {
    case lamp, graphite, classic, neon, dawn, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lamp: return "Лампа"
        case .graphite: return "Графіт"
        case .classic: return "Класика"
        case .neon: return "Неон"
        case .dawn: return "Світанок"
        case .custom: return "Власна"
        }
    }

    /// Один рядок під назвою в налаштуваннях.
    var blurb: String {
        switch self {
        case .lamp: return "Тепла лампа вдень, ніч без світла."
        case .graphite: return "Чорно-біла, з червоним акцентом."
        case .classic: return "Зелений і червоний, рівне тло."
        case .neon: return "Чорне тло й неонові трубки."
        case .dawn: return "Небо: світанок, ніч і сутінки."
        case .custom: return "Ваші кольори й тло."
        }
    }
}

/// Тло для «Власної» теми.
enum ThemeBackdrop: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Темна картка зі світінням кольору стану; без світла — ніч.
    case glow
    /// Рівне системне тло: чорне в темній темі, біле у світлій.
    case flat
    /// Градієнт кольору стану на всю картку, білий текст.
    case gradient

    var id: String { rawValue }

    var title: String {
        switch self {
        case .glow: return "Світіння"
        case .flat: return "Рівне"
        case .gradient: return "Градієнт"
        }
    }
}

/// Колір sRGB, у JSON — рядок «#RRGGBB».
struct RGB: Equatable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = min(1, max(0, r)); self.g = min(1, max(0, g)); self.b = min(1, max(0, b))
    }

    init(_ hex: UInt32) {
        self.init(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(v)
    }

    var hex: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    static let white = RGB(1, 1, 1)
    static let black = RGB(0, 0, 0)

    /// Відносна яскравість за WCAG.
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    func mix(_ other: RGB, _ t: Double) -> RGB {
        RGB(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t)
    }

    /// Відтінок, насиченість, яскравість (0…1).
    var hsb: (h: Double, s: Double, b: Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }

    init(h: Double, s: Double, b: Double) {
        let hh = (h - floor(h)) * 6, i = Int(hh), f = hh - Double(i)
        let p = b * (1 - s), q = b * (1 - s * f), t = b * (1 - s * (1 - f))
        switch i % 6 {
        case 0: self.init(b, t, p)
        case 1: self.init(q, b, p)
        case 2: self.init(p, b, t)
        case 3: self.init(p, q, b)
        case 4: self.init(t, p, b)
        default: self.init(b, p, q)
        }
    }

    /// Той самий відтінок, але достатньо темний (на світлому тлі) чи світлий (на темному), щоб мати потрібний контраст.
    /// На світлому тлі колір темнішає без втрати насиченості: бурштин стає паленим, а не сіро-коричневим.
    func readable(on surface: RGB, contrast target: Double = 4.2) -> RGB {
        if contrast(with: surface) >= target { return self }
        let c = hsb
        if surface.luminance > 0.4 {
            var v = c.b
            while v > 0.08 {
                v -= 0.03
                let out = RGB(h: c.h, s: c.s < 0.08 ? c.s : max(c.s, 0.82), b: v)
                if out.contrast(with: surface) >= target { return out }
            }
            return .black
        }
        var t = 0.0
        while t < 1 {
            t += 0.05
            let out = mix(.white, t)
            if out.contrast(with: surface) >= target { return out }
        }
        return .white
    }

    /// Для тексту й значків поверх заливки цим кольором.
    var prefersDarkInk: Bool { luminance > 0.45 }
}

extension RGB: Codable {
    init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let c = RGB(hex: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "очікувався колір #RRGGBB"))
        }
        self = c
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hex)
    }
}

/// «Власна» тема: три кольори станів і тип тла.
struct CustomTheme: Equatable, Sendable {
    // Типові значення навмисно не схожі на жодну готову тему: плитка «Власна» в налаштуваннях має виглядати інакше.
    /// Світло є.
    var on = RGB(0x1FB6A6)
    /// Світла немає.
    var off = RGB(0x7A5AF8)
    /// Перемикання.
    var maybe = RGB(0xF2589B)
    var backdrop = ThemeBackdrop.gradient
    /// Заголовок («Світло є») кольором стану, а не білим / чорним.
    var colorTitle = false
}

extension CustomTheme: Codable {
    private enum Keys: String, CodingKey { case on, off, maybe, backdrop, colorTitle }

    /// Терпимо до відсутніх і зіпсованих полів: кожне падає на типове значення окремо.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let d = CustomTheme()
        on = (try? c.decodeIfPresent(RGB.self, forKey: .on)) ?? d.on
        off = (try? c.decodeIfPresent(RGB.self, forKey: .off)) ?? d.off
        maybe = (try? c.decodeIfPresent(RGB.self, forKey: .maybe)) ?? d.maybe
        backdrop = (try? c.decodeIfPresent(String.self, forKey: .backdrop)).flatMap(ThemeBackdrop.init(rawValue:)) ?? d.backdrop
        colorTitle = (try? c.decodeIfPresent(Bool.self, forKey: .colorTitle)) ?? d.colorTitle
    }
}
