// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

extension EnvironmentValues {
    /// Whether the timeline scrolls when it is taller than its room. Previews and frame checks set `false` to draw
    /// every line at once, since a `ScrollView` does not render into an image (views.md §5.1).
    @Entry var activityTimelineScrolls = true
}

/// The activity timeline at 1× (B3): the lines, newest first, in one card inside the content's insets, a hairline in
/// `line` between two lines. It scrolls when the lines are taller than the window. It takes prebuilt lines and words
/// nothing; it reads no clock: each time is shown against the timeline's own moment.
///
/// The card is one container for VoiceOver, named "Activity feed", and each line one element in it. Nothing animates.
/// The group headers, the chips and the states other than Unavailable come with the timeline's fourth piece (P4).
public struct ActivityTimelineView: View {
    private let timeline: ActivityTimeline

    @Environment(\.activityTimelineScrolls) private var scrolls

    /// Makes the timeline.
    public init(_ timeline: ActivityTimeline) {
        self.timeline = timeline
    }

    public var body: some View {
        if scrolls {
            ScrollView(.vertical) {
                card(LazyVStack(alignment: .leading, spacing: 0) { rows })
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            card(VStack(alignment: .leading, spacing: 0) { rows })
        }
    }

    private var rows: some View {
        ForEach(Array(timeline.lines.enumerated()), id: \.element.id) { place, line in
            if place > 0 {
                HairlineDivider()
                    .frameProbe("row.\(place).line")
            }
            ActivityRow(line: line, now: timeline.now, place: place)
        }
    }

    private func card(_ content: some View) -> some View {
        content
            .systemCard()
            .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ActivityText.feed)
            .frameProbe("card")
            .padding(WindowLayout.contentInsets)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
