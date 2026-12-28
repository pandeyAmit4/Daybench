import SwiftUI
import AppKit

/// A complete visual treatment: background light, card material, ink and a category palette.
struct Theme: Identifiable, Equatable {
    var id: String
    var name: String
    var tagline: String
    var isLight: Bool
    var base: Color               // window background
    var glows: [Color]            // 3 soft light sources in the background
    var glowStrength: Double
    var stars: Bool
    var starTint: Color
    var ink: Color                // primary text
    var accent: Color
    var cardFill: Color
    var cardStroke: Color
    var cardShadow: Color
    var glassCards: Bool
    var numeralDesign: Font.Design
    var corona: Color             // halo around the dial
    var palette: [Category: Color]

    static func == (a: Theme, b: Theme) -> Bool { a.id == b.id }

    func color(_ c: Category) -> Color { palette[c] ?? accent }

    // MARK: Themes

    static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
    }

    static let crimson = Theme(
        id: "crimson", name: "Crimson", tagline: "Deep red, like a darkroom at night",
        isLight: false,
        base: hex(0x0B0406),
        glows: [hex(0xE11D48), hex(0x8B1538), hex(0x4A1470)],
        glowStrength: 0.62,
        stars: true, starTint: hex(0xFFE1E4),
        ink: hex(0xFFF1F2),
        accent: hex(0xFF4D63),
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
        accent: hex(0xFFB547),
        cardFill: hex(0x17130F, 0.88),
        cardStroke: hex(0xFFE2B8, 0.09),
        cardShadow: .black.opacity(0.45),
        glassCards: false,
        numeralDesign: .serif,
        corona: hex(0xFFA94D),
        palette: [
            .develop: hex(0xFFB547), .work: hex(0xEAD7AE), .create: hex(0xFF7B5C), .ai: hex(0xA7DCCB),
            .connect: hex(0x7FB59F), .browse: hex(0x8EA8CC), .play: hex(0xE26D8A), .social: hex(0xD8956A),
            .system: hex(0x8C857B), .other: hex(0xA89F94),
        ])

    static let aurora = Theme(
        id: "aurora", name: "Aurora", tagline: "Cool polar light, calm and crisp",
        isLight: false,
        base: hex(0x03090B),
        glows: [hex(0x14B8A6), hex(0x34D399), hex(0x4C3FCF)],
        glowStrength: 0.5,
        stars: true, starTint: hex(0xD8FFF4),
        ink: hex(0xE9FBF6),
        accent: hex(0x3DDC97),
        cardFill: hex(0x0A1614, 0.86),
        cardStroke: hex(0xBFFFEA, 0.12),
        cardShadow: .black.opacity(0.4),
        glassCards: true,
        numeralDesign: .rounded,
        corona: hex(0x3DDC97),
        palette: [
            .develop: hex(0x3DDC97), .work: hex(0x7BE0D6), .create: hex(0xC4F08C), .ai: hex(0xF3E26B),
            .connect: hex(0x5BC0EB), .browse: hex(0x5B8DF6), .play: hex(0xFF6B9A), .social: hex(0xFFA45B),
            .system: hex(0x7D908C), .other: hex(0x9FB0AC),
        ])

    static let daylight = Theme(
        id: "daylight", name: "Daylight", tagline: "Paper, ink and soft color",
        isLight: true,
        base: hex(0xF3EEE6),
        glows: [hex(0xFFC9A3), hex(0xBFD8FF), hex(0xE3D2FF)],
        glowStrength: 0.75,
        stars: false, starTint: .black,
        ink: hex(0x1D1B18),
        accent: hex(0xE4572E),
        cardFill: hex(0xFFFFFF, 0.9),
        cardStroke: hex(0x000000, 0.06),
        cardShadow: hex(0x5A4630, 0.10),
        glassCards: false,
        numeralDesign: .serif,
        corona: hex(0xFF9B6A),
        palette: [
            .develop: hex(0x2F6FED), .work: hex(0x7048D6), .create: hex(0xE4572E), .ai: hex(0xD49A00),
            .connect: hex(0x1F9E74), .browse: hex(0x2FA3C9), .play: hex(0xD6336C), .social: hex(0xEE8A1A),
            .system: hex(0x8A8F98), .other: hex(0x9AA0A6),
        ])

    static let nebula = Theme(
        id: "nebula", name: "Nebula", tagline: "The original deep-space neon",
        isLight: false,
        base: hex(0x05050D),
        glows: [hex(0x3A6FD8), hex(0x8E2DA8), hex(0x2BB3C9)],
        glowStrength: 0.6,
        stars: true, starTint: hex(0xDDE6FF),
        ink: .white,
        accent: hex(0x50D6FF),
        cardFill: hex(0x0B0B1A, 0.84),
        cardStroke: hex(0xFFFFFF, 0.11),
        cardShadow: .black.opacity(0.3),
        glassCards: true,
        numeralDesign: .rounded,
        corona: hex(0x50D6FF),
        palette: [
            .develop: hex(0x4FD6FF), .work: hex(0x9480FF), .create: hex(0xFF73DB), .ai: hex(0xFFBD66),
            .connect: hex(0x42E6A3), .browse: hex(0x618FFF), .play: hex(0xFF6180), .social: hex(0xFF994D),
            .system: hex(0x9EA8BF), .other: hex(0xC7C7E0),
        ])

    static let all: [Theme] = [.crimson, .eclipse, .aurora, .nebula, .daylight]

    /// macOS draws some things, like the selected sidebar row, in its own accent color. This sets that color for
    /// Daybench alone to the nearest one macOS has. It takes effect the next time Daybench opens.
    static func matchSystemAccent() {
        let nearest = ["crimson": 0, "eclipse": 1, "aurora": 3, "nebula": 4, "daylight": 1][current.id] ?? 0
        UserDefaults.standard.set(nearest, forKey: "AppleAccentColor")
    }

    /// The active theme. Views re-render on change because the root view is keyed by the theme id.
    nonisolated(unsafe) static var current: Theme = {
        let id = UserDefaults.standard.string(forKey: "theme") ?? "crimson"
        return all.first { $0.id == id } ?? .crimson
    }()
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
        if Surface.effectiveGlass {
            base
                .glassEffect(.regular.tint(t.glassTint), in: shape)
                .overlay(Surface.highContrast ? shape.strokeBorder(t.borderStroke, lineWidth: t.borderWidth) : nil)
        } else {
            base
                .background(
                    // No live blur here: cards sit over an animated background, and re-blurring it every frame is costly.
                    shape.fill(t.solidFill)
                        .shadow(color: t.cardShadow, radius: 18, y: 8)
                )
                .overlay(shape.strokeBorder(t.borderStroke, lineWidth: t.borderWidth))
                .overlay(
                    shape.strokeBorder(LinearGradient(colors: [Ink.o(t.isLight ? 0.0 : 0.07), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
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
        if glass && Surface.effectiveGlass {
            content
                .glassEffect(selected ? .regular.tint(t.accent.opacity(0.35)).interactive() : .regular.tint(t.glassTint).interactive(), in: Capsule())
                .overlay(Surface.highContrast ? Capsule().strokeBorder(selected ? t.accent : t.borderStroke, lineWidth: t.borderWidth) : nil)
        } else if Surface.effectiveGlass {
            // Controls inside a glass card get a light fill rather than glass on glass.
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
                self.buttonStyle(.glassProminent).tint(Theme.current.accent.opacity(0.75)).controlSize(size)
            } else {
                // Clear glass: the window's accent tint would otherwise fill every secondary button.
                self.buttonStyle(.glass).tint(nil).controlSize(size)
            }
        } else if selected {
            self.buttonStyle(.borderedProminent).tint(Theme.current.accent).controlSize(size)
        } else {
            self.buttonStyle(.bordered).controlSize(size)
        }
    }

    /// Primary action: prominent accent-tinted Liquid Glass.
    @ViewBuilder
    func accentButton(compact: Bool = false) -> some View {
        let size: ControlSize = compact ? .small : .regular
        if Surface.effectiveGlass {
            self.buttonStyle(.glassProminent).tint(Theme.current.accent).controlSize(size)
        } else {
            self.buttonStyle(.borderedProminent).tint(Theme.current.accent).controlSize(size)
        }
    }
}
