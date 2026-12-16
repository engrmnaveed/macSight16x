// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What each segment of the shared segmented control gives accessibility (`SegmentSpoken`), for its three users: the
/// depth dial, the range control and Activity's chips. Where each element sits is not held here: SwiftUI builds no
/// accessibility tree in a unit test, so the frames are the screen check's (views.md §7.8, §13.8).
@MainActor
struct SegmentSpokenTests {
    /// The dial: each segment by name with artboard 00's help as its hint, only the chosen one selected, all enabled.
    @Test(arguments: Depth.allCases)
    func `the dial's segments say their names and help, and which is chosen`(chosen: Depth) {
        let segments = SegmentSpoken.segments(
            Depth.allCases, selection: chosen, name: \.name, help: \.help, isEnabled: { _ in true }
        )
        #expect(segments.map(\.element) == [
            SpokenElement(label: "Glance", hint: "Glance. Sentences."),
            SpokenElement(label: "Detail", hint: "Detail. Rows."),
            SpokenElement(label: "Inspect", hint: "Inspect. The instrument."),
        ])
        #expect(segments.map(\.isSelected) == Depth.allCases.map { $0 == chosen })
        #expect(segments.map(\.isEnabled) == [true, true, true])
    }

    /// The range control: each value in full with no hint, the chosen one selected.
    @Test func `the range control's segments are read in full with no hint`() {
        let segments = SegmentSpoken.segments(
            SystemRange.allCases, selection: .week, name: \.spoken, help: { _ in nil }, isEnabled: { _ in true }
        )
        #expect(segments.map(\.element.label) == ["1 hour", "24 hours", "7 days", "30 days"])
        #expect(segments.allSatisfy { $0.element.hint == nil })
        #expect(segments.map(\.isSelected) == [false, false, true, false])
    }

    /// The chips as Activity gives them: a chip that keeps no line cannot be chosen and says so as its hint; an
    /// enabled one counts its lines; the chip in force is the one selected.
    @Test func `the chips say their counts, which is chosen, and which cannot be`() {
        let counts: [ActivityFilter: Int] = [.all: 9, .new: 0, .heldAndStopped: 1]
        let formatter = ActivityStateTests.formatter
        let segments = SegmentSpoken.segments(
            ActivityFilter.allCases,
            selection: ActivityChips.chosen(.new, counts: counts),
            name: \.name,
            help: { ActivitySpoken.chip($0, counts: counts, formatter: formatter) },
            isEnabled: { $0.isEnabled(counts) }
        )
        #expect(segments == [
            SegmentSpoken(element: SpokenElement(label: "All", hint: "9 events"), isSelected: true, isEnabled: true),
            SegmentSpoken(
                element: SpokenElement(label: "New", hint: "Nothing to show yet"), isSelected: false, isEnabled: false
            ),
            SegmentSpoken(
                element: SpokenElement(label: "Held and stopped", hint: "1 event"), isSelected: false, isEnabled: true
            ),
        ])
    }

    /// The chosen segment, and only it, carries the selected trait.
    @Test func `only the chosen segment carries the selected trait`() {
        let segments = SegmentSpoken.segments(
            [1, 2, 3], selection: 2, name: { "\($0)" }, help: { _ in nil }, isEnabled: { $0 != 3 }
        )
        #expect(segments.map { $0.traits == .isSelected } == [false, true, false])
        #expect(segments.map { $0.traits.isEmpty } == [true, false, true])
        #expect(segments.map(\.isEnabled) == [true, true, false])
    }
}
