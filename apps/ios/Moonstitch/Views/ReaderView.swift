import os
import SwiftData
import SwiftUI

struct ReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var narrator = Narrator()

    @State private var story: StoryDTO
    @State private var page = 0
    @State private var autoTurn = false
    @State private var choosingVoice = false
    @State private var reporting = false
    @State private var sleepTimer: SleepTimer = .off
    @State private var lightsOff = false
    @State private var nowPlaying = NowPlaying()
    @State private var reportError: String?
    @State private var revealed = false
    private let kid: Kid?
    private let personalizer: Personalizer

    private static let log = Logger(subsystem: "com.fotiventures.moonstitch", category: "reader")
    private static let pollAttempts = 45
    private static let pollInterval = Duration.seconds(4)
    private static let revealSeconds = 0.6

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
                    PageView(
                        page: p,
                        theme: Theme(rawValue: story.theme),
                        text: personalizer.apply(p.text),
                        title: i == 0 ? personalizer.apply(story.title) : nil,
                        ending: i == pages.count - 1 ? kid?.name : nil
                    )
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .opacity(revealed ? 1 : 0)

            topBar
        }
        .safeAreaInset(edge: .bottom) { controls.opacity(revealed ? 1 : 0) }
        .overlay {
            if lightsOff {
                LightsOffView(isPlaying: narrator.isPlaying) { withAnimation(.easeOut(duration: 0.3)) { lightsOff = false } }
                    .transition(.opacity)
            }
        }
        .statusBarHidden()
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            narrator.onPageFinished = advance
            page = resumePage()
            cueNextPage()
            nowPlaying.attach(play: playCurrentPage, pause: narrator.stop, toggle: togglePlayback)
            withAnimation(reduceMotion ? nil : .easeOut(duration: Self.revealSeconds)) { revealed = true }
        }
        .onDisappear {
            narrator.stop()
            nowPlaying.detach()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        // With the lights off the phone may lock; narration carries on and the lock screen can pause it.
        .onChange(of: lightsOff) { _, off in UIApplication.shared.isIdleTimerDisabled = !off }
        .onChange(of: narrator.isPlaying) { updateNowPlaying() }
        .task(id: sleepTimer) {
            guard let duration = sleepTimer.duration else { return }
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            narrator.stop()
            sleepTimer = .off
        }
        .onChange(of: page) { _, newPage in
            rememberPage(newPage)
            updateNowPlaying()
            // Keep reading when the listener swipes; follow along when narration turns the page.
            if autoTurn || narrator.isPlaying { narrator.play(personalizer.apply(pages[newPage].text)) }
            autoTurn = false
            cueNextPage()
        }
        .task {
            await keepOffline()
            await pollForPictures()
            await keepOffline()
        }
        .sheet(isPresented: $choosingVoice) { VoicePickerView(narrator: narrator, heroName: kid?.name ?? "") }
        .confirmationDialog("Report Story", isPresented: $reporting, titleVisibility: .visible) {
            ForEach(ReportReason.allCases) { reason in
                Button(reason.label) { Task { await report(reason) } }
            }
        } message: {
            Text("It leaves your Library and goes to us for review.")
        }
        .alert("Couldn't Send Report", isPresented: Binding(get: { reportError != nil }, set: { if !$0 { reportError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(reportError ?? "")
        }
    }

    private func playCurrentPage() {
        narrator.play(personalizer.apply(pages[page].text))
        cueNextPage()
    }

    /// While reading, the next page's opening is prepared; while paused, this page's is.
    private func cueNextPage() {
        let target = narrator.isPlaying ? page + 1 : page
        guard pages.indices.contains(target) else { return }
        narrator.cue(personalizer.apply(pages[target].text))
    }

    private func togglePlayback() {
        if narrator.isPlaying { narrator.stop() } else { playCurrentPage() }
    }

    private func updateNowPlaying() {
        nowPlaying.update(title: personalizer.apply(story.title), page: page, pageCount: pages.count,
                          isPlaying: narrator.isPlaying)
    }

    private func savedLink() -> SavedStory? {
        let id = story.id
        let match = FetchDescriptor<SavedStory>(predicate: #Predicate { $0.storyId == id })
        return try? context.fetch(match).first
    }

    /// Saved right away: autosave can be lost if the app is closed mid-story.
    private func rememberPage(_ newPage: Int) {
        guard let link = savedLink(), link.lastPage != newPage else { return }
        link.lastPage = newPage
        do {
            try context.save()
        } catch {
            Self.log.error("couldn't save the page: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// A finished story starts over; an unfinished one opens where reading stopped.
    private func resumePage() -> Int {
        guard let last = savedLink()?.lastPage, last < pages.count - 1 else { return 0 }
        return last
    }

    private func keepOffline() async {
        await StoryShelf.shared.keep(story) { try await APIClient.shared.image(path: $0) }
    }

    private func report(_ reason: ReportReason) async {
        do {
            try await APIClient.shared.reportStory(id: story.id, reason: reason)
            await StoryShelf.shared.remove(id: story.id)
            dismiss()
        } catch {
            reportError = error.localizedDescription
        }
    }

    private var topBar: some View {
        HStack(spacing: Space.l) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Palette.moon)
                    .frame(width: 44, height: 44)
                    .background(Palette.dusk.opacity(0.85), in: Circle())
                    .stitched(Circle(), inset: 3)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Close")

            PageProgress(current: page, total: pages.count)

            Menu {
                Button { narrator.stop(); choosingVoice = true } label: { Label("Voice", systemImage: "waveform") }
                Picker(selection: $sleepTimer) {
                    ForEach(SleepTimer.allCases) { Text($0.label).tag($0) }
                } label: {
                    Label("Sleep Timer", systemImage: "timer")
                }
                .pickerStyle(.menu)
                Button { withAnimation(.easeIn(duration: 0.4)) { lightsOff = true } } label: {
                    Label("Lights Off", systemImage: "moon.zzz")
                }
                Button(role: .destructive) { narrator.stop(); reporting = true } label: {
                    Label("Report Story", systemImage: "flag")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Palette.moon)
                    .frame(width: 44, height: 44)
                    .background(Palette.dusk.opacity(0.85), in: Circle())
                    .stitched(Circle(), inset: 3)
            }
            .accessibilityLabel("Story Options")
        }
        .padding(.horizontal, Space.screen)
        .padding(.top, Space.s)
    }

    private var controls: some View {
        HStack(spacing: Space.xxl) {
            turnButton("chevron.left", label: "Previous Page", disabled: page == 0) { page = max(0, page - 1) }

            Button {
                togglePlayback()
            } label: {
                Image(systemName: narrator.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(Palette.night)
                    .frame(width: 72, height: 72)
                    .background(Palette.lamp, in: Circle())
                    .stitched(Circle(), color: Palette.night.opacity(0.3), inset: 5)
                    .background { ListeningRing(active: narrator.isPlaying && !reduceMotion) }
                    .shadow(color: Palette.lamp.opacity(0.4), radius: 20, y: 6)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(narrator.isPlaying ? "Pause Reading" : "Read Aloud")

            turnButton("chevron.right", label: "Next Page", disabled: page >= pages.count - 1) {
                page = min(pages.count - 1, page + 1)
            }
        }
        .padding(.top, Space.l)
        .padding(.bottom, Space.s)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [Palette.abyss.opacity(0), Palette.abyss], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
    }

    private func turnButton(_ symbol: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.moon)
                .frame(width: 52, height: 52)
                .background(Palette.dusk.opacity(0.7), in: Circle())
                .stitched(Circle(), inset: 3)
        }
        .buttonStyle(PressableStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
    }

    private func advance() {
        guard page < pages.count - 1 else { return } // story's over: stay on the last page
        autoTurn = true
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { page += 1 }
    }

    /// Pictures are drawn after the text. Refresh until none are pending (gives up after ~3 minutes).
    private func pollForPictures() async {
        for _ in 0..<Self.pollAttempts {
            guard story.pages.contains(where: \.isWaitingForImage) else { return }
            try? await Task.sleep(for: Self.pollInterval)
            if Task.isCancelled { return }
            if let fresh = try? await APIClient.shared.story(id: story.id) { story = fresh }
        }
    }
}

/// One stitched segment per page; the read ones are lamp-lit.
private struct PageProgress: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? Palette.lamp : Palette.moon.opacity(0.18))
                    .frame(height: 4)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: current)
        .accessibilityElement()
        .accessibilityLabel("Page")
        .accessibilityValue("\(current + 1) of \(total)")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A soft ring that breathes around the play button while the story is read aloud.
private struct ListeningRing: View {
    let active: Bool
    @State private var expanded = false

    var body: some View {
        Circle()
            .stroke(Palette.lamp.opacity(expanded ? 0 : 0.5), lineWidth: 2)
            .scaleEffect(expanded ? 1.45 : 1)
            .opacity(active ? 1 : 0)
            .onChange(of: active, initial: true) { _, isActive in
                expanded = false
                guard isActive else { return }
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { expanded = true }
            }
            .accessibilityHidden(true)
    }
}

private struct PageView: View {
    let page: StoryPageDTO
    let theme: Theme?
    let text: String
    let title: String?
    let ending: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                Picture(page: page, theme: theme)
                if let title {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(title)
                            .font(Typeface.title(32))
                            .foregroundStyle(Palette.lamp)
                            .lineSpacing(2)
                            .multilineTextAlignment(.leading)
                            .accessibilityAddTraits(.isHeader)
                        Label("Written by AI", systemImage: "sparkles")
                            .font(Typeface.ui(.caption, weight: .medium))
                            .foregroundStyle(Palette.haze)
                    }
                }
                Text(text)
                    .font(Typeface.story(21))
                    .lineSpacing(10)
                    .foregroundStyle(Palette.moon)
                if let ending {
                    VStack(spacing: Space.m) {
                        StitchDivider().frame(width: 120)
                        Text("The End").font(Typeface.title(22)).italic().foregroundStyle(Palette.lamp)
                        Text("Sweet Dreams, \(ending)")
                            .font(Typeface.ui(.subheadline, weight: .medium))
                            .foregroundStyle(Palette.haze)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.l)
                }
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(.horizontal, Space.xl)
            .padding(.top, 72)
            .padding(.bottom, Space.xl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }
}

private struct Picture: View {
    let page: StoryPageDTO
    let theme: Theme?

    /// Matches the 1536x1024 images the API requests, and holds the same frame before the picture arrives.
    private static let aspect: CGFloat = 1.5

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.art, style: .continuous) }

    var body: some View {
        Color.clear
            .aspectRatio(Self.aspect, contentMode: .fit)
            .overlay { art }
            .clipShape(shape)
            .stitched(shape, color: Palette.moon.opacity(0.3), inset: 7)
            .shadow(color: Palette.ink.opacity(0.6), radius: 24, y: 12)
    }

    @ViewBuilder private var art: some View {
        ZStack {
            vignette(waiting: page.isWaitingForImage)
            if page.imageStatus == "READY", let url = page.imageUrl {
                RemoteImage(path: url)
            }
        }
    }

    /// Stand-in art when a page has no picture yet: the theme's symbol under a lamp that glows softly while one is drawn.
    private func vignette(waiting: Bool) -> some View {
        ZStack {
            LinearGradient(colors: [Palette.dusk, Palette.night], startPoint: .top, endPoint: .bottom)
            LampGlow(breathing: waiting)
            Starfield()
            Image(systemName: theme?.symbol ?? "moon.stars")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(Palette.moon)
                .shadow(color: Palette.lamp.opacity(0.6), radius: 18)
        }
        .accessibilityHidden(true)
    }
}

/// The lamp light behind a page's stand-in art. It breathes slowly while the picture is on its way.
private struct LampGlow: View {
    let breathing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    private static let breathSeconds = 2.4

    var body: some View {
        RadialGradient(colors: [Palette.lamp.opacity(0.34), .clear], center: .center, startRadius: 4, endRadius: 170)
            .opacity(bright ? 1 : 0.55)
            .onChange(of: breathing && !reduceMotion, initial: true) { _, animate in
                guard animate else {
                    withAnimation(.easeOut(duration: 0.6)) { bright = true }
                    return
                }
                bright = false
                withAnimation(.easeInOut(duration: Self.breathSeconds).repeatForever(autoreverses: true)) { bright = true }
            }
    }
}

/// Fades a downloaded picture in over whatever sits behind it.
struct RemoteImage: View {
    let path: String
    @State private var image: UIImage?

    private static let fadeSeconds = 0.6

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            }
        }
        .task(id: path) {
            guard let data = try? await APIClient.shared.image(path: path), let ui = UIImage(data: data) else { return }
            withAnimation(.easeInOut(duration: Self.fadeSeconds)) { image = ui }
        }
    }
}
