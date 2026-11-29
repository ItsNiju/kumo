import AppKit
import EventKit
import SwiftUI

/// What clicking a widget does: open the matching app or settings page, open an event, join a call.
@MainActor
enum WidgetActions {
    static func open(app bundleID: String, fallback: URL? = nil) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } else if let fallback {
            NSWorkspace.shared.open(fallback)
        }
    }

    static func settings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }

    /// Shows the event in Calendar, or just opens Calendar if that doesn't work.
    static func show(_ event: EKEvent) {
        let id = event.eventIdentifier?.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        if !id.isEmpty, let url = URL(string: "ical://ekevent/\(id)?method=show&options=more"),
           NSWorkspace.shared.open(url) {
            return
        }
        open(app: "com.apple.iCal")
    }

    private static let meetingHosts = [
        "zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
        "facetime.apple.com", "whereby.com", "meet.jit.si", "chime.aws", "gotomeeting.com",
        "around.co", "discord.gg", "slack.com/huddle",
    ]

    /// A video call link from the event's URL, location or notes.
    static func meetingLink(_ event: EKEvent) -> URL? {
        var candidates: [URL] = []
        if let url = event.url { candidates.append(url) }
        let text = [event.location, event.notes].compactMap { $0 }.joined(separator: "\n")
        if !text.isEmpty, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(text.startIndex..., in: text)
            candidates += detector.matches(in: text, range: range).compactMap(\.url)
        }
        return candidates.first { url in
            let s = url.absoluteString.lowercased()
            return meetingHosts.contains { s.contains($0) }
        }
    }
}

// MARK: - Hover feedback

private struct WidgetTap: ViewModifier {
    let help: String
    let highlight: Bool
    let radius: CGFloat
    let action: () -> Void
    @State private var hover = false

    func body(content: Content) -> some View {
        content
            .background {
                if highlight {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.white.opacity(hover ? 0.1 : 0))
                        .padding(-5)
                }
            }
            .contentShape(Rectangle())
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.15)) { hover = inside }
                if inside { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
            }
            .onTapGesture(perform: action)
            .help(help)
    }
}

extension View {
    /// Makes the view clickable. `highlight` shows a soft background on hover (for rows).
    func widgetTap(_ help: String, highlight: Bool = false, radius: CGFloat = 8, action: @escaping () -> Void) -> some View {
        modifier(WidgetTap(help: help, highlight: highlight, radius: radius, action: action))
    }
}
