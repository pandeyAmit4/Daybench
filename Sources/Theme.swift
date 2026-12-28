import SwiftUI
import AppKit

/// A complete visual treatment: background light, card material, ink and a category palette.
struct Theme: Identifiable, Equatable {
    var id: String
    var name: String
    var tagline: String
    var isLight: Bool
    var base: Color               // window background
    var glows: [Color]            // soft light sources in the background
    var glowStrength: Double
    var stars: Bool               // a night sky behind the pages; a plain color without it
    var starTint: Color
    var ink: Color                // primary text
    var accent: Color             // text, icons and bars
    var accentFill: Color         // behind white text, so it's deep enough to read
    var cardFill: Color
    var cardStroke: Color
    var cardShadow: Color
    var glassCards: Bool          // cards can be Liquid Glass; otherwise only controls are
    var numeralDesign: Font.Design
    var corona: Color             // halo around the dial
    var palette: [Category: Color]

    static func == (a: Theme, b: Theme) -> Bool { a.id == b.id }

    func color(_ c: Category) -> Color { palette[c] ?? accent }

    /// Eye breaks have their own color. In the plain look "Work" is gray, which would make their button look switched off.
    var eyes: Color { color(stars ? .work : .ai) }

    /// Text on a colored button: white or near-black, whichever is easier to read.
    static func text(on fill: Color) -> Color {
        guard let c = NSColor(fill).usingColorSpace(.sRGB) else { return .white }
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let y = 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
        return y > 0.183 ? hex(0x111214) : .white
    }

    // MARK: Themes

    static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
    }

    static let danger = hex(0xC4161C)

    /// The standard look: plain grays and one blue, light or dark to match the Mac.
    /// The category colors were picked by measuring them, so people with any kind of color vision can tell them apart
    /// (see the look tests). "Work" is gray on purpose: a neutral next to colors is the easiest pair to tell apart.
    static let light = Theme(
        id: "light", name: "Light", tagline: "Always light",
        isLight: true,
        base: hex(0xF2F2F3), glows: [hex(0xF2F2F3)], glowStrength: 0,
        stars: false, starTint: .black,
        ink: hex(0x1C1D1F),
        accent: hex(0x2370CD), accentFill: hex(0x2370CD),
        cardFill: hex(0xFFFFFF),
        cardStroke: hex(0x000000, 0.08),
        cardShadow: .black.opacity(0.05),
        glassCards: false,
        numeralDesign: .default,
        corona: hex(0x1C1D1F),
        palette: [
            .develop: hex(0x096EBA), .work: hex(0x424852), .create: hex(0xB75984), .ai: hex(0xBC8D2B),
            .connect: hex(0x007B5A), .browse: hex(0x4E9EAF), .play: hex(0x673A81), .social: hex(0x94431E),
            .system: hex(0x8B9098), .other: hex(0xA3A8AF),
        ])

    static let dark = Theme(
        id: "dark", name: "Dark", tagline: "Always dark",
        isLight: false,
        base: hex(0x1B1C1E), glows: [hex(0x1B1C1E)], glowStrength: 0,
        stars: false, starTint: .white,
        ink: hex(0xF1F2F3),
        accent: hex(0x4F96EE), accentFill: hex(0x2370CD),
        cardFill: hex(0x26282B),
        cardStroke: hex(0xFFFFFF, 0.07),
        cardShadow: .clear,
        glassCards: false,
        numeralDesign: .default,
        corona: hex(0xF1F2F3),
        palette: [
            .develop: hex(0x6AA3FA), .work: hex(0x70757E), .create: hex(0xF295C5), .ai: hex(0xF4C15E),
            .connect: hex(0x4CB593), .browse: hex(0x91DFF1), .play: hex(0x9B80BF), .social: hex(0xBE5C17),
            .system: hex(0x7C828B), .other: hex(0x9AA0A8),
        ])

    static let crimson = Theme(
        id: "crimson", name: "Crimson", tagline: "Deep red, like a darkroom at night",
        isLight: false,
        base: hex(0x0B0406),
        glows: [hex(0xE11D48), hex(0x8B1538), hex(0x4A1470)],
        glowStrength: 0.62,
        stars: true, starTint: hex(0xFFE1E4),
        ink: hex(0xFFF1F2),
        accent: hex(0xFF4D63), accentFill: hex(0xCF2F48),
        cardFill: hex(0x1A0A0E, 0.88),
        cardStroke: hex(0xFFC2CB, 0.10),
        cardShadow: .black.opacity(0.45),
        glassCards: true,
        numeralDesign: .rounded,
        corona: hex(0xFF3B5C),
        palette: [
            .develop: hex(0xFF5A6E), .work: hex(0xF4C7C3), .create: hex(0xFF8A5B), .ai: hex(0xFFC857),
            .connect: hex(0x6FD6B4), .browse: hex(0x82A8FF), .play: hex(0xC774FF), .social: hex(0xFFA36B),
            .system: hex(0x9C8A8E), .other: hex(0xBBA9AD),
        ])

    static let eclipse = Theme(
        id: "eclipse", name: "Eclipse", tagline: "Warm light at the edge of night",
        isLight: false,
        base: hex(0x0B0A09),
        glows: [hex(0xFF8A3D), hex(0xC2412D), hex(0x5C3A1E)],
        glowStrength: 0.55,
        stars: true, starTint: hex(0xFFE8CC),
        ink: hex(0xF6EFE5),
        accent: hex(0xFFB547), accentFill: hex(0xA85F0A),
        cardFill: hex(0x17130F, 0.88),
        cardStroke: hex(0xFFE2B8, 0.09),
        cardShadow: .black.opacity(0.45),
        glassCards: true,
        numeralDesign: .serif,
        corona: hex(0xFFA94D),
        palette: [
            .develop: hex(0xFFB547), .work: hex(0xEAD7AE), .create: hex(0xFF7B5C), .ai: hex(0xA7DCCB),
            .connect: hex(0x7FB59F), .browse: hex(0x8EA8CC), .play: hex(0xE26D8A), .social: hex(0xD8956A),
            .system: hex(0x8C857B), .other: hex(0xA89F94),
        ])

    static let all: [Theme] = [.light, .dark, .crimson, .eclipse]

    // MARK: Choosing one

    /// Follows the Mac between light and dark. It's what you get until you pick something else.
    static let automatic = "auto"
    static let choices = [automatic] + all.map(\.id)

    /// The choice a saved name stands for. Themes that were removed become the plain look nearest to them.
    static func choice(_ saved: String?) -> String? {
        switch saved {
        case "daylight": light.id
        case "graphite", "aurora", "nebula": dark.id
        case let id?: choices.contains(id) ? id : nil
        case nil: nil
        }
    }

    static func resolve(_ choice: String, systemDark: Bool) -> Theme {
        all.first { $0.id == choice } ?? (systemDark ? .dark : .light)
    }

    /// Whether the Mac itself is dark. Asks the app, not a window: windows are set to the theme's own light or dark.
    @MainActor static var systemIsDark: Bool {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// macOS draws some things, like the selected sidebar row, in its own accent color. This sets that color for
    /// Daybench alone to the nearest one macOS has. It takes effect the next time Daybench opens.
    static func matchSystemAccent() {
        UserDefaults.standard.set(["crimson": 0, "eclipse": 1][current.id] ?? 4, forKey: "AppleAccentColor")
    }

    /// The active theme. Views re-render on change because the root view is keyed by the look's id.
    nonisolated(unsafe) static var current: Theme = resolve(
        choice(UserDefaults.standard.string(forKey: "theme")) ?? automatic,
        systemDark: UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
}

/// Tracks macOS Accessibility display settings (Reduce Transparency and Increase Contrast) live.
@MainActor @Observable
final class AccessibilityDisplay {
    static let shared = AccessibilityDisplay()
    private(set) var reduceTransparency: Bool
    private(set) var increaseContrast: Bool

    nonisolated(unsafe) static var reduceTransparencyFlag = false
    nonisolated(unsafe) static var increaseContrastFlag = false

    private init() {
        let rt = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let ic = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        reduceTransparency = rt
        increaseContrast = ic
        Self.reduceTransparencyFlag = rt
        Self.increaseContrastFlag = ic
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { AccessibilityDisplay.shared.refresh() }
        }
    }

    func refresh() {
        let rt = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let ic = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        reduceTransparency = rt
        increaseContrast = ic
        Self.reduceTransparencyFlag = rt
        Self.increaseContrastFlag = ic
    }
}

/// Shorthand for the current theme's ink at a given strength.
enum Ink {
    static var c: Color { Theme.current.ink }

    nonisolated static func opacity(_ opacity: Double, highContrast: Bool) -> Double {
        if highContrast {
            if opacity <= 0.2 { return min(0.42, max(opacity * 2.2, opacity + 0.12)) }
            return min(1, opacity + (1 - opacity) * 0.72)
        }
        if opacity <= 0.2 { return opacity }
        // Small captions use 0.4 to 0.6, so the middle is lifted most; 1 stays 1.
        if opacity >= 0.3 { return opacity + (1 - opacity) * 0.4 }
        let k = (opacity - 0.2) / 0.1
        return opacity + (1 - opacity) * 0.4 * k
    }

    /// Lifts mid-strength ink (secondary text, labels) for crisper contrast; honors macOS Increase Contrast.
    static func o(_ opacity: Double) -> Color {
        Theme.current.ink.opacity(Self.opacity(opacity, highContrast: AccessibilityDisplay.increaseContrastFlag))
    }
}

// MARK: - Surfaces

/// Liquid Glass (default) or solid surfaces. Changing it rebuilds the window, like a theme change.
enum Surface {
    nonisolated(unsafe) static var glass: Bool = UserDefaults.standard.object(forKey: "surface.glass") as? Bool ?? true

    /// Glass is automatically turned off when macOS's Reduce Transparency is on.
    static var effectiveGlass: Bool { effectiveGlass(preference: glass, reduceTransparency: AccessibilityDisplay.reduceTransparencyFlag) }
    /// Cards are glass only over a sky. Over a plain color there's nothing to show through.
    static var glassCards: Bool { effectiveGlass && Theme.current.glassCards }
    static var highContrast: Bool { AccessibilityDisplay.increaseContrastFlag }

    nonisolated static func effectiveGlass(preference: Bool, reduceTransparency: Bool) -> Bool {
        preference && !reduceTransparency
    }
}

extension Theme {
    /// Glass is tinted with the theme's own base so text and charts on it keep their contrast.
    /// Kept light so it reads as real glass: the background shows through, text still holds its contrast.
    var glassTint: Color {
        let boost = Surface.highContrast ? 0.32 : 0.0
        return isLight ? Color.white.opacity(min(0.92, 0.28 + boost)) : base.opacity(min(0.92, 0.26 + boost))
    }
    /// Card border adjusted for macOS Increase Contrast.
    var borderStroke: Color { Surface.highContrast ? ink.opacity(isLight ? 0.38 : 0.36) : cardStroke }
    var borderWidth: CGFloat { Surface.highContrast ? 1.5 : 1 }
    var solidFill: Color { Surface.highContrast ? (isLight ? .white : base.mix(with: ink, by: 0.06)) : cardFill }
}

struct ThemeCard: ViewModifier {
    var padding: CGFloat = 18
    var radius: CGFloat = 24
    func body(content: Content) -> some View {
        let t = Theme.current
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let base = content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        if Surface.glassCards {
            base
                .glassEffect(.regular.tint(t.glassTint), in: shape)
                .overlay(Surface.highContrast ? shape.strokeBorder(t.borderStroke, lineWidth: t.borderWidth) : nil)
        } else {
            base
                .background(
                    // No live blur here: it costs power, and there's nothing to see through a solid card.
                    shape.fill(t.solidFill)
                        .shadow(color: t.cardShadow, radius: 18, y: 8)
                )
                .overlay(shape.strokeBorder(t.borderStroke, lineWidth: t.borderWidth))
                .overlay(
                    shape.strokeBorder(LinearGradient(colors: [Ink.o(t.stars ? 0.07 : 0), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                )
        }
    }
}

/// Capsule surface for standalone controls (search fields, the date navigator).
struct PillSurface: ViewModifier {
    var selected: Bool
    var glass: Bool
    func body(content: Content) -> some View {
        let t = Theme.current
        if glass && Surface.glassCards {
            content
                .glassEffect(selected ? .regular.tint(t.accent.opacity(0.35)).interactive() : .regular.tint(t.glassTint).interactive(), in: Capsule())
                .overlay(Surface.highContrast ? Capsule().strokeBorder(selected ? t.accent : t.borderStroke, lineWidth: t.borderWidth) : nil)
        } else if Surface.effectiveGlass {
            // Controls inside a card get a light fill: glass on glass blurs, and glass on a solid card disappears.
            content
                .background(Capsule().fill(selected ? t.accent.opacity(t.isLight ? 0.18 : 0.22) : Ink.o(t.isLight ? 0.06 : 0.09)))
                .overlay(Capsule().strokeBorder(selected ? t.accent.opacity(Surface.highContrast ? 0.9 : 0.55) : (Surface.highContrast ? t.borderStroke : Ink.o(0.1)), lineWidth: t.borderWidth))
        } else {
            content
                .background(Capsule().fill(selected ? t.accent.opacity(t.isLight ? 0.18 : 0.24) : t.solidFill))
                .overlay(Capsule().strokeBorder(selected ? t.accent.opacity(Surface.highContrast ? 0.9 : 0.55) : t.borderStroke, lineWidth: t.borderWidth))
                .shadow(color: t.cardShadow.opacity(0.5), radius: 3, y: 1)
        }
    }
}

extension View {
    func glassCard(padding: CGFloat = 18) -> some View { modifier(ThemeCard(padding: padding)) }

    /// Capsule surface. `glass: false` for controls that sit inside a card.
    func pillSurface(selected: Bool = false, glass: Bool = true) -> some View {
        modifier(PillSurface(selected: selected, glass: glass))
    }
}

// MARK: - Buttons

extension View {
    /// Secondary action: Apple's Liquid Glass button (bordered when Solid surfaces or Reduce Transparency are active).
    /// `selected` shows an on state with the prominent, accent-tinted glass.
    @ViewBuilder
    func softButton(compact: Bool = false, selected: Bool = false, standalone: Bool = false) -> some View {
        let size: ControlSize = compact ? .small : .regular
        if Surface.effectiveGlass {
            if selected {
                self.buttonStyle(.glassProminent).tint(Theme.current.accentFill).controlSize(size)
            } else if Surface.glassCards {
                // Clear glass: the window's accent tint would otherwise fill every secondary button.
                self.buttonStyle(.glass).tint(nil).controlSize(size)
            } else {
                // On a solid card, glass has nothing to show and the button would disappear into a white card.
                self.buttonStyle(.bordered).tint(nil).controlSize(size)
            }
        } else if selected {
            self.buttonStyle(.borderedProminent).tint(Theme.current.accentFill).controlSize(size)
        } else {
            self.buttonStyle(.bordered).controlSize(size)
        }
    }

    /// Takes something away. Always deep red, whatever the theme, so it never looks like an ordinary main button.
    @ViewBuilder
    func dangerButton(compact: Bool = false) -> some View {
        let size: ControlSize = compact ? .small : .regular
        if Surface.effectiveGlass {
            self.buttonStyle(.glassProminent).tint(Theme.danger).controlSize(size)
        } else {
            self.buttonStyle(.borderedProminent).tint(Theme.danger).controlSize(size)
        }
    }

    /// Primary action: prominent accent-tinted Liquid Glass.
    @ViewBuilder
    func accentButton(compact: Bool = false) -> some View {
        let size: ControlSize = compact ? .small : .regular
        if Surface.effectiveGlass {
            self.buttonStyle(.glassProminent).tint(Theme.current.accentFill).controlSize(size)
        } else {
            self.buttonStyle(.borderedProminent).tint(Theme.current.accentFill).controlSize(size)
        }
    }
}
