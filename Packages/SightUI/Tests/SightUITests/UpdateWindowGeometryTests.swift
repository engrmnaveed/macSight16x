// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the parts of the update window stand (docs/engineering/views.md §19.5). No frame draws it, so the numbers are
/// the ones the section gives. Sizes that text sets are checked to a point.
@MainActor
struct UpdateWindowGeometryTests {
    private typealias Samples = UpdateSamples

    private func rects(_ page: UpdateSamples.Page) -> [String: CGRect] {
        WindowCheck.rects(of: UpdatePreviewContent.window(page))
    }

    /// 62 for the words, 20 above and under them, and the footer's 52.
    @Test(arguments: UpdateSamples.all.map(\.name).filter { $0 != "offered" })
    func `whatever the window says beside an offer, it keeps its size`(name: String) throws {
        let page = try #require(Samples.all.first { $0.name == name }?.page)
        let rects = rects(page)
        expectRect(rects, "window", left: 0, top: 0, width: 440, height: 154)
        expectRect(rects, "footer", left: 0, top: 102, width: 440, height: 52)
        expectRect(rects, "headline", left: 20, top: 20)
        #expect(try #require(rects["headline"]).maxX <= 420.5)
    }

    /// The headline of two lines with the longest line that can stand under it: nothing is cut, and the window is a
    /// line of 18 higher.
    @Test func `two lines under the longest fault make the window a line higher`() {
        let rects = rects(Samples.Page(
            headline: Samples.listNotSigned.headline,
            detail: "Version 1.0.1 is available, but Sight can't install it by itself. "
                + "Last checked yesterday at 09:02.",
            buttons: Samples.listNotSigned.buttons
        ))
        expectRect(rects, "detail", left: 20, top: 64, height: 36, tolerance: 1)
        expectRect(rects, "footer", left: 0, top: 120, width: 440, height: 52, tolerance: 1)
        expectRect(rects, "window", width: 440, height: 172, tolerance: 1)
    }

    @Test func `an offer has the version, what changed and what the button does under one another`() {
        let rects = rects(Samples.offered)
        expectRect(rects, "headline", left: 20, top: 20, height: 20, tolerance: 1)
        expectRect(rects, "detail", left: 20, top: 44, height: 18, tolerance: 1)
        expectRect(rects, "notes.heading", left: 24, top: 78, height: 14, tolerance: 1)
        // Two lines of 18 with 4 between them, and 12 around them.
        expectRect(rects, "notes.card", left: 20, top: 96, width: 400, height: 64, tolerance: 1)
        expectRect(rects, "note.0", left: 32, top: 108, height: 18, tolerance: 1)
        expectRect(rects, "note.1", left: 32, top: 130, height: 18, tolerance: 1)
        expectRect(rects, "explanation", left: 20, top: 176, height: 14, tolerance: 1)
        expectRect(rects, "footer", left: 0, top: 210, width: 440, height: 52, tolerance: 1)
        expectRect(rects, "window", width: 440, height: 262, tolerance: 1)
    }

    /// The button that goes on is last, the one that ends it is beside it, and any other is at the other side.
    @Test func `the buttons stand where a window's buttons are`() throws {
        let rects = rects(Samples.notInstalled)
        expectRect(rects, "other", left: 20, top: 114, height: 28)
        expectRect(rects, "main", top: 114, height: 28, right: 420)
        let main = try #require(rects["main"])
        expectRect(rects, "closing", top: 114, height: 28, right: main.minX - 8)
        expectRect(self.rects(Samples.nothingNewer), "closing", top: 114, height: 28, right: 420)
    }

    /// While nothing can be pressed the footer stays, so nothing moves when a button comes back.
    @Test(arguments: ["unpacking", "installing"])
    func `with no button the footer is still there`(name: String) throws {
        let rects = try rects(#require(Samples.all.first { $0.name == name }?.page))
        #expect(rects["main"] == nil && rects["closing"] == nil && rects["other"] == nil)
        expectRect(rects, "footer", height: 52)
    }

    // MARK: The bar

    /// Both numbers come from the network, so a share outside the bar is drawn as its nearest end.
    @Test(arguments: [(0.25, 100.0), (1, 400), (0, 0), (1.5, 400), (-1, 0)])
    func `the bar is as long as the share that is here`(share: Double, length: CGFloat) {
        let rects = rects(Samples.Page(
            headline: "Downloading version 1.0.1.", detail: "3.0 MB of 12 MB", share: share,
            buttons: Samples.Page.Buttons()
        ))
        expectRect(rects, "bar", left: 20, top: 74, width: 400, height: 4, tolerance: 1)
        expectRect(rects, "bar.share", left: 20, width: length)
    }

    /// The first bytes bring the line with the amount. The bar is there before them.
    @Test func `the bar stays where it is when the first amount comes`() {
        let before = rects(Samples.Page(
            headline: "Downloading version 1.0.1.", share: 0, buttons: Samples.Page.Buttons()
        ))
        #expect(before["detail"] == nil)
        #expect(before["bar"] != nil && before["bar"] == rects(Samples.downloading)["bar"])
    }

    @Test func `where the amount isn't known there is no bar`() {
        for page in [Samples.checking, Samples.unpacking, Samples.installing] {
            #expect(rects(page)["bar"] == nil)
        }
    }

    // MARK: Long words

    /// Forty lines are the most an update brings (`UpdateNotes`). Past nine and a half of them the card scrolls, and
    /// the buttons stay on the smallest display.
    @Test func `many notes scroll in their card`() throws {
        let rects = rects(Samples.offeredWithMuch)
        expectRect(rects, "notes.card", left: 20, top: 96, width: 400, height: UpdateLayout.notesMaximum, tolerance: 1)
        #expect(try #require(rects["window"]).height < 480)
        #expect(rects["main"] != nil && rects["explanation"] != nil)
    }

    /// Nothing is cut: a long line goes on in the next.
    @Test func `a long note and a long headline wrap inside the window`() throws {
        let long = String(repeating: "words that go on ", count: 20)
        let rects = rects(Samples.Page(
            headline: long, detail: long, notes: Samples.Page.Notes(heading: "What changed", lines: [long]),
            buttons: Samples.offered.buttons
        ))
        for name in ["headline", "detail", "note.0"] {
            let part = try #require(rects[name])
            #expect(part.minX >= 20 && part.maxX <= 420.5 && part.height > 40, "\(name) is \(part)")
        }
        expectRect(rects, "window", width: 440)
    }
}
