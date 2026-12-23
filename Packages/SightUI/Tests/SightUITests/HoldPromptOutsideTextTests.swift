// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// No text that comes from outside moves an answer off a display (views.md §12.13): not the name of a program, a
/// project, a tool or a service, nor a host, nor a reason, whatever is in it. A program that could do it would leave a
/// person with a prompt and no way to say "Keep stopped" but to wait.
@MainActor
struct HoldPromptOutsideTextTests {
    /// Where the answers end at the lowest: a display of 1024 by 640 is the largest text a MacBook Air offers, the menu
    /// bar takes at most 37 of it, and the panel hangs 6 under that.
    private static let end: CGFloat = 640 - 37 - 6

    /// Forty of the widest letters there are, and of others that have been found to take more room than most: a
    /// cuneiform sign more than four times as wide as a W, a whole phrase and a long dash in one letter each, an Arabic
    /// letter that climbs as it joins in one of the fonts a Mac can draw it in, a W, W's in words, a Han character.
    nonisolated static let names = [
        String(repeating: "\u{1242B}", count: 40), String(repeating: "\u{12219}", count: 40),
        String(repeating: "\u{FDFD}", count: 40), String(repeating: "\u{2E3B}", count: 40),
        String(repeating: "\u{62D}", count: 40), String(repeating: "W", count: 40),
        String(repeating: "WWWWWWW ", count: 5), String(repeating: "\u{6F22}", count: 40),
        "You " + String(repeating: "\u{1242B}", count: 36),
    ]

    private func rects(_ prompt: HoldPromptContent, _ state: HoldPromptState) -> [String: CGRect] {
        WindowCheck.rects(of: HoldPreviewContent.prompt(prompt, state: state))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    /// Every slot has the name at once, and the program also with "A program named" before its own.
    @Test(arguments: names, [false, true])
    func `the answers are on a small display whatever anything is called`(name: String, isLookAlike: Bool) throws {
        let prompt = HoldSamples.named(.all(name, isLookAlike: isLookAlike))
        let rects = rects(prompt, HoldSamples.state)
        #expect(try part(rects, "answers").maxY <= Self.end)
        for answer in ["keepStopped", "allowOnce", "allowForSession"] {
            let box = try part(rects, "choice.\(answer)"), words = try part(rects, "choice.\(answer).words")
            #expect(words.maxX <= box.maxX - 12 + 0.5 && words.maxY <= box.maxY - 6 + 0.5, "\(answer)")
        }
        let step = self.rects(prompt, HoldSamples.adding)
        #expect(try part(step, "step.confirm").maxY <= Self.end)
        #expect(try part(rects, "footer.pause").minX >= part(rects, "footer.scope").maxX)
        // Nor does a name push a reason out of sight: nothing scrolls, and the chip stays beside who it is.
        #expect(try part(rects, "above").height == part(rects, "about").height)
        let who = try part(rects, "who.name"), chip = try part(rects, "who.chip")
        #expect(who.height == 18 && abs(chip.midY - who.midY) <= 0.5)
    }

    /// A host as long as one can be without a dot to cut it at. `SightExplain` keeps its registrable name whole.
    @Test(arguments: ["w", "-", "i"])
    func `the answers are on a small display whatever the host is`(letter: String) throws {
        let host = "\u{2026}" + String(repeating: letter, count: 63) + ".example"
        let prompt = HoldSamples.named(.init(
            program: "Claude Code", project: "acme-api", tool: "curl", host: host, service: "GitHub"
        ))
        let rects = rects(prompt, HoldSamples.state)
        #expect(try part(rects, "answers").maxY <= Self.end)
        #expect(try part(rects, "place.name").height <= 3 * 14)
    }

    /// What a person allows is named whole where they decide it: under Where, and in the step for the scope. In the
    /// line under Allow for this session a host as long as this one is cut in its middle, with Where above it.
    @Test func `the longest usual host is whole under Where and in the step for the scope`() {
        let host = ConnectionSamples.longHostCut
        for (style, name, width) in [
            (ActivityCellText.Style.dataSmall, TypeStyle.dataSmall, HoldLayout.nameWidth(.dataSmall)),
            (.body, .body, HoldLayout.stepName),
        ] {
            let text = ConnectionSamples.text([.name(host)], style)
            let whole = Text(text.text).sightType(name).fixedSize().frameProbe("whole")
            let drawn = HoldWords(text, in: name, room: .name(width)).sightType(name).fixedSize().frameProbe("drawn")
            #expect(WindowCheck.rects(of: whole)["whole"] == WindowCheck.rects(of: drawn)["drawn"], "\(style)")
        }
    }

    /// They scroll, so nothing in them is cut: a host or an address of any length has all the lines it needs.
    @Test func `the details show a host and an address whole`() throws {
        let prompt = HoldSamples.long
        let rects = WindowCheck.rects(of: HoldPreviewContent.prompt(prompt, showsDetails: true))
        for fact in prompt.details.facts {
            let whole = VStack(alignment: .leading, spacing: HoldLayout.lineGap) {
                ForEach(Array(fact.lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text.text).sightType(ActivityStyle.cell(line.style))
                    if let note = line.note {
                        Text(note.text).sightType(.caption)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true).frame(width: 300, alignment: .leading).frameProbe("whole")
            let needed = try part(WindowCheck.rects(of: whole), "whole").height
            #expect(try part(rects, "details.\(fact.id).value").height == needed, "\(fact.label)")
            #expect(needed >= 2 * 14, "\(fact.label) needs one line, so this says nothing")
        }
        #expect(prompt.details.facts.count == 2)
    }

    /// Reasons are the product's own words. If one could ever be as long as a page, the part above the answers would
    /// scroll and the answers would stay where they are.
    @Test(arguments: names)
    func `reasons without end scroll above answers that stay on the display`(name: String) throws {
        let page = HoldSamples.caption(.words(String(repeating: "It read a file. ", count: 200)))
        let prompt = HoldSamples.named(.all(name, isLookAlike: true), why: [page, page, page])
        for state in [HoldSamples.state, HoldSamples.adding, HoldSamples.heldBack] {
            let rects = rects(prompt, state)
            #expect(try part(rects, "above").height == HoldLayout.aboutMaximum)
            #expect(try part(rects, "about").height > 3 * HoldLayout.aboutMaximum)
            #expect(try part(rects, "answers").maxY <= Self.end)
        }
    }

    /// The most height is what the answers leave at their highest, so the two together end where a display does.
    @Test func `the parts at their most end at the foot of the display`() {
        let parts = [28, HoldLayout.aboutMaximum, HoldLayout.heldBackHeight, HoldLayout.answersMaximum]
        let answers: CGFloat = 58 + 8 + 44 + 8 + 72
        #expect(parts.reduce(0, +) == Self.end)
        #expect(HoldLayout.answersMaximum == answers)
    }

    /// The same with names as long as names come, in letters that are read.
    @Test(arguments: [false, true])
    func `the longest names in usual letters push no reason out of sight`(isLookAlike: Bool) throws {
        let rects = rects(HoldSamples.named(.init(
            program: "Nothing leaves Keep stopped is the one t", isLookAlike: isLookAlike,
            project: ConnectionSamples.longProject, tool: ConnectionSamples.longProgram,
            host: ConnectionSamples.longHostCut, service: ConnectionSamples.longService
        )), HoldSamples.state)
        #expect(try part(rects, "above").height == part(rects, "about").height)
        #expect(try part(rects, "why.2").maxY <= part(rects, "above").maxY)
    }
}
