// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// Nothing the program that is held can do moves an answer (views.md §12.13; policy-engine §6, "Which clicks are an
/// answer"). A program that opened and closed connections could else bring "Allow once" under a pointer on its way to
/// "Keep stopped".
@MainActor
struct HoldPromptStillTests {
    /// A prompt that says another thing of itself while the same hold waits.
    private func other(
        _ prompt: HoldPromptContent,
        sentence: ActivityCellText? = nil,
        choices: [HoldPromptContent.Choice]? = nil,
        waiting: [ActivityCellText]? = nil,
        place: HoldPromptContent.Place? = nil,
        forms: HoldPromptForms? = nil
    ) -> HoldPromptContent {
        HoldPromptContent(
            id: prompt.id, held: prompt.held, who: prompt.who, sentence: sentence ?? prompt.sentence,
            place: place ?? prompt.place, why: prompt.why, choices: choices ?? prompt.choices,
            forms: forms ?? prompt.forms, scopeStep: prompt.scopeStep, limit: prompt.limit,
            waiting: waiting ?? prompt.waiting, pause: prompt.pause, details: prompt.details
        )
    }

    /// Everything the prompt can come to say in the place of its sentence and its answers, each form at least once,
    /// with Allow once and without.
    private func everyState(_ prompt: HoldPromptContent) -> [HoldPromptContent] {
        let most = prompt.forms.answers.map(\.consequences.count).max() ?? 0
        return (0 ..< most).flatMap { turn in
            [true, false].map { offersOnce in
                let choices = prompt.forms.answers.filter { offersOnce || $0.answer != .allowOnce }.map {
                    HoldPromptContent.Choice(
                        $0.answer, label: $0.label, consequence: $0.consequences[turn % $0.consequences.count]
                    )
                }
                return other(
                    prompt, sentence: prompt.forms.sentences[turn % prompt.forms.sentences.count], choices: choices,
                    waiting: turn.isMultiple(of: 2) ? HoldSamples.several.waiting : []
                )
            }
        }
    }

    nonisolated static let answers = ["keepStopped", "allowOnce", "allowForSession"]

    /// Each state drawn for the first time, as when a hold comes on screen in it: the room is right from the start, not
    /// only once the longest words have been there.
    @Test(arguments: [HoldSamples.upload, HoldSamples.address, HoldSamples.service, HoldSamples.long])
    func `every answer stands in one place whatever the prompt comes to say`(prompt: HoldPromptContent) {
        let first = WindowCheck.rects(of: HoldPreviewContent.prompt(prompt))
        let states = everyState(prompt)
        #expect(states.count >= 6)
        for (turn, state) in states.enumerated() {
            for more in [HoldSamples.state, HoldSamples.refusedWhileChanging] {
                let rects = WindowCheck.rects(of: HoldPreviewContent.prompt(state, state: more))
                for answer in Self.answers {
                    #expect(rects["room.\(answer)"] == first["room.\(answer)"], "\(answer) in state \(turn)")
                    let isOffered = state.choices.contains { answer == "\($0.answer)" }
                    #expect(rects["choice.\(answer)"] == (isOffered ? first["room.\(answer)"] : nil))
                }
            }
        }
    }

    /// A sentence that needs one line more with an amount in it, as a long name can make it, has that line from the
    /// start.
    @Test func `the sentence has the room of its longest form from the start`() throws {
        let short = HoldSamples.service.sentence, long = HoldSamples.upload.sentence
        let forms = HoldPromptForms(sentences: [short, long], answers: HoldSamples.service.forms.answers)
        let drawn = [short, long].map {
            WindowCheck.rects(of: HoldPreviewContent.prompt(other(HoldSamples.service, sentence: $0, forms: forms)))
        }
        #expect(drawn.map { $0["sentence"]?.height } == [26, 52])
        for name in ["room.sentence", "place", "room.keepStopped", "room.allowForSession", "footer"] {
            let first = try #require(drawn[0][name], "\(name) was not drawn")
            #expect(drawn[1][name] == first, "\(name)")
        }
    }

    /// C1's hold through what really happens to it, on one view.
    @Test(.readsAccessibilityTree)
    func `an answer that goes leaves its place empty, and comes back to it`() throws {
        let tree = AccessibilityTree(HoldPreviewContent.prompt())
        let names = ["Keep stopped", "Allow once", "Allow for this session"]
        let before = try names.map { try #require(tree.button($0)).frame }
        for prompt in [HoldSamples.several, HoldSamples.gaveUp, HoldSamples.exited, HoldSamples.upload] {
            tree.show(HoldPreviewContent.prompt(prompt))
            for (name, frame) in zip(names, before) {
                let isGone = prompt == HoldSamples.gaveUp && name == "Allow once"
                #expect(tree.button(name)?.frame == (isGone ? nil : frame), "\(name)")
            }
        }
    }

    /// The lines under the answers push the footer down when they come, and nothing pulls it up when they go: a control
    /// that moves up would come to stand where another was.
    @Test(.readsAccessibilityTree)
    func `the footer never moves up`() throws {
        let tree = AccessibilityTree(HoldPreviewContent.prompt())
        let start = try #require(tree.button("Pause Claude Code")).frame.minY
        tree.show(HoldPreviewContent.prompt(HoldSamples.several, state: HoldSamples.refusedWhileChanging))
        let low = try #require(tree.button("Pause Claude Code")).frame.minY
        #expect(low > start + 60)
        for (prompt, state) in [
            (HoldSamples.several, HoldSamples.state), (HoldSamples.upload, HoldSamples.adding),
            (HoldSamples.upload, HoldSamples.state),
        ] {
            tree.show(HoldPreviewContent.prompt(prompt, state: state))
            #expect(try #require(tree.button("Pause Claude Code")).frame.minY == low)
        }
        // The next hold begins with none of it.
        tree.show(HoldPreviewContent.prompt(HoldSamples.service))
        #expect(try #require(tree.button("Pause OpenClaw")).frame.minY < low)
    }

    /// What Sight learns of a place is not among the forms, since the program does not cause it. Words that grow
    /// shorter by it pull nothing up either.
    @Test(.readsAccessibilityTree)
    func `a place that gets shorter words pulls no answer up`() throws {
        let tree = AccessibilityTree(HoldPreviewContent.prompt())
        let before = try #require(tree.button("Allow once")).frame
        let service = HoldSamples.service
        let known = other(
            HoldSamples.upload, sentence: service.sentence, place: service.place,
            forms: HoldPromptForms(sentences: [service.sentence], answers: HoldSamples.upload.forms.answers)
        )
        tree.show(HoldPreviewContent.prompt(known))
        #expect(tree.elements.contains { $0.label == "Where" && $0.value == "api.github.com, GitHub" })
        #expect(try #require(tree.button("Allow once")).frame == before)
    }

    /// Whoever makes the forms could leave out what an answer says, or the answer. It is drawn all the same, with the
    /// room it needs.
    @Test func `an answer that is missing among the forms is drawn all the same`() throws {
        let bare = other(HoldSamples.long, forms: HoldPromptForms(sentences: [], answers: []))
        let rects = WindowCheck.rects(of: HoldPreviewContent.prompt(bare))
        var top: CGFloat = 0
        for answer in Self.answers {
            let box = try #require(rects["choice.\(answer)"]), words = try #require(rects["choice.\(answer).words"])
            #expect(box.minY > top && words.maxY <= box.maxY - 6 + 0.5, "\(answer)")
            top = box.maxY
        }
    }
}
