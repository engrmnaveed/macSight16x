// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

extension EnvironmentValues {
    /// Only tests shorten the minute between requests for a newer Activity page.
    @Entry var activityRefreshInterval = Duration.seconds(60)
}

/// The Activity section's content (B3, F2; views.md §13.5, §13.8), in the F2 state `ActivityState` chooses: the
/// Unavailable banner while the day's connections cannot be shown; otherwise the Offline banner while the Mac has no
/// network path, the chips, and under them skeleton rows until the feed's first page, what there is to say of a day
/// with no line, the timeline at 1× or the table at 4× (B4). At 16×, which a later piece builds (P9) and Activity does
/// not offer yet, it is the empty content area. What the page says once of what Sight may have missed, and of whose
/// processes it saw, stands under the chips, whatever is under it.
///
/// While it is given `onRefresh`, which the app passes only while Activity can be seen, it asks the feed for a newer
/// page once a minute, so the times and the lines that read against the time ("is talking to", "was last seen")
/// move on. The chip chosen, what is open in the timeline and the table's order are the section's own while it is on
/// screen, and go back to where they began when it is left. The row selected in the table is the window's (`selection`,
/// `MainWindowState.activitySelection`), so that Escape clears it whatever holds the keyboard's focus.
public struct ActivitySectionView: View {
    private let page: ActivityPage?
    private let onRefresh: (@MainActor () -> Void)?
    @Binding private var selection: ActivityLine.Identity?
    @Binding private var isExplaining: Bool

    @Environment(\.sightDepth) private var depth
    @Environment(\.sightFormatter) private var formatter
    @Environment(\.activityRefreshInterval) private var refreshInterval
    @State private var filter = ActivityFilter.all
    @State private var sort = ActivitySort.newestFirst
    @State private var opened: ActivityOpened

    /// Makes the section's content from the feed's page, or `nil` before its first, the row selected in its table at
    /// 4× and whether its strip's explanation is open, and what to call once a minute while it is shown.
    public init(
        page: ActivityPage?,
        selection: Binding<ActivityLine.Identity?> = .constant(nil),
        isExplaining: Binding<Bool> = .constant(false),
        onRefresh: (@MainActor () -> Void)? = nil
    ) {
        self.init(
            page: page, selection: selection, isExplaining: isExplaining, initiallyOpened: ActivityOpened(),
            onRefresh: onRefresh
        )
    }

    /// Makes the section's content with lines and hours of the timeline open to begin with.
    init(
        page: ActivityPage?,
        selection: Binding<ActivityLine.Identity?>,
        isExplaining: Binding<Bool> = .constant(false),
        initiallyOpened: ActivityOpened,
        onRefresh: (@MainActor () -> Void)? = nil
    ) {
        self.page = page
        _selection = selection
        _isExplaining = isExplaining
        _opened = State(initialValue: initiallyOpened)
        self.onRefresh = onRefresh
    }

    public var body: some View {
        content(ActivityState.of(page, depth: depth, filter: filter, calendar: formatter.calendar))
            .task(id: onRefresh != nil) {
                guard let onRefresh else { return }
                await SystemRefresh.every(refreshInterval, perform: onRefresh)
            }
    }

    @ViewBuilder
    private func content(_ state: ActivityState) -> some View {
        switch state.content {
        case .none:
            SectionPlaceholder()
        case .unavailable:
            if case let .unavailable(words) = page {
                ActivityUnavailableView(words: words)
            }
        case .loading, .empty, .lines, .table:
            VStack(alignment: .leading, spacing: 0) {
                above(state)
                    .padding(ActivityLayout.aboveChips)
                if let timeline, state.content != .loading {
                    day(timeline, as: state.content)
                } else {
                    ActivitySkeleton()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The Offline banner, the chips, and what the page says once of the day.
    private func above(_ state: ActivityState) -> some View {
        VStack(alignment: .leading, spacing: SightSpacing.space3) {
            if state.isOffline {
                ActivityBanner(text: SystemText.offline)
                    .frameProbe("offline")
            }
            ActivityChips(selection: $filter, counts: timeline?.counts)
            if let timeline, timeline.depth == depth {
                ActivityDayWords(timeline: timeline)
            }
        }
    }

    /// The day under the chips: that there is nothing, the table at 4×, or the timeline.
    @ViewBuilder
    private func day(_ timeline: ActivityTimeline, as content: ActivityState.Content) -> some View {
        switch content {
        case .empty:
            ActivityEmptyView(nothing: timeline.nothing)
        case .table:
            ActivityTableView(
                timeline,
                filter: filter,
                sort: $sort,
                selection: $selection,
                isExplaining: $isExplaining
            )
        default:
            ActivityTimelineView(timeline, filter: filter, opened: $opened)
        }
    }

    /// The day's timeline, or `nil` before the first page and while there is none.
    private var timeline: ActivityTimeline? {
        guard case let .timeline(timeline) = page else { return nil }
        return timeline
    }
}

/// What the page says once of the whole day, over its lines: what Sight may have missed, then whose processes it saw.
/// Without either it is nothing at all, and takes no room.
struct ActivityDayWords: View {
    let timeline: ActivityTimeline

    var body: some View {
        if !timeline.notes.isEmpty || timeline.covers != nil {
            VStack(alignment: .leading, spacing: SightSpacing.space2) {
                DayNotes(notes: timeline.notes)
                if let covers = timeline.covers {
                    DayCovers(scope: covers)
                }
            }
        }
    }
}

/// The chips (B3: `.seg`, named "Show"): All, New, and Held and stopped, in the design system's segmented control. A
/// chip that keeps no line is disabled and its help tag says so; before the first page all can be chosen (F2,
/// Loading: "The filter is usable straight away"); with nothing yet, All is chosen and the others are disabled (F2,
/// Empty). The segment's words are `caption` (the frames' 11 pt chip text), `ink` when chosen and `ink-2` otherwise.
struct ActivityChips: View {
    @Binding var selection: ActivityFilter
    /// How many lines each chip keeps, or `nil` before the first page.
    let counts: [ActivityFilter: Int]?

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let counts = counts
        SightSegmentedControl(
            label: ActivityText.chips,
            options: ActivityFilter.allCases,
            selection: Self.shown($selection, counts: counts),
            name: \.name,
            help: { filter in counts.map { ActivitySpoken.chip(filter, counts: $0, formatter: formatter) } },
            isEnabled: { filter in counts.map(filter.isEnabled) ?? true },
            probe: "chips",
            segment: { filter, isSelected in
                Text(verbatim: filter.name)
                    .sightType(.caption)
                    .foregroundStyle(isSelected ? SightColor.ink : SightColor.ink2)
            }
        )
    }

    /// The binding the control is given: it reads the chip in force (`chosen`), so a chip that keeps no line never
    /// shows as chosen, and it writes the person's choice as made.
    static func shown(_ selection: Binding<ActivityFilter>, counts: [ActivityFilter: Int]?) -> Binding<ActivityFilter> {
        Binding {
            chosen(selection.wrappedValue, counts: counts)
        } set: { filter in
            selection.wrappedValue = filter
        }
    }

    /// The chip drawn as chosen for the one the person chose: the one in force once there are counts, so a chip that
    /// keeps no line gives way to All; before the first page, the one chosen.
    nonisolated static func chosen(_ selection: ActivityFilter, counts: [ActivityFilter: Int]?) -> ActivityFilter {
        counts.map(selection.inForce) ?? selection
    }
}

/// F2's Loading state: six skeleton rows at a line's final size in the timeline's card, for the moment before the
/// feed's first page. Never a spinner. Hidden from VoiceOver.
struct ActivitySkeleton: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(ActivityLayout.skeletonWidths.enumerated()), id: \.offset) { place, width in
                if place > 0 {
                    HairlineDivider()
                }
                HStack(spacing: SightSpacing.space3) {
                    SystemSkeleton(width: ActivityLayout.tile, height: ActivityLayout.tile)
                    SystemSkeleton(width: width)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    SystemSkeleton(width: ActivityLayout.skeletonTime)
                }
                .padding(.horizontal, SightSpacing.space4)
                .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow)
                .frameProbe("skeleton.\(place)")
            }
        }
        .systemCard()
        .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
        .accessibilityHidden(true)
        .frameProbe("card")
        .padding(ActivityLayout.belowChips)
    }
}

/// F2's Empty state: "Nothing yet." in `heading` and `ink`, and under it its second sentence in `body` and `ink-2`,
/// centred in the room left (`.empty`). Where Sight cannot say that nothing happened, what it has seen stands in the
/// place of both (`ActivityTimeline.nothing`): what may have been missed stands under the chips. No action: Sight finds
/// activity by itself.
struct ActivityEmptyView: View {
    let nothing: String?

    var body: some View {
        VStack(spacing: SightSpacing.space2) {
            // F2's own title is one short line. A sentence in its place can take two.
            Text(verbatim: nothing ?? ActivityText.emptyTitle)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .multilineTextAlignment(nothing == nil ? .leading : .center)
            if nothing == nil {
                Text(verbatim: ActivityText.emptyDetail)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: ActivityLayout.emptyWidth)
                    .frameProbe("empty.detail")
            }
        }
        .padding(SightSpacing.space8)
        .accessibilityElement(children: .combine)
        .frameProbe("empty")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A sentence Activity says once at the top (F2: `.banner`): `body` in `ink` on `surface-2` with `radius-md` corners,
/// with no button.
struct ActivityBanner: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .sightType(.body)
            .foregroundStyle(SightColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(SystemLayout.noticePadding)
            .frame(maxWidth: .infinity, minHeight: SystemLayout.noticeHeight, alignment: .leading)
            .background(
                SightColor.surface2,
                in: RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
            )
    }
}

/// F2's Unavailable state while the day's connections cannot be shown (the lead's ruling D8 on M2-11): the banner at
/// the top of the content, with no button, since there is nothing to turn on yet, and no chips, since there is nothing
/// to filter.
struct ActivityUnavailableView: View {
    let words: String

    var body: some View {
        ActivityBanner(text: words)
            .frameProbe("banner")
            .padding(WindowLayout.contentInsets)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
