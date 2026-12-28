import AppKit
import UserNotifications

/// Сповіщення про нову версію. Дозволу на сповіщення заради нього не просимо: він потрібен нагадуванням про світло,
/// а про оновлення й так скажуть картка в панелі та крапка в рядку меню.
@MainActor
final class UpdateNotifier: NSObject {
    static let id = "update"

    /// Що робить клацання по сповіщенню. Воно може й запустити програму; тоді чекає, поки буде що робити.
    var openPanel: (() -> Void)? {
        didSet {
            if isClicked { openPanel?() }
            isClicked = false
        }
    }
    private var isClicked = false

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
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier, response.notification.request.identifier == Self.id else { return }
        if let openPanel { openPanel() } else { isClicked = true }
    }
}
