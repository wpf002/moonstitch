import SwiftUI

/// Moonstitch's colors: a dark bedroom lit by one warm lamp.
enum Palette {
    static let night = Color("Night")   // background
    static let dusk = Color("Dusk")     // cards, fields
    static let lamp = Color("Lamp")     // accent, primary actions
    static let moon = Color("Moon")     // primary text
    static let haze = Color("Haze")     // secondary text
    static let ember = Color("Ember")   // destructive, warnings

    static let glow = RadialGradient(
        colors: [lamp.opacity(0.22), night.opacity(0)],
        center: .topTrailing,
        startRadius: 10,
        endRadius: 420
    )
}

enum Typeface {
    /// Story text: a serif that reads like a picture book.
    static func story(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .serif) }
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static func ui(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .rounded, weight: weight)
    }
}

struct NightBackground: View {
    var body: some View {
        ZStack {
            Palette.night
            Palette.glow
        }
        .ignoresSafeArea()
    }
}

struct LampButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typeface.ui(.headline, weight: .semibold))
            .foregroundStyle(Palette.night)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Palette.lamp.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 16))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct Chip: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(Typeface.ui(.subheadline, weight: selected ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .foregroundStyle(selected ? Palette.night : Palette.moon)
                .background(selected ? Palette.lamp : Palette.dusk, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
