import AppKit
import Combine
import ServiceManagement
import SwiftUI
import WidgetKit

/// Час значка в рядку меню. Значок видно завжди, тож годинник у нього свій: вікон за собою він не тягне.
@MainActor
final class MenuBarClock: ObservableObject {
    @Published fileprivate(set) var now = Date()
}

/// Стан застосунку: місця, налаштування, кеші регіонів, фонове оновлення й сповіщення.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var places: [Place]
    @Published var settings: AppSettings { didSet { settingsChanged(oldValue) } }
    @Published private(set) var stores: [String: ScheduleStore] = [:]
    /// Час, за яким малюються вікна й панель. Іде, лише поки хоч щось із них видно.
    @Published private(set) var now = Date()
    @Published private(set) var refreshing = false
    @Published var selection: Place.ID?
    /// Дозвіл на сповіщення: true — є, false — заборонено в системі, nil — ще не питали / не відповіли.
    @Published private(set) var notificationsAllowed: Bool? = nil
    /// Показати вибір теми в головному вікні: перший запуск або «Показати вибір теми ще раз…» у налаштуваннях.
    @Published var choosingTheme = false

    let menuBarClock = MenuBarClock()
    let notifier = UpdateNotifier()
    let updater: Updater
    /// Запуск із вигаданими даними: годинник стоїть, нічого не зберігається й не завантажується.
    let isDemo: Bool

    private var ticks: [AnyCancellable] = []
    private var clock: Timer?
    private var seenWindows: Set<ObjectIdentifier> = []
    private var lastRefresh = Date.distantPast

    init() {
        updater = Updater(notifier: notifier)
        if let demo = Demo(arguments: CommandLine.arguments) {
            isDemo = true
            places = demo.places
            settings = AppSettings()
            settings.themeChosen = true
            stores = demo.stores
            now = demo.now
            menuBarClock.now = demo.now
            selection = demo.places.first?.id
            notificationsAllowed = true
            return
        }
        isDemo = false
        var places = SharedStore.loadPlaces()
        var settings = SharedStore.loadSettings()
        // Міграція з першої версії: одна черга Полтави в @AppStorage → місце «Дім».
        let d = UserDefaults.standard
        if places.isEmpty, let queue = d.string(forKey: "queue") {
            places = [Place(name: "Дім", regionId: "poltava", queue: queue)]
            settings.switchingAsOn = d.bool(forKey: "switchingAsOn")
            SharedStore.savePlaces(places)
            SharedStore.saveSettings(settings)
        }
        self.places = places
        self.settings = settings
        Brand.theme = WidgetTheme.resolve(settings)
        self.selection = places.first?.id
        for id in Set(places.map(\.regionId)) { stores[id] = SharedStore.loadCache(id) }

        // Дозвіл міг змінитися в Системних параметрах — перевіряємо щоразу, коли повертаємось у застосунок.
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in Task { await self?.refreshNotificationStatus() } }
            .store(in: &ticks)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in Task { await self?.refreshAll() } }
            .store(in: &ticks)
        // Таймер не рахує час сну й не знає, що годинник перевели.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemClockDidChange))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.startClock() }
            .store(in: &ticks)
        Task { await refreshAll(); await refreshNotificationStatus() }
        startClock()
        launchAtLoginOnce()
    }

    // MARK: Час

    /// Б’є рівно щохвилини: саме тоді міняються «ще N хв» і сам стан. Тут і фонове оновлення кожні 20 хв, поки застосунок працює.
    private func startClock() {
        let time = Date()
        menuBarClock.now = time
        if !seenWindows.isEmpty { now = time }
        if time.timeIntervalSince(lastRefresh) > 19.5 * 60 { Task { await refreshAll() } }

        let minute = (time.timeIntervalSinceReferenceDate / 60).rounded(.down) + 1
        let next = Timer(fire: Date(timeIntervalSinceReferenceDate: minute * 60), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.startClock() }
        }
        next.tolerance = 0.5
        RunLoop.main.add(next, forMode: .common)
        clock?.invalidate()
        clock = next
    }

    /// Вікно з’явилося перед очима або зникло: закрите, згорнуте чи повністю перекрите іншими.
    func window(_ window: ObjectIdentifier, isSeen: Bool) {
        guard isSeen else { seenWindows.remove(window); return }
        guard seenWindows.insert(window).inserted, !isDemo else { return }
        // Поки вікна не було видно, час у ньому стояв. Наздоганяє він одразу, без перетікання цифр.
        withTransaction(\.disablesAnimations, true) { now = Date() }
    }

    // MARK: Дані

    func status(for p: Place, at date: Date? = nil) -> QueueStatus {
        let store = stores[p.regionId] ?? ScheduleStore()
        var st = store.status(queue: p.queue, at: date ?? now, switchingAsOn: settings.switchingAsOn)
        st.placeName = p.name
        st.regionName = p.region?.name
        return st
    }

    /// Черги регіону: з кешу, якщо він є, інакше — типовий список.
    func queues(for regionId: String) -> [String] {
        if let store = stores[regionId] ?? Optional(SharedStore.loadCache(regionId)),
           let day = store.days.values.max(by: { $0.date < $1.date }), !day.queues.isEmpty {
            return day.queues.keys.sorted(by: queueSort)
        }
        return Regions.byId(regionId)?.defaultQueues ?? allQueues
    }

    var selectedPlace: Place? { places.first { $0.id == selection } ?? places.first }

    /// Тема оформлення з налаштувань: вікно, рядок меню й прев’ю віджетів.
    var theme: WidgetTheme { WidgetTheme.resolve(settings) }

    func refreshAll() async {
        guard !refreshing, !isDemo else { return }
        refreshing = true
        lastRefresh = Date()
        let regions = Set(places.map(\.regionId)).compactMap(Regions.byId)
        await withTaskGroup(of: (String, ScheduleStore).self) { group in
            for r in regions { group.addTask { (r.id, await SharedStore.refresh(r)) } }
            for await (id, store) in group { stores[id] = store }
        }
        now = Date()
        refreshing = false
        WidgetCenter.shared.reloadAllTimelines()
        await rescheduleNotifications()
    }

    // MARK: Місця

    func save(_ place: Place) {
        let regionChanged = places.first { $0.id == place.id }?.regionId != place.regionId
        if let i = places.firstIndex(where: { $0.id == place.id }) { places[i] = place } else { places.append(place) }
        selection = place.id
        guard !isDemo else { return }
        SharedStore.savePlaces(places)
        WidgetCenter.shared.reloadAllTimelines()
        if place.notificationsOn { Task { await requestNotificationPermission() } }
        Task {
            if regionChanged || stores[place.regionId] == nil, let r = place.region {
                stores[r.id] = await SharedStore.refresh(r)
                WidgetCenter.shared.reloadAllTimelines()
            }
            await rescheduleNotifications()
        }
    }

    func delete(_ place: Place) {
        places.removeAll { $0.id == place.id }
        if selection == place.id { selection = places.first?.id }
        guard !isDemo else { return }
        SharedStore.savePlaces(places)
        WidgetCenter.shared.reloadAllTimelines()
        Task { await rescheduleNotifications() }
    }

    func move(from: IndexSet, to: Int) {
        places.move(fromOffsets: from, toOffset: to)
        if !isDemo { SharedStore.savePlaces(places) }
    }

    // MARK: Налаштування

    private func settingsChanged(_ old: AppSettings) {
        Brand.theme = theme
        guard old != settings, !isDemo else { return }
        SharedStore.saveSettings(settings)
        WidgetCenter.shared.reloadAllTimelines()
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }

    /// Програма має бути в рядку меню одразу після ввімкнення Mac. Вмикається раз, у встановленої копії; далі вирішує користувач.
    private func launchAtLoginOnce() {
        let key = "didSetLaunchAtLogin", defaults = UserDefaults.standard
        guard Bundle.main.bundlePath.contains("/Applications/"), !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        launchAtLogin = true
    }

    // MARK: Сповіщення

    func requestNotificationPermission() async {
        guard !isDemo else { return }
        if notificationsAllowed != true { _ = await NotificationPlanner.requestAuthorization() }
        await refreshNotificationStatus()
    }

    func refreshNotificationStatus() async {
        guard !isDemo else { return }
        let was = notificationsAllowed
        notificationsAllowed = await NotificationPlanner.authorization()
        // Щойно дозволили — ставимо нагадування, які досі не могли поставити.
        if was != true, notificationsAllowed == true { await rescheduleNotifications() }
    }

    func rescheduleNotifications() async {
        await NotificationPlanner.reschedule(places: places, stores: stores, now: Date())
    }
}
