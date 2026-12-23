// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What a press on the hold prompt can reach (views.md §12.13): each control answers in its own box and in no other's,
/// and where nothing is offered there is nothing to press. And that what is read is the plain reading of each text, not
/// what is drawn.
@MainActor
struct HoldPromptPressTests {
    private nonisolated static let states = [HoldSamples.state, HoldSamples.adding, HoldSamples.heldBack]

    /// The control each probe stands for, by what VoiceOver calls it.
    private func boxes(_ prompt: HoldPromptContent, _ state: HoldPromptState) -> [String: CGRect] {
        let rects = WindowCheck.rects(of: HoldPreviewContent.prompt(prompt, state: state))
        var names = ["footer.details": prompt.details.show.spoken]
        for choice in prompt.choices {
            names["choice.\(choice.answer)"] = choice.label.spoken
        }
        names["footer.pause"] = prompt.pause?.spoken
        names["footer.link"] = prompt.scopeStep?.opens.spoken
        names["step.confirm"] = prompt.scopeStep?.confirm.spoken
        names["step.back"] = prompt.scopeStep?.back.spoken
        return Dictionary(uniqueKeysWithValues: names.compactMap { probe, label in rects[probe].map { (label, $0) } })
    }

    /// A control that answered beyond its box would take a press meant for the one beside it. The place an assistive
    /// program is given is the shape that takes the click.
    @Test(.readsAccessibilityTree, arguments: [
        HoldSamples.upload, HoldSamples.gaveUp, HoldSamples.address, HoldSamples.service, HoldSamples.nowhere,
        HoldSamples.long,
    ], states)
    func `every control answers in its own box and in no other's`(
        prompt: HoldPromptContent, state: HoldPromptState
    ) throws {
        let boxes = boxes(prompt, state)
        let buttons = AccessibilityTree(HoldPreviewContent.prompt(prompt, state: state)).buttons
        #expect(Set(buttons.map(\.label)) == Set(boxes.keys))
        #expect(buttons.count == boxes.count)
        for button in buttons {
            let box = try #require(boxes[button.label], "\(button.label)")
            #expect(
                abs(button.frame.minX - box.minX) <= 0.5 && abs(button.frame.maxX - box.maxX) <= 0.5
                    && abs(button.frame.minY - box.minY) <= 0.5 && abs(button.frame.maxY - box.maxY) <= 0.5,
                "\(button.label) answers at \(button.frame), and is drawn at \(box)"
            )
            for other in buttons where other.label != button.label {
                let shared = button.frame.intersection(other.frame)
                #expect(shared.isNull || shared.width <= 0.5 || shared.height <= 0.5, "\(button.label), \(other.label)")
            }
        }
    }

    /// What `every control answers in its own box and in no other's` would see: two buttons, the first of which answers
    /// over the second.
    @Test(.readsAccessibilityTree)
    func `a control that answers beyond its box is seen`() throws {
        let view = VStack(spacing: 8) {
            Button {} label: {
                Text(verbatim: "Keep stopped").frame(width: 100, height: 44).contentShape(Rectangle().inset(by: -30))
            }
            Button {} label: { Text(verbatim: "Allow once").frame(width: 100, height: 44) }
        }.buttonStyle(.plain)
        let tree = AccessibilityTree(view)
        let first = try #require(tree.button("Keep stopped")), second = try #require(tree.button("Allow once"))
        #expect(first.frame.intersection(second.frame).height > 5)
    }

    /// While the step for the scope stands in their place the answers are not there at all, nor is the link that opened
    /// it: no button that is only hidden or switched off. Their places are, so that nothing moves.
    @Test(arguments: [HoldSamples.upload, HoldSamples.long])
    func `under the step for the scope there is no answer`(prompt: HoldPromptContent) {
        let closed = WindowCheck.rects(of: HoldPreviewContent.prompt(prompt))
        let open = WindowCheck.rects(of: HoldPreviewContent.prompt(prompt, state: HoldSamples.adding))
        let controls = ["choice.keepStopped", "choice.allowOnce", "choice.allowForSession", "footer.link"]
        for name in controls {
            #expect(closed[name] != nil && open[name] == nil, "\(name)")
        }
        for name in ["room.keepStopped", "room.allowOnce", "room.allowForSession", "footer.scope"] {
            #expect(closed[name] != nil && open[name] == closed[name], "\(name)")
        }
    }

    // MARK: What is read

    /// Why an answer is missing stands first under the answers, also where there is more to say.
    @Test(.readsAccessibilityTree)
    func `why an answer is missing is read whatever waits besides`() throws {
        let words = AccessibilityTree(HoldPreviewContent.prompt(HoldSamples.nowhere)).elements.map(\.words)
        let last = try #require(words.firstIndex { $0.hasPrefix("AXButton | Allow once") })
        #expect(Array(words[(last + 1)...].prefix(3)) == [
            "AXStaticText | Sight can't see where this goes, so it can only allow it once.",
            "AXStaticText | 2 connections are waiting.",
            "AXStaticText | Sight doesn't know how much all of them would send.",
        ])
        #expect(HoldSamples.address.waiting.isEmpty && HoldSamples.address.limit != nil, "and where nothing does")
    }

    /// A text whose two readings share no word.
    private func heard(_ words: String, _ style: ActivityCellText.Style) -> ActivityCellText {
        ActivityCellText(text: "Drawn", names: [], spoken: words, style: style)
    }

    /// A prompt drawn with one word everywhere, whose plain readings say what each text is.
    private var twoReadings: HoldPromptContent {
        let keeps = HoldPromptContent.Choice(
            .keepStopped, label: heard("keep", .body), consequence: heard("what keep does", .caption)
        )
        let session = HoldPromptContent.Choice(
            .allowForSession, label: heard("session", .body), consequence: heard("what session does", .caption),
            detail: heard("how long", .caption)
        )
        return HoldPromptContent(
            id: HoldSamples.identity(7), held: heard("held", .body),
            who: .init(
                .bot, name: heard("who", .body), project: heard("project", .caption), tool: heard("tool", .caption)
            ),
            sentence: heard("sentence", .title),
            place: .init(
                .init(heard("place", .dataSmall), style: .dataSmall, note: heard("caption", .caption)),
                service: heard("service", .caption)
            ),
            why: [heard("why 1", .caption), heard("why 2", .caption)], choices: [keeps, session],
            forms: .init(sentences: [heard("a form", .title)], answers: [
                .init(.keepStopped, label: keeps.label, consequences: [heard("a form", .caption)]),
            ]),
            scopeStep: .init(
                opens: heard("opens", .body), sentence: heard("adds", .body), confirm: heard("confirm", .body),
                back: heard("back", .body)
            ),
            limit: heard("limit", .caption), waiting: [heard("waiting", .caption)], pause: heard("pause", .body),
            details: .init(
                show: heard("show", .body), hide: heard("hide", .body), facts: [],
                ports: heard("ports", .caption), reason: heard("reason", .caption),
                signals: [.init(heard("signal", .caption), strength: "Strong")]
            )
        )
    }

    /// A name can be drawn in letters that are cut, quoted or set apart. VoiceOver has the plain reading of each text,
    /// and never the drawn one.
    @Test(.readsAccessibilityTree)
    func `every text is read by its plain reading`() {
        let state = HoldPromptState(
            countdown: heard("countdown", .caption), heldBack: heard("held back", .caption),
            lines: [heard("line", .body)]
        )
        let answers = [
            "AXButton | keep | what keep does", "AXButton | session | what session does",
        ]
        let head = [
            "AXGroup | Held connection", "AXStaticText | held | countdown", "AXStaticText | who | Bot, project, tool",
            "AXHeading | sentence", "AXStaticText | Where | place, service, caption",
            "AXStaticText | Why it was held | why 1, why 2", "AXStaticText | held back",
        ]
        let notes = ["AXStaticText | line", "AXStaticText | limit", "AXStaticText | waiting"]
        let details = [
            "AXStaticText | ports", "AXStaticText | Decision | reason, signal, Strong",
            "AXStaticText | session | how long",
        ]
        #expect(AccessibilityTree(HoldPreviewContent.prompt(twoReadings, state: state, showsDetails: true)).elements
            .map(\.words) == head + answers + notes + ["AXButton | opens", "AXButton | pause", "AXButton | hide"]
            + details)
        var adding = state
        adding.isAddingToScope = true
        #expect(AccessibilityTree(HoldPreviewContent.prompt(twoReadings, state: adding)).elements.map(\.words)
            == head + ["AXStaticText | adds", "AXButton | confirm | adds", "AXButton | back"] + notes
            + ["AXButton | pause", "AXButton | show"])
        #expect(AccessibilityTree(HoldNoticeView(heard("notice", .body))).elements.map(\.words)
            == ["AXGroup | Held connection", "AXStaticText | notice"])
    }
}
