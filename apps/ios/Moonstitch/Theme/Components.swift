import SwiftUI

// MARK: - Sky

struct NightBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.night, Palette.abyss], startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [Palette.lamp.opacity(0.16), Palette.lamp.opacity(0)],
                center: UnitPoint(x: 0.92, y: 0.0),
                startRadius: 0,
                endRadius: 420
            )
            Starfield()
        }
        .ignoresSafeArea()
    }
}

/// A fixed scatter of stars that twinkle slowly. Still when Reduce Motion is on.
struct Starfield: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let stars = Star.scatter(count: 80, seed: 11)
    private static let frameInterval = 1.0 / 15
    private static let skyFraction = 0.72

    var body: some View {
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for star in Self.stars {
                    let twinkle = reduceMotion ? 0.8 : 0.55 + 0.45 * sin(time * star.speed + star.phase)
                    let rect = CGRect(
                        x: star.x * size.width,
                        y: star.y * size.height * Self.skyFraction,
                        width: star.diameter,
                        height: star.diameter
                    )
                    context.opacity = star.brightness * twinkle
                    context.fill(Path(ellipseIn: rect), with: .color(Palette.moon))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Star {
    let x: Double
    let y: Double
    let diameter: Double
    let brightness: Double
    let speed: Double
    let phase: Double

    static func scatter(count: Int, seed: UInt64) -> [Star] {
        var random = SeededRandom(seed: seed)
        return (0..<count).map { _ in
            Star(
                x: random.next(in: 0...1),
                y: random.next(in: 0...1),
                diameter: random.next(in: 0.8...2.4),
                brightness: random.next(in: 0.25...0.9),
                speed: random.next(in: 0.4...1.4),
                phase: random.next(in: 0...(2 * .pi))
            )
        }
    }
}

/// SplitMix64, so the sky looks the same on every launch.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        let unit = Double(z >> 11) / Double(1 << 53)
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }
}

// MARK: - Stitching

extension View {
    /// The signature dashed thread just inside a shape's edge.
    func stitched<S: InsettableShape>(_ shape: S, color: Color = Palette.thread, inset: CGFloat = 5) -> some View {
        overlay(
            shape.inset(by: inset)
                .stroke(color, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [5, 4]))
                .allowsHitTesting(false)
        )
    }

    /// A raised surface: dusk fill, stitched edge, layered ink shadow.
    func card(radius: CGFloat = Radius.card, fill: Color = Palette.dusk.opacity(0.78),
              thread: Color = Palette.thread) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(fill, in: shape)
            .stitched(shape, color: thread)
            .shadow(color: Palette.ink.opacity(0.6), radius: 1, y: 1)
            .shadow(color: Palette.ink.opacity(0.45), radius: 18, y: 10)
    }
}

struct StitchDivider: View {
    var body: some View {
        Line()
            .stroke(Palette.thread, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [5, 4]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

// MARK: - Controls

struct LampButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return configuration.label
            .font(Typeface.ui(.headline, weight: .semibold))
            .foregroundStyle(Palette.night)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Palette.lamp, in: shape)
            .stitched(shape, color: Palette.night.opacity(0.28), inset: 5)
            .shadow(color: Palette.lamp.opacity(isEnabled ? 0.35 : 0), radius: 22, y: 8)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// Feedback for any plain tappable surface: a short press-in.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// One-of-many choice with a lamp-lit pill that slides between options.
struct PillPicker<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(options) { option in
                let isOn = option == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { selection = option }
                } label: {
                    Text(label(option))
                        .font(Typeface.ui(.subheadline, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? Palette.night : Palette.moon)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if isOn {
                                Capsule().fill(Palette.lamp).matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(Space.xs)
        .background(Palette.dusk.opacity(0.78), in: Capsule())
        .stitched(Capsule(), inset: 2)
    }
}

struct Chip: View {
    let label: String
    var symbol: String?
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.caption.weight(.semibold)) }
            Text(label).font(Typeface.ui(.footnote, weight: .medium))
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.caption2.weight(.bold)).frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(label)")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, onRemove == nil ? 12 : 2)
        .frame(minHeight: 30)
        .foregroundStyle(Palette.moon)
        .background(Palette.night.opacity(0.55), in: Capsule())
        .stitched(Capsule(), inset: 2)
    }
}

/// Small caps label that sits above a group of controls.
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(Typeface.ui(.caption, weight: .semibold))
            .tracking(1.4)
            .foregroundStyle(Palette.haze)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A kid's initial in a stitched circle.
struct Monogram: View {
    let name: String
    var size: CGFloat = 48
    var selected = false

    private var initial: String { name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?" }

    var body: some View {
        Text(initial)
            .font(Typeface.title(size * 0.42))
            .foregroundStyle(selected ? Palette.night : Palette.lamp)
            .frame(width: size, height: size)
            .background(selected ? Palette.lamp : Palette.dusk, in: Circle())
            .stitched(Circle(), color: selected ? Palette.night.opacity(0.3) : Palette.thread, inset: 3)
            .accessibilityHidden(true)
    }
}

/// Lays children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width && !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let last = rows.count - 1
            rows[last].width += (rows[last].indices.isEmpty ? 0 : spacing) + size.width
            rows[last].height = max(rows[last].height, size.height)
            rows[last].indices.append(index)
        }
        return rows
    }
}

// MARK: - Moon

/// A cream crescent with a lamp-colored stitch along its inner edge.
struct MoonMark: View {
    var size: CGFloat = 120

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Palette.lamp.opacity(0.35), .clear], center: .center,
                                     startRadius: size * 0.3, endRadius: size * 0.95))
                .frame(width: size * 1.9, height: size * 1.9)
            Circle()
                .fill(Palette.moon)
                .frame(width: size, height: size)
                .mask {
                    ZStack {
                        Circle()
                        Circle().offset(x: size * 0.28, y: -size * 0.16).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
            Circle()
                .trim(from: 0.19, to: 0.64)
                .stroke(Palette.lamp, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5]))
                .frame(width: size * 0.82, height: size * 0.82)
        }
        .accessibilityHidden(true)
    }
}

/// A lamp-colored inline link that opens the Plus paywall.
struct PlusLink: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "sparkles")
                .font(Typeface.ui(.footnote, weight: .semibold))
                .foregroundStyle(Palette.lamp)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}
