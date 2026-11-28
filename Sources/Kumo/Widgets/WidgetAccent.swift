import AppKit
import SwiftUI

/// The highlight color inside a widget: the calendar's month and today circle, headers,
/// the music progress bar. "Standard" keeps each widget's own color.
enum WidgetAccent: String, CaseIterable, Identifiable {
    case standard, wallpaper, red, orange, yellow, green, teal, blue, purple, pink, white
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .wallpaper: "Match wallpaper"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .teal: "Teal"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .white: "White"
        }
    }

    var swatch: Color {
        switch self {
        case .standard, .red: Color(hex: 0xff5f57)
        case .wallpaper: .gray
        case .orange: Color(hex: 0xff9f0a)
        case .yellow: Color(hex: 0xffd60a)
        case .green: Color(hex: 0x30d158)
        case .teal: Color(hex: 0x40c8e0)
        case .blue: Color(hex: 0x0a84ff)
        case .purple: Color(hex: 0xbf5af2)
        case .pink: Color(hex: 0xff375f)
        case .white: .white
        }
    }

    /// The color to use, or nil for the widget's own color.
    @MainActor var resolved: Color? {
        switch self {
        case .standard: nil
        case .wallpaper:
            // Lift the wallpaper color a little so it reads on glass.
            WidgetManager.shared.wallpaperColor
                .map { Color(nsColor: $0.blended(withFraction: 0.15, of: .white) ?? $0) }
        default: swatch
        }
    }
}

extension Settings {
    static let widgetAccent = "widgetAccent"
}

extension WidgetKind {
    var accentKey: String { "widget.\(rawValue).accent" }

    /// Widgets that have a highlight color to change.
    var hasAccent: Bool {
        [.calendar, .upNext, .reminders, .music, .note, .countdown, .clock].contains(self)
    }

    @MainActor var accent: WidgetAccent {
        let d = UserDefaults.standard
        return WidgetAccent(rawValue: d.string(forKey: accentKey) ?? "")
            ?? WidgetAccent(rawValue: d.string(forKey: Settings.widgetAccent) ?? "") ?? .standard
    }
}

private struct WidgetAccentKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    /// The chosen accent, or nil when the widget should use its own color.
    var widgetAccent: Color? {
        get { self[WidgetAccentKey.self] }
        set { self[WidgetAccentKey.self] = newValue }
    }
}

extension Color {
    /// True for colors light enough that text on top of them should be dark.
    var isLight: Bool {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return false }
        let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return luminance > 0.7
    }
}
