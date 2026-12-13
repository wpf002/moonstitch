import SwiftUI

struct ReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var narrator = Narrator()

    @State private var story: StoryDTO
    @State private var page = 0
    @State private var autoTurn = false
    private let kid: Kid?
    private let personalizer: Personalizer

    init(story: StoryDTO, kid: Kid?) {
        _story = State(initialValue: story)
        self.kid = kid
        self.personalizer = Personalizer(kid: kid)
    }

    private var pages: [StoryPageDTO] { story.pages.sorted { $0.index < $1.index } }

    var body: some View {
        ZStack(alignment: .top) {
            NightBackground()
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { i, p in
                    PageView(page: p, text: personalizer.apply(p.text), title: i == 0 ? personalizer.apply(story.title) : nil)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            topBar
        }
        .safeAreaInset(edge: .bottom) { controls }
        .statusBarHidden()
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            narrator.onPageFinished = advance
        }
        .onDisappear {
            narrator.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: page) { _, newPage in
            // Keep reading when the listener swipes; follow along when narration turns the page.
            if autoTurn || narrator.isPlaying { narrator.play(personalizer.apply(pages[newPage].text)) }
            autoTurn = false
        }
        .task { await pollForPictures() }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).padding(12).background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Close")
            Spacer()
            Text("\(page + 1) of \(pages.count)")
                .font(Typeface.ui(.footnote, weight: .medium))
                .foregroundStyle(Palette.haze)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var controls: some View {
        HStack(spacing: 28) {
            Button { page = max(0, page - 1) } label: { Image(systemName: "chevron.left") }
                .disabled(page == 0)
                .accessibilityLabel("Previous Page")
            Button {
                if narrator.isPlaying { narrator.stop() } else { narrator.play(personalizer.apply(pages[page].text)) }
            } label: {
                Image(systemName: narrator.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .foregroundStyle(Palette.night)
                    .frame(width: 64, height: 64)
                    .background(Palette.lamp, in: Circle())
            }
            .accessibilityLabel(narrator.isPlaying ? "Pause Reading" : "Read Aloud")
            Button { page = min(pages.count - 1, page + 1) } label: { Image(systemName: "chevron.right") }
                .disabled(page >= pages.count - 1)
                .accessibilityLabel("Next Page")
        }
        .font(.title3.weight(.semibold))
        .foregroundStyle(Palette.moon)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
    }

    private func advance() {
        guard page < pages.count - 1 else { return } // story's over: stay on the last page
        autoTurn = true
        withAnimation(.easeInOut(duration: 0.6)) { page += 1 }
    }

    /// Pictures are drawn after the text. Refresh until none are pending (gives up after ~3 minutes).
    private func pollForPictures() async {
        for _ in 0..<45 {
            guard story.pages.contains(where: \.isWaitingForImage) else { return }
            try? await Task.sleep(for: .seconds(4))
            if Task.isCancelled { return }
            if let fresh = try? await APIClient.shared.story(id: story.id) { story = fresh }
        }
    }
}

private struct PageView: View {
    let page: StoryPageDTO
    let text: String
    let title: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Picture(page: page)
                if let title {
                    Text(title).font(Typeface.title(30)).foregroundStyle(Palette.lamp)
                }
                Text(text)
                    .font(Typeface.story(22))
                    .lineSpacing(9)
                    .foregroundStyle(Palette.moon)
            }
            .padding(.horizontal, 24)
            .padding(.top, 64)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }
}

private struct Picture: View {
    let page: StoryPageDTO

    var body: some View {
        switch page.imageStatus {
        case "READY":
            if let url = page.imageUrl {
                RemoteImage(path: url).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 22))
            }
        case "PENDING":
            RoundedRectangle(cornerRadius: 22)
                .fill(Palette.dusk)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Painting the picture…").font(Typeface.ui(.footnote)).foregroundStyle(Palette.haze)
                    }
                }
        default:
            EmptyView()
        }
    }
}

struct RemoteImage: View {
    let path: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Palette.dusk
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            }
        }
        .task(id: path) {
            guard let data = try? await APIClient.shared.image(path: path), let ui = UIImage(data: data) else { return }
            withAnimation(.easeIn(duration: 0.3)) { image = ui }
        }
    }
}
