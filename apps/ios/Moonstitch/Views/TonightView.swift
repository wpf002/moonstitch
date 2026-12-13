import SwiftData
import SwiftUI

struct TonightView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Kid.createdAt) private var kids: [Kid]

    @State private var kidId: UUID?
    @State private var theme: Theme = .space
    @State private var mood: Mood = .calm
    @State private var length: StoryLength = .medium
    @State private var writing = false
    @State private var error: String?
    @State private var me: MeDTO?
    @State private var opened: OpenedStory?

    private var kid: Kid? { kids.first { $0.id == kidId } ?? kids.first }

    var body: some View {
        NavigationStack {
            ZStack {
                NightBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        header
                        if kids.count > 1 { kidPicker }
                        themeGrid
                        section("Mood") {
                            HStack { ForEach(Mood.allCases) { m in Chip(label: m.label, selected: mood == m) { mood = m } } }
                        }
                        section("Length") {
                            HStack { ForEach(StoryLength.allCases) { l in Chip(label: l.label, selected: length == l) { length = l } } }
                        }
                        if let error {
                            Text(error).font(Typeface.ui(.callout)).foregroundStyle(Palette.ember)
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 90)
                }
                VStack {
                    Spacer()
                    writeButton.padding(.horizontal, 20).padding(.bottom, 12)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task { me = try? await APIClient.shared.me() }
            .fullScreenCover(item: $opened) { open in
                ReaderView(story: open.story, kid: open.kid)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tonight").font(Typeface.title(36)).foregroundStyle(Palette.moon)
            if let kid {
                Text("A story for \(kid.name)").font(Typeface.ui(.title3)).foregroundStyle(Palette.haze)
            }
        }
        .padding(.top, 12)
    }

    private var kidPicker: some View {
        section("For") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(kids) { k in Chip(label: k.name, selected: k.id == kid?.id) { kidId = k.id } }
                }
            }
        }
    }

    private var themeGrid: some View {
        section("About") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                ForEach(Theme.allCases) { t in
                    Button { theme = t } label: {
                        VStack(spacing: 8) {
                            Image(systemName: t.symbol).font(.title2)
                            Text(t.label).font(Typeface.ui(.footnote, weight: .medium))
                        }
                        .frame(maxWidth: .infinity, minHeight: 78)
                        .foregroundStyle(theme == t ? Palette.night : Palette.moon)
                        .background(theme == t ? Palette.lamp : Palette.dusk, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(theme == t ? .isSelected : [])
                }
            }
        }
    }

    private var writeButton: some View {
        VStack(spacing: 8) {
            Button {
                Task { await write() }
            } label: {
                if writing {
                    HStack(spacing: 10) { ProgressView().tint(Palette.night); Text("Writing…") }
                } else {
                    Text("Write Tonight's Story")
                }
            }
            .buttonStyle(LampButtonStyle())
            .disabled(writing || kid == nil || me?.remaining == 0)

            if let me {
                Text(me.remaining == 0 ? "That's tonight's stories. More tomorrow." : "\(me.remaining) left today")
                    .font(Typeface.ui(.caption))
                    .foregroundStyle(Palette.haze)
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(Typeface.ui(.caption, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(Palette.haze)
            content()
        }
    }

    private func write() async {
        guard let kid else { return }
        writing = true
        error = nil
        defer { writing = false }
        let request = StoryRequest(
            ageYears: kid.ageYears,
            pronoun: kid.pronoun.rawValue,
            theme: theme.rawValue,
            mood: mood.rawValue,
            lengthMinutes: length.rawValue,
            interests: kid.interests,
            sidekickKind: kid.hasSidekick ? kid.sidekickKind : nil
        )
        do {
            let story = try await APIClient.shared.createStory(request)
            context.insert(SavedStory(storyId: story.id, kidId: kid.id))
            opened = OpenedStory(story: story, kid: kid)
            me = try? await APIClient.shared.me()
        } catch {
            self.error = error.localizedDescription
            if (error as? APIError)?.isDailyLimit == true { me = try? await APIClient.shared.me() }
        }
    }
}

struct OpenedStory: Identifiable {
    let story: StoryDTO
    let kid: Kid?
    var id: String { story.id }
}
