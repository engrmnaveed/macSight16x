// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The hold prompt as a person who uses VoiceOver or the keyboard meets it (views.md §12.13), read from the
/// accessibility tree the view gives: every answer is there, says what it does, can be pressed and answers the hold it
/// was drawn for; the countdown can be read and follows the time; and nothing takes the keyboard or answers a key.
@Suite(.readsAccessibilityTree) @MainActor
struct HoldPromptAccessibilityTests {
    /// What the controls did, in order.
    @MainActor
    private final class Pressed {
        var log: [String] = []

        var actions: HoldPromptActions {
            HoldPromptActions(
                answer: { answer, hold in self.log.append("\(answer) \(hold.rawValue)") },
                setAddingToScope: { adding, hold in self.log.append("adding \(adding) \(hold.rawValue)") },
                pause: { hold in self.log.append("pause \(hold.rawValue)") }
            )
        }
    }

    private let pressed = Pressed()

    private func view(
        _ prompt: HoldPromptContent = HoldSamples.upload,
        _ state: HoldPromptState = HoldSamples.state
    ) -> HoldPromptView {
        HoldPromptView(prompt, state: state, actions: pressed.actions)
    }

    private static let c1Reasons = "12 seconds earlier it read your AWS credentials file, "
        + "Upload: 1.2 MB, more than this agent usually sends to a new service, "
        + "New: no app on this Mac other than a browser has contacted it before"

    private static let c1Head = [
        "AXGroup | Held connection",
        "AXStaticText | Held | Stops by itself in 0:24",
        "AXStaticText | Claude Code | Agent, \u{201C}acme-api\u{201D}, through curl",
        "AXHeading | Claude Code tried to send 1.2 MB to an address Sight doesn't recognize.",
        "AXStaticText | Where | files.drop.example, Not recognized. No app on this Mac other than a browser has "
            + "contacted it before.",
        "AXStaticText | Why it was held | \(c1Reasons)",
    ]

    private static let c1Foot = [
        "AXButton | Add to scope\u{2026}", "AXButton | Pause Claude Code", "AXButton | Show details",
    ]

    private static let c1Decision = "What Sight noticed about it decided this., "
        + "12 seconds earlier it read your AWS credentials file, Strong, "
        + "Upload: 1.2 MB, more than this agent usually sends to a new service, Medium, "
        + "New: no app on this Mac other than a browser has contacted it before, Light"

    private static let c1Details: [String] = [
        "AXButton | Hide details",
        "AXStaticText | Address and port | 203.0.113.77:443",
        "AXStaticText | Decision | \(c1Decision)",
        "AXStaticText | Allow for this session | At most 24 hours.",
    ]

    // MARK: What is read

    @Test func `the whole prompt is read in order, the answers with what each does`() {
        #expect(AccessibilityTree(view()).elements.map(\.words) == Self.c1Head + [
            "AXButton | Keep stopped | Nothing leaves. Claude Code keeps working.",
            "AXButton | Allow once | This upload goes through. The next one is held again.",
            "AXButton | Allow for this session | Allowed until Claude Code stops working in acme-api.",
        ] + Self.c1Foot)
    }

    /// Why no answer that allows counts now is read before the answers, and what stands under them after, what the
    /// panel says first.
    @Test func `the lines above and under the answers are read in their places`() {
        let tree = AccessibilityTree(view(HoldSamples.several, HoldSamples.refusedWhileChanging))
        let words = tree.elements.map(\.words)
        let changing = "This keeps changing. You can keep it stopped, or allow it once it's still."
        #expect(words[Self.c1Head.count] == "AXStaticText | \(changing)")
        let refused = "Sight couldn't make that change, so it's still held. You can allow it once or keep it stopped."
        let expected: [String] = [
            "AXStaticText | \(refused)",
            "AXStaticText | 3 connections are waiting, on ports 443 and 8443.",
            "AXStaticText | Together these connections tried to send at least 1.2 MB.",
            "AXStaticText | At least 48 KB had already been sent.",
            "AXStaticText | The reasons are the first connection's.",
            "AXStaticText | 2 more holds for the same place are waiting. Keep stopped covers them too.",
        ] + Self.c1Foot
        #expect(Array(words.dropFirst(Self.c1Head.count + 4)) == expected)
    }

    /// The countdown is one element's value, so it can be read at any moment, and nothing else says it.
    @Test func `the countdown is read in one place and follows the time`() throws {
        let tree = AccessibilityTree(view())
        for clock in ["0:24", "0:23", "0:00"] {
            let words = "Stops by itself in \(clock)"
            tree.show(view(HoldSamples.upload, HoldPromptState(countdown: HoldSamples.caption(.words(words)))))
            let holding = tree.elements.filter { $0.words.contains(clock) }
            try #require(holding.count == 1)
            #expect(holding[0].label == "Held" && holding[0].value == words)
        }
        tree.show(view(HoldSamples.address, HoldSamples.passing))
        #expect(tree.elements.first { $0.label == "Held" }?.value == "Goes through by itself in 0:24")
    }

    @Test func `a notice is read under the panel's name, with nothing to press`() {
        #expect(AccessibilityTree(HoldNoticeView(HoldSamples.tooLate)).elements.map(\.words) == [
            "AXGroup | Held connection",
            "AXStaticText | It had already stopped by itself. Nothing was allowed.",
        ])
    }

    // MARK: What can be pressed

    /// Every answer of every prompt: it is there once, it can be pressed, and it answers with itself and its hold.
    @Test(arguments: [
        HoldSamples.upload, HoldSamples.several, HoldSamples.gaveUp, HoldSamples.exited, HoldSamples.address,
        HoldSamples.service, HoldSamples.long,
    ])
    func `every answer can be reached and pressed, and answers its own hold`(prompt: HoldPromptContent) throws {
        let tree = AccessibilityTree(view(prompt))
        for choice in prompt.choices {
            let button = try #require(tree.button(choice.label.spoken))
            #expect(button.isEnabled && button.value == choice.consequence.spoken)
            #expect(button.press())
        }
        if let pause = prompt.pause {
            #expect(try #require(tree.button(pause.spoken)).press())
        }
        if let step = prompt.scopeStep {
            #expect(try #require(tree.button(step.opens.spoken)).press())
        }
        let hold = prompt.id.rawValue
        #expect(pressed.log == prompt.choices.map { "\($0.answer) \(hold)" }
            + (prompt.pause == nil ? [] : ["pause \(hold)"]) + (prompt.scopeStep == nil ? [] : ["adding true \(hold)"]))
        #expect(tree.buttons.allSatisfy { $0.isEnabled && $0.frame.height >= SightSize.sizeHit })
    }

    /// While the step for the scope is open only its own controls answer: the answers behind it are not in the tree.
    @Test func `the step for the scope says what it adds, and stands alone`() throws {
        let tree = AccessibilityTree(view(HoldSamples.upload, HoldSamples.adding))
        let adds = "Adds files.drop.example to Claude Code's scope for acme-api."
        #expect(tree.elements.map(\.words) == Self.c1Head + [
            "AXStaticText | \(adds)", "AXButton | Add to scope | \(adds)", "AXButton | Back",
        ] + Self.c1Foot.dropFirst())
        #expect(try #require(tree.button("Add to scope")).press())
        #expect(try #require(tree.button("Back")).press())
        let hold = HoldSamples.upload.id.rawValue
        #expect(pressed.log == ["addToScope \(hold)", "adding false \(hold)"])
        tree.show(view())
        #expect(tree.button("Allow once") != nil && tree.button("Back") == nil)
    }

    /// The details open and close by their button, under everything else, and those of one hold do not stay open for
    /// the next.
    @Test func `the details are read once they are open, and close with the hold`() throws {
        let tree = AccessibilityTree(view())
        let closed = tree.elements.map(\.words)
        #expect(try #require(tree.button("Show details")).press())
        tree.show(view())
        let open = tree.elements.map(\.words)
        #expect(open.dropLast(4) == closed.dropLast())
        #expect(Array(open.suffix(4)) == Self.c1Details)
        tree.show(view(HoldSamples.service))
        #expect(tree.button("Hide details") == nil && tree.button("Show details") != nil)
        #expect(pressed.log.isEmpty, "opening the details is no answer")
    }

    // MARK: The keyboard

    /// Return, Enter, Escape, Space, Tab, two letters of the answers and the period, each with its key code.
    private static let keys: [(characters: String, code: UInt16)] = [
        ("\r", 36), ("\u{3}", 76), ("\u{1B}", 53), (" ", 49), ("\t", 48), ("k", 40), ("a", 0), (".", 47),
    ]

    /// Typing answers nothing: the prompt takes no key, with Command or without, in any state, and asks for no focus.
    @Test(arguments: [HoldSamples.state, HoldSamples.adding, HoldSamples.refused])
    func `no key answers the prompt, and it takes no focus`(state: HoldPromptState) {
        let tree = AccessibilityTree(view(HoldSamples.upload, state))
        for key in Self.keys {
            for command in [false, true] {
                #expect(!tree.takesShortcut(key.characters, code: key.code, command: command), "key \(key.code)")
            }
        }
        #expect(pressed.log.isEmpty)
        #expect(!tree.tookFocus)
    }

    /// What `no key answers the prompt, and it takes no focus` would see if the prompt did either: a default button, a
    /// cancel button, and a view that asks for the keyboard.
    @Test func `a view that answers a key or asks for focus is seen`() {
        var count = 0
        let press = { count += 1 }
        let button = AccessibilityTree(Button(action: press) { Text(verbatim: "Keep stopped") }
            .keyboardShortcut(.defaultAction))
        #expect(button.takesShortcut("\r", code: 36))
        let cancel = AccessibilityTree(Button(action: press) { Text(verbatim: "Back") }.keyboardShortcut(.cancelAction))
        #expect(cancel.takesShortcut("\u{1B}", code: 53))
        #expect(count == 2)
        #expect(AccessibilityTree(FocusTaker()).tookFocus)
    }

    private struct FocusTaker: View {
        @State private var text = ""
        @FocusState private var isFocused: Bool

        var body: some View {
            TextField(text: $text) { Text(verbatim: "Answer") }
                .focused($isFocused)
                .onAppear { isFocused = true }
        }
    }
}
