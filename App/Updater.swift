import AppKit
import Sparkle

/// Нові версії. Sparkle їх знаходить, перевіряє і встановлює, а про все, що він показав би у власних вікнах, говорить панель.
///
/// Пошук нової версії непомітний. Оновлення починає тільки кнопка, і далі воно йде до кінця саме:
/// завантаження, перевірка підпису, новий запуск.
@MainActor
final class Updater: NSObject, ObservableObject {
    enum Stage: Equatable {
        case waiting, downloading(Double?), installing, failed(String)
    }

    /// Версія, яку можна встановити.
    @Published private(set) var release: Release?
    @Published private(set) var stage = Stage.waiting
    @Published private(set) var isLooking = false
    /// Що показала остання перевірка вручну.
    @Published private(set) var answer: String?
    @Published private var laterUntil = UserDefaults.standard.object(forKey: laterKey) as? Date ?? .distantPast

    @Published var looksByItself = UserDefaults.standard.object(forKey: looksKey) as? Bool ?? true {
        didSet {
            Self.save(looksByItself, Self.looksKey)
            lookIfDue()
        }
    }
    @Published var installsByItself = UserDefaults.standard.bool(forKey: installsKey) {
        didSet { Self.save(installsByItself, Self.installsKey) }
    }

    private static let looksKey = "looksForUpdates", installsKey = "installsUpdates", laterKey = "updateLaterUntil", countedKey = "updateCountedAt", toldKey = "updateTold"
    private let notifier: UpdateNotifier
    private var sparkle: SPUUpdater?
    private var clock: Timer?
    private var lookedAt = Date.distantPast
    private var isCounting = false
    private var expected: UInt64 = 0, received: UInt64 = 0

    init(notifier: UpdateNotifier) {
        self.notifier = notifier
        super.init()
        let arguments = CommandLine.arguments
        if arguments.contains("--demo") {
            show(arguments.firstIndex(of: "--update").flatMap { arguments.dropFirst($0 + 1).first })
            return
        }
        let sparkle = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        do { try sparkle.start() } catch {
            NSLog("Оновлення не працюють: %@", error.localizedDescription)
            return
        }
        self.sparkle = sparkle
        let clock = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in Task { @MainActor in self?.lookIfDue() } }
        clock.tolerance = 30
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
        Task {
            try? await Task.sleep(for: .seconds(5))
            lookIfDue()
        }
    }

    /// Картка в панелі й крапка в рядку меню.
    var isOffered: Bool { release != nil && (stage != .waiting || laterUntil < Date()) }

    /// Уже завантажується чи встановлюється.
    var isBusy: Bool {
        switch stage {
        case .waiting, .failed: false
        case .downloading, .installing: true
        }
    }

    // MARK: Пошук

    /// Таймер не рахує час сну, тому вирішує час від останньої перевірки.
    func lookIfDue(after pause: TimeInterval = ReleaseFeed.pace) {
        guard looksByItself, Date().timeIntervalSince(lookedAt) >= pause else { return }
        look()
    }

    func look(byHand: Bool = false) {
        guard let sparkle, !sparkle.sessionInProgress, !isBusy else { return }
        answer = nil
        isLooking = byHand
        lookedAt = Date()
        if byHand { postpone(until: .distantPast) }
        sparkle.checkForUpdateInformation()
    }

    func later() { postpone(until: Date().addingTimeInterval(24 * 60 * 60)) }

    private func postpone(until date: Date) {
        laterUntil = date
        Self.save(date, Self.laterKey)
    }

    /// Вигадані дані для знімків не мають змінювати справжніх налаштувань.
    private static func save(_ value: Any, _ key: String) {
        if !CommandLine.arguments.contains("--demo") { UserDefaults.standard.set(value, forKey: key) }
    }

    // MARK: Встановлення

    func install() {
        guard let sparkle, release != nil, !isBusy else { return }
        stage = .downloading(nil)
        Task {
            // Може ще тривати пошук, а оновлення починається тільки після нього.
            for _ in 0..<180 where !sparkle.canCheckForUpdates { try? await Task.sleep(for: .milliseconds(500)) }
            if sparkle.canCheckForUpdates { sparkle.checkForUpdates() } else { stage = .failed("Не вдалося почати оновлення.") }
        }
    }

    private func found(_ item: SUAppcastItem) {
        let release = Release(version: item.displayVersionString, notes: item.itemDescription)
        self.release = release
        // Оновлення, яке не вдалося, пропонуємо знову під час наступної перевірки.
        if case .failed = stage { stage = .waiting }
        guard stage == .waiting else { return }
        // «Пізніше» стосується й оновлень без запитань.
        if installsByItself, laterUntil < Date(), !NSApp.isActive {
            install()
        } else if UserDefaults.standard.string(forKey: Self.toldKey) != release.version {
            UserDefaults.standard.set(release.version, forKey: Self.toldKey)
            Task { await notifier.deliver(release) }
        }
    }

    /// `--demo --update waiting|downloading|installing|failed`: так картку перевіряють на знімках.
    private func show(_ stage: String?) {
        guard let stage else { return }
        laterUntil = .distantPast
        release = Release(version: "2.0", notes: """
        - Графіки ще двох областей.
        - Панель відкривається вдвічі швидше.
        """)
        self.stage = switch stage {
        case "downloading": .downloading(0.42)
        case "installing": .installing
        case "failed": .failed("Немає інтернету.")
        default: .waiting
        }
    }
}

extension Updater: SPUUpdaterDelegate {
    func feedURLString(for updater: SPUUpdater) -> String? {
        // `--feed http://127.0.0.1…` перевіряє оновлення до публікації. Підпис у стрічки однаково має бути справжній.
        if let flag = CommandLine.arguments.firstIndex(of: "--feed"), let feed = CommandLine.arguments.dropFirst(flag + 1).first { return feed }
        let url = ReleaseFeed.url(lastCounted: UserDefaults.standard.object(forKey: Self.countedKey) as? Date, now: Date())
        isCounting = url == ReleaseFeed.ofRelease
        return url.absoluteString
    }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        if isCounting { UserDefaults.standard.set(Date(), forKey: Self.countedKey) }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { found(item) }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        if stage == .waiting { release = nil }
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) { AppDelegate.rememberWindow() }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        guard isLooking else { return }
        isLooking = false
        guard release == nil else { return }
        let isNewest = error == nil || (error as? NSError)?.code == Int(SUError.noUpdateError.rawValue)
        answer = isNewest ? "У вас найновіша версія." : "Не вдалося перевірити."
    }
}

extension Updater: SPUUserDriver {
    func show(_ request: SPUUpdatePermissionRequest) async -> SUUpdatePermissionResponse { SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false) }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState) async -> SPUUserUpdateChoice { stage == .waiting ? .dismiss : .install }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error) async {
        release = nil
        stage = .waiting
    }

    func showUpdaterError(_ error: any Error) async { stage = .failed(error.localizedDescription) }

    func showDownloadInitiated(cancellation: @escaping () -> Void) { (expected, received) = (0, 0) }
    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) { expected = length }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        if expected > 0 { stage = .downloading(min(1, Double(received) / Double(expected))) }
    }

    func showDownloadDidStartExtractingUpdate() { stage = .installing }
    func showExtractionReceivedProgress(_ progress: Double) {}
    func showReadyToInstallAndRelaunch() async -> SPUUserUpdateChoice { .install }
    func showInstallingUpdate(withApplicationTerminated isTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) { stage = .installing }
    func showUpdateInstalledAndRelaunched(_ isRelaunched: Bool) async {}
    func showUpdateInFocus() {}

    func dismissUpdateInstallation() {
        if case .failed = stage { return }
        stage = .waiting
    }
}
