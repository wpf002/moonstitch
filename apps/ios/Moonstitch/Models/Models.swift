import Foundation
import SwiftData

/// A child profile. Lives only on this phone: the server never sees the name.
@Model
final class Kid {
    @Attribute(.unique) var id: UUID
    var name: String
    var ageYears: Int
    var pronounRaw: String
    var interests: [String]
    var sidekickKind: String?
    var sidekickName: String?
    var createdAt: Date

    init(name: String, ageYears: Int, pronoun: Pronoun, interests: [String] = [],
         sidekickKind: String? = nil, sidekickName: String? = nil) {
        self.id = UUID()
        self.name = name
        self.ageYears = ageYears
        self.pronounRaw = pronoun.rawValue
        self.interests = interests
        self.sidekickKind = sidekickKind
        self.sidekickName = sidekickName
        self.createdAt = .now
    }

    var pronoun: Pronoun {
        get { Pronoun(rawValue: pronounRaw) ?? .they }
        set { pronounRaw = newValue.rawValue }
    }

    var hasSidekick: Bool { !(sidekickKind ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
}

/// Which kid a server story belongs to, so the library can fill in the right name.
@Model
final class SavedStory {
    @Attribute(.unique) var storyId: String
    var kidId: UUID
    var createdAt: Date
    /// Where reading stopped, so the story reopens there.
    var lastPage: Int = 0

    init(storyId: String, kidId: UUID, createdAt: Date = .now) {
        self.storyId = storyId
        self.kidId = kidId
        self.createdAt = createdAt
    }
}

enum Pronoun: String, CaseIterable, Identifiable, Codable {
    case she, he, they
    var id: String { rawValue }
    var label: String {
        switch self {
        case .she: "She / Her"
        case .he: "He / Him"
        case .they: "They / Them"
        }
    }
}

enum Theme: String, CaseIterable, Identifiable, Codable {
    case space, ocean, forest, dinosaurs, castles, farm, trains, weather, bugs, snow
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .space: "moon.stars"
        case .ocean: "water.waves"
        case .forest: "tree"
        case .dinosaurs: "lizard"
        case .castles: "building.columns"
        case .farm: "carrot"
        case .trains: "tram"
        case .weather: "cloud.rainbow.half"
        case .bugs: "ladybug"
        case .snow: "snowflake"
        }
    }
}

enum Mood: String, CaseIterable, Identifiable, Codable {
    case calm, silly, brave, magical
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum StoryLength: Int, CaseIterable, Identifiable, Codable {
    case short = 3, medium = 5, long = 10
    var id: Int { rawValue }
    var label: String { "\(rawValue) Min" }
}

/// Same rule the server enforces: plain words only, 2–30 characters.
enum InputRules {
    static func isPlainWords(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard (2...30).contains(t.count), let first = t.unicodeScalars.first,
              CharacterSet.letters.contains(first) else { return false }
        let allowed = CharacterSet.letters.union(CharacterSet(charactersIn: " '-"))
        return t.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
