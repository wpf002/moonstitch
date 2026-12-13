import Foundation

/// Fills the server's placeholders with names that never leave the phone.
struct Personalizer {
    static let hero = "{{HERO}}"
    static let sidekick = "{{SIDEKICK}}"

    let heroName: String
    let sidekickName: String?
    let sidekickKind: String?

    init(heroName: String, sidekickName: String? = nil, sidekickKind: String? = nil) {
        self.heroName = heroName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sidekickName = sidekickName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sidekickKind = sidekickKind?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    init(kid: Kid?) {
        self.init(heroName: kid?.name ?? "", sidekickName: kid?.sidekickName, sidekickKind: kid?.sidekickKind)
    }

    func apply(_ text: String) -> String {
        let hero = heroName.isEmpty ? "Little One" : heroName
        let sidekick: String
        if let name = sidekickName, !name.isEmpty {
            sidekick = name
        } else if let kind = sidekickKind, let last = kind.split(separator: " ").last {
            sidekick = last.capitalized // "stuffed bunny" -> "Bunny"
        } else {
            sidekick = "Buddy"
        }
        return text
            .replacingOccurrences(of: Self.hero, with: hero)
            .replacingOccurrences(of: Self.sidekick, with: sidekick)
    }
}
