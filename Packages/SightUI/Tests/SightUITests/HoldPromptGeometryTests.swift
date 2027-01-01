// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the hold prompt puts its parts, against C1b (views.md §12.13): the numbers are the frame's, whose panel is 440
/// wide. Every departure is named there.
@MainActor
struct HoldPromptGeometryTests {
    private func rects(
        _ prompt: HoldPromptContent = HoldSamples.upload,
        _ state: HoldPromptState = HoldSamples.state,
        details: Bool = false
    ) -> [String: CGRect] {
        WindowCheck.rects(of: HoldPreviewContent.prompt(prompt, state: state, showsDetails: details))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    // MARK: C1b

    @Test func `the demo notice fits above the hold`() throws {
        let view = HoldPreviewContent.prompt(HoldSamples.upload, state: HoldSamples.state, showsDetails: false)
            .environment(\.sightDemoNotice, FirstRunSamples.demoMode)
        let frames = WindowCheck.rects(of: view)
        let notice = try part(frames, "demo.notice")
        #expect(try part(frames, "panel").contains(notice))
        #expect(try notice.maxY <= part(frames, "strip").minY)
    }

    /// C1b: `gap: 8px; height: 28px; padding: 0 16px`, the glyph 12, the countdown at the trailing edge.
    @Test func `the strip is 28 high across the panel`() {
        let rects = rects()
        expectRect(rects, "panel", left: 0, top: 0, width: 440)
        expectRect(rects, "strip", left: 0, top: 0, width: 440, height: 28)
        expectRect(rects, "strip.glyph", left: 16, top: 8, width: 12, height: 12)
        expectRect(rects, "strip.held", left: 36)
        expectRect(rects, "strip.countdown", right: 424)
    }

    /// C1b: `gap: 12px; padding: 16px 16px 14px`. The tile is 28 with 4 of its own beside the gap of 8.
    @Test func `who, what, where and why stand under each other at the frame's distances`() throws {
        let rects = rects()
        expectRect(rects, "who.tile", left: 16, top: 44, width: 28, height: 28)
        expectRect(rects, "who.name", left: 56)
        let name = try part(rects, "who.name"), chip = try part(rects, "who.chip"), rest = try part(rects, "who.rest")
        #expect(abs(chip.minX - (name.maxX + 8)) <= 0.5 && abs(rest.minX - (chip.maxX + 8)) <= 0.5)
        #expect(abs(name.midY - 58) <= 0.5 && abs(chip.midY - 58) <= 0.5 && abs(rest.midY - 58) <= 1)
        // Two lines of `t-title`.
        expectRect(rects, "sentence", left: 16, top: 84, height: 52)
        expectRect(rects, "place", left: 16, top: 148, width: 408)
        // `grid-template-columns: 96px minmax(0, 1fr); column-gap: 12px`, its lines 2 apart.
        expectRect(rects, "place.label", left: 16, top: 148, width: 96)
        expectRect(rects, "place.value", left: 124, top: 148, width: 300)
        let host = try part(rects, "place.name"), place = try part(rects, "place")
        expectRect(rects, "place.caption", left: 124, top: host.maxY + 2)
        expectRect(rects, "why", left: 16, top: place.maxY + 8, width: 408)
        expectRect(rects, "why.label", left: 16, width: 96)
        for line in 1 ... 2 {
            let above = try part(rects, "why.\(line - 1)")
            expectRect(rects, "why.\(line)", left: 124, top: above.maxY + 2)
        }
        // Then the held-back line's place, where the frame has 14 px and no line: a `caption`, 4 above it and 8 below.
        try expectRect(rects, "room.heldBack", left: 0, top: part(rects, "why").maxY, width: 440, height: 26)
    }

    /// C1b: `gap: 8px; padding: 0 16px 16px`, each 44 high with `padding: 0 12px`, its two lines in the middle.
    @Test func `the answers are 44 high at full width, and the room kept for them adds nothing`() throws {
        let rects = rects()
        var top = try part(rects, "room.heldBack").maxY
        for answer in ["keepStopped", "allowOnce", "allowForSession"] {
            expectRect(rects, "choice.\(answer)", left: 16, top: top, width: 408, height: 44)
            expectRect(rects, "choice.\(answer).words", left: 28, top: top + 6, height: 32)
            top += 52
        }
        let sentence = try part(rects, "sentence"), room = try part(rects, "room.sentence")
        #expect(room.height == sentence.height)
    }

    /// C1b: `gap: 4px; height: 44px; padding: 0 8px 0 16px`, 16 under the answers.
    @Test func `the footer is 44 high at the end of the panel`() throws {
        let rects = rects()
        let last = try part(rects, "choice.allowForSession")
        expectRect(rects, "footer", left: 0, top: last.maxY + 16, width: 440, height: 44)
        let footer = try part(rects, "footer"), pause = try part(rects, "footer.pause")
        let details = try part(rects, "footer.details")
        expectRect(rects, "footer.scope", left: 16)
        expectRect(rects, "footer.details", right: 432)
        expectRect(rects, "footer.pause", right: details.minX - 4)
        for name in ["footer.scope", "footer.pause", "footer.details"] {
            #expect(try abs(part(rects, name).midY - footer.midY) <= 0.5, "\(name)")
        }
        #expect(pause.height >= SightSize.sizeHit)
        expectRect(rects, "panel", height: footer.maxY)
    }

    // MARK: Other shapes

    @Test func `a prompt with no reasons and two answers closes up`() throws {
        let rects = rects(HoldSamples.address, HoldSamples.passing)
        #expect(rects["why"] == nil && rects["choice.allowForSession"] == nil && rects["footer.scope"] == nil)
        #expect(rects["room.allowForSession"] == nil, "no place is kept for an answer this hold can never offer")
        try expectRect(rects, "room.heldBack", top: part(rects, "place").maxY, height: 26)
        let last = try part(rects, "choice.allowOnce"), limit = try part(rects, "notes.0")
        #expect(abs(limit.minY - (last.maxY + 12)) <= 0.5)
        expectRect(rects, "footer", top: limit.maxY + 16, height: 44)
    }

    @Test func `a known service has a line of its own under the host`() throws {
        let rects = rects(HoldSamples.service)
        let host = try part(rects, "place.name")
        expectRect(rects, "place.service", left: 124, top: host.maxY + 2)
        #expect(rects["place.caption"] == nil)
    }

    /// Two answers and a step that says more than they do, as an app outside a session has.
    private nonisolated static let tallStep: HoldPromptContent = {
        let wide = HoldSamples.wide
        return HoldPromptContent(
            id: wide.id, held: wide.held, who: wide.who, sentence: wide.sentence, place: wide.place, why: wide.why,
            choices: [HoldSamples.keepStopped(), HoldSamples.allowOnce("This upload goes through.")],
            forms: HoldSamples.forms(wide.forms.sentences, working: [[HoldSamples.agent]]),
            scopeStep: wide.scopeStep, limit: nil, waiting: [], pause: wide.pause, details: wide.details
        )
    }()

    /// The step's sentence stands where the first answer did, its two controls under it. The answers have the room of
    /// the higher of the two before the step was ever open, so nothing moves when it opens and closes.
    @Test(arguments: [HoldSamples.upload, HoldSamples.service, HoldSamples.long, tallStep])
    func `the step for the scope opens in room that is there already`(prompt: HoldPromptContent) throws {
        let closed = rects(prompt), open = rects(prompt, HoldSamples.adding)
        for (name, rect) in closed where !name.hasPrefix("choice.") && name != "footer.link" {
            #expect(open[name] == rect, "\(name)")
        }
        let answers = try part(open, "answers"), sentence = try part(open, "step.sentence")
        expectRect(open, "step.sentence", left: 16, top: answers.minY)
        expectRect(open, "step.confirm", left: 16, top: sentence.maxY + 12)
        let confirm = try part(open, "step.confirm")
        expectRect(open, "step.back", left: confirm.maxX + 8, top: confirm.minY)
        #expect(confirm.maxY <= answers.maxY)
    }

    /// The one prompt above whose step is the higher part, without which the test says nothing of that case.
    @Test func `a step can be higher than the answers`() throws {
        let rects = rects(Self.tallStep)
        #expect(try part(rects, "answers").maxY > part(rects, "choice.allowOnce").maxY + 10)
    }

    /// The line that an answer is held back has its place on every prompt, and takes no other when it comes.
    @Test(arguments: [HoldSamples.upload, HoldSamples.address, HoldSamples.nowhere, HoldSamples.long])
    func `nothing moves when a line says that an answer is held back`(prompt: HoldPromptContent) throws {
        let without = rects(prompt), with = rects(prompt, HoldSamples.moved)
        for (name, rect) in without {
            #expect(with[name] == rect, "\(name)")
        }
        let line = try part(with, "heldBack"), place = try part(with, "room.heldBack")
        expectRect(with, "heldBack", left: 16, top: place.minY + 4, height: 14)
        #expect(line.maxX <= 424 && without["heldBack"] == nil)
        #expect(try part(with, "room.keepStopped").minY == place.maxY)
    }

    /// It has one line of room, so each of its forms is drawn whole on one: none is cut, and none is as wide as the
    /// room, which says that it was not.
    @Test(arguments: HoldSamples.HeldBack.allCases)
    func `each form of that line is whole in its room`(form: HoldSamples.HeldBack) throws {
        let state = HoldPromptState(countdown: HoldSamples.countdown, heldBack: form.line)
        let line = try part(rects(HoldSamples.upload, state), "heldBack")
        let free = HoldWords(form.line, in: .caption).sightType(.caption).fixedSize()
        #expect(try part(WindowCheck.rects(of: free.frameProbe("free")), "free").width == line.width)
        #expect(line.width < 408 && line.height == 14)
    }

    @Test(arguments: [HoldSamples.upload, HoldSamples.long])
    func `the details open under everything else and move nothing`(prompt: HoldPromptContent) throws {
        let closed = rects(prompt), open = rects(prompt, details: true)
        for (name, rect) in closed where !["panel", "footer.pause", "footer.details"].contains(name) {
            #expect(open[name] == rect, "\(name)")
        }
        let footer = try part(open, "footer"), details = try part(open, "details")
        expectRect(open, "details", left: 0, top: footer.maxY, width: 440)
        // Its hairline and at most 240, past which it scrolls.
        #expect(details.height <= 241 && (prompt.id != HoldSamples.long.id || details.height == 241))
        expectRect(open, "panel", height: details.maxY)
    }

    // MARK: As long as it comes

    /// How high a text is that is given a width and all the lines it needs, its names as wide as names are drawn.
    private func height(
        _ text: ActivityCellText,
        _ style: TypeStyle,
        width: CGFloat,
        room: HoldWords.Room? = nil
    ) throws -> CGFloat {
        let free = HoldWords(text, in: style, room: room).sightType(style).fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
        return try part(WindowCheck.rects(of: free.frameProbe("free")), "free").height
    }

    /// Every text of the prompt is as high as all its lines, so none is cut.
    @Test func `the longest prompt cuts no line`() throws {
        let prompt = HoldSamples.long, state = HoldSamples.addingWithEveryLine
        let rects = rects(prompt, HoldPromptState(countdown: state.countdown, lines: state.lines))
        var texts = [
            ("sentence", prompt.sentence, TypeStyle.title, CGFloat(408)),
            ("place.name", prompt.place.name.text, .dataSmall, 300),
        ]
        texts += try [("place.caption", #require(prompt.place.name.note), .caption, 300)]
        texts += prompt.why.enumerated().map { ("why.\($0)", $1, .caption, 300) }
        texts += state.lines.enumerated().map { ("notes.said.\($0)", $1, .body, 408) }
        texts += prompt.waiting.enumerated().map { ("notes.\($0)", $1, .caption, 408) }
        for (name, text, style, width) in texts {
            #expect(try part(rects, name).height == height(text, style, width: width), "\(name)")
        }
        for choice in prompt.choices {
            let words = try part(rects, "choice.\(choice.answer).words")
            let label = try height(choice.label, .body, width: 384)
            #expect(try words.height == label + height(choice.consequence, .caption, width: 384), "\(choice.answer)")
        }
        let step = try #require(prompt.scopeStep)
        let sentence = try part(self.rects(prompt, HoldSamples.adding), "step.sentence")
        #expect(try sentence.height == height(step.sentence, .body, width: 408, room: .name(HoldLayout.stepName)))
    }

    @Test func `the longest prompt keeps every part inside the panel`() throws {
        let rects = rects(HoldSamples.long)
        let panel = try part(rects, "panel")
        for (name, rect) in rects {
            #expect(panel.insetBy(dx: -0.5, dy: -0.5).contains(rect), "\(name) is \(rect)")
        }
        for answer in ["keepStopped", "allowOnce", "allowForSession"] {
            let box = try part(rects, "choice.\(answer)"), words = try part(rects, "choice.\(answer).words")
            #expect(words.maxX <= box.maxX - 12 + 0.5 && words.maxY <= box.maxY - 6 + 0.5, "\(answer)")
        }
        let pause = try part(rects, "footer.pause"), scope = try part(rects, "footer.scope")
        #expect(pause.minX >= scope.maxX, "the pause is cut before it runs into the link")
    }

    /// Every line of the details is there too: a reason of two lines is as high beside its strength as it needs. And
    /// the word beside each reason is its own: no two strengths are as wide as each other.
    @Test func `the details cut no line, and each reason has its own strength`() throws {
        let prompt = HoldSamples.upload
        let rects = rects(prompt, details: true)
        var widths: Set<CGFloat> = []
        for (place, signal) in prompt.details.signals.enumerated() {
            let row = try part(rects, "details.signal.\(place)")
            let strength = Text(verbatim: signal.strength ?? "").sightType(.caption).fixedSize()
            let beside = try part(WindowCheck.rects(of: strength.frameProbe("free")), "free").width
            #expect(try row.height == height(signal.text, .caption, width: 300 - 12 - beside), "\(place)")
            #expect(try part(rects, "details.signal.\(place).strength").width == beside, "\(place)")
            widths.insert(beside)
        }
        #expect(try part(rects, "details.signal.1").height > 14, "no reason has two lines, so this says nothing")
        #expect(widths.count == 3, "two strengths are as wide as each other, so this says nothing")
    }
}
