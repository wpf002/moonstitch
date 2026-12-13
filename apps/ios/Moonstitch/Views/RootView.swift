import SwiftData
import SwiftUI

struct RootView: View {
    @Query(sort: \Kid.createdAt) private var kids: [Kid]

    var body: some View {
        if kids.isEmpty {
            WelcomeView()
        } else {
            TabView {
                TonightView()
                    .tabItem { Label("Tonight", systemImage: "moon.stars.fill") }
                LibraryView()
                    .tabItem { Label("Library", systemImage: "books.vertical.fill") }
                KidsView()
                    .tabItem { Label("Kids", systemImage: "person.2.fill") }
            }
        }
    }
}

struct WelcomeView: View {
    @State private var addingKid = false

    var body: some View {
        ZStack {
            NightBackground()
            VStack(alignment: .leading, spacing: 18) {
                Spacer()
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Palette.lamp)
                Text("Moonstitch")
                    .font(Typeface.title(44))
                    .foregroundStyle(Palette.moon)
                Text("A new story every night, starring your kid. Their name stays on this phone.")
                    .font(Typeface.ui(.title3))
                    .foregroundStyle(Palette.haze)
                Spacer()
                Button("Add Your Kid") { addingKid = true }
                    .buttonStyle(LampButtonStyle())
            }
            .padding(28)
        }
        .sheet(isPresented: $addingKid) { KidEditorView(kid: nil) }
    }
}
