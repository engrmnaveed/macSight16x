// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

extension EnvironmentValues {
    /// Whether the timeline scrolls when it is taller than its room. Previews and frame checks set `false` to draw
    /// every line at once, since a `ScrollView` does not render into an image (views.md §5.1).
    @Entry var activityTimelineScrolls = true
}

/// The activity timeline at 1× (B3): the entries a chip keeps, newest first, in groups under headers that stick to
/// the top while the rows scroll (ruling D9), all in one card, a hairline in `line` above every row and every header
/// but the first. Under a short list of today's lines, shown whole under All with no gap, "That's everything so far
/// today." (F2, Very little). It takes prebuilt lines and words nothing; it reads no clock: each time is shown against
/// the timeline's own moment.
///
/// The card is one container for VoiceOver, named "Activity feed"; each header is a heading that reads its count, and
/// each line one element. Nothing animates.
public struct ActivityTimelineView: View {
    private let timeline: ActivityTimeline
    private let filter: ActivityFilter

    @Environment(\.activityTimelineScrolls) private var scrolls
    @Environment(\.sightFormatter) private var formatter

    /// Makes the timeline, showing what a chip keeps.
    public init(_ timeline: ActivityTimeline, filter: ActivityFilter = .all) {
        self.timeline = timeline
        self.filter = filter
    }

    public var body: some View {
        let groups = ActivityGroups.make(
            timeline.entries(filter.inForce(timeline.counts)),
            now: timeline.now,
            calendar: formatter.calendar
        )
        let isComplete = ActivityState.of(
            .timeline(timeline), depth: .glance, filter: filter, calendar: formatter.calendar
        ).isComplete
        if scrolls {
            ScrollView(.vertical) {
                content(LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    sections(groups)
                }, isComplete: isComplete)
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            content(VStack(alignment: .leading, spacing: 0) { sections(groups) }, isComplete: isComplete)
        }
    }

    private func sections(_ groups: [ActivityGroup]) -> some View {
        let starts = groups.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.entries.count) }
        return ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
            Section {
                ForEach(Array(group.entries.enumerated()), id: \.element.id) { offset, entry in
                    let place = starts[index] + offset
                    HairlineDivider()
                        .frameProbe("row.\(place).line")
                    switch entry {
                    case let .line(line):
                        ActivityRow(line: line, now: timeline.now, place: place)
                    case let .gap(gap):
                        ActivityGapRow(gap: gap, now: timeline.now, place: place)
                    }
                }
            } header: {
                ActivityGroupHeader(group: group, now: timeline.now, place: index)
            }
        }
    }

    private func content(_ rows: some View, isComplete: Bool) -> some View {
        VStack(alignment: .leading, spacing: SightSpacing.space3) {
            rows
                .systemCard()
                .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(ActivityText.feed)
                .frameProbe("card")
            if isComplete {
                Text(verbatim: ActivityText.complete)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .frameProbe("complete")
            }
        }
        .padding(ActivityLayout.belowChips)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// A group's header (B3: `.grp`): `ActivityLayout.groupHeader` high, `space-4` before and after, on `surface-2`, its
/// words in `caption` and `ink-3`, and a hairline above it but for the first. An hour's header also shows its count,
/// in `micro` and `ink-3`, at the trailing edge (F2, Very much). It is opaque, so rows scroll under it where it sticks.
/// A heading for VoiceOver that reads its count.
struct ActivityGroupHeader: View {
    let group: ActivityGroup
    let now: Date
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        VStack(spacing: 0) {
            if place > 0 {
                HairlineDivider()
            }
            HStack(spacing: SightSpacing.space3) {
                Text(verbatim: group.heading(now: now, formatter: formatter))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if group.showsCount {
                    Text(verbatim: group.count(formatter: formatter))
                        .sightType(.micro)
                        .foregroundStyle(SightColor.ink3)
                        .lineLimit(1)
                        .frameProbe("group.\(place).count")
                }
            }
            .padding(.horizontal, SightSpacing.space4)
            .frame(maxWidth: .infinity, minHeight: ActivityLayout.groupHeader, maxHeight: ActivityLayout.groupHeader)
            .background(SightColor.surface2)
            .frameProbe("group.\(place)")
        }
        .accessibilityElement(children: .ignore)
        .spoken(ActivitySpoken.header(group, now: now, formatter: formatter))
        .accessibilityAddTraits(.isHeader)
    }
}
