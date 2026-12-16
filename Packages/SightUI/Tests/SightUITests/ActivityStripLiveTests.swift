// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The table as the window draws it, with its rows in a scroll view and the strip under it (views.md §13.12), at the
/// heights of the sweep: the room is offered to the strip first, so that it has the height the table drawn whole gives
/// it, up to its cap, and the table keeps its five rows. (`ImageRenderer` lays a scroll view's content out and reports
/// its frames, though it draws none of it, so this holds the arrangement the window makes; what it cannot hold is what
/// the app does as a person resizes, scrolls or presses keys: views.md §13.12's Verify list.)
@MainActor
struct ActivityStripLiveTests {
    /// The table of the day's sample rows with `strip`'s row last and selected, its rows in a scroll view.
    static func live(_ strip: ActivityTableRow, isOffline: Bool, area: CGSize) -> some View {
        let timeline = ActivityTimeline(
            lines: [],
            rows: ActivityTableSamples.rows + [strip],
            now: ActivitySamples.now,
            depth: .detail,
            isOffline: isOffline
        )
        return WindowContentArea {
            ActivitySectionView(page: .timeline(timeline), selection: .constant(strip.id))
        }
        .environment(\.sightDepth, .detail)
        .environment(\.activityTimelineScrolls, true)
        .frame(width: area.width, height: area.height, alignment: .topLeading)
        .clipped()
        .frameProbe("content")
    }

    /// At each height, with the Offline notice and without: the strip is as high as it is where the table is drawn
    /// whole with five rows above it, and nothing is over a row or over the strip's own fields.
    static func expectLiveIsAsWhole(_ strip: ActivityTableRow) {
        for isOffline in [true, false] {
            for height in ActivityStripSweepTests.heights {
                let area = ActivityStripSweepTests.area(window: height)
                let live = WindowCheck.rects(of: Self.live(strip, isOffline: isOffline, area: area))
                let whole = WindowCheck.rects(of: ActivityStripSweepTests.view(strip, isOffline: isOffline, area: area))
                let note = "a window 960 × \(height), notice \(isOffline)"
                guard let inWindow = live["strip"], let drawnWhole = whole["strip"] else {
                    Issue.record("\(note): the strip is not drawn")
                    continue
                }
                #expect(
                    abs(inWindow.height - drawnWhole.height) <= 0.5,
                    "\(note): the strip is \(inWindow.height) high, drawn whole \(drawnWhole.height)"
                )
                let room = ActivityStripSweepTests.room(area, isOffline: isOffline)
                let wrong = ActivityStripSweepTests.wrong(live, room: room)
                #expect(wrong.isEmpty, "\(note): \(wrong)")
            }
        }
    }

    @Test(arguments: ActivityStripSweepTests.names)
    func `a tall sentence's strip has the height the table drawn whole gives it`(name: String) {
        Self.expectLiveIsAsWhole(ActivityStripCapTests.hostile(name))
    }

    @Test func `the longest ordinary strip has the height the table drawn whole gives it`() {
        Self.expectLiveIsAsWhole(ActivityDetailStripTests.longest)
    }

    /// A strip that needs room, under a table with more rows than the room holds, is held to its cap and not to half
    /// of the room, and the table keeps its header and five rows.
    @Test func `a strip that needs the cap has it, and the table keeps five rows`() throws {
        let strip = ActivityStripCapTests.hostile(ActivityStripCapTests.ligatures)
        for isOffline in [true, false] {
            let area = ActivityStripSweepTests.area(window: 700)
            let room = ActivityStripSweepTests.room(area, isOffline: isOffline)
            let rects = WindowCheck.rects(of: Self.live(strip, isOffline: isOffline, area: area))
            let inWindow = try #require(rects["strip"])
            let cap = ActivityLayout.stripMaximum(available: room)
            #expect(inWindow.height > room / 2, "more than half of the room: \(inWindow.height) of \(room)")
            #expect(abs(inWindow.height - cap) <= 0.5, "the cap, \(cap): \(inWindow.height)")
            let header = try #require(rects["card"])
            #expect(inWindow.minY - ActivityLayout.aroundStrip.top - header.minY >= ActivityLayout.tableMinimum - 0.5)
        }
    }

    /// Under a table that has room, the strip sits right under it, a gap below the card of rows.
    @Test func `under a table that fits, the strip sits right under it`() throws {
        for isOffline in [true, false] {
            for height in [CGFloat(800), 850, 900] {
                let area = ActivityStripSweepTests.area(window: height)
                let rects = WindowCheck.rects(
                    of: Self.live(ActivityDetailStripTests.longest, isOffline: isOffline, area: area)
                )
                let card = try #require(rects["card"])
                let strip = try #require(rects["strip"])
                let note = "a window 960 × \(height), notice \(isOffline)"
                #expect(
                    abs(strip.minY - (card.maxY + ActivityLayout.aroundStrip.top)) <= 0.5,
                    "\(note): the card ends at \(card.maxY), the strip starts at \(strip.minY)"
                )
            }
        }
    }
}
