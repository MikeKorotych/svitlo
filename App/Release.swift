import Foundation

/// Що відомо про версію, новішу за цю.
struct Release: Equatable {
    var version: String
    /// Що змінилося: по рядку на кожну зміну.
    var news: [String]

    /// Новинами вважаються лише пункти списку з `notes/<версія>.md`.
    init(version: String, notes: String?) {
        self.version = version
        news = (notes ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
    }
}

/// Де програма шукає нові версії. За обома адресами лежить той самий підписаний файл.
///
/// GitHub рахує, скільки разів брали файл релізу. Перша перевірка за день іде туди, тож кількість живих копій можна оцінити,
/// хоча програма нічого про себе не повідомляє. Решта перевірок бере файл із репозиторію.
enum ReleaseFeed {
    static let ofRelease = URL(string: "https://github.com/MikeKorotych/svitlo/releases/latest/download/appcast.xml")!
    static let ofRepository = URL(string: "https://raw.githubusercontent.com/MikeKorotych/svitlo/main/appcast.xml")!
    /// Як часто шукати.
    static let pace: TimeInterval = 60 * 60

    static func url(lastCounted: Date?, now: Date, calendar: Calendar = .current) -> URL {
        lastCounted.map { calendar.isDate($0, inSameDayAs: now) } == true ? ofRepository : ofRelease
    }
}
