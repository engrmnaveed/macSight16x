// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The line at the foot of Glance while a newer version of Sight is known (M6-02, docs/engineering/views.md §19.6):
/// one sentence, and the button that opens the update window.
public struct GlanceUpdate: Sendable, Hashable {
    let text: String
    let button: String?

    /// Makes the line. It is there only with a newer version, so nothing here says that there is none. Without a button
    /// it is its words alone, as in demo mode: nothing in Glance is shown that can't be pressed.
    public init(text: String, button: String?) {
        self.text = text
        self.button = button
    }
}

/// The line, between what Glance shows and its footer. It never scrolls away and takes no color of a status: an update
/// is nothing that needs the person.
struct GlanceUpdateRow: View {
    let update: GlanceUpdate
    let open: @MainActor () -> Void

    var body: some View {
        HStack(spacing: SightSpacing.space2) {
            Text(verbatim: update.text)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .frameProbe("update.text")
            Spacer(minLength: 0)
            if let button = update.button {
                Button(button, action: open)
                    .buttonStyle(.sightQuiet)
                    // The Tab key leads to the button alone, so it says the line too.
                    .accessibilityHint(update.text)
                    .frameProbe("update.button")
            }
        }
        .padding(.leading, SightSpacing.space3)
        .padding(.trailing, SightSpacing.space2)
        .frame(height: GlanceLayout.updateHeight)
        .background(SightColor.surface0)
    }
}
