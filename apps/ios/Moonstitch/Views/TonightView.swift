import SwiftData
import SwiftUI

struct TonightView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Kid.createdAt) private var kids: [Kid]

    @State private var kidId: UUID?
    @State private var theme: Theme = .space
    @State private var mood: Mood = .calm
    @State private var length: StoryLength = .medium
    @State private var writing = false
    @State private var error: String?
    @Environment(Account.self) private var account
    @State private var opened: OpenedStory?
    @State private var showingPlus = false

    private var kid: Kid? { kids.first { $0.id == kidId } ?? kids.first }
    private var me: MeDTO? { account.me }
    private var outOfStories: Bool { me?.remaining == 0 }

    var body: some View {
        NavigationStack {
            ZStack {
                NightBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xxl) {
                        header
                        if kids.count > 1 { kidPicker }
                        themeGrid
                        VStack(alignment: .leading, spacing: Space.m) {
                            SectionLabel("Mood")
                            PillPicker(options: Mood.allCases, selection: $mood) { $0.label }
                        }
                        VStack(alignment: .leading, spacing: Space.m) {
                            SectionLabel("Length")
                            PillPicker(options: StoryLength.allCases, selection: $length) { $0.label }
                        }
                    }
                    .padding(.horizontal, Space.screen)
                    .padding(.top, Space.l)
                    .padding(.bottom, 140)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .safeAreaInset(edge: .bottom) { writeBar }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(writing ? .hidden : .visible, for: .tabBar)
            .task { await account.refresh() }
            .sheet(isPresented: $showingPlus) { PlusView() }
            .fullScreenCover(item: $opened) { open in
                ReaderView(story: open.story, kid: open.kid)
            }
            .overlay {
                if writing {
                    WritingOverlay(heroName: kid?.name ?? "")
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: writing)
        }
    }

    private var header: some View {
        let phase = MoonPhase.on(.now)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Image(systemName: phase.symbol).foregroundStyle(Palette.lamp)
                Text("\(Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) · \(phase.label)")
            }
            .font(Typeface.ui(.footnote, weight: .medium))
            .foregroundStyle(Palette.haze)
            .accessibilityElement(children: .combine)

            Text("Tonight")
                .font(Typeface.title(44))
                .foregroundStyle(Palette.moon)
                .accessibilityAddTraits(.isHeader)
            if let kid {
                Text("A story for \(Text(kid.name).foregroundStyle(Palette.lamp))")
                    .font(Typeface.story(22))
                    .foregroundStyle(Palette.moon.opacity(0.85))
            }
        }
    }

    private var kidPicker: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionLabel("Starring")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.l) {
                    ForEach(kids) { k in
                        let isOn = k.id == kid?.id
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { kidId = k.id }
                        } label: {
                            VStack(spacing: Space.s) {
                                Monogram(name: k.name, size: 56, selected: isOn)
                                Text(k.name)
                                    .font(Typeface.ui(.footnote, weight: isOn ? .semibold : .medium))
                                    .foregroundStyle(isOn ? Palette.moon : Palette.haze)
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 64)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(k.name)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var themeGrid: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionLabel("Set In")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: [GridItem(.fixed(92), spacing: Space.m), GridItem(.fixed(92))], spacing: Space.m) {
                    ForEach(Theme.allCases) { t in
                        ThemeTile(theme: t, selected: theme == t) {
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { theme = t }
                        }
                        .frame(width: 104)
                    }
                }
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.s)
            }
            .padding(.horizontal, -Space.screen)
            .padding(.vertical, -Space.s)
        }
    }

    private var writeBar: some View {
        VStack(spacing: Space.s) {
            if let error {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(error).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(Typeface.ui(.footnote, weight: .medium))
                .foregroundStyle(Palette.ember)
                .padding(Space.m)
                .card(radius: Radius.small, fill: Palette.night, thread: Palette.ember.opacity(0.4))
                .transition(.opacity)
            }
            if outOfStories && !account.isPlus {
                Button {
                    showingPlus = true
                } label: {
                    Label("Get More Stories", systemImage: "sparkles")
                }
                .buttonStyle(LampButtonStyle())
            } else {
                Button {
                    Task { await write() }
                } label: {
                    Label("Write Tonight's Story", systemImage: "sparkles")
                }
                .buttonStyle(LampButtonStyle())
                .disabled(writing || kid == nil || outOfStories)
            }

            if let me {
                Text(quotaLabel(me))
                    .font(Typeface.ui(.caption, weight: .medium))
                    .foregroundStyle(Palette.haze)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, Space.screen)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.s)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [Palette.abyss.opacity(0), Palette.abyss.opacity(0.92), Palette.abyss],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    private func quotaLabel(_ me: MeDTO) -> String {
        if outOfStories {
            return me.dailyLimit == 1 ? "That's Tonight's Story. More Tomorrow." : "That's Tonight's Stories. More Tomorrow."
        }
        return me.dailyLimit == 1 ? "1 Story Tonight" : "\(me.remaining) of \(me.dailyLimit) Left Today"
    }

    private func write() async {
        guard let kid else { return }
        withAnimation { error = nil }
        writing = true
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
            // The reader replaces the writing screen in place instead of sliding up over it.
            var inPlace = Transaction()
            inPlace.disablesAnimations = true
            withTransaction(inPlace) { opened = OpenedStory(story: story, kid: kid) }
            await account.refresh()
        } catch {
            withAnimation { self.error = error.localizedDescription }
            if (error as? APIError)?.isDailyLimit == true { await account.refresh() }
        }
    }
}

private struct ThemeTile: View {
    let theme: Theme
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.s) {
                Image(systemName: theme.symbol)
                    .font(.system(size: 26, weight: .regular))
                    .symbolEffect(.bounce, value: selected)
                    .frame(height: 32)
                Text(theme.label).font(Typeface.ui(.footnote, weight: selected ? .semibold : .medium))
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            .foregroundStyle(selected ? Palette.night : Palette.moon)
            .card(radius: 18,
                  fill: selected ? Palette.lamp : Palette.dusk.opacity(0.7),
                  thread: selected ? Palette.night.opacity(0.3) : Palette.thread)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(theme.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Full-screen wait while the server writes and checks the story.
private struct WritingOverlay: View {
    let heroName: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    @State private var spin = false

    private static let steps = ["Picking a Place", "Stitching the Plot", "Checking It's Sleepy", "Tucking in the Ending", "Taking a Little Longer"]
    private static let stepSeconds = 5.0
    private static let slowSeconds = 40.0

    var body: some View {
        ZStack {
            // Same sky as the reader, so the finished story fades in without a change of backdrop.
            NightBackground()
            VStack(spacing: Space.xl) {
                ZStack {
                    MoonMark(size: 96)
                    Circle()
                        .trim(from: 0, to: 0.7)
                        .stroke(Palette.lamp.opacity(0.7), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [5, 5]))
                        .frame(width: 150, height: 150)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                }
                .frame(height: 200)

                VStack(spacing: Space.s) {
                    Text(heroName.isEmpty ? "Writing" : "Writing for \(heroName)")
                        .font(Typeface.title(28))
                        .foregroundStyle(Palette.moon)
                    Text(Self.steps[step])
                        .font(Typeface.ui(.callout, weight: .medium))
                        .foregroundStyle(Palette.haze)
                        .contentTransition(.opacity)
                        .id(step)
                        .transition(.opacity)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 8).repeatForever(autoreverses: false)) { spin = true }
        }
        .task {
            let lastTimedStep = Self.steps.count - 2
            while !Task.isCancelled && step < lastTimedStep {
                try? await Task.sleep(for: .seconds(Self.stepSeconds))
                withAnimation(.easeInOut(duration: 0.4)) { step += 1 }
            }
            try? await Task.sleep(for: .seconds(Self.slowSeconds))
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.4)) { step += 1 } }
        }
    }
}

struct OpenedStory: Identifiable {
    let story: StoryDTO
    let kid: Kid?
    var id: String { story.id }
}
