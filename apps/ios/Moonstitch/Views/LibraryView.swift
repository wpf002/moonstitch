import SwiftData
import SwiftUI

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Environment(Account.self) private var account
    @Query private var kids: [Kid]
    @Query private var saved: [SavedStory]

    @State private var stories: [StorySummaryDTO] = []
    @State private var loading = true
    @State private var error: String?
    @State private var opened: OpenedStory?
    @State private var opening: String?
    @State private var showingPlus = false

    private var latest: StorySummaryDTO? { stories.first }
    private var earlier: [StorySummaryDTO] { Array(stories.dropFirst()) }

    var body: some View {
        NavigationStack {
            List {
                if let latest {
                    Section {
                        Button { Task { await open(latest) } } label: { LatestCard(story: latest, title: title(for: latest), date: date(latest.createdAt), opening: opening == latest.id) }
                            .buttonStyle(PressableStyle())
                            .listRowInsets(EdgeInsets(top: Space.s, leading: Space.screen, bottom: Space.s, trailing: Space.screen))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .swipeActions { deleteAction(latest) }
                    } header: {
                        SectionLabel("Latest")
                    }
                }
                if !earlier.isEmpty {
                    Section {
                        ForEach(earlier) { s in
                            Button { Task { await open(s) } } label: { row(s) }
                                .buttonStyle(PressableStyle())
                                .listRowInsets(EdgeInsets(top: Space.xs, leading: Space.screen, bottom: Space.xs, trailing: Space.screen))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .swipeActions { deleteAction(s) }
                        }
                    } header: {
                        SectionLabel("Earlier")
                    }
                }
                if let limit = account.me?.libraryLimit, !account.isPlus, stories.count >= limit {
                    PlusLink("Free Keeps the Last \(limit) Stories") { showingPlus = true }
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .padding(.vertical, Space.m)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(NightBackground())
            .overlay { emptyState }
            .safeAreaInset(edge: .bottom) { errorBanner }
            .navigationTitle("Library")
            .sheet(isPresented: $showingPlus) { PlusView() }
            .refreshable { await load() }
            .task { await load() }
            .fullScreenCover(item: $opened, onDismiss: { Task { await load() } }) {
                ReaderView(story: $0.story, kid: $0.kid)
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if loading && stories.isEmpty {
            ProgressView().tint(Palette.lamp)
        } else if let error, stories.isEmpty {
            ContentUnavailableView {
                Label("Can't Reach the Library", systemImage: "wifi.slash")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again") { Task { await load() } }
                    .font(Typeface.ui(.callout, weight: .semibold))
            }
        } else if stories.isEmpty {
            ContentUnavailableView("No Stories Yet", systemImage: "book.closed",
                                   description: Text("Tonight's story lands here."))
        }
    }

    @ViewBuilder private var errorBanner: some View {
        if let error, !stories.isEmpty {
            Text(error)
                .font(Typeface.ui(.footnote, weight: .medium))
                .foregroundStyle(Palette.ember)
                .padding(Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: Radius.small, fill: Palette.night, thread: Palette.ember.opacity(0.4))
                .padding(.horizontal, Space.screen)
                .padding(.bottom, Space.s)
                .onTapGesture { self.error = nil }
        }
    }

    private func deleteAction(_ s: StorySummaryDTO) -> some View {
        Button(role: .destructive) { Task { await delete(s) } } label: { Label("Delete", systemImage: "trash") }
            .tint(Palette.ember)
    }

    private func row(_ s: StorySummaryDTO) -> some View {
        HStack(spacing: Space.l) {
            Cover(story: s)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title(for: s))
                    .font(Typeface.title(18))
                    .foregroundStyle(Palette.moon)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(Theme(rawValue: s.theme)?.label ?? s.theme) · \(date(s.createdAt))")
                    .font(Typeface.ui(.caption, weight: .medium))
                    .foregroundStyle(Palette.haze)
            }
            Spacer(minLength: 0)
            if opening == s.id {
                ProgressView().tint(Palette.lamp)
            } else {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.haze)
            }
        }
        .padding(Space.m)
        .card(radius: 18)
    }

    private func title(for s: StorySummaryDTO) -> String {
        Personalizer(kid: kid(for: s.id)).apply(s.title)
    }

    private func kid(for storyId: String) -> Kid? {
        guard let link = saved.first(where: { $0.storyId == storyId }) else { return kids.first }
        return kids.first { $0.id == link.kidId }
    }

    private func date(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: iso) else { return "" }
        return d.formatted(.relative(presentation: .named)).capitalized
    }

    private func load() async {
        loading = true
        defer { loading = false }
        async let plan: Void = account.refresh()
        do {
            stories = try await APIClient.shared.stories()
            error = nil
            await StoryShelf.shared.keepOnly(ids: Set(stories.map(\.id)))
        } catch {
            let kept = await StoryShelf.shared.summaries()
            if kept.isEmpty {
                self.error = error.localizedDescription
            } else {
                stories = kept
                self.error = "Offline. Showing Saved Stories."
            }
        }
        await plan
    }

    private func open(_ s: StorySummaryDTO) async {
        opening = s.id
        defer { opening = nil }
        do {
            let story = try await APIClient.shared.story(id: s.id)
            opened = OpenedStory(story: story, kid: kid(for: s.id))
        } catch {
            if let kept = await StoryShelf.shared.story(id: s.id) {
                opened = OpenedStory(story: kept, kid: kid(for: s.id))
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    /// Removes the row at once and puts it back if the server refuses.
    private func delete(_ s: StorySummaryDTO) async {
        guard let index = stories.firstIndex(of: s) else { return }
        withAnimation { _ = stories.remove(at: index) }
        do {
            try await APIClient.shared.deleteStory(id: s.id)
            await StoryShelf.shared.remove(id: s.id)
            if let link = saved.first(where: { $0.storyId == s.id }) { context.delete(link) }
        } catch {
            withAnimation { stories.insert(s, at: min(index, stories.count)) }
            self.error = "Couldn't delete that story. \(error.localizedDescription)"
        }
    }
}

private struct Cover: View {
    let story: StorySummaryDTO
    var symbolSize: CGFloat = 24

    var body: some View {
        if let cover = story.coverUrl {
            ZStack {
                Palette.dusk
                RemoteImage(path: cover)
            }
        } else {
            ZStack {
                LinearGradient(colors: [Palette.dusk, Palette.night], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Palette.lamp.opacity(0.25), .clear], center: .center, startRadius: 2, endRadius: 80)
                Image(systemName: Theme(rawValue: story.theme)?.symbol ?? "moon.stars")
                    .font(.system(size: symbolSize, weight: .light))
                    .foregroundStyle(Palette.moon)
            }
            .accessibilityHidden(true)
        }
    }
}

private struct LatestCard: View {
    let story: StorySummaryDTO
    let title: String
    let date: String
    let opening: Bool

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.art, style: .continuous) }

    var body: some View {
        Color.clear
            .aspectRatio(1.25, contentMode: .fit)
            .overlay { Cover(story: story, symbolSize: 72) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(date.uppercased())
                        .font(Typeface.ui(.caption, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Palette.lamp)
                    Text(title)
                        .font(Typeface.title(26))
                        .foregroundStyle(Palette.moon)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                }
                .padding(Space.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(colors: [Palette.abyss.opacity(0), Palette.abyss.opacity(0.92)],
                                   startPoint: .top, endPoint: .bottom)
                )
            }
            .overlay {
                if opening { ProgressView().tint(Palette.lamp).controlSize(.large) }
            }
            .clipShape(shape)
            .stitched(shape, color: Palette.moon.opacity(0.3), inset: 7)
            .shadow(color: Palette.ink.opacity(0.6), radius: 1, y: 1)
            .shadow(color: Palette.ink.opacity(0.5), radius: 24, y: 12)
            .accessibilityElement(children: .combine)
    }
}
