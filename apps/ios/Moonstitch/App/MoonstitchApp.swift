import SwiftData
import SwiftUI

@main
struct MoonstitchApp: App {
    @State private var account = Account()

    init() {
        Chrome.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(account)
                .preferredColorScheme(.dark)
                .tint(Palette.lamp)
        }
        .modelContainer(for: [Kid.self, SavedStory.self])
    }
}
