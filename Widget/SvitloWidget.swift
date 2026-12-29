import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration

/// Збережене місце (Дім, Батьки, Дача…) зі спільного сховища застосунку.
struct PlaceEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Місце"
    static var defaultQuery = PlaceQuery()

    var id: String
    var name: String
    var detail: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
    }

    init(_ p: Place) {
        id = p.id.uuidString
        name = p.name
        detail = "\(p.region?.name ?? "—") · черга \(p.queue)"
    }
}

struct PlaceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [PlaceEntity] {
        SharedStore.loadPlaces().filter { identifiers.contains($0.id.uuidString) }.map(PlaceEntity.init)
    }
    func suggestedEntities() async throws -> [PlaceEntity] { SharedStore.loadPlaces().map(PlaceEntity.init) }
    func defaultResult() async -> PlaceEntity? { SharedStore.loadPlaces().first.map(PlaceEntity.init) }
}

struct SelectQueueIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Місце"
    static var description = IntentDescription("Оберіть місце, графік якого показувати. Місця додаються в застосунку «Світло».")

    @Parameter(title: "Місце")
    var place: PlaceEntity?

    init() {}
}

// MARK: - Timeline

struct SvitloEntry: TimelineEntry {
    let date: Date
    let status: QueueStatus
    var theme: WidgetTheme = .lamp
}

/// Що показувати для конкретного віджета.
struct WidgetTarget {
    var region: Region?
    var queue = ""
    var switchingAsOn: Bool
    var title: String?
    var message: String?
    var theme: WidgetTheme

    init(_ c: SelectQueueIntent) {
        // Тема й налаштування завжди ті, що обрані в застосунку.
        let settings = SharedStore.loadSettings(), places = SharedStore.loadPlaces()
        theme = WidgetTheme.resolve(settings)
        switchingAsOn = settings.switchingAsOn
        if let chosen = c.place, !places.contains(where: { $0.id.uuidString == chosen.id }) {
            title = chosen.name
            message = "Місце «\(chosen.name)» видалено. Клацніть правою кнопкою по віджету → «Редагувати віджет» і оберіть інше."
        } else if let place = places.first(where: { $0.id.uuidString == c.place?.id }) ?? places.first {
            region = place.region
            queue = place.queue
            title = place.name
        } else {
            title = "Світло"
            message = "Відкрийте «Світло» й додайте місце: область і чергу."
        }
    }

    /// Кеш, а якщо він застарів, то й мережа.
    func store(at now: Date) async -> ScheduleStore {
        guard let region else { return ScheduleStore() }
        return await SharedStore.refreshIfStale(region, now: now)
    }

    func status(_ store: ScheduleStore, at d: Date) -> QueueStatus {
        var st = (message == nil ? store : ScheduleStore()).status(queue: queue, at: d, switchingAsOn: switchingAsOn)
        st.placeName = title
        st.regionName = region?.name
        if let message { st.todayNote = message }
        return st
    }
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SvitloEntry {
        SvitloEntry(date: Date(), status: storeOrSample(ScheduleStore()).status(queue: "3.1", at: Date(), switchingAsOn: false),
                    theme: WidgetTheme.resolve(SharedStore.loadSettings()))
    }

    /// Для галереї віджетів, поки кеш ще порожній.
    private func storeOrSample(_ store: ScheduleStore) -> ScheduleStore {
        let key = Kyiv.key(Date())
        guard store.days[key] == nil else { return store }
        var sample = store
        // Типовий день: 3 год без світла, 30 хв перемикання, 4 год зі світлом.
        sample.days[key] = SampleSchedule.day(key)
        return sample
    }

    func snapshot(for configuration: SelectQueueIntent, in context: Context) async -> SvitloEntry {
        let now = Date()
        let t = WidgetTarget(configuration)
        // Галерея віджетів відкрита ще до першого місця: показуємо приклад.
        if context.isPreview, t.region == nil { return placeholder(in: context) }
        var store = t.region.map { SharedStore.loadCache($0.id) } ?? ScheduleStore()
        if store.days[Kyiv.key(now)] == nil { store = context.isPreview ? storeOrSample(store) : await t.store(at: now) }
        return SvitloEntry(date: now, status: t.status(store, at: now), theme: t.theme)
    }

    func timeline(for configuration: SelectQueueIntent, in context: Context) async -> Timeline<SvitloEntry> {
        // Поступаємося місцем процесові нової версії: macOS запустить його й спитає графік ще раз.
        if SvitloWidgetBundle.build.isReplaced { exit(0) }
        let now = Date()
        let t = WidgetTarget(configuration)
        // Застосунок у рядку меню оновлює кеш сам; мережа тут — лише якщо кеш застарів.
        let store = await t.store(at: now)

        let dates = WidgetTimeline.dates(now: now) { t.status(store, at: $0).current?.end }
        let entries = dates.map { d in SvitloEntry(date: d, status: t.status(store, at: d), theme: t.theme) }
        // Графіки часто змінюють — перезавантажуємо кожні 30 хв (WidgetKit може відкласти).
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60)))
    }
}

// MARK: - Widget

struct SvitloWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SvitloEntry

    var body: some View {
        ScheduleView(status: entry.status, size: size)
            .containerBackground(for: .widget) {
                WidgetBackground(state: entry.status.current?.state).environment(\.widgetTheme, entry.theme)
            }
            .environment(\.widgetTheme, entry.theme)
            .environment(\.widgetCountdown, true)
    }

    private var size: LayoutSize {
        switch family {
        case .systemSmall: return .small
        case .systemMedium: return .medium
        default: return .large
        }
    }
}

struct SvitloWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "SvitloWidget", intent: SelectQueueIntent.self, provider: Provider()) { entry in
            SvitloWidgetView(entry: entry)
        }
        .configurationDisplayName("Світло")
        .description("Графік відключень світла для обраного місця.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct SvitloWidgetBundle: WidgetBundle {
    nonisolated static let build = RunningBuild()

    // Номер треба прочитати одразу, поки програму ще не замінили.
    init() { _ = Self.build }

    var body: some Widget { SvitloWidget() }
}
