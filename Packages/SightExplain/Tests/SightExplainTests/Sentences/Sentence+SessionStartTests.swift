// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The session start (copy guide §3, "Session start"; B3 at 1×, B4 at 4×).
struct SessionStartSentenceTests {
    static let acmeAPI = Names.observed("acme-api")

    @Test func `at 1× it is the copy guide's example, character for character`() throws {
        let sentence = Sentence.sessionStart(agent: Names.claudeCode, project: .known(Self.acmeAPI), depth: .glance)
        #expect(sentence.text == "Claude Code started working in acme-api.")
        #expect(try sentence.text == CopyGuide.pattern("Session start"))
        #expect(sentence.lead == nil)
        #expect(sentence.body == sentence.text)
    }

    @Test func `at 4× it is B4's row phrase, and 16× uses the same`() {
        for depth in [Depth.detail, .inspect] {
            let sentence = Sentence.sessionStart(agent: Names.claudeCode, project: .known(Self.acmeAPI), depth: depth)
            #expect(sentence.text == "Started working in acme-api")
        }
    }

    /// Proposals: the copy guide has no form without a project.
    @Test(arguments: [
        Observed<SentenceName>.unknown(.notReported),
        .unknown(.notCovered),
        .known(Names.observed("\u{200B}"))
    ])
    func `with no project known or readable, it says only that the agent started working`(
        _ project: Observed<SentenceName>
    ) {
        #expect(Sentence.sessionStart(agent: Names.claudeCode, project: project, depth: .glance).text
            == "Claude Code started working.")
        #expect(Sentence.sessionStart(agent: Names.claudeCode, project: project, depth: .detail).text
            == "Started working")
    }

    /// Proposals: the words for an agent whose name reads as another, or has nothing readable.
    @Test func `an agent named like another, or with no readable name, is said so`() {
        let project = Observed.known(Self.acmeAPI)
        #expect(Sentence.sessionStart(agent: Names.observed("macOS"), project: project, depth: .glance).text
            == "A program named macOS started working in acme-api.")
        #expect(Sentence.sessionStart(agent: Names.observed("\u{2060}"), project: project, depth: .glance).text
            == "A program with no readable name started working in acme-api.")
    }

    @Test func `a project is a place, so its name is shown as it is even when it reads as another`() {
        let sentence = Sentence.sessionStart(
            agent: Names.claudeCode,
            project: .known(Names.observed("Example Agent")),
            depth: .glance
        )
        #expect(sentence.reading(.styled).text == "Claude Code started working in Example Agent.")
        // An observed name of more than one word, so the plain reading quotes it (ruling G2).
        #expect(sentence.text == "Claude Code started working in \u{201C}Example Agent\u{201D}.")
    }

    @Test func `a non-ASCII project is isolated inside the sentence`() {
        let sentence = Sentence.sessionStart(
            agent: Names.claudeCode,
            project: .known(Names.observed("פרויקט")),
            depth: .glance
        )
        #expect(sentence.text == "Claude Code started working in \u{2068}פרויקט\u{2069}.")
    }
}
