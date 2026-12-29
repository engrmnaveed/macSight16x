// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the first run's screens put their parts, against D1, D2 and D6 (views.md §18, which names each departure). The
/// screen with no frame takes D6's places.
@MainActor
struct FirstRunGeometryTests {
    private func rects(_ page: FirstRunPage, vitals: GlanceVitalsModel? = GlanceSamples.calm) -> [String: CGRect] {
        WindowCheck.rects(of: FirstRunPreviewContent.screen(page, vitals: vitals))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    /// `.onb`: 680 × 480. Its footer: `height: 60px; padding: 0 20px 0 40px; gap: 8px`, the dots 6 and 6 apart.
    @Test(arguments: FirstRunPage.Kind.allCases)
    func `the window and its footer are the frames'`(kind: FirstRunPage.Kind) throws {
        let page = FirstRunSamples.page(kind)
        let rects = rects(page)
        expectRect(rects, "window", left: 0, top: 0, width: 680, height: 480)
        expectRect(rects, "footer", left: 0, top: 420, width: 680, height: 60)
        for number in 1 ... 4 {
            expectRect(rects, "step.\(number)", left: 40 + CGFloat(number - 1) * 12, top: 447, width: 6, height: 6)
        }
        #expect(rects["step.5"] == nil)
        expectRect(rects, "forward", top: 436, height: 28, right: 660)
        let forward = try part(rects, "forward")
        if page.buttons.back == nil {
            #expect(rects["back"] == nil)
        } else {
            expectRect(rects, "back", top: 436, height: 28, right: forward.minX - 8)
        }
    }

    /// D1: `gap: 24px; padding: 56px 40px 24px`, the mark 64 with its name 16 beside it, the title in two lines of 34.
    @Test func `the first screen has the mark, two lines of title, and its small lines at the foot`() throws {
        let rects = rects(FirstRunSamples.welcome)
        expectRect(rects, "mark", left: 40, top: 56, width: 64, height: 64)
        expectRect(rects, "name", left: 120, top: 75, height: 26)
        expectRect(rects, "title", left: 40, top: 144, height: 68)
        expectRect(rects, "paragraph.0", left: 40, top: 224, height: 18)
        expectRect(rects, "note.1", left: 40, top: 382, height: 14)
        expectRect(rects, "note.0", left: 40, top: 364, height: 14)
        // The frame's two lines are alike: neither is one word, and the title is narrower than one line of it.
        #expect(try part(rects, "title").width < FirstRunLayout.welcomeTitleWidth)
    }

    /// D2: `gap: 20px; padding: 44px 40px 0`, each half in the middle of what is left, the vitals as wide as Glance.
    @Test func `the second screen has its words beside Glance's vitals`() throws {
        let rects = rects(FirstRunSamples.vitals)
        expectRect(rects, "vitals", left: 292, top: 194, width: 348, height: 76)
        let title = try part(rects, "title"), last = try part(rects, "paragraph.1")
        #expect(abs((title.minY + last.maxY) / 2 - 232) <= 0.5)
        expectRect(rects, "title", left: 40, height: 34)
        expectRect(rects, "paragraph.0", left: 40, top: title.maxY + 12, height: 36)
        try expectRect(rects, "paragraph.1", left: 40, top: part(rects, "paragraph.0").maxY + 12, height: 36)
        #expect(last.maxX <= 272)
    }

    /// Before the first reading nothing stands where a value will, and nothing else moves.
    @Test(arguments: [FirstRunSamples.vitals, FirstRunSamples.menuBar()])
    func `before the first reading the vitals keep their room`(page: FirstRunPage) {
        let read = rects(page), unread = rects(page, vitals: nil)
        for (name, rect) in read where !name.hasPrefix("tile.") {
            #expect(unread[name] == rect, "\(name)")
        }
        #expect(!unread.keys.contains { $0.hasPrefix("tile.") })
    }

    /// No frame draws it. Each line is one line, inside the window's sides.
    @Test func `the third screen has what Sight doesn't show under its sentence`() throws {
        let rects = rects(FirstRunSamples.connections)
        expectRect(rects, "title", left: 40, top: 52, height: 34)
        expectRect(rects, "paragraph.0", left: 40, top: 98, height: 36)
        #expect(try part(rects, "paragraph.0").width <= 440)
        expectRect(rects, "list.heading", left: 40, top: 158, height: 18)
        for index in 0 ..< 5 {
            let top = 184 + CGFloat(index) * 26
            expectRect(rects, "list.\(index).cell", left: 40, top: top + 6, width: 6, height: 6)
            expectRect(rects, "list.\(index)", left: 54, top: top, height: 18)
            #expect(try part(rects, "list.\(index)").maxX <= 640)
        }
    }

    /// D6: `padding: 52px 40px 0`, the meter 64, its rows' names 12 beside it on lines of 16. Its gap of 28 is 24.
    @Test func `the last screen names each of the meter's rows beside it`() {
        let rects = rects(FirstRunSamples.menuBar())
        expectRect(rects, "title", left: 40, top: 52, height: 34)
        expectRect(rects, "paragraph.0", left: 40, top: 98, height: 18)
        expectRect(rects, "meter", left: 40, top: 140, width: 64, height: 64)
        let cells = GlanceSamples.calmMeter.cells(multiple: 4).filter { $0.column == 0 }
        for index in 0 ..< 4 {
            expectRect(rects, "meter.row.\(index)", left: 116, top: 140 + CGFloat(index) * 16, height: 16)
            #expect(cells[index].rect.midY == CGFloat(index) * 16 + 8, "a name is level with its row's cells")
        }
        expectRect(rects, "choices", left: 40, top: 228, width: 600)
    }

    @Test func `where there is no choice its line stands in their place`() {
        let rects = rects(FirstRunSamples.menuBar(insteadOfChoices: FirstRunSamples.moveToApplications))
        expectRect(rects, "insteadOfChoices", left: 40, top: 228, height: 18)
        #expect(rects["choices"] == nil)
    }

    /// Whichever screen a person in demo mode is on, it says so, whole and clear of the buttons. Nothing moves for it.
    @Test(arguments: FirstRunPage.Kind.allCases)
    func `a notice stands beside the steps on every screen`(kind: FirstRunPage.Kind) throws {
        let page = FirstRunSamples.page(kind)
        let plain = rects(page), noticed = rects(Self.demo(page))
        expectRect(noticed, "notice", left: 98, top: 443, height: 14)
        let notice = try part(noticed, "notice")
        let button = try part(noticed, page.buttons.back == nil ? "forward" : "back")
        #expect(notice.maxX + SightSpacing.space2 <= button.minX)
        // The first screen has one button and the most room. A notice that is narrower elsewhere is cut there.
        #expect(try notice.width == part(rects(Self.demo(FirstRunSamples.welcome)), "notice").width)
        #expect(plain["notice"] == nil)
        // Demo mode has another line under the login item's name, which begins where the other one does.
        #expect(noticed["login.caption"]?.origin == plain["login.caption"]?.origin)
        for (name, rect) in plain where name != "login.caption" {
            #expect(noticed[name] == rect, "\(name)")
        }
    }

    /// The same screen in demo mode.
    private static func demo(_ page: FirstRunPage) -> FirstRunPage {
        FirstRunPage(
            kind: page.kind, title: page.title, paragraphs: page.paragraphs, list: page.list, meterRows: page.meterRows,
            insteadOfChoices: page.insteadOfChoices, notes: page.notes, buttons: page.buttons, step: page.step,
            notice: FirstRunSamples.demoMode
        )
    }

    /// Settings' own rows in one card, 44 and 62 high as there, with a line between them.
    @Test func `the choices are two rows of one card, as wide as the screen`() {
        let rects = rects(FirstRunSamples.menuBar())
        expectRect(rects, "login", left: 40, top: 228, width: 600, height: 48)
        expectRect(rects, "updates.automatic", left: 40, top: 276, width: 600, height: 62)
        expectRect(rects, "login.switch", width: 44, height: 20, right: 624)
        expectRect(rects, "updates.switch", width: 44, height: 20, right: 624)
        expectRect(rects, "choices", left: 40, top: 228, width: 600, height: 110)
    }

    /// Whatever macOS says of the login item, also with the button to System Settings beside the line.
    @Test(arguments: LoginItemRow.Line.allCases)
    func `the choices stay clear of the footer with every line`(line: LoginItemRow.Line) throws {
        let view = FirstRunPreviewContent.screen(FirstRunSamples.menuBar(), login: line)
        let rects = WindowCheck.rects(of: view)
        #expect(try part(rects, "choices").maxY <= 420 - SightSpacing.space6)
        #expect((rects["login.open"] != nil) == SettingsPreviewContent.loginItem(line).offersLoginItems)
        for name in ["login.caption", "login.switch", "updates.automatic.caption", "updates.switch"] {
            let rect = try part(rects, name)
            #expect(rect.minX >= 40 && rect.maxX <= 640, "\(name)")
        }
    }

    /// The choices have room to grow: a line more under each, as when macOS stands in the way.
    @Test(arguments: FirstRunPage.Kind.allCases)
    func `nothing runs into the footer`(kind: FirstRunPage.Kind) {
        let rects = rects(FirstRunSamples.page(kind))
        let below = ["window", "footer", "forward", "back"]
        for (name, rect) in rects where !below.contains(name) && !name.hasPrefix("step.") {
            #expect(rect.maxY <= 420 - 2 * TypeStyle.caption.lineHeight || name.hasPrefix("note."), "\(name)")
            #expect(rect.minX >= 40 && rect.maxX <= 640, "\(name)")
        }
    }

    // MARK: The wordmark

    /// Design system §2.
    @Test func `the wordmark is the product's name in two parts`() {
        #expect(SightWordmark.numeral == "16x")
        #expect(SightWordmark.numeralStyle.weight == .medium && SightWordmark.numeralStyle.family == .mono)
        #expect(TypeStyle.title.weight == .semibold && TypeStyle.title.size == SightWordmark.numeralStyle.size)
    }
}
