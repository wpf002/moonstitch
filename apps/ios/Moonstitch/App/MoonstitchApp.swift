import SwiftData
import SwiftUI

@main
struct MoonstitchApp: App {
    @State private var account: Account
    @State private var store: PlusStore

    init() {
        Chrome.configure()
        let account = Account()
        _account = State(initialValue: account)
        _store = State(initialValue: PlusStore(account: account))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(account)
                .environment(store)
                .task { await store.start() }
                .preferredColorScheme(.dark)
                .tint(Palette.lamp)
        }
        .modelContainer(for: [Kid.self, SavedStory.self])
    }
}
