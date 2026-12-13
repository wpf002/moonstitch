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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var addingKid = false
    @State private var shown = false

    var body: some View {
        ZStack {
            NightBackground()
            VStack(alignment: .leading, spacing: 0) {
                Spacer()
                MoonMark(size: 132)
                    .frame(maxWidth: .infinity)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.92)
                    .opacity(shown ? 1 : 0)
                Spacer()
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Moonstitch")
                        .font(Typeface.title(48))
                        .foregroundStyle(Palette.moon)
                    Text("A new story every night, starring your kid.")
                        .font(Typeface.story(22))
                        .foregroundStyle(Palette.moon.opacity(0.82))
                        .lineSpacing(4)
                    Label("Their Name Stays on This Phone", systemImage: "lock.fill")
                        .font(Typeface.ui(.footnote, weight: .medium))
                        .foregroundStyle(Palette.haze)
                        .padding(.top, Space.xs)
                }
                .opacity(shown ? 1 : 0)
                .padding(.bottom, Space.xxl)

                Button("Add Your Kid") { addingKid = true }
                    .buttonStyle(LampButtonStyle())
            }
            .padding(.horizontal, 28)
            .padding(.bottom, Space.l)
            .frame(maxWidth: 560)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { shown = true }
        }
        .sheet(isPresented: $addingKid) { KidEditorView(kid: nil) }
    }
}
