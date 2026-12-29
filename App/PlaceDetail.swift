import SwiftUI

// MARK: - Сторінка місця

struct PlaceDetail: View {
    @EnvironmentObject var model: AppModel
    let place: Place
    var onEdit: () -> Void

    var body: some View {
        let status = model.status(for: place)
        GeometryReader { geo in
            let width = max(320, min(geo.size.width, 1320) - 40)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PlaceHeader(place: place, status: status, onEdit: onEdit)
                    HeroCard(status: status, wide: width >= 640)

                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Графік")
                        DayCard(day: .today, status: status, width: width)
                        DayCard(day: .tomorrow, status: status, width: width)
                    }

                    lower(status, width: width)
                }
                .frame(width: width, alignment: .leading)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
        }
        .background(PaneBackground().ignoresSafeArea())
    }

    /// Віджети й сповіщення: поруч, коли широко; одне під одним — коли ні.
    @ViewBuilder private func lower(_ status: QueueStatus, width: CGFloat) -> some View {
        let side = width - WidgetGallery.bentoWidth - 24
        if side >= 300 {
            HStack(alignment: .top, spacing: 24) {
                section("Віджети", "справжній розмір") { WidgetGallery(status: status, width: WidgetGallery.bentoWidth) }
                    .frame(width: WidgetGallery.bentoWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: 24) {
                    section("Сповіщення", nil) { NotificationCard(place: place) }
                    section("Джерело", nil) { Card { SourceNote(status: status) } }
                }
            }
        } else {
            section("Сповіщення", nil) { NotificationCard(place: place) }
            section("Віджети", "справжній розмір") { WidgetGallery(status: status, width: width) }
            SourceNote(status: status)
        }
    }

    private func section<C: View>(_ title: String, _ detail: String?, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: title, detail: detail)
            content()
        }
    }
}

// MARK: - Шапка: назва, область, велика кнопка черги

struct PlaceHeader: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.widgetTheme) private var theme
    let place: Place
    let status: QueueStatus
    var onEdit: () -> Void
    @State private var pickingQueue = false

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            PlaceTile(symbol: place.symbol, state: status.state, size: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(place.name).font(.system(size: 28, weight: .bold)).lineLimit(1)
                Text(place.region?.name ?? "Невідомий регіон").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            Button { pickingQueue = true } label: {
                HStack(spacing: 8) {
                    Text("Черга").foregroundStyle(Color.secondary)
                    Text(place.queue).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(Brand.accent(theme))
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Brand.accent(theme).opacity(0.8))
                }
                .padding(.horizontal, 16)
            }
            .buttonStyle(ThemedPillButtonStyle())
            .help("Змінити чергу")
            .popover(isPresented: $pickingQueue, arrowEdge: .bottom) {
                QueuePopover(place: place) { pickingQueue = false }.environmentObject(model)
                    .tint(Brand.accent(theme))
                    .focusEffectDisabled()
            }
            Button { model.choosingTheme = true } label: {
                Image(systemName: "paintpalette.fill").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Brand.accent(theme))
                    .frame(width: 44)
            }
            .buttonStyle(ThemedPillButtonStyle())
            .help("Тема оформлення")
            .accessibilityLabel("Тема оформлення")
            Button(action: onEdit) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Brand.accent(theme))
                    .frame(width: 44)
            }
            .buttonStyle(ThemedPillButtonStyle())
            .help("Редагувати місце")
            .accessibilityLabel("Редагувати місце")
        }
    }
}

/// Кнопка-«пігулка» в кольорі теми: м'яка підкладка акценту, підсвітка при наведенні й натисканні.
struct ThemedPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ThemedPill(configuration: configuration)
    }

    private struct ThemedPill: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false
        @Environment(\.widgetTheme) private var theme
        var body: some View {
            let accent = Brand.accent(theme)
            configuration.label
                .frame(height: 40)
                .background(Capsule().fill(accent.opacity(configuration.isPressed ? 0.26 : hover ? 0.19 : 0.12)))
                .overlay(Capsule().strokeBorder(accent.opacity(hover ? 0.35 : 0.18)))
                .contentShape(Capsule())
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.12), value: hover)
        }
    }
}

struct QueuePopover: View {
    @EnvironmentObject var model: AppModel
    let place: Place
    var done: () -> Void

    var body: some View {
        let queues = model.queues(for: place.regionId)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Черга").font(.headline)
                Text(place.region?.name ?? "").font(.caption).foregroundStyle(.secondary)
            }
            QueueGrid(queues: queues, selection: Binding(get: { place.queue }, set: { q in
                var p = place
                p.queue = q
                model.save(p)
                done()
            }))
            Footnote("Номер черги є в рахунку за електроенергію або на сайті вашого обленерго.")
        }
        .padding(16)
        .frame(width: queues.count > 12 ? 420 : 380)
    }
}

// MARK: - «Герой»: стан зараз

struct HeroCard: View {
    let status: QueueStatus
    var wide = true
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                StateBadge(state: status.state, size: 58)
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title)
                        .font(theme.titleFont(wide ? 36 : 30))
                        .foregroundStyle(theme.colorTitle ? theme.text(status.state, dark: true) : Color.white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(subtitle)
                        .font(.ui(15, .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(status.current == nil ? 3 : 1)
                }
                Spacer(minLength: 12)
                if let r = status.remainingShort {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("лишилось").font(.ui(12, .medium)).foregroundStyle(.white.opacity(0.6))
                        Text(r).font(theme.titleFont(wide ? 36 : 28, .semibold).monospacedDigit()).foregroundStyle(.white)
                            .lineLimit(1).fixedSize()
                            .contentTransition(.numericText())
                    }
                }
            }
            if status.current != nil {
                HeroProgress(status: status)
                HeroStats(status: status, wide: wide)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroBackground(state: status.state))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.10)))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .environment(\.colorScheme, .dark)
    }

    private var subtitle: String {
        if status.current == nil {
            if let m = status.message { return m }
            if let n = status.todayNote, !n.isEmpty { return n }
            return "Обленерго ще не опублікувало графік"
        }
        if status.openEnded { return "до кінця доби · \(status.openEndNote)" }
        return status.untilText ?? ""
    }
}

struct HeroProgress: View {
    let status: QueueStatus
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        if let cur = status.current, let p = status.currentProgress {
            let color = theme.fill(cur.state, dark: true)
            VStack(spacing: 6) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.22))
                            .mask(LinearGradient(stops: [.init(color: .black, location: status.openEnded ? 0.55 : 1),
                                                         .init(color: .black.opacity(status.openEnded ? 0.15 : 1), location: 1)],
                                                 startPoint: .leading, endPoint: .trailing))
                        Capsule().fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(10, geo.size.width * p))
                            .shadow(color: color.opacity(0.5), radius: 6)
                    }
                }
                .frame(height: 10)
                .accessibilityElement()
                .accessibilityLabel("Минуло \(Int((p * 100).rounded())) % періоду")
                HStack {
                    Text("з \(status.periodStartText ?? "")")
                    Spacer()
                    Text(status.openEnded ? "до кінця доби" : "до \(status.periodEndText ?? "")").foregroundStyle(.white)
                }
                .font(.ui(12, .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

/// Три-чотири факти під прогресом: що далі, скільки без світла сьогодні й завтра, коли перевіряли.
struct HeroStats: View {
    let status: QueueStatus
    var wide = true
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        let items = stats
        Group {
            if wide {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, s in
                        if i > 0 { Rectangle().fill(.white.opacity(0.12)).frame(width: 1).padding(.horizontal, 14) }
                        s.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                          alignment: .leading, spacing: 12) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, s in s }
                }
            }
        }
        .padding(.top, 14)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }
    }

    private var stats: [HeroStat] {
        var out: [HeroStat] = []
        if let n = status.nextInfo {
            out.append(HeroStat(symbol: n.state == .off ? "bolt.slash.fill" : n.state == .on ? "bolt.fill" : "questionmark",
                                tint: n.state.map { theme.text($0, dark: true) } ?? .white.opacity(0.6), label: n.label, value: n.value, detail: n.detail))
        }
        if status.todaySlots != nil {
            let o = status.todayOutages
            out.append(HeroStat(symbol: "sun.max.fill", tint: Palette.amber, label: "Сьогодні без світла",
                                value: o.isEmpty ? "0 год" : Fmt.total(o), detail: o.isEmpty ? "відключень немає" : Fmt.outages(o.count)))
        }
        if status.tomorrowSlots != nil {
            let o = status.tomorrowOutages
            out.append(HeroStat(symbol: "sunrise.fill", tint: Palette.amber, label: "Завтра без світла",
                                value: o.isEmpty ? "0 год" : Fmt.total(o), detail: o.isEmpty ? "відключень немає" : Fmt.outages(o.count)))
        } else {
            out.append(HeroStat(symbol: "sunrise.fill", tint: .white.opacity(0.5), label: "Завтра", value: "Ще немає", detail: "графік не опубліковано"))
        }
        out.append(HeroStat(symbol: status.lastAttemptFailed ? "wifi.exclamationmark" : "checkmark.circle.fill",
                            tint: status.lastAttemptFailed ? Palette.maybe : .white.opacity(0.5),
                            label: "Перевірено", value: status.updatedStamp ?? "—",
                            detail: status.lastAttemptFailed ? "останнє оновлення не вдалося" : status.sourceName))
        return out
    }
}

struct HeroStat: View {
    let symbol: String
    let tint: Color
    let label: String
    let value: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(tint)
                Text(label).font(.ui(11.5, .medium)).foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            Text(value).font(.rounded(17, .semibold).monospacedDigit()).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.75)
            if let detail {
                Text(detail).font(.ui(11.5).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - День: стрічка на всю ширину й список відключень

struct DayCard: View {
    enum Day { case today, tomorrow }
    let day: Day
    let status: QueueStatus
    /// Ширина картки: від неї залежить, у скільки колонок лягає список відключень.
    var width: CGFloat = 700

    /// Стільки колонок, скільки влазить (не вужчих за 255 pt) і не більше, ніж відключень, — щоб рядок займав усю ширину.
    private var columns: [GridItem] {
        let fit = Int((width - 32 + 10) / 265)
        return Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .leading), count: max(1, min(outages.count, fit)))
    }

    private var isToday: Bool { day == .today }
    private var slots: [SlotState]? { isToday ? status.todaySlots : status.tomorrowSlots }
    private var outages: [Segment] { isToday ? status.todayOutages : status.tomorrowOutages }
    private var date: Date {
        let start = Kyiv.startOfDay(status.now)
        return isToday ? start : Kyiv.calendar.date(byAdding: .day, value: 1, to: start)!
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(isToday ? "Сьогодні" : "Завтра").font(.headline)
                    Text(DayText.long(date)).font(.callout).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if slots != nil { summary }
                }
                .lineLimit(1)
                if let slots {
                    WideTimeline(slots: slots, now: isToday ? status.now : nil, height: isToday ? 34 : 26)
                    if !outages.isEmpty {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                            ForEach(Array(outages.enumerated()), id: \.offset) { _, o in
                                OutageCell(outage: o, now: status.now, relative: isToday,
                                           endUnknown: status.openEnded && o.end == status.current?.end)
                            }
                        }
                    }
                } else {
                    empty
                }
            }
        }
    }

    @ViewBuilder private var summary: some View {
        if outages.isEmpty {
            Label(isToday && status.todayNoOutages ? "відключень не прогнозується" : "відключень за графіком немає", systemImage: "bolt.fill")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            HStack(spacing: 5) {
                Image(systemName: "bolt.slash.fill").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Text("без світла").foregroundStyle(.secondary)
                Text(Fmt.total(outages)).fontWeight(.semibold).monospacedDigit()
            }
            .font(.callout)
        }
    }

    @ViewBuilder private var empty: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isToday ? "questionmark.circle" : "calendar.badge.clock")
                .font(.title3).foregroundStyle(.secondary)
            if isToday {
                Text(status.todayNote.flatMap { $0.isEmpty ? nil : $0 } ?? "Обленерго ще не опублікувало графік")
                    .foregroundStyle(.secondary).textSelection(.enabled)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Графік на завтра ще не опубліковано")
                    Text("Зазвичай він зʼявляється ввечері. Застосунок перевіряє джерело щохвилини.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Добова стрічка на всю ширину: тонка рейка «світло є», високі блоки відключень із часом усередині,
/// минуле приглушене, позначка «зараз» із підписом.
struct WideTimeline: View {
    let slots: [SlotState]
    var now: Date? = nil
    var height: CGFloat = 34
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetTheme) private var theme

    private struct Run: Identifiable {
        let id: Int
        let start: Int
        let end: Int
        let state: SlotState
    }

    private var runs: [Run] {
        guard slots.count == 48 else { return [] }
        var out: [Run] = []
        var from = 0
        for i in 1...48 where i == 48 || slots[i] != slots[from] {
            out.append(Run(id: from, start: from, end: i, state: slots[from]))
            from = i
        }
        return out
    }

    private static func hm(_ slot: Int) -> String { String(format: "%02d:%02d", slot / 2, (slot % 2) * 30) }

    var body: some View {
        let fraction = now.map(nowFraction)
        VStack(spacing: 5) {
            GeometryReader { geo in
                let w = geo.size.width
                let unit = w / 48
                ZStack(alignment: .leading) {
                    ForEach(runs) { r in
                        block(r, unit: unit, past: fraction.map { Double(r.end) / 48 <= $0 } ?? false, nowX: fraction.map { w * $0 })
                    }
                    if let f = fraction, let now {
                        nowMarker(now).offset(x: min(w - 1, max(1, w * f)))
                    }
                }
                .frame(width: w, height: height, alignment: .leading)
            }
            .frame(height: height)
            .padding(.top, now == nil ? 0 : 16)
            hours
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func block(_ r: Run, unit: CGFloat, past: Bool, nowX: CGFloat?) -> some View {
        let gap: CGFloat = 3
        let x = CGFloat(r.start) * unit + gap / 2
        let rw = max(2, CGFloat(r.end - r.start) * unit - gap)
        let tall = r.state != .on
        let rh = tall ? height : max(6, height * 0.24)
        let dark = scheme == .dark
        let color: Color = r.state == .on ? theme.fill(.on, dark: dark).opacity(dark ? 0.7 : 0.8) : theme.fill(r.state, dark: dark)
        // Підпис не має ховатися під позначкою «зараз»: беремо ширшу частину блока обабіч неї.
        let label = Self.labelSpan(x: x, width: rw, nowX: nowX)
        RoundedRectangle(cornerRadius: min(7, rw / 2, rh / 2), style: .continuous)
            .fill(color)
            .frame(width: rw, height: rh)
            .opacity(past ? 0.38 : 1)
            .overlay(alignment: .leading) {
                if r.state == .off, label.width >= 78 {
                    Text("\(Self.hm(r.start))–\(r.end == 48 ? "24:00" : Self.hm(r.end))")
                        .font(.ui(11.5, .semibold).monospacedDigit())
                        .foregroundStyle(past ? Color.primary.opacity(0.55) : theme.onFill(.off, dark: dark))
                        .lineLimit(1)
                        .frame(width: label.width)
                        .offset(x: label.offset)
                }
            }
            .offset(x: x)
    }

    /// Де в блоці є місце для підпису: (зсув від лівого краю блока, ширина).
    private static func labelSpan(x: CGFloat, width: CGFloat, nowX: CGFloat?) -> (offset: CGFloat, width: CGFloat) {
        guard let nowX, nowX > x, nowX < x + width else { return (0, width) }
        let left = nowX - x - 4, right = x + width - nowX - 4
        return left >= right ? (0, left) : (width - right, right)
    }

    private func nowMarker(_ now: Date) -> some View {
        Capsule().fill(Color.primary)
            .frame(width: 2.5, height: height + 10)
            .overlay(alignment: .top) {
                Text(Kyiv.hm(now))
                    .font(.ui(10.5, .bold).monospacedDigit())
                    .foregroundStyle(scheme == .dark ? Palette.graphite : Color.white)
                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.primary))
                    .fixedSize()
                    .offset(y: -15)
            }
            .frame(width: 0)
    }

    private var hours: some View {
        HStack(spacing: 0) {
            ForEach(Array(stride(from: 0, through: 24, by: 3)), id: \.self) { h in
                Text(String(format: "%02d", h)).fixedSize()
                    .frame(width: 0, alignment: h == 0 ? .leading : h == 24 ? .trailing : .center)
                if h != 24 { Spacer(minLength: 0) }
            }
        }
        .font(.ui(10.5, .medium).monospacedDigit())
        .foregroundStyle(.tertiary)
        .frame(height: 12)
    }
}

struct OutageCell: View {
    let outage: Segment
    let now: Date
    /// Для сьогоднішнього дня праворуч пишемо «минуло» / «зараз» / «через …».
    var relative = true
    var endUnknown = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetTheme) private var theme

    private var past: Bool { relative && outage.end <= now }
    private var active: Bool { relative && outage.start <= now && now < outage.end }
    private var offFill: Color { theme.fill(.off, dark: scheme == .dark) }

    var body: some View {
        let stateText = theme.text(.off, dark: scheme == .dark)
        // Найповніший варіант, який влазить: з тривалістю й відліком, без тривалості, лише час.
        ViewThatFits(in: .horizontal) {
            row(stateText, duration: true, long: true)
            row(stateText, duration: false, long: true)
            row(stateText, duration: false, long: false)
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(active ? offFill.opacity(scheme == .dark ? 0.16 : 0.10) : Color.primary.opacity(0.045)))
        .opacity(past ? 0.5 : 1)
    }

    private func row(_ stateText: Color, duration: Bool, long: Bool) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(offFill).frame(width: 4, height: 18)
            Text(Fmt.range(outage)).font(.ui(14, active ? .bold : .semibold).monospacedDigit()).fixedSize()
            if duration {
                Text(Fmt.duration(outage.end.timeIntervalSince(outage.start))).font(.ui(12.5).monospacedDigit())
                    .foregroundStyle(.secondary).fixedSize()
            }
            Spacer(minLength: 6)
            if active {
                Text(endUnknown || !long ? "зараз" : "зараз · ще \(Fmt.duration(outage.end.timeIntervalSince(now)))")
                    .font(.ui(12, .semibold).monospacedDigit()).foregroundStyle(stateText).fixedSize()
            } else if relative {
                Text(past ? "минуло" : "через \(Fmt.duration(outage.start.timeIntervalSince(now)))")
                    .font(.ui(12).monospacedDigit()).foregroundStyle(.secondary).fixedSize()
            }
        }
    }
}

// MARK: - Віджети

/// Картка в справжньому розмірі віджета macOS; 16 pt — системні поля вмісту.
struct WidgetCard: View {
    let status: QueueStatus
    let size: LayoutSize
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ScheduleView(status: status, size: size)
            .padding(16)
            .frame(width: size.points.width, height: size.points.height)
            .background(WidgetBackground(state: status.current?.state))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.10)))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            // Як у віджеті між записами таймлайна: цифри відліку й смуга змінюються плавно.
            .animation(.smooth(duration: 0.6), value: status.now)
    }
}

/// Три розміри віджета одним блоком без порожніх кутів: великий, поруч середній, під ним малий і підказка.
struct WidgetGallery: View {
    let status: QueueStatus
    let width: CGFloat

    static let gap: CGFloat = 16
    static let bentoWidth: CGFloat = LayoutSize.large.points.width + gap + LayoutSize.medium.points.width

    var body: some View {
        let gap = Self.gap
        let small = LayoutSize.small.points, medium = LayoutSize.medium.points, large = LayoutSize.large.points
        if width >= Self.bentoWidth {
            // Лишок праворуч займає покрокова підказка; тоді в клітинці біля малого — про вибір місця.
            let guide = width - Self.bentoWidth - gap >= 180
            HStack(alignment: .top, spacing: gap) {
                WidgetCard(status: status, size: .large)
                VStack(alignment: .leading, spacing: gap) {
                    WidgetCard(status: status, size: .medium)
                    HStack(alignment: .top, spacing: gap) {
                        WidgetCard(status: status, size: .small)
                        WidgetTip(kind: guide ? .place : .add).frame(height: small.height)
                    }
                }
                .frame(width: medium.width)
                if guide { WidgetTip(kind: .steps).frame(height: large.height) }
            }
        } else if width >= small.width + gap + medium.width {
            VStack(alignment: .leading, spacing: gap) {
                HStack(alignment: .top, spacing: gap) {
                    WidgetCard(status: status, size: .small)
                    WidgetCard(status: status, size: .medium)
                }
                HStack(alignment: .top, spacing: gap) {
                    WidgetCard(status: status, size: .large)
                    WidgetTip(kind: .steps).frame(height: large.height)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: gap) {
                WidgetCard(status: status, size: .medium)
                HStack(alignment: .top, spacing: gap) {
                    WidgetCard(status: status, size: .small)
                    WidgetTip(kind: .add).frame(height: small.height)
                }
                WidgetCard(status: status, size: .large)
            }
        }
    }
}

/// Підказка поруч із віджетами: коротка (у клітинці) або покрокова (у високій колонці).
struct WidgetTip: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    enum Kind { case add, place, steps }
    let kind: Kind

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            switch kind {
            case .add:
                short("plus.rectangle.on.rectangle", "На робочий стіл",
                      "Клік правою по столу → «Редагувати віджети…» → «Світло». Місце обирається в налаштуваннях віджета.")
            case .place:
                short("mappin.and.ellipse", "Інше місце",
                      "Клік правою по віджету → «Редагувати “Світло”» → оберіть місце. Кожен віджет може показувати своє.")
            case .steps:
                Image(systemName: "plus.rectangle.on.rectangle").font(.title2.weight(.medium)).foregroundStyle(Brand.accent(brandTheme))
                Text("Як додати на робочий стіл").font(.headline).padding(.bottom, 4)
                    .fixedSize(horizontal: false, vertical: true)
                step(1, "Клацніть правою кнопкою по робочому столу й оберіть «Редагувати віджети…».")
                step(2, "Знайдіть «Світло» та перетягніть потрібний розмір.")
                step(3, "Клік правою по віджету → «Редагувати “Світло”», щоб обрати місце.")
            }
            Spacer(minLength: 0)
        }
        .padding(kind == .steps ? 18 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(shape.fill(Color.primary.opacity(0.04)))
        .overlay(shape.strokeBorder(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    @ViewBuilder private func short(_ symbol: String, _ title: String, _ text: String) -> some View {
        Image(systemName: symbol).font(.title3.weight(.medium)).foregroundStyle(Brand.accent(brandTheme))
        Text(title).font(.callout.weight(.semibold))
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)").font(.system(.caption, design: .rounded).weight(.bold)).foregroundStyle(Brand.onGlow(brandTheme))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Brand.glow(brandTheme)))
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Сповіщення

/// Ті самі перемикачі, що в редакторі місця: зміни зберігаються одразу.
struct NotificationCard: View {
    @EnvironmentObject var model: AppModel
    let place: Place

    var body: some View {
        Card {
            NotificationControls(place: Binding(get: { place }, set: { model.save($0) }), permission: model.notificationsAllowed,
                                 onAllow: { Task { await model.requestNotificationPermission() } })
        }
    }
}

struct NotificationControls: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    @Binding var place: Place
    /// Дозвіл на сповіщення в системі: true — є, false — заборонено, nil — ще не відповіли.
    var permission: Bool? = true
    var onAllow: () -> Void = {}

    private var warnOn: Binding<Bool> {
        Binding(get: { place.warnBefore != nil }, set: { place.warnBefore = $0 ? 15 : nil })
    }

    private var returnSubtitle: String {
        let lead = place.returnLead ?? 0
        return lead == 0 ? "За графіком, у момент увімкнення" : "За \(lead) хв до увімкнення за графіком"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingRow(symbol: "calendar.badge.exclamationmark", color: Palette.amber, title: "Повідомляти, коли змінять графік",
                       subtitle: "Щойно відключення перенесуть, додадуть чи скасують") {
                Toggle("", isOn: Binding(get: { place.tellsChanges }, set: { place.notifyChanges = $0 })).labelsHidden().toggleStyle(.switch).tint(Brand.toggle(brandTheme))
            }
            Divider().padding(.leading, 38)
            SettingRow(symbol: "bell.badge.fill", color: Palette.off, title: "Попереджати про вимкнення",
                       subtitle: "Нагадування перед початком відключення") {
                Toggle("", isOn: warnOn).labelsHidden().toggleStyle(.switch).tint(Brand.toggle(brandTheme))
            }
            if place.warnBefore != nil {
                Picker("За скільки попереджати", selection: Binding(get: { place.warnBefore ?? 15 }, set: { place.warnBefore = $0 })) {
                    ForEach([5, 15, 30, 60], id: \.self) { Text("\($0) хв").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .padding(.leading, 38)
            }
            Divider().padding(.leading, 38)
            SettingRow(symbol: "bolt.fill", color: Palette.on, title: "Повідомляти, коли світло має повернутися",
                       subtitle: returnSubtitle) {
                Toggle("", isOn: $place.notifyOn).labelsHidden().toggleStyle(.switch).tint(Brand.toggle(brandTheme))
            }
            if place.notifyOn {
                Picker("Коли повідомляти про повернення", selection: Binding(get: { place.returnLead ?? 0 }, set: { place.returnLead = $0 })) {
                    Text("У момент").tag(0)
                    ForEach([5, 15, 30], id: \.self) { Text("за \($0) хв").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .padding(.leading, 38)
            }
            Footnote("Графік перевіряється щохвилини. Нагадування ставляться наперед, тож спрацюють і без інтернету, а якщо графік змінять, застосунок їх переставить.")
            if place.notificationsOn && permission != true {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.maybe)
                    Text(permission == nil
                         ? "Сповіщення ще не дозволені — без дозволу нагадування не прийдуть."
                         : "Сповіщення вимкнені в Системних параметрах → Сповіщення → Світло.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if permission == nil {
                        Button("Дозволити", action: onAllow).controlSize(.small)
                    } else {
                        Button("Відкрити") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                }
                .font(.caption)
            }
        }
    }
}

// MARK: - Джерело

struct SourceNote: View {
    let status: QueueStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let note = status.todayNote, !note.isEmpty, status.todaySlots != nil {
                DisclosureGroup("Повідомлення джерела") {
                    Text(note).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
                .font(.callout)
            }
            Footnote("Джерело: \(status.sourceName ?? "—")\(status.sourceUpdated.map { ", оновлено \($0)" } ?? ""). Незалежний застосунок; графік може змінюватися і не підтверджує, чи світло є насправді — звіряйтеся з оператором.")
            if status.sourceName?.contains("OE_OUTAGE_DATA") == true {
                Link("Помилка в графіку? Повідомте в Telegram", destination: AppLinks.outageChat).font(.caption)
            }
        }
    }
}
