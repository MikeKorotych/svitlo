import AppKit
import Combine
import Network
import OSLog
import ServiceManagement
import SwiftUI
import WidgetKit

/// Час значка в рядку меню. Значок видно завжди, тож годинник у нього свій: вікон за собою він не тягне.
@MainActor
final class MenuBarClock: ObservableObject {
    @Published fileprivate(set) var now = Date()
}

/// Стан застосунку: місця, налаштування, графіки регіонів, стеження за їхніми змінами й сповіщення.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var places: [Place]
    @Published var settings: AppSettings { didSet { settingsChanged(oldValue) } }
    /// Про нові графіки оголошує `keep`: щохвилинна перевірка без новин не має нічого перемальовувати.
    private(set) var stores: [String: ScheduleStore] = [:]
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

    /// Регіон → цикл, що питає його джерело, перевірка, що триває зараз, і графік, про який людина вже знає.
    private var watches: [String: Task<Void, Never>] = [:]
    private var checks: [String: Task<Bool, Never>] = [:]
    private var told: [String: [String: DaySchedule]] = [:]
    /// Регіони, на відповідь яких зараз чекає людина: їй кажемо й про невдачу.
    private var asked: Set<String> = []
    private var planning: Task<Void, Never>?
    private var lastSweep = Date.distantPast
    private let network = NWPathMonitor()
    private var isOnline = true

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
        for id in Set(places.map(\.regionId)) { told[id] = SharedStore.loadTold(id) }

        // Дозвіл міг змінитися в Системних параметрах — перевіряємо щоразу, коли повертаємось у застосунок.
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in Task { await self?.refreshNotificationStatus() } }
            .store(in: &ticks)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.watch(again: true) }
            .store(in: &ticks)
        // Мережа повертається разом зі світлом: саме тоді графік цікавить найбільше.
        network.pathUpdateHandler = { [weak self] path in
            MainActor.assumeIsolated {
                guard let self else { return }
                let wasOnline = self.isOnline
                self.isOnline = path.status == .satisfied
                if self.isOnline, !wasOnline { self.watch(again: true) }
            }
        }
        network.start(queue: .main)
        // Таймер не рахує час сну й не знає, що годинник перевели.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemClockDidChange))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.startClock() }
            .store(in: &ticks)
        watch()
        Task { await refreshNotificationStatus(); await askForNotificationsOnce() }
        startClock()
        launchAtLoginOnce()
    }

    // MARK: Час

    /// Б’є рівно щохвилини: саме тоді міняються «ще N хв» і сам стан.
    private func startClock() {
        let time = Date()
        menuBarClock.now = time
        if !seenWindows.isEmpty { now = time }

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
           let day = store.days.values.max(by: { $0.date < $1.date }), !day.queueNames.isEmpty {
            return day.queueNames
        }
        return Regions.byId(regionId)?.defaultQueues ?? allQueues
    }

    var selectedPlace: Place? { places.first { $0.id == selection } ?? places.first }

    /// Тема оформлення з налаштувань: вікно, рядок меню й прев’ю віджетів.
    var theme: WidgetTheme { WidgetTheme.resolve(settings) }

    // MARK: Стеження за графіками

    private var regions: Set<Region> { Set(places.compactMap(\.region)) }

    /// Кнопка «Оновити»: питає всі джерела зараз, не чекаючи наступної хвилини.
    func refreshAll() async {
        guard !refreshing, !isDemo else { return }
        refreshing = true
        await withTaskGroup(of: Void.self) { group in
            for region in regions { group.addTask { _ = await self.check(region, isAsked: true) } }
        }
        refreshing = false
    }

    /// Кожен регіон місць має свій цикл перевірок, що починається одразу.
    /// - Parameter again: почати всі цикли спочатку: Mac прокинувся або повернулася мережа.
    private func watch(again: Bool = false) {
        let regions = regions
        for (id, loop) in watches where again || !regions.contains(where: { $0.id == id }) {
            loop.cancel()
            watches[id] = nil
        }
        for region in regions where watches[region.id] == nil {
            // Збережений графік видно одразу, ще до відповіді джерела.
            if stores[region.id] == nil { stores[region.id] = SharedStore.loadCache(region.id) }
            watches[region.id] = Task {
                var misses = 0
                while !Task.isCancelled {
                    misses = await check(region) ? 0 : misses + 1
                    let pause = WatchPace.pause(misses: misses)
                    try? await Task.sleep(for: .seconds(pause), tolerance: .seconds(pause / 10))
                }
            }
        }
        // Місце можуть додати знову за місяць, і тоді старий графік не має стати «зміною».
        for id in Set(told.keys).subtracting(regions.map(\.id)) {
            told[id] = nil
            SharedStore.forgetTold(id)
        }
    }

    /// Питає джерело. Хто спитав, поки відповідь уже їде, дочекається її ж.
    private func check(_ region: Region, isAsked: Bool = false) async -> Bool {
        if isAsked { asked.insert(region.id) }
        defer { if isAsked { asked.remove(region.id) } }
        if let running = checks[region.id] { return await running.value }
        let check = Task {
            let store = await SharedStore.refresh(region, from: stores[region.id] ?? ScheduleStore())
            await keep(store, region)
            return !store.lastAttemptFailed
        }
        checks[region.id] = check
        defer { checks[region.id] = nil }
        return await check.value
    }

    private func keep(_ store: ScheduleStore, _ region: Region) async {
        guard regions.contains(region) else { return } // місце видалили, поки відповідь їхала
        var store = store
        let old = stores[region.id], hasAnswer = !store.lastAttemptFailed
        // Запасне джерело може додати завтрашній графік і тоді, коли сьогоднішнього не підтверджує.
        let hasDays = hasAnswer || store.days != old?.days
        if hasDays { SharedStore.saveCache(store, region.id) }
        // Одна невдача ще не новина: за пів хвилини буде наступна спроба.
        if !hasAnswer, !asked.contains(region.id), let last = store.fetchedAt, Date().timeIntervalSince(last) < 5 * 60 { store.lastAttemptFailed = false }
        let isNews = store.unstamped != old?.unstamped
        if isNews || !seenWindows.isEmpty { objectWillChange.send() }
        stores[region.id] = store

        if hasDays { await tell(store.days, region) }
        // Без новин віджети й нагадування освіжаємо зрідка: щоб віджет знав час перевірки, а нагадування встигали за бюджетом.
        if isNews || Date().timeIntervalSince(lastSweep) > 20 * 60 {
            lastSweep = Date()
            WidgetCenter.shared.reloadAllTimelines()
            await rescheduleNotifications()
        }
    }

    /// Порівнює графік із тим, про який людина вже знає, і каже про зміни. Уперше порівнювати немає з чим.
    private func tell(_ days: [String: DaySchedule], _ region: Region) async {
        let known = told[region.id]
        guard known != days else { return }
        told[region.id] = days
        SharedStore.saveTold(days, region.id)
        guard let known else { return }
        let news = ScheduleChange.news(for: places.filter { $0.regionId == region.id }, known: known, new: days, now: Date())
        Logger().notice("Новий графік \(region.id, privacy: .public), сповіщень: \(news.count)")
        for (place, change) in news { await NotificationPlanner.tell(change, place) }
    }

    // MARK: Місця

    func save(_ place: Place) {
        if let i = places.firstIndex(where: { $0.id == place.id }) { places[i] = place } else { places.append(place) }
        selection = place.id
        guard !isDemo else { return }
        SharedStore.savePlaces(places)
        WidgetCenter.shared.reloadAllTimelines()
        if place.notificationsOn { Task { await requestNotificationPermission() } }
        watch()
        Task { await rescheduleNotifications() }
    }

    func delete(_ place: Place) {
        places.removeAll { $0.id == place.id }
        if selection == place.id { selection = places.first?.id }
        guard !isDemo else { return }
        SharedStore.savePlaces(places)
        WidgetCenter.shared.reloadAllTimelines()
        watch()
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

    /// До версії 1.2 про зміну графіка програма не казала, тож у тих, хто нагадувань не вмикав, дозволу могла й не просити. Питаємо раз.
    private func askForNotificationsOnce() async {
        let key = "didAskForNotifications", defaults = UserDefaults.standard
        guard notificationsAllowed == nil, places.contains(where: \.notificationsOn), !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        await requestNotificationPermission()
    }

    func refreshNotificationStatus() async {
        guard !isDemo else { return }
        let was = notificationsAllowed
        notificationsAllowed = await NotificationPlanner.authorization()
        // Щойно дозволили — ставимо нагадування, які досі не могли поставити.
        if was != true, notificationsAllowed == true { await rescheduleNotifications() }
    }

    /// Черга нагадувань одна на всі регіони, тож перебудови йдуть одна за одною, і кожна бере графіки, свіжі на свій початок.
    func rescheduleNotifications() async {
        let previous = planning
        let next = Task {
            await previous?.value
            await NotificationPlanner.reschedule(places: places, stores: stores, now: Date())
        }
        planning = next
        await next.value
    }
}
