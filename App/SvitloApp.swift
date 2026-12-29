import SwiftUI
import WidgetKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Відкриває головне вікно. З’являється разом зі значком у рядку меню.
    var openMain: (() -> Void)? { didSet { openIfWanted() } }
    private var wantsMain = false

    /// Застосунок лишається в рядку меню, щоб оновлювати графік і ставити нагадування.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// macOS запустила програму сама, під час входу в систему: вистачить значка. Людина запустила: показуємо вікно.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isLogin = event?.eventID == kAEOpenApplication && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        let isShot = CommandLine.arguments.contains("--panel") || CommandLine.arguments.contains("--settings")
        wantsMain = !isLogin && !isShot && !Self.isQuietStart()
        openIfWanted()
        // До macOS 15 система відкриває перше вікно сама.
        if !wantsMain, #unavailable(macOS 15) {
            DispatchQueue.main.async { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.close() }
        }
    }

    private static let quietKey = "startsQuietly"

    /// Оновлення саме запускає програму знову. Якщо вікно було закрите, воно закритим і лишається.
    static func rememberWindow() {
        let isOpen = NSApp.windows.contains { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }
        UserDefaults.standard.set(!isOpen, forKey: quietKey)
    }

    private static func isQuietStart() -> Bool {
        defer { UserDefaults.standard.removeObject(forKey: quietKey) }
        return UserDefaults.standard.bool(forKey: quietKey)
    }

    /// Програму відкрили ще раз: із Finder, Spotlight чи Launchpad.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { openMain?() }
        return true
    }

    private func openIfWanted() {
        guard wantsMain, let openMain else { return }
        openMain()
    }
}

/// Поки відкрите справжнє вікно, програма є в Dock і в ⌘Tab. Без вікон лишається тільки значок у рядку меню.
private struct InTheDock: ViewModifier {
    func body(content: Content) -> some View {
        content.onAppear { Dock.enter() }.onDisappear { Dock.leave() }
    }
}

@MainActor
private enum Dock {
    private static var windows = 0

    static func enter() {
        windows += 1
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func leave() {
        windows = max(0, windows - 1)
        if windows == 0 { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Каже моделі, чи видно вікно, у якому стоїть. Про вікно, що відкривається, дізнаємося ще до першого кадру.
private struct TellsWhenSeen: NSViewRepresentable {
    let model: AppModel

    func makeNSView(context: Context) -> Watcher { Watcher(model) }
    func updateNSView(_ view: Watcher, context: Context) {}

    final class Watcher: NSView {
        private let model: AppModel
        private var opening: NSKeyValueObservation?

        init(_ model: AppModel) {
            self.model = model
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            NotificationCenter.default.removeObserver(self)
            opening = nil
            model.window(ObjectIdentifier(self), isSeen: false)
            guard let newWindow else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(look), name: NSWindow.didChangeOcclusionStateNotification, object: newWindow)
            opening = newWindow.observe(\.isVisible) { [weak self] window, _ in
                MainActor.assumeIsolated { self?.tell(window.isVisible) }
            }
        }

        @objc private func look() { tell(window?.occlusionState.contains(.visible) == true) }

        private func tell(_ isSeen: Bool) { model.window(ObjectIdentifier(self), isSeen: isSeen) }
    }
}

private extension Scene {
    /// Вікно відкриває `AppDelegate`, а не система.
    func closedAtLaunch() -> some Scene {
        if #available(macOS 15, *) { return defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled) } else { return self }
    }
}

@main
struct SvitloApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Світло", id: "main") {
            MainView()
                .environmentObject(model)
                .environment(\.widgetTheme, model.theme)
                .frame(minWidth: 860, minHeight: 620)
                .tint(Brand.accent)
                .focusEffectDisabled()
                .background(TellsWhenSeen(model: model))
                .modifier(InTheDock())
        }
        .defaultSize(width: 1040, height: 720)
        .closedAtLaunch()

        Settings {
            SettingsView().environmentObject(model).environment(\.widgetTheme, model.theme).tint(Brand.accent).focusEffectDisabled()
                .background(TellsWhenSeen(model: model))
                .modifier(InTheDock())
        }

        MenuBarExtra {
            panel
        } label: {
            MenuBarLabel(model: model, clock: model.menuBarClock, updater: model.updater, delegate: delegate)
        }
        .menuBarExtraStyle(.window)

        // SwiftUI не вміє розкрити панель рядка меню сам, тож для знімків та сама панель відкривається вікном: `--demo --panel`.
        Window("Світло", id: "panel") { panel.modifier(InTheDock()) }
            .windowResizability(.contentSize)
            .closedAtLaunch()
    }

    private var panel: some View {
        MenuBarContent(updater: model.updater).environmentObject(model).environment(\.widgetTheme, model.theme).tint(Brand.accent).focusEffectDisabled()
            .background(TellsWhenSeen(model: model))
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var clock: MenuBarClock
    @ObservedObject var updater: Updater
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack { menuLabel }
            .onAppear {
                delegate.openMain = {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                model.notifier.open = { subject in
                    switch subject {
                    case .release: openWindow(id: "panel")
                    case .place(let id):
                        model.selection = id
                        delegate.openMain?()
                    }
                }
                if CommandLine.arguments.contains("--panel") { openWindow(id: "panel") }
                if CommandLine.arguments.contains("--settings") { openSettings() }
            }
    }

    /// Кільце з часткою поточного періоду, що минула, і час до його кінця («1:16»).
    @ViewBuilder private var menuLabel: some View {
        if let p = model.places.first {
            let s = model.status(for: p, at: clock.now)
            Image(nsImage: MenuBarRing.image(state: s.current?.state, progress: s.currentProgress, theme: model.theme))
            // Крапка після часу: вийшла нова версія.
            if let r = s.menuBarRemaining { Text(updater.isOffered ? r + " •" : r) }
        } else {
            Image(systemName: "bolt")
        }
    }
}

/// Значок у рядку меню: блискавка в кільці, що заповнюється, поки минає поточний період.
@MainActor
enum MenuBarRing {
    private struct Look: Equatable {
        let state: SlotState?
        let progress: Double?
        let theme: WidgetTheme
    }

    private static var last: (look: Look, image: NSImage)?

    /// Кожна нова картинка в рядку меню коштує системі десятки мілісекунд, тож однакову віддаємо ту саму.
    static func image(state: SlotState?, progress: Double?, theme: WidgetTheme) -> NSImage {
        let look = Look(state: state, progress: progress, theme: theme)
        if let last, last.look == look { return last.image }
        let image = draw(state: state, progress: progress, theme: theme)
        last = (look, image)
        return image
    }

    private static func draw(state: SlotState?, progress: Double?, theme: WidgetTheme) -> NSImage {
        guard let state, let progress, let tone = theme.tone(state) else {
            let img = NSImage(systemSymbolName: "bolt", accessibilityDescription: "Світло") ?? NSImage()
            img.isTemplate = true
            return img
        }
        let side: CGFloat = 18
        // Порожнє поле праворуч: відступ між кільцем і часом, бо проміжок у MenuBarExtra не налаштовується.
        let gap: CGFloat = 3
        // Колір вибирається під час малювання: рядок меню буває світлим і темним незалежно від системної теми.
        let img = NSImage(size: NSSize(width: side + gap, height: side), flipped: false) { _ in
            let rect = NSRect(x: 0, y: 0, width: side, height: side)
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = dark ? tone.dark : tone.lightText
            let color = NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
            let line: CGFloat = 2
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius = (side - line) / 2 - 0.5

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = line
            (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.22).setStroke()
            track.stroke()

            if progress > 0 {
                // Від верхньої точки за годинниковою стрілкою.
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                              endAngle: 90 - 360 * CGFloat(min(1, progress)), clockwise: true)
                arc.lineWidth = line
                arc.lineCapStyle = .round
                color.setStroke()
                arc.stroke()
            }

            let symbol = state == .off ? "bolt.slash.fill" : "bolt.fill"
            let config = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .bold)
                .applying(.init(paletteColors: [color]))
            if let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                let g = glyph.size
                glyph.draw(in: NSRect(x: center.x - g.width / 2, y: center.y - g.height / 2, width: g.width, height: g.height))
            }
            return true
        }
        img.isTemplate = false
        img.accessibilityDescription = "\(state.title), минуло \(Int((progress * 100).rounded()))%"
        return img
    }
}

extension QueueStatus {
    /// Короткий залишок для рядка меню: «1:16», «0:45»; nil — кінець періоду невідомий.
    var menuBarRemaining: String? {
        guard let cur = current, next != nil else { return nil }
        let mins = max(0, Int((cur.end.timeIntervalSince(now) / 60).rounded(.up)))
        return String(format: "%d:%02d", mins / 60, mins % 60)
    }
}

// MARK: - Головне вікно

enum SidebarItem: Hashable {
    case overview
    case place(Place.ID)
}

struct MainView: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    @EnvironmentObject var model: AppModel
    @State private var editing: Place?
    @State private var showOverview = false

    /// «Усі місця» має сенс, коли місць більше одного.
    private var hasOverview: Bool { model.places.count > 1 }

    private var sidebarSelection: Binding<SidebarItem?> {
        Binding(get: {
            if showOverview && hasOverview { return .overview }
            return model.selectedPlace.map { .place($0.id) }
        }, set: { item in
            switch item {
            case .overview: showOverview = true
            case .place(let id):
                showOverview = false
                model.selection = id
            case nil: break
            }
        })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: sidebarSelection) {
                if hasOverview {
                    Label { Text("Усі місця") } icon: {
                        Image(systemName: "square.grid.2x2.fill").foregroundStyle(Brand.accent(brandTheme))
                    }
                    .padding(.vertical, 3)
                        .tag(SidebarItem.overview)
                }
                Section("Місця") {
                    ForEach(model.places) { p in
                        PlaceRow(place: p, status: model.status(for: p)).tag(SidebarItem.place(p.id))
                            .contextMenu {
                                Button("Редагувати…") { editing = p }
                                Button("Видалити", role: .destructive) { model.delete(p) }
                            }
                    }
                    .onMove(perform: model.move)
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 320)
            .scrollContentBackground(.hidden)
            .background(SidebarBackground().ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                Button(action: addPlace) {
                    Label("Додати місце", systemImage: "plus.circle.fill")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Brand.accent(brandTheme))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        } detail: {
            if showOverview && hasOverview {
                PlacesOverview(onOpen: { p in
                    showOverview = false
                    model.selection = p.id
                }, onAdd: addPlace)
            } else if let p = model.selectedPlace {
                PlaceDetail(place: p, onEdit: { editing = p })
            } else {
                EmptyPlaces(onAdd: addPlace)
            }
        }
        .navigationSubtitle(model.lastCheckedText ?? "")
        .toolbar {
            ToolbarItem {
                Button { Task { await model.refreshAll() } } label: {
                    if model.refreshing { ProgressView().controlSize(.small) } else { Label("Оновити", systemImage: "arrow.clockwise") }
                }
                .help("Оновити графіки всіх місць")
            }
        }
        .sheet(item: $editing) { p in
            PlaceEditor(place: p).environmentObject(model).environment(\.widgetTheme, model.theme).tint(Brand.accent(brandTheme)).focusEffectDisabled()
        }
        .sheet(isPresented: $model.choosingTheme) {
            ThemeChooser(current: model.settings.theme, firstRun: !model.settings.themeChosen)
                .environmentObject(model).tint(Brand.accent(brandTheme)).focusEffectDisabled()
                // Перший запуск: після теми одразу питаємо, де ви живете.
                .onDisappear { if model.places.isEmpty { addPlace() } }
        }
        .onChange(of: model.selection) { _, _ in showOverview = false }
        // Перший запуск (і перший запуск після оновлення): спершу тема.
        .onAppear { if !model.settings.themeChosen { model.choosingTheme = true } }
    }

    private func addPlace() {
        editing = Place(name: model.places.isEmpty ? "Дім" : "", symbol: "house.fill", regionId: model.selectedPlace?.regionId ?? "kyiv", queue: "1.1")
    }
}

/// Рядок бічної панелі: плитка кольору стану, назва, стан і скільки лишилось.
struct PlaceRow: View {
    let place: Place
    let status: QueueStatus

    var body: some View {
        HStack(spacing: 10) {
            PlaceTile(symbol: place.symbol, state: status.state, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(place.name).font(.body.weight(.medium)).lineLimit(1)
                    if place.notificationsOn {
                        Image(systemName: "bell.fill").font(.system(size: 8.5)).foregroundStyle(.tertiary)
                            .help("Сповіщення: \(place.notificationSummary ?? "")")
                    }
                    Spacer(minLength: 4)
                    if let r = status.remainingShort {
                        Text(r).font(.system(.caption, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    }
                }
                Text(status.shortLine ?? place.locationLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}

struct EmptyPlaces: View {
    var onAdd: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label("Додайте місце", systemImage: "house")
        } description: {
            Text("Дім, батьки, дача — кожне зі своєю областю й чергою.")
        } actions: {
            Button("Додати місце", action: onAdd).buttonStyle(GlowButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PaneBackground().ignoresSafeArea())
    }
}

// MARK: - Усі місця

struct PlacesOverview: View {
    @EnvironmentObject var model: AppModel
    var onOpen: (Place) -> Void
    var onAdd: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Усі місця").font(.system(size: 28, weight: .bold))
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 560), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                    ForEach(model.places) { p in
                        Button { onOpen(p) } label: { PlaceSummaryCard(place: p, status: model.status(for: p)) }
                            .buttonStyle(.plain)
                    }
                    AddPlaceCard(action: onAdd)
                }
            }
            .padding(28)
            .frame(maxWidth: 1280, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(PaneBackground().ignoresSafeArea())
    }

    private var summary: String {
        let states = model.places.map { model.status(for: $0).state }
        let off = states.filter { $0 == .off }.count
        if off == 0 { return states.contains(.maybe) ? "Десь триває перемикання" : "Зараз світло є всюди" }
        return off == states.count ? "Зараз світла немає ніде" : "Без світла зараз: \(off) з \(states.count)"
    }
}

/// Маленький «герой» місця для огляду.
struct PlaceSummaryCard: View {
    let place: Place
    let status: QueueStatus
    @State private var hover = false
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                PlaceTile(symbol: place.symbol, state: status.state, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(place.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    Text(place.locationLine).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if place.notificationsOn {
                    Image(systemName: "bell.fill").font(.caption).foregroundStyle(.white.opacity(0.5))
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(hover ? 0.8 : 0.35))
            }
            HStack(alignment: .firstTextBaseline) {
                Text(status.title).font(theme.titleFont(24))
                    .foregroundStyle(theme.colorTitle ? theme.text(status.state, dark: true) : Color.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                if let r = status.remainingShort {
                    Text(r).font(.rounded(20, .semibold).monospacedDigit()).foregroundStyle(.white).lineLimit(1).fixedSize()
                }
            }
            if status.current != nil {
                PeriodProgress(status: status, height: 7)
                DayTimeline(slots: status.todaySlots, nowFraction: nowFraction(status.now), height: 14)
                if let n = status.nextInfo {
                    HStack(spacing: 5) {
                        if status.openEnded {
                            Text(status.openEndNote).foregroundStyle(.white.opacity(0.6))
                        } else {
                            Text(n.label).foregroundStyle(.white.opacity(0.6))
                            Text(n.value).fontWeight(.semibold).foregroundStyle(.white)
                        }
                        Spacer(minLength: 0)
                    }
                    .font(.ui(12).monospacedDigit())
                    .lineLimit(1)
                }
            } else {
                Text(status.todayNote.flatMap { $0.isEmpty ? nil : $0 } ?? "Графіка ще немає")
                    .font(.callout).foregroundStyle(.white.opacity(0.7)).lineLimit(4)
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 208, alignment: .topLeading)
        .background(HeroBackground(state: status.state, anchor: CGPoint(x: 35, y: 35), reach: 1.6))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(hover ? 0.22 : 0.10)))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        .environment(\.colorScheme, .dark)
        .contentShape(shape)
        .onHover { hover = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct AddPlaceCard: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.system(size: 28)).foregroundStyle(Brand.accent(brandTheme))
                Text("Додати місце").font(.headline)
                Text("Батьки, дача, офіс…").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 208)
            .background(shape.fill(Color.primary.opacity(hover ? 0.07 : 0.035)))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [6, 5])))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Налаштування

struct SettingsView: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            ThemeSection()

            Section {
                SettingRow(symbol: "arrow.triangle.2.circlepath", color: Palette.maybe, title: "Рахувати перемикання як «світло є»") {
                    Toggle("", isOn: $model.settings.switchingAsOn).labelsHidden().toggleStyle(.switch).tint(Brand.toggle(brandTheme))
                }
            } header: {
                Text("Графік")
            } footer: {
                footer("Півгодини, коли оператор лише попереджає, що світла може не бути. Увімкніть, якщо у вашій області вимикають точно за графіком.")
            }

            Section {
                SettingRow(symbol: "power", color: Color(red: 0.16, green: 0.50, blue: 0.56), title: "Запускати під час входу в систему") {
                    Toggle("", isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                        .labelsHidden().toggleStyle(.switch).tint(Brand.toggle(brandTheme))
                }
            } header: {
                Text("Система")
            } footer: {
                footer("Застосунок живе в рядку меню: щохвилини перевіряє графіки й ставить нагадування, навіть коли вікно закрите.")
            }

            UpdateSection(updater: model.updater)

            if model.notificationsAllowed == false {
                Section {
                    SettingRow(symbol: "bell.slash.fill", color: Palette.off, title: "Сповіщення вимкнені",
                               subtitle: "Системні параметри → Сповіщення → Світло") {
                        Button("Відкрити") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                } header: {
                    Text("Сповіщення")
                }
            }

            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Світло \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                            .fontWeight(.medium)
                        Text("Незалежний застосунок, не пов’язаний з операторами систем розподілу. Графіки беруться з відкритих даних операторів і можуть змінюватися — звіряйтеся з офіційними повідомленнями. Графік не підтверджує, чи світло є насправді; дані надаються «як є», без гарантій точності й безперервної доступності.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 16) {
                    Link("Код на GitHub", destination: AppLinks.project)
                    Link("Підтримка", destination: AppLinks.support)
                    Link("Конфіденційність", destination: AppLinks.privacy)
                    Link("Джерела даних", destination: AppLinks.sources)
                    Link("Помилка в графіку?", destination: AppLinks.outageChat)
                        .help("Чат OE_OUTAGE_DATA у Telegram")
                }
                .font(.caption)
            } footer: {
                footer("Дані: Полтаваобленерго (poe.pl.ua), YASNO (yasno.ua), відкриті набори outage-data-ua, OE_OUTAGE_DATA, gpv-voe-vinnytsia на GitHub.")
            }
        }
        .formStyle(.grouped)
        // Висота: сітка тем видна цілком, решта секцій гортається.
        .frame(width: 500, height: 680)
    }

    private func footer(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Рядок меню

struct MenuBarContent: View {
    @ObservedObject var updater: Updater
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.fill").foregroundStyle(Brand.accent(brandTheme))
                Text("Світло").font(.headline)
                Spacer()
                if let t = model.lastCheckedText {
                    Text(t).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Button { Task { await model.refreshAll() } } label: {
                    if model.refreshing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                }
                .buttonStyle(.borderless)
                .frame(width: 20)
                .help("Оновити графіки")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if let release = updater.isOffered ? updater.release : nil {
                UpdateCard(updater: updater, release: release)
                Divider()
            }

            VStack(spacing: 2) {
                if model.places.isEmpty {
                    Text("Місць ще немає").font(.callout).foregroundStyle(.secondary).padding(.vertical, 18)
                }
                ForEach(model.places) { p in
                    MenuPlaceRow(place: p, status: model.status(for: p)) { open(p) }
                }
            }
            .padding(6)

            Divider()

            HStack(spacing: 8) {
                Button("Відкрити вікно") { open(nil) }.lineLimit(1).fixedSize()
                    .buttonStyle(GlowButtonStyle())
                Spacer()
                Button { openURL(AppLinks.project) } label: { Image("GitHubMark").resizable().frame(width: 13, height: 13) }
                    .help("Код на GitHub. Сподобалося – поставте зірочку")
                    .accessibilityLabel("Світло на GitHub")
                SettingsLink { Image(systemName: "gearshape") }
                    .help("Налаштування")
                Button("Вийти") { NSApp.terminate(nil) }
            }
            .padding(10)
        }
        .frame(width: 330)
        // Хто відкрив панель, бачить нову версію зараз, а не за годину.
        .onAppear { updater.lookIfDue(after: 60) }
    }

    private func open(_ place: Place?) {
        if let place { model.selection = place.id }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct MenuPlaceRow: View {
    let place: Place
    let status: QueueStatus
    var action: () -> Void
    @State private var hover = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetTheme) private var theme

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    PlaceTile(symbol: place.symbol, state: status.state, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(place.name).font(.body.weight(.semibold)).lineLimit(1)
                            Text(place.queue).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 4) {
                            Text(status.title).fontWeight(.semibold)
                                .foregroundStyle(status.state == nil ? Color.secondary : theme.text(status.state, dark: scheme == .dark))
                            if let u = status.untilText { Text(u).foregroundStyle(.secondary) }
                        }
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if let r = status.remainingShort {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(r).font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit()).lineLimit(1).fixedSize()
                            Text("лишилось").font(.system(size: 9.5)).foregroundStyle(.secondary)
                        }
                    }
                }
                if status.todaySlots != nil {
                    DayTimeline(slots: status.todaySlots, nowFraction: nowFraction(status.now), height: 10, showHours: false)
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(hover ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Відкрити «\(place.name)»")
    }
}

// MARK: - Лише для читання

extension AppModel {
    /// «перевірено 18:45» — найсвіжіше успішне оновлення серед регіонів.
    var lastCheckedText: String? {
        guard let f = stores.values.compactMap(\.fetchedAt).max() else { return nil }
        let today = Kyiv.key(now)
        return "перевірено \(Kyiv.hm(f))\(Kyiv.key(f) == today ? "" : " \(Fmt.dayTitle(Kyiv.key(f)))")"
    }
}
