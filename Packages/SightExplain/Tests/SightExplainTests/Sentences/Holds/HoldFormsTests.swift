// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// Everything the sentence and the answers of a hold can come to say while it waits (`HoldText.Forms`). A view keeps
/// room for it, so a state that is not among the forms could move an answer under the pointer.
struct HoldFormsTests {
    // MARK: One of each

    @Test func `the forms of an agent's upload, line for line`() throws {
        let forms = try HoldWords.text(.agent(), HoldTextTests.known).forms
        #expect(forms.sentences.map(\.text) == [
            "Claude Code tried to send data to an address Sight doesn't recognize.",
            "Claude Code tried to send 999 bytes to an address Sight doesn't recognize.",
        ])
        #expect(forms.answers.map(\.choice) == [.keepStopped, .allowOnce, .allowForSession])
        #expect(forms.answers.map(\.label.text) == ["Keep stopped", "Allow once", "Allow for this session"])
        #expect(forms.answers.map { $0.consequences.map(\.text) } == [
            [
                "Nothing leaves. Claude Code keeps working.",
                "Nothing more leaves. Claude Code keeps working.",
                "Nothing leaves. What its session left running keeps working.",
                "Nothing more leaves. What its session left running keeps working.",
            ],
            [
                "This upload goes through. The next one is held again.",
                "This connection goes through. The next one is held again.",
                "These 32 connections go through. The next one is held again.",
            ],
            [
                "Allowed until Claude Code stops working in acme-api.",
                "Allowed for what its session left running, for at most 24 hours.",
            ],
        ])
    }

    /// An app has no session that could end, and this one was held before any of its data left.
    @Test func `the forms of an app's connection, line for line`() throws {
        let forms = try HoldWords.text(.app(), reason: .rule).forms
        #expect(forms.sentences.map(\.text) == ["Zoom tried to reach an address Sight doesn't recognize."])
        #expect(forms.answers.map(\.choice) == [.keepStopped, .allowOnce])
        #expect(forms.answers.first?.consequences.map(\.text) == [
            "Nothing leaves. Zoom keeps working.", "Nothing more leaves. Zoom keeps working.",
        ])
    }

    /// The amount with the most characters stands for every other.
    @Test func `no amount is longer than the one that room is kept for`() {
        let formatter = CopyGuideTimelineTests.formatter
        let longest = formatter.byteSize(999).count
        var random = SplitMix(seed: 5)
        for _ in 0 ..< 5000 {
            let bytes = Int64.random(in: 1 ... .max, using: &random) >> Int64.random(in: 0 ..< 63, using: &random)
            #expect(formatter.byteSize(bytes).count <= longest)
        }
    }

    // MARK: In any state

    static func actors() throws -> [HeldActor] {
        try [
            .agent(), .agent(named: .unknown(.notReported)), .agent(rootRunning: .known(false)),
            .agent(rootRunning: .unknown(.notReported)), .app(), .app("Safari", isBrowser: true), .app(signed: false),
            .system(.remembered), .program(), .notKnown(),
        ]
    }

    /// Flows that join and close at random, with other holds beside them, and a session's root that exits: whatever is
    /// said is one of the forms the hold had at its first drawing, but for its numbers. What else stands above the
    /// answers says what it said then.
    @Test(arguments: 0 ..< 10)
    func `a hold never says anything else than its forms`(_ index: Int) throws {
        var random = SplitMix(seed: UInt64(index) + 90)
        for destination in HoldAnswerWordsTests.destinations {
            var words = try HoldWords(Self.actors()[index])
            words.hold(destination, Self.amount(&random))
            var opened = 1
            let first = try words.text()
            for _ in 0 ..< 12 {
                if Int.random(in: 0 ..< 2, using: &random) == 0 {
                    words.close(Int.random(in: 0 ..< opened, using: &random))
                } else {
                    words.hold(destination, Self.amount(&random))
                    opened += 1
                }
                let hasSinceExited = Int.random(in: 0 ..< 3, using: &random) == 0
                try Self.check(words.text(hasSinceExited: hasSinceExited), against: first)
            }
            words.giveUp()
            try Self.check(words.text(), against: first)
        }
    }

    private static func amount(_ random: inout SplitMix) -> HoldAmount {
        switch Int.random(in: 0 ..< 4, using: &random) {
        case 0: .atStart
        case 1: .midFlow(alreadySent: 0, attempted: .unknown(.notReported))
        default: .midFlow(
                alreadySent: UInt64.random(in: 0 ... 1, using: &random) * 5000,
                attempted: .known(UInt64.random(in: 0 ... 5_000_000, using: &random))
            )
        }
    }

    /// Holds the words against those of the first drawing.
    private static func check(_ text: HoldText, against first: HoldText) {
        let forms = first.forms
        #expect(text.forms == forms)
        #expect(text.who == first.who && text.place == first.place && text.why == first.why)
        #expect(text.scopeStep == first.scopeStep)
        #expect(forms.sentences.map(shape).contains(shape(text.sentence)), "\(text.sentence.text)")
        for choice in text.choices {
            let form = forms.answers.first { $0.choice == choice.choice }
            #expect(form?.label == choice.label)
            #expect(
                form?.consequences.map(shape).contains(shape(choice.consequence)) == true,
                "\(choice.consequence.text)"
            )
        }
        #expect(text.choices.map(\.choice) == forms.answers.map(\.choice).filter(text.choices.map(\.choice).contains))
    }

    /// The words with every amount as "#" and every count of connections as "# connections".
    private static func shape(_ sentence: Sentence) -> String {
        sentence.text
            .replacing(/[0-9.]+\s(bytes|KB|MB|GB)/, with: "#")
            .replacing(/These [0-9]+ connections/, with: "These # connections")
    }
}
