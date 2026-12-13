import SwiftUI

/// Pick who reads the story. Tapping a voice plays a short sample.
struct VoicePickerView: View {
    @ObservedObject var narrator: Narrator
    let heroName: String

    @Environment(\.dismiss) private var dismiss

    private var sample: String {
        "Once upon a time, \(heroName.isEmpty ? "a sleepy little star" : heroName) looked up at the moon and smiled."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    personalVoiceRow
                    if !narrator.hasNaturalVoice { downloadHint }
                    VStack(spacing: Space.s) {
                        ForEach(narrator.voices) { voice in
                            row(voice)
                        }
                    }
                }
                .padding(Space.screen)
            }
            .background(NightBackground())
            .navigationTitle("Voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { narrator.stop(); dismiss() }
                        .font(Typeface.ui(.body, weight: .semibold))
                }
            }
            .onAppear { narrator.refreshVoices() }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.night)
    }

    @ViewBuilder private var personalVoiceRow: some View {
        if !narrator.voices.contains(where: { $0.tier == .personal }) {
            Button { Task { await narrator.requestPersonalVoice() } } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: "person.wave.2.fill").font(.title3).foregroundStyle(Palette.lamp)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Read in Your Voice").font(Typeface.ui(.callout, weight: .semibold)).foregroundStyle(Palette.moon)
                        Text("Uses Personal Voice").font(Typeface.ui(.caption, weight: .medium)).foregroundStyle(Palette.haze)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.haze)
                }
                .padding(Space.l)
                .card(radius: 18)
            }
            .buttonStyle(PressableStyle())
        }
    }

    private var downloadHint: some View {
        Label {
            Text("For a warmer voice, download a Premium voice in Settings › Accessibility › Spoken Content › Voices.")
        } icon: {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Palette.lamp)
        }
        .font(Typeface.ui(.footnote, weight: .medium))
        .foregroundStyle(Palette.haze)
    }

    private func row(_ voice: VoiceOption) -> some View {
        let isOn = narrator.selected == voice
        return Button { narrator.choose(voice, preview: sample) } label: {
            HStack(spacing: Space.m) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? Palette.lamp : Palette.haze)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(voice.name).font(Typeface.ui(.callout, weight: isOn ? .semibold : .medium)).foregroundStyle(Palette.moon)
                    Text(Locale.current.localizedString(forIdentifier: voice.language) ?? voice.language)
                        .font(Typeface.ui(.caption, weight: .medium))
                        .foregroundStyle(Palette.haze)
                }
                Spacer()
                if voice.tier >= .enhanced {
                    Text(voice.tier.label.uppercased())
                        .font(Typeface.ui(.caption2, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(Palette.night)
                        .padding(.horizontal, Space.s)
                        .padding(.vertical, 3)
                        .background(Palette.lamp, in: Capsule())
                }
            }
            .padding(.horizontal, Space.l)
            .frame(minHeight: 60)
            .card(radius: 16, thread: isOn ? Palette.lamp.opacity(0.6) : Palette.thread)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
