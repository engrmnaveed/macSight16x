// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The Activity section against reference images, in light and dark: B3's lines at 1× in the first window's content
/// area, with their groups, chips, lead words and the gap's line; a day of looks, with what the page says once of what
/// Sight may have missed (§13.8), which no frame draws; F2's Unavailable, Loading and Empty states; B4's table at 4×
/// (views.md §13.10), with its header, cells, verdict chips and the gap's row, also with Increase Contrast; and B4's
/// selected row with its detail strip (§13.11), at the first window and at the smallest, where the rows that
/// fit above the strip are drawn, and a row with the strip's longest values at the smallest window, wrapped. This
/// guards against change only: the lead compares each reference with its frame (B3, B4, F2) when it is recorded. See
/// `ReferenceImages`.
@MainActor
struct ActivityReferenceTests {
    /// What the reference of a name shows: its page.
    static func page(_ name: String) -> ActivityPage? {
        switch name {
        case "activity-unavailable": .unavailable
        case "activity-loading": nil
        case "activity-empty": .timeline(ActivityTimeline(lines: [], now: ActivitySamples.now, depth: .glance))
        case "activity-1x-looks", "activity-1x-looks-minimum": .timeline(ActivitySamples.looks)
        case "activity-4x", "activity-4x-contrast", "activity-4x-selected": .timeline(ActivityTableSamples.timeline)
        case "activity-4x-selected-minimum": .timeline(ActivityDetailStripTests.fewer)
        case "activity-4x-longest-minimum": .timeline(ActivityDetailStripTests.longestTimeline)
        case "activity-4x-events", "activity-4x-other-account": .timeline(ActivityTableSamples.withEvents)
        case "activity-4x-events-minimum", "activity-4x-other-account-minimum":
            .timeline(ActivityEventRowViewTests.few)
        default: .timeline(ActivitySamples.timeline)
        }
    }

    /// The row of the table the reference of a name has selected, or none.
    static func selection(_ name: String) -> ActivityLine.Identity? {
        switch name {
        case "activity-4x-longest-minimum": ActivityDetailStripTests.longest.id
        case "activity-4x-events": ActivityLine.Identity(ActivityEventRowTests.start)
        case "activity-4x-events-minimum": ActivityLine.Identity(ActivityEventRowTests.read)
        case "activity-4x-other-account", "activity-4x-other-account-minimum":
            ActivityLine.Identity(ActivityEventRowTests.other)
        case _ where name.hasPrefix("activity-4x-selected"): ActivityTableSamples.selected
        default: nil
        }
    }

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let depth: Depth = name.hasPrefix("activity-4x") ? .detail : .glance
        let size = name.hasSuffix("-minimum") ? ActivityDetailStripTests.minimum : ActivityPreviewContent.first
        return try WindowCheck.image(
            of: ActivityPreviewContent.content(page(name), depth: depth, size: size, selection: selection(name)),
            scheme: scheme,
            increasedContrast: name.hasSuffix("-contrast")
        )
    }

    nonisolated static let names = [
        "activity-1x", "activity-1x-contrast", "activity-1x-looks", "activity-1x-looks-minimum",
        "activity-unavailable", "activity-loading", "activity-empty",
        "activity-4x", "activity-4x-contrast", "activity-4x-selected", "activity-4x-selected-minimum",
        "activity-4x-longest-minimum", "activity-4x-events", "activity-4x-events-minimum",
        "activity-4x-other-account", "activity-4x-other-account-minimum",
    ]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }
}
