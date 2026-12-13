import SwiftData
import SwiftUI

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query private var kids: [Kid]
    @Query private var saved: [SavedStory]

    @State private var stories: [StorySummaryDTO] = []
    @State private var loading = true
    @State private var error: String?
    @State private var opened: OpenedStory?

    var body: some View {
        NavigationStack {
            List {
                ForEach(stories) { s in
                    Button { Task { await open(s) } } label: { row(s) }
                        .listRowBackground(Palette.dusk)
                }
                .onDelete { offsets in
                    let doomed = offsets.map { stories[$0] }
                    stories.remove(atOffsets: offsets)
                    Task { await delete(doomed) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(NightBackground())
            .overlay { emptyState }
            .navigationTitle("Library")
            .refreshable { await load() }
            .task { await load() }
            .fullScreenCover(item: $opened) { ReaderView(story: $0.story, kid: $0.kid) }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if loading && stories.isEmpty {
            ProgressView()
        } else if let error, stories.isEmpty {
            ContentUnavailableView("Can't Reach the Library", systemImage: "wifi.slash", description: Text(error))
        } else if stories.isEmpty {
            ContentUnavailableView("No Stories Yet", systemImage: "book.closed",
                                   description: Text("Tonight's story lands here once it's written."))
        }
    }

    private func row(_ s: StorySummaryDTO) -> some View {
        HStack(spacing: 14) {
            Group {
                if let cover = s.coverUrl {
                    RemoteImage(path: cover)
                } else {
                    ZStack {
                        Palette.night
                        Image(systemName: Theme(rawValue: s.theme)?.symbol ?? "moon.stars").foregroundStyle(Palette.lamp)
                    }
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text(Personalizer(kid: kid(for: s.id)).apply(s.title))
                    .font(Typeface.ui(.headline, weight: .semibold))
                    .foregroundStyle(Palette.moon)
                    .lineLimit(2)
                Text(date(s.createdAt)).font(Typeface.ui(.caption)).foregroundStyle(Palette.haze)
            }
        }
        .padding(.vertical, 4)
    }

    private func kid(for storyId: String) -> Kid? {
        guard let link = saved.first(where: { $0.storyId == storyId }) else { return kids.first }
        return kids.first { $0.id == link.kidId }
    }

    private func date(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: iso) else { return "" }
        return d.formatted(.relative(presentation: .named))
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            stories = try await APIClient.shared.stories()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func open(_ s: StorySummaryDTO) async {
        do {
            let story = try await APIClient.shared.story(id: s.id)
            opened = OpenedStory(story: story, kid: kid(for: s.id))
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete(_ doomed: [StorySummaryDTO]) async {
        for s in doomed {
            try? await APIClient.shared.deleteStory(id: s.id)
            if let link = saved.first(where: { $0.storyId == s.id }) { context.delete(link) }
        }
    }
}
