import SwiftUI

/// Read-only release notes, capped to a scrollable height so a long changelog
/// doesn't push the restart controls off screen.
struct ReleaseNotesView: View {
    let notes: String
    var maxHeight: CGFloat = 180

    var body: some View {
        if notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("No release notes were provided.")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            ScrollView {
                Text(notes)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: maxHeight)
        }
    }
}
