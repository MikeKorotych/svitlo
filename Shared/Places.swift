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
    /// Повідомляти, коли графік змінять. У місць, збережених до версії 1.2, поля немає: nil означає «так».
    var notifyChanges: Bool? = nil

    var region: Region? { Regions.byId(regionId) }
    var tellsChanges: Bool { notifyChanges ?? true }
    var notificationsOn: Bool { warnBefore != nil || notifyOn || tellsChanges }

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

    // Графік, про який людина вже знає: з ним порівнюється новий. Кеш для цього не годиться, бо його оновлює й віджет.
    static func loadTold(_ regionId: String) -> [String: DaySchedule]? { read("told-\(regionId).json", as: [String: DaySchedule].self) }
    static func saveTold(_ days: [String: DaySchedule], _ regionId: String) { write(days, "told-\(regionId).json") }
    static func forgetTold(_ regionId: String) { try? FileManager.default.removeItem(at: dir.appendingPathComponent("told-\(regionId).json")) }

    private static func legacyCache() -> ScheduleStore? {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("svitlo-schedule.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ScheduleStore.self, from: data)
    }

    /// Оновлює графік регіону: джерела по черзі, перше, що відповіло, перемагає. Невдача не затирає того, що вже відомо.
    /// - Returns: `hasAnswer` — чи відповіло хоч одне джерело, навіть якщо графіка на екрані воно не підтвердило.
    static func refresh(_ region: Region, from cached: ScheduleStore, now: Date = Date(),
                        fetch: (Source, Date) async throws -> SourceFetcher.Answer = SourceFetcher.fetch) async -> (store: ScheduleStore, hasAnswer: Bool) {
        var store = cached, hasAnswer = false
        store.lastAttemptFailed = true
        let today = Kyiv.key(now), yesterday = Kyiv.key(Kyiv.calendar.date(byAdding: .day, value: -1, to: Kyiv.startOfDay(now))!)
        for source in region.sources {
            guard let answer = try? await fetch(source, now) else { continue }
            hasAnswer = true
            guard mayReplace(store, with: source, in: region, now: now) else { continue }
            // Основне відповіло, а дня вже не називає: екстрені відключення скінчилися, графіка ще немає.
            if source == region.sources.first { store.days = store.days.filter { $0.key < today || $0.value.emergency == nil } }
            for var day in answer.days {
                day.source = source.label
                if replaces(day, store.days[day.date], from: source, in: region) { store.days[day.date] = day }
            }
            // На екрані міг лишитися сьогоднішній графік з основного джерела: тоді й назва його.
            let shown = store.days[today], isOwn = shown.map { $0.source == source.label } ?? true
            if isOwn { (store.sourceName, store.sourceUpdated) = (source.label, answer.updated) }
            // І якщо запасне його не підтверджує, то й не перевірено.
            guard isOwn || source == region.sources.first || confirms(answer, shown) else { continue }
            store.fetchedAt = now
            store.lastAttemptFailed = false
            break
        }
        store.days = store.days.filter { $0.key >= yesterday }
        return (store, hasAnswer)
    }

    /// Запасне, яке рахує черги по-своєму, вступає, лише коли графіка на сьогодні немає, а основне мовчить понад годину:
    /// інакше кожен збій виглядав би як новий графік.
    private static func mayReplace(_ store: ScheduleStore, with source: Source, in region: Region, now: Date) -> Bool {
        guard !region.isMirrored, source != region.sources.first, store.sourceName == region.sources.first?.label else { return true }
        return store.days[Kyiv.key(now)] == nil && now.timeIntervalSince(store.fetchedAt ?? .distantPast) > 3600
    }

    /// Поки основне джерело мовчить, запасне не затирає його днів, хіба що має новіший графік. Інакше кожен збій виглядав би як зміна.
    private static func replaces(_ new: DaySchedule, _ old: DaySchedule?, from source: Source, in region: Region) -> Bool {
        guard let old, let known = old.source, known != source.label, source != region.sources.first else { return true }
        guard region.isMirrored, let theirs = Fmt.stamp(new.published), let ours = Fmt.stamp(old.published) else { return false }
        return theirs > ours
    }

    /// Копія переказує той самий графік, що й на екрані. Якщо вона відстала, то нічого про нього не каже.
    private static func confirms(_ answer: SourceFetcher.Answer, _ shown: DaySchedule?) -> Bool {
        guard let shown, let stamp = Fmt.stamp(shown.published) else { return false }
        return answer.days.contains { $0.date == shown.date && Fmt.stamp($0.published) == stamp }
    }

    /// Для віджета: мережа лише якщо кеш старший за `maxAge`.
    static func refreshIfStale(_ region: Region, now: Date = Date(), maxAge: TimeInterval = 10 * 60) async -> ScheduleStore {
        let cached = loadCache(region.id)
        if let f = cached.fetchedAt, now.timeIntervalSince(f) < maxAge, cached.days[Kyiv.key(now)] != nil { return cached }
        let store = await refresh(region, from: cached, now: now).store
        saveCache(store, region.id)
        return store
    }
}

/// Версія, з якою процес почав роботу. Після оновлення програми macOS лишає старий процес віджета живим, але відкидає все,
/// що він намалював («Bundle version did not match»), і віджет завмирає на останньому графіку.
struct RunningBuild: Sendable {
    private let number: String?, info: URL

    init(of bundle: URL = Bundle.main.bundleURL) {
        info = bundle.appendingPathComponent("Contents/Info.plist")
        number = Self.read(info)
    }

    /// На диску вже інша збірка. Коли прочитати не вдалося (її саме замінюють), вважаємо, що та сама.
    var isReplaced: Bool {
        guard let number, let now = Self.read(info) else { return false }
        return now != number
    }

    private static func read(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])?["CFBundleVersion"] as? String
    }
}
