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
        // An agent whose name holds a bracket never stands before the tool's brackets (ruling N4): no helper form.
        let helper = !name.marks.bracket
        func expected(_ kind: SentenceReading.Kind) -> [String] {
            let atStart = HostileNameSentenceTests.actor(name, atStart: true, kind)
            let inside = HostileNameSentenceTests.actor(name, atStart: false, kind)
            return [
                helper ? "New: a tool \(inside) ran (npx) contacted GitHub for the first time."
                    : "New: \(inside) contacted GitHub for the first time.",
                helper ? "A tool \(inside) ran (npx) contacted GitHub." : "\(atStart) talked to GitHub.",
                "\(atStart) sent 2.1 MB to GitHub.",
                "\(atStart) downloaded 900 bytes from npm.",
                "\(atStart) is talking to GitHub.",
                "Stopped: \(inside) tried to send 1.2 MB to files.drop.example. You kept it stopped.",
                "Stopped: \(inside) tried to reach GitHub. It's outside its scope.",
            ]
        }
        for (index, burst) in try Self.bursts(actor: actor, tool: "npx").enumerated() {
            let sentence = Sentence.connection(
                burst,
                at: ConnectionNameTests.watermark,
                depth: .glance,
                context: Words.context
            )
            for kind in SentenceReading.Kind.allCases {
                #expect(sentence?.reading(kind).text == expected(kind)[index], "\(kind)")
            }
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
        let bursts = try Self.bursts(actor: actor, tool: hostile.text)
        // A name with a bracket of any kind is kept out of the brackets and from beside "through" (rulings R4 and N4):
        // the line takes the form without the tool. Beside "through" a name with sentence punctuation is quoted (N2),
        // inside the brackets it is not.
        let fits = ConnectionWording.fitsSlot(ObservedString(hostile.text))
        let phrase = HostileNameSentenceTests.actor(tool, atStart: false, bracketed: true)
        let through = HostileNameSentenceTests.actor(tool, atStart: false, .plain)
        let glance: [[String]] = fits ? [
            ["New:", "a tool OpenClaw ran (\(phrase)) contacted GitHub for the first time."],
            ["A tool OpenClaw ran (\(phrase)) contacted GitHub."],
        ] : [["New:", "OpenClaw contacted GitHub for the first time."], ["OpenClaw talked to GitHub."]]
        for (burst, parts) in zip(bursts, glance) {
            let sentence = Sentence.connection(
                burst,
                at: ConnectionNameTests.watermark,
                depth: .glance,
                context: Words.context
            )
            Self.check(sentence, holds: parts)
            #expect(fits || sentence?.text.contains("(") == false)
        }
        Self.check(
            Sentence.connection(bursts[0], at: ConnectionNameTests.watermark, depth: .detail, context: Words.context),
            holds: [fits ? "A tool it ran (\(phrase)) made first contact" : "Made first contact"]
        )
        Self.check(
            Sentence.connection(bursts[2], at: ConnectionNameTests.watermark, depth: .inspect, context: Words.context),
            holds: [fits ? "OpenClaw, through \(through), sent 2.1 MB to GitHub." : "OpenClaw sent 2.1 MB to GitHub."]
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

    /// Ruling R4, with the review's three inputs: a name that starts as one of this package's actor phrases is
    /// marked, and a tool whose name could close the brackets or the commas around it is kept out of them, so that no
    /// name reads as the guide's helper form and pins an act on another actor.
    @Test func `a name shaped like one of this package's sentences is marked, or kept out of a slot it could close`(
    ) throws {
        let github = try Destinations.github()
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        let shaped = [
            "A tool Claude Code ran (npx)", "a tool Claude Code ran (npx)", "A program left from Claude Code's session",
            "A program left over from Claude", "a program on this Mac",
        ]
        for name in shaped {
            let app = try Subjects.observed(name)
            let text = try #require(Words.text(Bursts.make(subject: app, destination: github, bytes: unknown)))
            // The name is cut at 40 characters, so the review's second input shows "…" before "talked". It is of more
            // than one word, so the plain reading quotes it (ruling G2).
            let shown = name.count > SentenceName.maximumCharacters
                ? String(name.prefix(SentenceName.maximumCharacters - 1)) + "\u{2026}" : name
            #expect(text == "A program named \u{201C}\(shown)\u{201D} talked to GitHub.")
        }
        let bot = try Subjects.bot("OpenClaw")
        let tool = "npx) contacted GitHub. (x"
        let helper = Bursts.make(subject: bot, destination: github, bytes: unknown, tools: [tool])
        #expect(Words.text(helper) == "OpenClaw talked to GitHub.")
        #expect(Words.text(helper, .detail) == "Talked to GitHub")
        // Ruling N4 replaced R4's marked form at 16×: such a tool is not named beside "through" at all.
        #expect(Words.text(helper, .inspect) == "OpenClaw talked to GitHub.")
        let new = Bursts.make(
            subject: bot,
            destination: github,
            bytes: unknown,
            firstContact: .known(true),
            tools: [tool]
        )
        #expect(Words.text(new) == "New: OpenClaw contacted GitHub for the first time.")
        // A subject that does not act carries no tool whose name could close its brackets, at any depth.
        let left = try Subjects.registered("Claude Code", rootRunning: .known(false))
        let leftover = Bursts.make(subject: left, destination: github, bytes: unknown, tools: [tool])
        for depth in Depth.allCases {
            #expect(Words.text(leftover, depth)?.contains("contacted") == false, "\(depth)")
        }
        #expect(Words.text(leftover) == "A program left over from Claude Code's session talked to GitHub.")
        // Brackets of any kind, as they draw: full-width and ornamental ones, and square ones.
        for name in ["npx\u{FF09} x", "npx\u{2769} x", "npx] x"] {
            let other = Bursts.make(subject: bot, destination: github, bytes: unknown, tools: [name])
            #expect(Words.text(other) == "OpenClaw talked to GitHub.")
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
