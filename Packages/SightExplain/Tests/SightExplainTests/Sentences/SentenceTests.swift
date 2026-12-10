// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import Testing

/// What a sentence gives: its text, and its lead and body apart.
struct SentenceTests {
    @Test func `a sentence with a lead joins it to the body with one space`() {
        let sentence = Sentence(lead: "Held:", body: "Claude Code tried to send 1.2 MB to files.drop.example.")
        #expect(sentence.lead == "Held:")
        #expect(sentence.body == "Claude Code tried to send 1.2 MB to files.drop.example.")
        #expect(sentence.text == "Held: Claude Code tried to send 1.2 MB to files.drop.example.")
    }

    @Test func `a sentence with no lead is its body`() {
        let sentence = Sentence(body: "Claude Code is talking to Anthropic.")
        #expect(sentence.lead == nil)
        #expect(sentence.text == "Claude Code is talking to Anthropic.")
    }

    /// A sentence holds names read from outside the product, so printing one never gives its text by accident.
    @Test func `printing a sentence gives a placeholder, never its text`() {
        let sentence = Sentence.ongoing(
            actor: Names.observed("secret-tool"),
            destination: Names.anthropic,
            depth: .glance
        )
        #expect(String(describing: sentence) == "<sentence>")
        #expect(String(reflecting: sentence) == "<sentence>")
        #expect(!"\(sentence)".contains("secret"))
        #expect(Mirror(reflecting: sentence).children.isEmpty)
    }

    @Test func `two sentences are equal when their lead and body are`() {
        let one = Sentence.ongoing(actor: Names.claudeCode, destination: Names.anthropic, depth: .glance)
        let two = Sentence.ongoing(actor: Names.validated("Claude Code"), destination: Names.anthropic, depth: .glance)
        #expect(one == two)
        #expect(one != Sentence.ongoing(actor: Names.claudeCode, destination: Names.anthropic, depth: .detail))
    }
}
