// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What the Activity page says once of what Sight may have missed (views.md §13.8), which no frame draws: under the
/// chips, in Network's words, type and ink, with B3's gap around it.
@MainActor
struct ActivityNotesTests {
    typealias State = ActivityStateTests

    private func rects(
        _ timeline: ActivityTimeline,
        depth: Depth = .glance,
        size: CGSize = ActivityPreviewContent.first
    ) -> [String: CGRect] {
        WindowCheck.rects(of: ActivityPreviewContent.content(.timeline(timeline), depth: depth, size: size))
    }

    private static func timeline(_ lines: [ActivityLine], offline: Bool = false) -> ActivityTimeline {
        ActivityTimeline(
            lines: lines, now: State.now, depth: .glance, notes: ActivitySamples.looks.notes, isOffline: offline
        )
    }

    @Test func `the notes stand under the chips and over the card, twelve apart`() throws {
        let rects = rects(ActivitySamples.looks)
        let chips = try #require(rects["chips"])
        expectRect(rects, "chips", left: 24, top: 20)
        expectRect(rects, "note.0", left: 24, top: chips.maxY + 12, height: 14)
        expectRect(rects, "note.1", left: 24, top: chips.maxY + 12 + 14 + 2, height: 14)
        expectRect(rects, "covers", left: 24, top: chips.maxY + 12 + 30 + 8, height: 14)
        expectRect(rects, "card", left: 24, top: chips.maxY + 12 + 30 + 8 + 14 + 12, width: 924)
        #expect(rects["note.2"] == nil)
    }

    /// Whose processes the day covers stands under the notes, and in their place where there are none.
    @Test func `whose processes the day covers is said with notes and without, on an empty day too`() throws {
        for lines in [[], [State.line(1, secondsAgo: 60)]] {
            let alone = rects(ActivityTimeline(
                lines: lines, now: State.now, depth: .glance, covers: .yourProcesses
            ))
            let chips = try #require(alone["chips"])
            expectRect(alone, "covers", left: 24, top: chips.maxY + 12, height: 14)
            let below = try #require(alone[lines.isEmpty ? "empty" : "card"])
            #expect(below.minY >= chips.maxY + 12 + 14 + 12)
            #expect(rects(Self.timeline(lines))["covers"] == nil, "with nothing given nothing is said")
        }
    }

    /// With none, the page is as B3 has it.
    @Test func `a page with nothing to say has no room for it`() throws {
        let rects = rects(ActivitySamples.timeline)
        let chips = try #require(rects["chips"])
        expectRect(rects, "card", top: chips.maxY + 12)
        #expect(rects["note.0"] == nil && rects["covers"] == nil)
    }

    /// "Nothing yet." is where silence is most easily read as nothing having happened.
    @Test func `an empty day and one offline say it too`() throws {
        let empty = rects(Self.timeline([], offline: true))
        let (banner, chips) = try (#require(empty["offline"]), #require(empty["chips"]))
        #expect(chips.minY > banner.maxY)
        expectRect(empty, "note.0", left: 24, top: chips.maxY + 12)
        let words = try #require(empty["empty"])
        #expect(try words.minY > #require(empty["note.1"]).maxY)
    }

    /// Where Sight cannot say that nothing happened, what it has seen stands where "Nothing yet." would, and the second
    /// sentence of that state, which says that something appears as soon as it happens, goes too.
    @Test func `an empty day says what was seen in the place of both its sentences`() throws {
        let missed = ActivitySamples.missed(lines: [])
        let seen = rects(missed)
        #expect(seen["empty"] != nil && seen["empty.detail"] == nil)
        let plain = rects(ActivityTimeline(lines: [], now: State.now, depth: .glance))
        #expect(plain["empty.detail"] != nil && plain["note.0"] == nil)
        // The sentence is longer than "Nothing yet.", and the smallest window holds it whole.
        let minimum = ActivityDetailStripTests.minimum
        let small = try #require(rects(missed, size: minimum)["empty"])
        #expect(small.minX >= 0 && small.maxX <= minimum.width)
        #expect(try small.minY > #require(rects(missed, size: minimum)["covers"]).maxY)
    }

    /// The table says over its rows, as the timeline over its lines, what was erased or could not be read.
    @Test func `the notes stand over the table too`() throws {
        let rects = rects(ActivityTimeline(
            lines: [], rows: ActivityTableSamples.rows, now: State.now, depth: .detail,
            notes: ActivitySamples.missed(lines: []).notes, mayHaveMissed: true
        ), depth: .detail)
        let chips = try #require(rects["chips"])
        let notes = try (0 ..< 3).map { try #require(rects["note.\($0)"], "note \($0)") }
        expectRect(rects, "note.0", left: 24, top: chips.maxY + 12)
        #expect(zip(notes, notes.dropFirst()).allSatisfy { $0.maxY < $1.minY })
        try expectRect(rects, "card", left: 24, top: #require(notes.last).maxY + 12, width: 924)
    }

    /// The smallest window holds each on one line, and a longer one wraps and is never cut.
    @Test func `a long note wraps`() throws {
        let minimum = ActivityDetailStripTests.minimum
        for place in 0 ..< 2 {
            expectRect(rects(ActivitySamples.looks, size: minimum), "note.\(place)", height: 14)
        }
        let long = ActivityTimeline(
            lines: ActivitySamples.lines, now: State.now, depth: .glance,
            notes: [Array(repeating: "Sight looks every 5 seconds.", count: 9).joined(separator: " ")]
        )
        let note = try #require(rects(long, size: minimum)["note.0"])
        #expect(note.height > 14 && note.maxX <= minimum.width - 24)
    }

    /// Lines worded at one depth are not drawn at another, and nor is what is said over them.
    @Test func `the notes of another depth are not drawn`() {
        let rects = rects(ActivitySamples.looks, depth: .detail)
        #expect(rects["note.0"] == nil && rects["covers"] == nil)
    }

    /// "That's everything so far today." is never said where something may have been missed.
    @Test func `beside a note the closing sentence is never said`() {
        let few = [State.line(1, secondsAgo: 60)]
        #expect(rects(State.timeline(few))["complete"] != nil)
        #expect(rects(Self.timeline(few))["complete"] == nil)
        let state = ActivityState.of(
            .timeline(Self.timeline(few)), depth: .glance, filter: .all, calendar: State.formatter.calendar
        )
        #expect(state.content == .lines && !state.isComplete)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `a note is in ink-2`(scheme: ColorScheme) throws {
        let view = ActivityPreviewContent.content(.timeline(ActivitySamples.looks))
        let rect = try #require(WindowCheck.rects(of: view, scheme: scheme)["note.1"])
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let inked = mostInked(pixels, in: rect, background: rgba(.surface0, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink2, scheme), "note.1")
    }
}
