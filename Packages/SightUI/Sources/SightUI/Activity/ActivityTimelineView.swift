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
/// A line that stands for several addresses opens to them in place, and the hours of a day of more than 200 lines
/// fold (views.md §13.8; `ActivityOpened`). A closed hour still shows its gaps and its lines that are worth a look.
///
/// The card is one container for VoiceOver, named "Activity feed"; each header is a heading that reads its count, and
/// each line one element. Nothing animates.
public struct ActivityTimelineView: View {
    private let timeline: ActivityTimeline
    private let filter: ActivityFilter
    @Binding private var opened: ActivityOpened

    @Environment(\.activityTimelineScrolls) private var scrolls
    @Environment(\.sightFormatter) private var formatter

    /// Makes the timeline, showing what a chip keeps, with nothing the person opened or closed.
    public init(_ timeline: ActivityTimeline, filter: ActivityFilter = .all) {
        self.init(timeline, filter: filter, opened: .constant(ActivityOpened()))
    }

    /// Makes the timeline with what is open in it.
    init(_ timeline: ActivityTimeline, filter: ActivityFilter, opened: Binding<ActivityOpened>) {
        self.timeline = timeline
        self.filter = filter
        _opened = opened
    }

    public var body: some View {
        let entries = timeline.entries(filter.inForce(timeline.counts))
        let groups = ActivityGroups.make(
            entries, now: timeline.now, calendar: formatter.calendar, programs: timeline.programs
        )
        let chevrons = ActivityChevrons(
            onRows: entries.contains { $0.line?.addresses != nil }, onHours: groups.contains(where: \.folds)
        )
        let isComplete = ActivityState.of(
            .timeline(timeline), depth: .glance, filter: filter, calendar: formatter.calendar
        ).isComplete
        Group {
            if scrolls {
                ScrollView(.vertical) {
                    content(LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        sections(groups, chevrons)
                    }, isComplete: isComplete)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                content(
                    VStack(alignment: .leading, spacing: 0) { sections(groups, chevrons) }, isComplete: isComplete
                )
            }
        }
        .onChange(of: presentHour) { passed, _ in
            opened.moveOn(from: passed)
        }
        .onChange(of: Set(groups.filter { $0.goingOnCount > 0 }.compactMap(\.hour))) { before, _ in
            opened.stayOpen(before)
        }
    }

    /// The first moment of the hour that holds the timeline's moment.
    private var presentHour: Date {
        ActivityHours.hour(of: timeline.now, now: timeline.now, calendar: formatter.calendar).start
    }

    private func sections(_ groups: [ActivityGroup], _ chevrons: ActivityChevrons) -> some View {
        let starts = groups.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.entries.count) }
        return ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
            let isOpen = opened.isOpen(group)
            Section {
                ForEach(Array(group.shown(isOpen: isOpen).enumerated()), id: \.element.id) { offset, entry in
                    let place = starts[index] + offset
                    HairlineDivider()
                        .frameProbe("row.\(place).line")
                    row(entry, place: place, hasChevrons: chevrons.onAny)
                }
            } header: {
                ActivityGroupHeader(
                    group: group, now: timeline.now, place: index, hasChevrons: chevrons.onHours, isOpen: isOpen
                ) {
                    opened.toggle(group)
                }
            }
        }
    }

    @ViewBuilder private func row(_ entry: ActivityEntry, place: Int, hasChevrons: Bool) -> some View {
        switch entry {
        case let .line(line):
            ActivityRow(
                line: line, now: timeline.now, place: place, hasChevrons: hasChevrons, isOpen: opened.isOpen(line)
            ) {
                opened.toggle(line)
            }
        case let .gap(gap):
            ActivityGapRow(gap: gap, now: timeline.now, place: place, hasChevrons: hasChevrons)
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

/// Where a timeline has chevrons, so that what has none beside them keeps their space.
private struct ActivityChevrons {
    let onRows: Bool
    let onHours: Bool

    var onAny: Bool {
        onRows || onHours
    }
}
