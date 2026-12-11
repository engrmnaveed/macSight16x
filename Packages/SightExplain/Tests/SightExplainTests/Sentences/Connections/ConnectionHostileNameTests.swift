// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Hostile names as the actor and as the tool of every connection form, at every depth: the template's words stay as
/// they are and in their order, the name stays in its slot, and no direction character is left unpaired.
struct ConnectionHostileNameTests {
    /// One burst of each form, with the actor and the tool given.
    static func bursts(actor: Subject, tool: String) throws -> [Burst] {
        let github = try Destinations.github()
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        let tools = [tool]
        return try [
            Bursts.make(subject: actor, destination: github, bytes: unknown, firstContact: .known(true), tools: tools),
            Bursts.make(subject: actor, destination: github, bytes: unknown, tools: tools),
            Bursts.make(subject: actor, destination: github, tools: tools),
            Bursts.make(
                subject: actor,
                destination: Destinations.npm(),
                bytes: .known(ByteCounts(sent: 1, received: 900))
            ),
            Bursts.make(
                subject: actor,
                destination: github,
                bytes: unknown,
                open: 1,
                talking: .whileOpen,
                tools: tools,
                seal: nil
            ),
            Bursts.make(
                subject: actor,
                destination: Destinations.drop(),
                line: Bursts.hold(.keptStoppedByYou),
                tools: tools
            ),
            Bursts.make(subject: actor, destination: github, line: .stopped(reason: .lockdown), tools: tools),
        ]
    }

    static func check(_ sentence: Sentence?, holds parts: [String]) {
        guard let sentence else {
            Issue.record("no sentence")
            return
        }
        let text = sentence.text
        #expect(Scalars.directionIsPaired(text))
        #expect(!Scalars.hasControlOrBreak(text))
        var rest = Substring(text)
        for part in parts {
            guard let found = rest.range(of: part) else {
                Issue.record("the template's words are not all there, in order")
                return
            }
            rest = rest[found.upperBound...]
        }
    }

    @Test(arguments: HostileNameSentenceTests.names)
    func `a hostile actor's name stays in its slot in every form`(_ hostile: HostileNameSentenceTests.Hostile) throws {
        let actor = try Subjects.bot(hostile.text)
        let name = Names.observed(hostile.text)
        let atStart = HostileNameSentenceTests.actor(name, atStart: true)
        let inside = HostileNameSentenceTests.actor(name, atStart: false)
        let expected = [
            "New: a tool \(inside) ran (npx) contacted GitHub for the first time.",
            "A tool \(inside) ran (npx) contacted GitHub.",
            "\(atStart) sent 2.1 MB to GitHub.",
            "\(atStart) downloaded 900 bytes from npm.",
            "\(atStart) is talking to GitHub.",
            "Stopped: \(inside) tried to send 1.2 MB to files.drop.example. You kept it stopped.",
            "Stopped: \(inside) tried to reach GitHub. It's outside its scope.",
        ]
        for (burst, text) in try zip(Self.bursts(actor: actor, tool: "npx"), expected) {
            let sentence = Sentence.connection(
                burst,
                at: ConnectionNameTests.watermark,
                depth: .glance,
                context: Words.context
            )
            #expect(sentence?.text == text)
            Self.check(sentence, holds: [])
            for depth in [Depth.detail, .inspect] {
                Self.check(
                    Sentence.connection(burst, at: ConnectionNameTests.watermark, depth: depth, context: Words.context),
                    holds: []
                )
            }
        }
    }

    @Test(arguments: HostileNameSentenceTests.names)
    func `a hostile tool's name stays in its slot in every form`(_ hostile: HostileNameSentenceTests.Hostile) throws {
        let actor = try Subjects.bot("OpenClaw")
        let tool = SentenceName(observed: ObservedString(hostile.text), reserved: Registry.reserved)
        let phrase = HostileNameSentenceTests.actor(tool, atStart: false)
        let bursts = try Self.bursts(actor: actor, tool: hostile.text)
        let glance: [[String]] = [
            ["New:", "a tool OpenClaw ran (\(phrase)) contacted GitHub for the first time."],
            ["A tool OpenClaw ran (\(phrase)) contacted GitHub."],
        ]
        for (burst, parts) in zip(bursts, glance) {
            Self.check(
                Sentence.connection(burst, at: ConnectionNameTests.watermark, depth: .glance, context: Words.context),
                holds: parts
            )
        }
        Self.check(
            Sentence.connection(bursts[0], at: ConnectionNameTests.watermark, depth: .detail, context: Words.context),
            holds: ["A tool it ran (\(phrase)) made first contact"]
        )
        Self.check(
            Sentence.connection(bursts[2], at: ConnectionNameTests.watermark, depth: .inspect, context: Words.context),
            holds: ["OpenClaw, through \(phrase), sent 2.1 MB to GitHub."]
        )
        for burst in bursts {
            for depth in Depth.allCases {
                Self.check(
                    Sentence.connection(burst, at: ConnectionNameTests.watermark, depth: depth, context: Words.context),
                    holds: []
                )
            }
        }
    }

    @Test func `a host that would cut long keeps its registrable domain in the sentence`() throws {
        let host = "github.com." + String(repeating: "a", count: 40) + ".evil.example"
        let burst = try Bursts.make(
            subject: Subjects.registered("Claude Code"),
            destination: Places.host(host),
            bytes: .unknown(.notReported)
        )
        #expect(Words.text(burst) == "Claude Code talked to \u{2026}evil.example.")
    }
}
