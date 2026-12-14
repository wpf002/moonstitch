import SwiftUI

/// A grown-up check: a times-table question a young child can't answer by tapping around.
struct ParentalChallenge: Equatable {
    static let factors = 6...9

    let left: Int
    let right: Int

    var answer: Int { left * right }

    static func random<G: RandomNumberGenerator>(using generator: inout G) -> ParentalChallenge {
        ParentalChallenge(left: .random(in: factors, using: &generator),
                          right: .random(in: factors, using: &generator))
    }

    static func random() -> ParentalChallenge {
        var generator = SystemRandomNumberGenerator()
        return random(using: &generator)
    }

    func accepts(_ input: String) -> Bool {
        Int(input.trimmingCharacters(in: .whitespaces)) == answer
    }
}

/// Something that only runs once a grown-up passes the check: a purchase or a link out of the app.
struct GatedAction: Identifiable {
    let id = UUID()
    let run: () -> Void
}

extension View {
    /// Shows the grown-up check whenever `action` is set, and runs it after a correct answer.
    func parentalGate(_ action: Binding<GatedAction?>) -> some View {
        modifier(ParentalGateModifier(action: action))
    }
}

private struct ParentalGateModifier: ViewModifier {
    @Binding var action: GatedAction?
    @State private var approved: GatedAction?

    func body(content: Content) -> some View {
        content.sheet(item: $action, onDismiss: runApproved) { pending in
            ParentalGateView {
                approved = pending
                action = nil
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// Runs after the sheet is gone so the App Store sheet or browser isn't blocked by it.
    private func runApproved() {
        approved?.run()
        approved = nil
    }
}

private struct ParentalGateView: View {
    let onPass: () -> Void

    static let maxTries = 3

    @Environment(\.dismiss) private var dismiss
    @State private var challenge = ParentalChallenge.random()
    @State private var input = ""
    @State private var misses = 0
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Ask a Grown-Up")
                        .font(Typeface.title(30))
                        .foregroundStyle(Palette.moon)
                        .accessibilityAddTraits(.isHeader)
                    Text("What is \(challenge.left) × \(challenge.right)?")
                        .font(Typeface.story(22))
                        .foregroundStyle(Palette.moon.opacity(0.85))
                        .accessibilityLabel("What is \(challenge.left) times \(challenge.right)?")
                }

                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Answer")
                        .font(Typeface.ui(.footnote, weight: .semibold))
                        .foregroundStyle(Palette.haze)
                    TextField("", text: $input)
                        .keyboardType(.numberPad)
                        .font(Typeface.ui(.title2, weight: .semibold))
                        .foregroundStyle(Palette.moon)
                        .monospacedDigit()
                        .focused($focused)
                        .padding(.horizontal, Space.l)
                        .frame(minHeight: 52)
                        .card(radius: Radius.small)
                        .accessibilityLabel("Answer")
                    if misses > 0 {
                        Text("Not Quite. Try This One.")
                            .font(Typeface.ui(.footnote, weight: .medium))
                            .foregroundStyle(Palette.ember)
                    }
                }

                Button("Continue", action: check)
                    .buttonStyle(LampButtonStyle())
                    .disabled(input.isEmpty)
                Spacer(minLength: 0)
            }
            .padding(Space.screen)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(NightBackground())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { focused = true }
        }
    }

    private func check() {
        if challenge.accepts(input) {
            onPass()
            return
        }
        misses += 1
        guard misses < Self.maxTries else {
            dismiss()
            return
        }
        input = ""
        challenge = ParentalChallenge.random()
    }
}
