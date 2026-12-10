// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The toolbar's title (B frames: `h1.t-heading`): the page's title in `heading`, and under it, when there is one, a
/// subtitle in `caption`, `ink-2`, such as the demo mode notice. It reads as one heading.
///
/// Drawn by Sight in the toolbar, so the title takes the design system's type; the window's own title and subtitle
/// carry the same words for the Window menu and VoiceOver, and are not drawn (views.md §7).
public struct WindowTitle: View {
    private let title: String
    private let subtitle: String?

    /// Makes the title, with a subtitle under it when one is given.
    public init(_ title: String, subtitle: String?) {
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: title)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .frameProbe("title.text")
            if let subtitle {
                Text(verbatim: subtitle)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .frameProbe("title.subtitle")
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .spoken(WindowSpoken.title(title, subtitle: subtitle))
        .accessibilityAddTraits(.isHeader)
        .frameProbe("title")
    }
}
