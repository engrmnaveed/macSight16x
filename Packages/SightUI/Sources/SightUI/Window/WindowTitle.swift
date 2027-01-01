// SPDX-License-Identifier: Apache-2.0

import SwiftUI

public extension EnvironmentValues {
    /// The subtitle for windows showing the sample day, absent in live mode.
    @Entry var sightDemoNotice: String?
}

/// A panel has no title bar. Give its subtitle one compact row inside the rim.
struct PanelSubtitle: ViewModifier {
    @Environment(\.sightDemoNotice) private var notice

    func body(content: Content) -> some View {
        if let notice {
            VStack(spacing: 0) {
                Text(verbatim: notice)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize()
                    .frameProbe("demo.notice")
                    .frame(maxWidth: .infinity)
                    .frame(height: SightSize.sizeRowCompact)
                    .background(SightColor.surface1)
                content
            }
        } else {
            content
        }
    }
}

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
