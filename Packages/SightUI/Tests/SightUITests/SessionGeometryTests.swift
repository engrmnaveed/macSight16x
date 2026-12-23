// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// B7's geometry against its frame (views.md §5.1, §14.8), at the first window and at the smallest, drawn whole since a
/// region that scrolls draws nothing into an image. The numbers are B7's: `.view`'s insets and `gap: 16px`; the 48 pt
/// tile; the timeline's `padding: 12px 16px`, its columns of 76 and 112 with 12 between, its lanes 18, 40, 18 and 12
/// high, 6 apart; the ledger's `124px minmax(0, 1fr) 84px 112px`.
@MainActor
struct SessionGeometryTests {
    /// The width of the content area of a window, and of a lane in it.
    struct Window: Sendable, CustomStringConvertible {
        let size: CGSize
        let lane: CGFloat

        var description: String {
            "\(size.width) wide"
        }
    }

    nonisolated static let windows = [
        Window(size: CGSize(width: 972, height: 708), lane: 680),
        Window(size: CGSize(width: 752, height: 548), lane: 460),
    ]

    private func rects(
        _ page: AgentSessionPage = SessionSamples.pageWatched,
        size: CGSize = CGSize(width: 972, height: 708),
        showsAll: Bool = false,
        contrast: Bool = false
    ) -> [String: CGRect] {
        WindowCheck.rects(
            of: SessionPreviewContent.content(page, size: size, showsAll: showsAll), increasedContrast: contrast
        )
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    // MARK: The page and its header

    @Test(arguments: windows)
    func `the parts are 16 apart inside the content's insets`(window: Window) throws {
        let rects = rects(size: window.size)
        let width = window.size.width - 48
        expectRect(rects, "header", left: 24, top: 20, width: width, height: 48)
        var last = try part(rects, "header")
        for name in ["summary", "timeline", "ledger"] {
            expectRect(rects, name, left: 24, top: last.maxY + 16, width: name == "ledger" ? 584 : width)
            last = try part(rects, name)
        }
    }

    /// B7: `minmax(0, 1fr) 316px`, 24 apart, which is 584 at the first window. A wider one gives the ledger the rest;
    /// a narrower one keeps its 584 while there is room for it.
    @Test func `the ledger is as wide as the cards to come beside it leave`() {
        #expect(SessionLayout.ledgerWidth(content: 972) == 584)
        #expect(SessionLayout.ledgerWidth(content: 1272) == 884)
        #expect(SessionLayout.ledgerWidth(content: 752) == 584)
        #expect(SessionLayout.ledgerWidth(content: 400) == 352)
        #expect(SessionLayout.ledgerWidth(content: 0) == 0)
    }

    @Test func `the header is the tile, 16 to the name with its chip 8 after it, and the line 4 under it`() throws {
        let rects = rects()
        expectRect(rects, "header.tile", left: 24, top: 20, width: 48, height: 48)
        expectRect(rects, "header.name", left: 88, top: 20, height: 26)
        let name = try part(rects, "header.name")
        expectRect(rects, "header.chip", left: name.maxX + 8, height: 20)
        let chip = try part(rects, "header.chip")
        #expect(abs(chip.midY - name.midY) <= 0.5)
        expectRect(rects, "header.line", left: 88, top: name.maxY + 4, height: 18)
    }

    @Test func `a part the page does not have is not drawn, and leaves no gap`() {
        let page = AgentSessionPage(
            id: .init(1), header: SessionSamples.header, notice: nil, ledger: SessionSamples.ledger
        )
        let rects = rects(page)
        #expect(rects["summary"] == nil && rects["timeline"] == nil)
        expectRect(rects, "ledger", top: 84)
        #expect(rects["notice"] == nil)
    }

    /// The line that says why the figures are the least there may have been stands right under the sentence with the
    /// first of them, at the content's edge as the sentence is, before the timeline and the ledger. It takes one line
    /// at the first window and at the smallest, and wraps where it is longer (`SessionWrapTests`).
    @Test(arguments: windows)
    func `the line that says why figures are at least is under the sentence, a part like the others`(
        window: Window
    ) throws {
        let rects = rects(SessionSamples.behind, size: window.size)
        var last = try part(rects, "header")
        for name in ["summary", "notice", "timeline", "ledger"] {
            expectRect(rects, name, left: 24, top: last.maxY + 16)
            last = try part(rects, name)
        }
        expectRect(rects, "notice", width: window.size.width - 48, height: 14)
    }

    /// The timeline and the ledger have figures of their own, so the line stands with no sentence over it too.
    @Test func `a page with no sentence has the line all the same, under its header`() throws {
        let page = AgentSessionPage(
            id: .init(1), header: SessionSamples.header, notice: SessionSamples.readLessFar,
            ledger: SessionSamples.behind.ledger
        )
        let rects = rects(page)
        #expect(rects["summary"] == nil)
        try expectRect(rects, "notice", left: 24, top: part(rects, "header").maxY + 16)
        try expectRect(rects, "ledger", left: 24, top: part(rects, "notice").maxY + 16)
    }

    // MARK: The timeline

    @Test(arguments: windows)
    func `the lanes are the frame's, in the frame's three columns`(window: Window) throws {
        let rects = rects(size: window.size)
        let card = try part(rects, "timeline")
        expectRect(rects, "timeline.title", left: card.minX + 16, top: card.minY + 12, height: 14)
        let title = try part(rects, "timeline.title")
        // Commands, 18 high, 8 under the title; then a row of marks and Network's 40, Files' 18 and the axis' 12, 6
        // apart.
        var top = title.maxY + 8
        for (name, height) in [("commands", 18.0), ("network", 14 + 40.0), ("files", 18.0)] {
            expectRect(rects, name, left: card.minX + 16, top: top, height: height)
            expectRect(rects, "\(name).name", left: card.minX + 16, width: 76)
            expectRect(rects, "\(name).lane", left: card.minX + 104, top: top, width: window.lane, height: height)
            expectRect(rects, "\(name).total", width: 112, right: card.maxX - 16)
            top += height + 6
        }
        expectRect(rects, "axis", left: card.minX + 104, top: top, width: window.lane, height: 12)
        expectRect(rects, "scales", left: card.minX + 104, top: top + 12 + 6, height: 14)
        let scales = try part(rects, "scales")
        #expect(abs(card.maxY - (scales.maxY + 12)) <= 0.5, "the card ends 12 under its last line")
    }

    @Test func `a lane's name and total are centred on its bars, whatever stands above them`() throws {
        let rects = rects()
        let bars = try part(rects, "network.bars")
        #expect(bars.height == 40)
        for name in ["network.name", "network.total"] {
            let words = try part(rects, name)
            #expect(abs(words.midY - bars.midY) <= 0.5, "\(name)")
        }
    }

    @Test(arguments: windows)
    func `a mark's glyph is centred on its time, above the bars, with its word 4 after it`(window: Window) throws {
        let rects = rects(size: window.size)
        let lane = try part(rects, "network.lane")
        let bars = try part(rects, "network.bars")
        for (place, share) in [0.28, 0.56].enumerated() {
            let glyph = try part(rects, "mark.\(place).glyph")
            #expect(abs(glyph.midX - (lane.minX + window.lane * share)) <= 0.5)
            #expect(abs(glyph.width - 10) < 0.01 && glyph.maxY <= bars.minY + 0.5)
            expectRect(rects, "mark.\(place).word", left: glyph.maxX + 4, height: 12)
        }
    }

    @Test func `with no mark the Network lane is the frame's 40, with no row kept for one`() {
        let timeline = SessionSamples.timeline(network: .seen(SessionSamples.bars, marks: [], total: "14 services"))
        let rects = rects(SessionSamples.page(timeline: timeline))
        expectRect(rects, "network", height: 40)
    }

    @Test(arguments: windows)
    func `a read is a diamond at its time, 5 down, with its words 12 after its middle`(window: Window) throws {
        let rects = rects(size: window.size)
        let lane = try part(rects, "files.lane")
        // 9:39:55, 1,675 seconds into 50 minutes.
        let middle = lane.minX + window.lane * 1675 / 3000
        expectRect(rects, "read.0.diamond", left: middle - 4, top: lane.minY + 5, width: 8, height: 8)
        expectRect(rects, "read.0.words", left: middle + 12, top: lane.minY + 2, height: 14)
        let words = try part(rects, "read.0.words")
        #expect(words.maxX <= lane.maxX)
    }

    @Test(arguments: windows)
    func `the axis has its start, its end and a time every ten minutes, none over another`(window: Window) throws {
        let rects = rects(size: window.size)
        let axis = try part(rects, "axis")
        expectRect(rects, "axis.start", left: axis.minX, top: axis.minY, height: 12)
        expectRect(rects, "axis.end", right: axis.maxX)
        for (place, share) in [0.16, 0.36, 0.56, 0.76].enumerated() {
            let label = try part(rects, "axis.\(place)")
            #expect(abs(label.midX - (axis.minX + window.lane * share)) <= 0.5)
        }
        let labels = try ["axis.start", "axis.0", "axis.1", "axis.2", "axis.3", "axis.end"].map { try part(rects, $0) }
        for (one, two) in zip(labels, labels.dropFirst()) {
            #expect(one.maxX + 4 <= two.minX, "a time runs into the next")
        }
    }

    /// The Files lane is gone, and the line under the lanes is 8 below them: 1 pt of dashes and 8 to the words, or 2
    /// and 7 with Increase Contrast.
    @Test(arguments: [false, true])
    func `while files are not watched a line under a dashed rule says so in place of the lane`(contrast: Bool) throws {
        let rects = rects(SessionSamples.page, contrast: contrast)
        #expect(rects["files"] == nil && rects["read.0.diamond"] == nil)
        let scales = try part(rects, "scales")
        let card = try part(rects, "timeline")
        let left = card.minX + 16
        expectRect(rects, "files.off", left: left, top: scales.maxY + 8, right: card.maxX - 16)
        expectRect(rects, "files.border", left: left, top: scales.maxY + 8, height: contrast ? 2 : 1)
        expectRect(rects, "files.words", left: left, top: scales.maxY + 8 + 9, height: 14)
    }

    @Test func `a lane that is not watched says why where its lane would be, and draws no lane`() throws {
        let timeline = SessionSamples.timeline(
            commands: .notWatched("Commands aren't being watched."),
            network: .notWatched("Connections aren't being watched.")
        )
        let rects = rects(SessionSamples.page(timeline: timeline))
        let card = try part(rects, "timeline")
        #expect(rects["commands.lane"] == nil && rects["network.lane"] == nil && rects["network.bars"] == nil)
        #expect(rects["scales"] == nil)
        expectRect(rects, "commands.words", left: card.minX + 104, height: 18)
        expectRect(rects, "network.words", left: card.minX + 104, height: 40)
    }

    // MARK: The ledger

    @Test(arguments: windows)
    func `a row is 28 high in the frame's columns, with a hairline above each category`(window: Window) throws {
        let rects = rects(size: window.size)
        let card = try part(rects, "ledger")
        expectRect(rects, "ledger.title", left: card.minX + 16, top: card.minY + 12, height: 14)
        var top = card.minY + 12 + 14 + 6
        for place in 0 ..< 8 {
            if place == 3 {
                #expect(rects["row.3.line"] == nil, "PyPI is in npm's category")
            } else {
                expectRect(rects, "row.\(place).line", left: card.minX, top: top, width: card.width, height: 1)
                top += 1
            }
            expectRect(rects, "row.\(place)", left: card.minX, top: top, width: card.width, height: 28)
            expectRect(rects, "row.\(place).category", left: card.minX + 16, width: 124)
            expectRect(rects, "row.\(place).name", left: card.minX + 16 + 124 + 12 + 12 + 8)
            expectRect(rects, "row.\(place).amount", width: 112, right: card.maxX - 16)
            expectRect(rects, "row.\(place).status", width: 92, right: card.maxX - 16 - 112 - 12)
            top += 28
        }
        expectRect(rects, "fold.line", top: top, height: 1)
        expectRect(rects, "fold", left: card.minX, top: top + 1, height: 28)
        expectRect(rects, "fold.words", left: card.minX + 16)
        expectRect(rects, "fold.button", height: 28, right: card.maxX - 16)
        let fold = try part(rects, "fold")
        #expect(abs(card.maxY - (fold.maxY + 8)) <= 0.5)
    }

    @Test(arguments: windows)
    func `what stays on this Mac is said on the row's one line`(window: Window) throws {
        let name = try part(rects(size: window.size), "row.6.name")
        #expect(name.height == 18)
        let line = NetworkServiceCell.line(title: SessionSamples.rows[12].name, owner: SessionSamples.rows[12].detail)
        #expect(String(line.characters) == "This Mac this Mac only")
        let alone = Text(line).sightType(.body).fixedSize().frameProbe("line")
        #expect(try #require(WindowCheck.rects(of: alone)["line"]).width <= name.width)
    }

    /// Near the lane's end the words stand before the glyph, which stays at its time.
    @Test(arguments: windows)
    func `a mark and a read near the lane's end are at their time, with their words before them`(
        window: Window
    ) throws {
        let time = SessionSamples.time(10, 1)
        let timeline = SessionSamples.timeline(
            network: .seen([], marks: [.init(notice: .stopped, time: time, spoken: "")], total: ""),
            files: .seen([.init(time: time, words: AgentWords(plain: "Read a file"))], total: "")
        )
        let rects = rects(SessionSamples.page(timeline: timeline), size: window.size)
        let lane = try part(rects, "network.lane")
        let middle = lane.minX + window.lane * 49 / 50
        let glyph = try part(rects, "mark.0.glyph")
        #expect(abs(glyph.midX - middle) <= 0.5)
        expectRect(rects, "mark.0.word", right: glyph.minX - 4)
        let diamond = try part(rects, "read.0.diamond")
        #expect(abs(diamond.midX - middle) <= 0.5)
        expectRect(rects, "read.0.words", right: middle - 12)
    }

    @Test func `show all draws fourteen rows and no fold line`() {
        let rects = rects(showsAll: true)
        #expect(rects["row.13"] != nil && rects["row.14"] == nil)
        #expect(rects["fold"] == nil && rects["fold.button"] == nil)
    }

    @Test func `a status with no glyph keeps its space, so names line up`() throws {
        let seen = SessionSamples.row(
            "seen", NetworkSamples.codeHosting, "Sample", "not known", status: .seenOnly, word: "Seen only"
        )
        let ledger = AgentSessionLedger(caption: "", rows: [SessionSamples.telemetry, seen, SessionSamples.filesDrop])
        let rects = rects(SessionSamples.page(timeline: nil, ledger: ledger))
        #expect(rects["row.0.glyph"] != nil && rects["row.1.glyph"] == nil)
        let names = try (0 ..< 3).map { try part(rects, "row.\($0).name").minX }
        #expect(Set(names).count == 1)
    }
}

/// The widths kept for words of the session's page against the widest words they must hold (views.md §14.8).
@MainActor
struct SessionRoomTests {
    /// The width of a text on one line, at a weight.
    private func width(_ text: String, _ style: TypeStyle, _ weight: TypeStyle.Weight) -> CGFloat {
        let view = Text(verbatim: text).networkType(style, weight: weight).fixedSize().frameProbe("text")
        return WindowCheck.rects(of: view)["text"]?.width ?? .infinity
    }

    @Test func `a time fits the room it is given on the axis`() {
        let formatter = FixedRendering.formatter
        let times = [(0, 50), (10, 50), (12, 40), (22, 0), (22, 40)].map {
            formatter.clockTime(SessionSamples.time($0.0, $0.1))
        }
        let widest = times.map { width($0, .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        #expect(widest <= SessionLayout.tickRoom - 4, "\(widest)")
        // The start's room and half a tick's hold the start's label and half a time's, and 2 points between them.
        #expect(widest + widest / 2 + 2 <= SessionLayout.startRoom + SessionLayout.tickRoom / 2, "\(widest)")
        #expect(width("Yesterday", .micro, TypeStyle.micro.weight) <= SessionLayout.tickRoom - 4)
        let end = times.map { width(SessionText.now($0), .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        #expect(end <= SessionLayout.endRoom + SessionLayout.tickRoom / 2 - widest / 2 - 2, "\(end)")
    }

    /// Other formats write a time wider: "10:50 a. m." in US Spanish. A few are wider than any room that leaves B7's
    /// four times at the smallest window, as Amharic's 61 (§14.8).
    @Test(arguments: ["en_US", "en_GB", "en_IN", "es_US", "es_MX", "de_DE", "fr_FR", "ja_JP", "ko_KR", "zh_TW"])
    func `a time keeps clear of its neighbors and of the end's label in other formats`(locale: String) throws {
        let formatter = try SightFormatter(
            locale: Locale(identifier: locale), calendar: Calendar(identifier: .gregorian),
            timeZone: #require(TimeZone(identifier: "UTC"))
        )
        let times = [(0, 50), (10, 50), (12, 40), (22, 40)].map {
            formatter.clockTime(SessionSamples.time($0.0, $0.1))
        }
        let widest = times.map { width($0, .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        let end = times.map { width(SessionText.now($0), .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        let room = SessionLayout.endRoom + SessionLayout.tickRoom / 2
        #expect(widest <= SessionLayout.tickRoom - 2 && end + widest / 2 + 2 <= room, "\(widest), \(end), \(room)")
    }

    @Test func `a day with its year fits the room it is given, beside another and beside the ends`() {
        let formatter = FixedRendering.formatter
        let days = [(2024, 12, 27), (2024, 11, 30), (2024, 10, 28), (2024, 3, 20)].map { year, month, day in
            let date = DateComponents(calendar: formatter.calendar, year: year, month: month, day: day).date
            return formatter.day(date ?? .distantPast, now: SessionSamples.now)
        }
        #expect(days.first == "Dec 27, 2024")
        let widest = days.map { width($0, .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        #expect(widest <= SessionLayout.yearRoom - 4, "\(widest)")
    }

    @Test func `a mark's word and a read's fit theirs at weight 600`() {
        let mark = SessionLayout.markGlyph + SessionLayout.markGap
        #expect(width("99 stopped", .micro, .semibold) + mark + 4 <= SessionLayout.markRoom)
        let read = SessionLayout.diamond / 2 + SessionLayout.readIndent
        #expect(width("Read your AWS credentials file", .caption, .semibold) + read + 4 <= SessionLayout.readRoom)
    }

    @Test func `every status word fits its column on one line`() {
        for (word, weight) in [
            ("Stopped by you", TypeStyle.Weight.semibold), ("In scope", .regular), ("Seen only", .regular),
        ] {
            #expect(width(word, .caption, weight) <= SessionLayout.statusWidth, "\(word)")
        }
    }

    @Test func `every category of the guide fits its column on one line`() {
        for title in ["Model providers", "Package registries", "Your own services", "Content delivery"] {
            #expect(width(title, .caption, .regular) <= SessionLayout.categoryWidth, "\(title)")
        }
    }
}
