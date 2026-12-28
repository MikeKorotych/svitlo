import AppKit
import SwiftUI

// MARK: - Налаштування: тема оформлення

/// Який стан показувати на прев’ю тем.
enum ThemePreviewState: String, CaseIterable, Identifiable {
    case now, on, off, maybe

    var id: String { rawValue }

    var title: String {
        switch self {
        case .now: return "Як зараз"
        case .on: return "Світло є"
        case .off: return "Немає"
        case .maybe: return "Перемикання"
        }
    }

    var slot: SlotState? {
        switch self {
        case .now: return nil
        case .on: return .on
        case .off: return .off
        case .maybe: return .maybe
        }
    }
}

/// Малий віджет у зменшеному масштабі: той самий `ScheduleView`, що й на робочому столі.
struct ThemePreviewTile: View {
    let theme: WidgetTheme
    let status: QueueStatus
    var side: CGFloat = 136

    var body: some View {
        let full = LayoutSize.small.points
        ScheduleView(status: status, size: .small)
            .padding(16)
            .frame(width: full.width, height: full.height)
            .background(WidgetBackground(state: status.current?.state))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .environment(\.widgetTheme, theme)
            .scaleEffect(side / full.width)
            .frame(width: side, height: side)
            // Перемикання стану над сіткою програє той самий перехід, що й віджет між записами таймлайна.
            .animation(.smooth(duration: 0.6), value: status.current?.state)
            .accessibilityHidden(true)
    }
}

/// Плитка вибору теми: прев’ю, назва, позначка вибраної.
struct ThemeChoice: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    let id: ThemeID
    let theme: WidgetTheme
    let status: QueueStatus
    let selected: Bool
    var side: CGFloat = 136
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ThemePreviewTile(theme: theme, status: status, side: side)
                    .overlay(RoundedRectangle(cornerRadius: 22 * side / 170, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10)))
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 22 * side / 170 + 4, style: .continuous)
                        .strokeBorder(selected ? Brand.accent(brandTheme) : Color.primary.opacity(hover ? 0.18 : 0), lineWidth: selected ? 2.5 : 1.5))
                HStack(spacing: 4) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Brand.accent(brandTheme))
                    }
                    Text(id.title).font(.callout.weight(selected ? .semibold : .regular))
                }
                .frame(height: 16)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel("Тема «\(id.title)»")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Секція «Оформлення»: готові теми з живими прев’ю й кольори «Власної».
struct ThemeSection: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var previewState = ThemePreviewState.now
    /// Кольори, які саме зараз тягнуть у палітрі: прев’ю бере їх одразу, а у файл і віджети вони йдуть із паузою.
    @State private var draft: CustomTheme?

    private var custom: CustomTheme { draft ?? model.settings.custom }
    private var selectedID: ThemeID { model.settings.theme }

    private var status: QueueStatus {
        let place = model.selectedPlace
        if previewState == .now, let place { return model.status(for: place) }
        var st = SampleSchedule.status(previewState == .now ? .on : previewState.slot, label: place?.name)
        if let place { st.queue = place.queue }
        return st
    }

    private let columns = Array(repeating: GridItem(.fixed(144), spacing: 6), count: 3)

    var body: some View {
        Section {
            VStack(spacing: 14) {
                Picker("Стан на прев’ю", selection: $previewState) {
                    ForEach(ThemePreviewState.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                let status = status
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(ThemeID.allCases) { id in
                        ThemeChoice(id: id, theme: .preset(id, custom: custom), status: status, selected: selectedID == id) {
                            model.settings.theme = id
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            // Палітра шле десятки змін на секунду: записуємо й перезавантажуємо віджети, коли колір перестали тягнути.
            .task(id: draft) {
                guard let d = draft else { return }
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { commit(d) }
            }
            // Вікно закрили раніше, ніж минула пауза: останній колір не має загубитися.
            .onDisappear { if let d = draft { commit(d) } }

            if selectedID == .custom { customControls }

            HStack {
                Text("Той самий вибір, що під час першого запуску: прев’ю самі перемикаються між «світло є» і «світла немає».")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Button("Показати вибір теми ще раз…") {
                    model.choosingTheme = true
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .fixedSize()
            }
        } header: {
            Text("Оформлення")
        } footer: {
            Text("\(selectedID.blurb) Тема діє на вікно, панель і всі віджети.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func commit(_ custom: CustomTheme) {
        if model.settings.custom != custom { model.settings.custom = custom }
    }

    @ViewBuilder private var customControls: some View {
        colorRow("Світло є", symbol: "bolt.fill", \.on)
        colorRow("Світла немає", symbol: "bolt.slash.fill", \.off)
        colorRow("Перемикання", symbol: "arrow.triangle.2.circlepath", \.maybe)
        SettingRow(symbol: "square.stack.3d.down.forward.fill", color: Color(red: 0.36, green: 0.42, blue: 0.55), title: "Тло",
                   subtitle: backdropNote) {
            Picker("Тло", selection: binding(\.backdrop)) {
                ForEach(ThemeBackdrop.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        SettingRow(symbol: "textformat", color: Color(red: 0.36, green: 0.42, blue: 0.55), title: "Заголовок кольором стану") {
            Toggle("", isOn: binding(\.colorTitle)).labelsHidden().toggleStyle(.switch).tint(Brand.toggle(brandTheme))
        }
        HStack {
            Menu("Взяти кольори з теми") {
                ForEach(ThemeID.allCases.filter { $0 != .custom }) { id in
                    Button(id.title) { draft = WidgetTheme.preset(id).asCustom }
                }
            }
            .fixedSize()
            Spacer()
            Button("Скинути") { draft = CustomTheme() }
                .disabled(custom == CustomTheme())
        }
    }

    private var backdropNote: String {
        switch custom.backdrop {
        case .glow: return "Темна картка, світло від значка; без світла — ніч."
        case .flat: return "Чорне в темній темі системи, біле у світлій."
        case .gradient: return "Колір стану на всю картку, білий текст."
        }
    }

    private func colorRow(_ title: String, symbol: String, _ path: WritableKeyPath<CustomTheme, RGB>) -> some View {
        SettingRow(symbol: symbol, color: Color(custom[keyPath: path]), title: title) {
            Text(custom[keyPath: path].hex).font(.caption.monospaced()).foregroundStyle(.secondary)
            ColorPicker(title, selection: Binding(
                get: { Color(custom[keyPath: path]) },
                set: { color in
                    guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
                    var next = custom
                    next[keyPath: path] = RGB(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
                    draft = next
                }), supportsOpacity: false)
                .labelsHidden()
        }
    }

    private func binding<T>(_ path: WritableKeyPath<CustomTheme, T>) -> Binding<T> {
        Binding(get: { custom[keyPath: path] }, set: { value in
            var next = custom
            next[keyPath: path] = value
            draft = next
        })
    }
}

// MARK: - Вибір теми під час першого запуску

/// Аркуш у головному вікні: усі теми з живими прев’ю малого віджета, які кожні дві секунди разом
/// перемикаються між «світло є» і «світла немає». Дані вигадані (`SampleSchedule`), тож працює до першого оновлення графіка.
struct ThemeChooser: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorScheme) private var scheme
    /// Перший запуск: без «Скасувати» — вибір теми треба пройти.
    let firstRun: Bool
    @State private var selection: ThemeID
    /// Для «Зменшення руху»: прев’ю не перемикаються самі, стан обирають вручну.
    @State private var manualOff = false
    @State private var started = Date()

    static let period: TimeInterval = 2
    private let side: CGFloat = 160
    private var columns: [GridItem] { Array(repeating: GridItem(.fixed(side + 8), spacing: 14), count: 3) }

    init(current: ThemeID, firstRun: Bool) {
        self.firstRun = firstRun
        _selection = State(initialValue: current)
    }

    private var reduceMotion: Bool { systemReduceMotion }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if reduceMotion {
                header(off: manualOff)
                grid(off: manualOff)
            } else {
                // Один годинник на всі плитки: вони перемикаються одночасно.
                TimelineView(.periodic(from: started, by: Self.period)) { context in
                    let off = Int(max(0, context.date.timeIntervalSince(started)) / Self.period) % 2 == 1
                    VStack(alignment: .leading, spacing: 20) {
                        header(off: off)
                        grid(off: off)
                    }
                }
            }
            footer
        }
        // Ширина стала: інакше аркуш смикався б, коли підпис стану міняє довжину.
        .frame(width: 3 * (side + 8) + 2 * 14)
        .padding(28)
        .fixedSize(horizontal: false, vertical: true)
        .background(PaneBackground())
    }

    private func header(off: Bool) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Оберіть тему").font(.system(size: 26, weight: .bold))
                Text("Так виглядатимуть віджети й вікно. Змінити можна будь-коли в Налаштуваннях.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if reduceMotion {
                Picker("Стан на прев’ю", selection: $manualOff) {
                    Text("Світло є").tag(false)
                    Text("Світла немає").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            } else {
                indicator(off: off)
            }
        }
    }

    /// Який стан зараз показують усі прев’ю: лише значок у сталому квадраті, без тексту —
    /// щоб нічого в шапці не міняло ширину. Світло є — яскрава блискавка зі світінням, немає — перекреслена й приглушена.
    private func indicator(off: Bool) -> some View {
        let amber = WidgetTheme.lamp.fill(.on, dark: scheme == .dark)
        return ZStack {
            Circle().fill(off ? Color.primary.opacity(0.07) : amber.opacity(0.18))
            Image(systemName: off ? "bolt.slash.fill" : "bolt.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(off ? Color.secondary.opacity(0.75) : amber)
                .shadow(color: off ? .clear : amber.opacity(0.9), radius: 7)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 40, height: 40)
        .animation(.smooth(duration: 0.4), value: off)
        .accessibilityElement()
        .accessibilityLabel("Прев’ю показують стан: \(off ? "світла немає" : "світло є")")
    }

    private func grid(off: Bool) -> some View {
        var status = SampleSchedule.status(off ? .off : .on, label: model.selectedPlace?.name)
        if let place = model.selectedPlace { status.queue = place.queue }
        return LazyVGrid(columns: columns, spacing: 16) {
            ForEach(ThemeID.allCases) { id in
                ThemeChoice(id: id, theme: .preset(id, custom: model.settings.custom), status: status, selected: selection == id, side: side) {
                    selection = id
                }
            }
        }
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("«\(selection.title)»").font(.callout.weight(.semibold))
                // Один рядок для будь-якої теми: висота вікна не стрибає при виборі.
                Text(selection == .custom ? "Свої кольори — налаштуєте далі." : selection.blurb)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: selection)
            }
            Spacer(minLength: 16)
            if !firstRun {
                Button("Скасувати") { dismiss() }.keyboardShortcut(.cancelAction).controlSize(.large)
            }
            Button("Продовжити", action: confirm)
                .buttonStyle(GlowButtonStyle())
                .keyboardShortcut(.defaultAction)
        }
    }

    private func confirm() {
        // Одна зміна налаштувань: один запис у файл і одне перезавантаження таймлайнів віджетів.
        var next = model.settings
        next.theme = selection
        next.themeChosen = true
        model.settings = next
        dismiss()
        if selection == .custom { openSettings() }
    }
}
