// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The status sentence after Sight stopped connections (copy guide §4, "Stopped"): a count through the formatter, and
/// its plural form chosen by the one helper.
struct StoppedStatusSentenceTests {
    @Test func `one connection is the copy guide's sentence, character for character`() throws {
        let sentence = try #require(Sentence.stoppedStatus(
            count: 1,
            actor: Names.claudeCode,
            formatter: Formats.formatter
        ))
        #expect(sentence.text == "Stopped 1 connection from Claude Code.")
        #expect(try sentence.text == CopyGuide.status("Stopped"))
        #expect(sentence.lead == nil)
    }

    /// Proposals: the copy guide gives only the singular.
    @Test func `more than one takes the plural, with the count as the formatter writes it`() {
        #expect(Sentence.stoppedStatus(count: 2, actor: Names.claudeCode, formatter: Formats.formatter)?.text
            == "Stopped 2 connections from Claude Code.")
        #expect(Sentence.stoppedStatus(count: 1450, actor: Names.claudeCode, formatter: Formats.formatter)?.text
            == "Stopped 1,450 connections from Claude Code.")
    }

    @Test(arguments: [0, -1, Int.min])
    func `there is no sentence for no stopped connection, nor for a count that cannot be right`(_ count: Int) {
        #expect(Sentence.stoppedStatus(count: count, actor: Names.claudeCode, formatter: Formats.formatter) == nil)
    }

    /// Proposals, as in the other templates, in the middle of a sentence.
    @Test func `an actor named like another, or with no readable name, is said so in lower case`() {
        #expect(Sentence.stoppedStatus(count: 1, actor: Names.observed("macOS"), formatter: Formats.formatter)?.text
            == "Stopped 1 connection from a program named macOS.")
        #expect(Sentence.stoppedStatus(count: 1, actor: Names.observed("\n"), formatter: Formats.formatter)?.text
            == "Stopped 1 connection from a program with no readable name.")
    }

    @Test func `the plural helper picks the singular for exactly one`() {
        #expect(Plural
            .key(for: 1, one: SentenceKey.stoppedConnection, other: .stoppedConnections) == .stoppedConnection)
        for count in [0, 2, 11, 21, 101, 1450, Int.max] {
            #expect(Plural
                .key(for: count, one: SentenceKey.stoppedConnection, other: .stoppedConnections) == .stoppedConnections)
        }
    }
}
