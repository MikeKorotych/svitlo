import AppKit
import UserNotifications

/// Сповіщення про нову версію й клацання по будь-якому сповіщенню. Дозволу заради оновлень не просимо: він потрібен новинам про світло,
/// а про нову версію й так скажуть картка в панелі та крапка в рядку меню.
@MainActor
final class UpdateNotifier: NSObject {
    static let id = "update"

    enum Subject { case release, place(UUID) }

    /// Що робить клацання по сповіщенню. Воно може й запустити програму; тоді чекає, поки буде що робити.
    var open: ((Subject) -> Void)? {
        didSet {
            if let clicked { open?(clicked) }
            clicked = nil
        }
    }
    private var clicked: Subject?

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func deliver(_ release: Release) async {
        let content = UNMutableNotificationContent()
        content.title = "Вийшло «Світло» \(release.version)"
        content.body = release.news.first ?? "Натисніть, щоб оновити."
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.id, content: content, trigger: nil))
    }
}

extension UpdateNotifier: @preconcurrency UNUserNotificationCenterDelegate {
    /// Без цього нагадування не показуються, поки відкрите вікно програми.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let request = response.notification.request
        guard let subject = request.identifier == Self.id ? .release : UUID(uuidString: request.content.threadIdentifier).map(Subject.place) else { return }
        if let open { open(subject) } else { clicked = subject }
    }
}
