import SwiftData
import SwiftUI

@main
struct MoonstitchApp: App {
    init() {
        Chrome.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .tint(Palette.lamp)
        }
        .modelContainer(for: [Kid.self, SavedStory.self])
    }
}
