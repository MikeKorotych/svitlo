import Foundation

// MARK: - Місця й налаштування (спільні для застосунку й віджета через App Group)

struct Place: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var symbol: String = "house.fill"
    var regionId: String
    var queue: String
    /// За скільки хвилин попереджати про вимкнення; nil — не попереджати.
    var warnBefore: Int? = nil
    /// Повідомляти, коли за графіком світло повертається.
    var notifyOn: Bool = false
    /// За скільки хвилин до повернення світла повідомляти; nil або 0 — у момент увімкнення.
    var returnLead: Int? = nil

    var region: Region? { Regions.byId(regionId) }
    var notificationsOn: Bool { warnBefore != nil || notifyOn }

    static let symbols = ["house.fill", "building.2.fill", "figure.2.and.child.holdinghands", "tree.fill",
                          "briefcase.fill", "heart.fill", "leaf.fill", "car.fill"]
}

struct AppSettings: Codable, Equatable, Sendable {
    /// Рахувати півгодини «можливо/перемикання» як «світло є» (як energy-ua.info).
    var switchingAsOn = false
    /// Тема оформлення віджетів і вікна; типова — «Лампа».
    var theme = ThemeID.lamp
    /// Кольори «Власної» теми: зберігаються, навіть коли вибрано готову.
    var custom = CustomTheme()
    /// Користувач уже бачив вибір теми й натиснув «Продовжити». У файлі попередньої версії поля немає,
    /// тож після оновлення вибір теми покажеться один раз і тим, хто вже користується застосунком.
    var themeChosen = false
}

extension AppSettings {
    private enum Keys: String, CodingKey { case switchingAsOn, theme, custom, themeChosen }

    /// Нові поля необов’язкові: settings.json від попередньої версії (лише `switchingAsOn`) читається як є,
    /// а невідома назва теми (файл від новішої версії) стає типовою, а не скидає всі налаштування.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switchingAsOn = (try? c.decodeIfPresent(Bool.self, forKey: .switchingAsOn)) ?? false
        theme = (try? c.decodeIfPresent(String.self, forKey: .theme)).flatMap(ThemeID.init(rawValue:)) ?? .lamp
        custom = (try? c.decodeIfPresent(CustomTheme.self, forKey: .custom)) ?? CustomTheme()
        themeChosen = (try? c.decodeIfPresent(Bool.self, forKey: .themeChosen)) ?? false
    }
}

enum SharedStore {
    /// Група застосунку й віджета. Починається з Team ID того, хто підписує збірку, тому записана в Info.plist (див. project.yml).
    static let groupId = Bundle.main.object(forInfoDictionaryKey: "SvitloAppGroup") as? String ?? ""

    /// Спільний контейнер; якщо групи немає (наприклад, у тестах) — власна Application Support.
    static var dir: URL = {
        let fm = FileManager.default
        let base = fm.containerURL(forSecurityApplicationGroupIdentifier: groupId)
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("Svitlo", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static func read<T: Decodable>(_ name: String, as: T.Type) -> T? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    private static func write<T: Encodable>(_ value: T, _ name: String) {
        if let data = try? JSONEncoder().encode(value) {
            try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
        }
    }

    // Місця
    static func loadPlaces() -> [Place] { read("places.json", as: [Place].self) ?? [] }
    static func savePlaces(_ p: [Place]) { write(p, "places.json") }

    // Налаштування
    static func loadSettings() -> AppSettings { read("settings.json", as: AppSettings.self) ?? AppSettings() }
    static func saveSettings(_ s: AppSettings) { write(s, "settings.json") }

    // Кеш графіка — один на регіон, скільки б місць його не використовувало.
    static func loadCache(_ regionId: String) -> ScheduleStore {
        if let s = read("cache-\(regionId).json", as: ScheduleStore.self) { return s }
        // Міграція: до появи регіонів кеш Полтави лежав у власному контейнері процесу.
        if regionId == "poltava", let legacy = legacyCache() { return legacy }
        return ScheduleStore()
    }

    static func saveCache(_ store: ScheduleStore, _ regionId: String) {
        // Інший процес (застосунок чи віджет) міг щойно записати свіжіший результат — не затираємо його.
        if let existing = read("cache-\(regionId).json", as: ScheduleStore.self),
           let theirs = existing.fetchedAt, let ours = store.fetchedAt, theirs > ours { return }
        write(store, "cache-\(regionId).json")
    }

    private static func legacyCache() -> ScheduleStore? {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("svitlo-schedule.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ScheduleStore.self, from: data)
    }

    /// Оновлює графік регіону: джерела по черзі, перше валідне перемагає. Помилки не затирають кеш.
    static func refresh(_ region: Region, now: Date = Date()) async -> ScheduleStore {
        var store = loadCache(region.id)
        var ok = false
        for source in region.sources {
            do {
                let r = try await SourceFetcher.fetch(source, now: now)
                for d in r.days { store.days[d.date] = d }
                store.sourceName = source.label
                store.sourceUpdated = r.updated
                store.fetchedAt = now
                ok = true
                break
            } catch {
                continue
            }
        }
        store.lastAttemptFailed = !ok
        let yesterday = Kyiv.key(Kyiv.calendar.date(byAdding: .day, value: -1, to: Kyiv.startOfDay(now))!)
        store.days = store.days.filter { $0.key >= yesterday }
        saveCache(store, region.id)
        return store
    }

    /// Для віджета: мережа лише якщо кеш старший за `maxAge`.
    static func refreshIfStale(_ region: Region, now: Date = Date(), maxAge: TimeInterval = 10 * 60) async -> ScheduleStore {
        let cached = loadCache(region.id)
        if let f = cached.fetchedAt, now.timeIntervalSince(f) < maxAge, cached.days[Kyiv.key(now)] != nil { return cached }
        return await refresh(region, now: now)
    }
}
