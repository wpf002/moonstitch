import SwiftUI
import UIKit

/// Moonstitch's colors: a dark bedroom lit by one warm lamp.
enum Palette {
    static let night = Color("Night")   // background
    static let abyss = Color("Abyss")   // bottom of the sky gradient
    static let dusk = Color("Dusk")     // cards, fields
    static let lamp = Color("Lamp")     // accent, primary actions
    static let moon = Color("Moon")     // primary text
    static let haze = Color("Haze")     // secondary text
    static let ember = Color("Ember")   // destructive, warnings

    /// Dashed "thread" used for the stitched borders.
    static let thread = moon.opacity(0.22)
    /// Shadow ink: the night hue, never pure black.
    static let ink = abyss.opacity(0.9)
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let screen: CGFloat = 20
}

enum Radius {
    static let small: CGFloat = 12
    static let card: CGFloat = 20
    static let art: CGFloat = 28
}

enum Typeface {
    private static let uiFaces: [Font.Weight: String] = [
        .regular: "AvenirNext-Regular",
        .medium: "AvenirNext-Medium",
        .semibold: "AvenirNext-DemiBold",
        .bold: "AvenirNext-Bold",
    ]

    private static let uiSizes: [Font.TextStyle: CGFloat] = [
        .caption2: 11, .caption: 12, .footnote: 13, .subheadline: 15, .callout: 16,
        .body: 17, .headline: 17, .title3: 20, .title2: 22, .title: 28, .largeTitle: 34,
    ]

    /// Story text: New York, the system serif, reads like a picture book.
    static func story(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .serif) }
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }

    /// Interface text: Avenir Next, scaled with Dynamic Type.
    static func ui(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        let name = uiFaces[weight] ?? "AvenirNext-Regular"
        return .custom(name, size: uiSizes[style] ?? 17, relativeTo: style)
    }

    static func uiFont(size: CGFloat, weight: Font.Weight) -> UIFont {
        UIFont(name: uiFaces[weight] ?? "AvenirNext-Regular", size: size) ?? .systemFont(ofSize: size)
    }

    static func serifUIFont(size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .semibold)
        guard let serif = base.fontDescriptor.withDesign(.serif) else { return base }
        return UIFont(descriptor: serif, size: size)
    }
}

/// Bars styled once at launch so UIKit chrome matches the night palette.
enum Chrome {
    static func configure() {
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(Palette.abyss)
        tab.shadowColor = UIColor(Palette.thread)
        let item = UITabBarItemAppearance()
        let labelFont = Typeface.uiFont(size: 11, weight: .semibold)
        item.normal.iconColor = UIColor(Palette.haze)
        item.normal.titleTextAttributes = [.foregroundColor: UIColor(Palette.haze), .font: labelFont]
        item.selected.iconColor = UIColor(Palette.lamp)
        item.selected.titleTextAttributes = [.foregroundColor: UIColor(Palette.lamp), .font: labelFont]
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor(Palette.moon), .font: Typeface.serifUIFont(size: 36)]
        nav.titleTextAttributes = [.foregroundColor: UIColor(Palette.moon), .font: Typeface.uiFont(size: 17, weight: .semibold)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
    }
}
