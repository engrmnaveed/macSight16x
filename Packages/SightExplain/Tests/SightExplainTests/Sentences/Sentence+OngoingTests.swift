// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The ongoing form (copy guide §3, "Ongoing"; B3 at 1×, B4 at 4×).
struct OngoingSentenceTests {
    @Test func `at 1× it is the copy guide's example, character for character`() throws {
        let sentence = Sentence.ongoing(actor: Names.claudeCode, destination: Names.anthropic, depth: .glance)
        #expect(sentence.text == "Claude Code is talking to Anthropic.")
        #expect(try sentence.text == CopyGuide.pattern("Ongoing"))
        #expect(sentence.lead == nil)
        #expect(sentence.body == sentence.text)
    }

    @Test func `at 4× it is B4's row phrase, and 16× uses the same`() {
        for depth in [Depth.detail, .inspect] {
            let sentence = Sentence.ongoing(actor: Names.claudeCode, destination: Names.anthropic, depth: depth)
            #expect(sentence.text == "Talking to Anthropic")
        }
    }

    @Test func `a host stands where the service would, cut as hosts are`() throws {
        let short = try Names.host("files.drop.example")
        #expect(Sentence.ongoing(actor: Names.claudeCode, destination: short, depth: .glance).text
            == "Claude Code is talking to files.drop.example.")
        let long = try Names.host("github.com.login-and-account-recovery-for-github.evil.example")
        #expect(Sentence.ongoing(actor: Names.claudeCode, destination: long, depth: .glance).text
            == "Claude Code is talking to …evil.example.")
    }

    /// Proposals: the words for an actor named like another, or with no readable name, and for a destination with no
    /// readable name.
    @Test func `an actor named like another, or names with nothing readable, are said so`() {
        let marked = Sentence.ongoing(
            actor: Names.observed("Example Agent"),
            destination: Names.anthropic,
            depth: .glance
        )
        #expect(marked.reading(.styled).text == "A program named Example Agent is talking to Anthropic.")
        #expect(marked.text == "A program named \u{201C}Example Agent\u{201D} is talking to Anthropic.")
        #expect(Sentence.ongoing(actor: Names.observed(""), destination: Names.anthropic, depth: .glance).text
            == "A program with no readable name is talking to Anthropic.")
        #expect(Sentence.ongoing(actor: Names.claudeCode, destination: Names.validated("\u{2800}"), depth: .glance)
            .text == "Claude Code is talking to a service with no readable name.")
        #expect(Sentence.ongoing(actor: Names.claudeCode, destination: Names.validated("\u{2800}"), depth: .detail)
            .text == "Talking to a service with no readable name")
    }

    @Test func `an observed app's own name stands as it is`() {
        #expect(Sentence.ongoing(actor: Names.observed("Zoom"), destination: Names.anthropic, depth: .glance).text
            == "Zoom is talking to Anthropic.")
    }

    /// A destination does not act, so its mark is not said; pull request D gives destinations a role of their own.
    @Test func `a destination is never said with a mark`() {
        let destination = Names.observed("macOS")
        #expect(destination.readsAsAnother)
        #expect(Sentence.ongoing(actor: Names.claudeCode, destination: destination, depth: .glance).text
            == "Claude Code is talking to macOS.")
        #expect(Sentence.ongoing(actor: Names.claudeCode, destination: destination, depth: .detail).text
            == "Talking to macOS")
    }
}
