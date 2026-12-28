import Foundation

enum AppLinks {
    static let project = URL(string: "https://github.com/MikeKorotych/svitlo")!
    static let releases = URL(string: "https://github.com/MikeKorotych/svitlo/releases/latest")!
    static let support = URL(string: "https://github.com/MikeKorotych/svitlo/issues")!
    static let privacy = URL(string: "https://github.com/MikeKorotych/svitlo#приватність".addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed.union(["#"]))!)!
    static let sources = URL(string: "https://github.com/MikeKorotych/svitlo#джерела-даних".addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed.union(["#"]))!)!
    /// Чат автора OE_OUTAGE_DATA для повідомлень про помилки в графіках (умова дозволу на дані).
    static let outageChat = URL(string: "https://t.me/OUTAGE_CHAT")!
}
