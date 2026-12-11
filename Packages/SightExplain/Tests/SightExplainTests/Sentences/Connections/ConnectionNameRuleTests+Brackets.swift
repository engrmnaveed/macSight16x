// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

extension ConnectionNameRuleTests {
    // MARK: N4

    /// A tool whose name holds a bracket is named at no depth beside "through" or in brackets: the line takes the form
    /// without the tool. This replaces R4's marked form at 16×.
    @Test func `a tool with a bracket is named neither in brackets nor beside through, at any depth`() throws {
        let bot = try Subjects.bot("OpenClaw")
        for tool in ["npx) contacted GitHub. (x", "Code Helper (Plugin)", "npx\u{FF09} x", "npx] x"] {
            #expect(try Self.depths(Self.talked(bot, tools: [tool])) == [
                "OpenClaw talked to GitHub.", "Talked to GitHub", "OpenClaw talked to GitHub.",
            ])
            let sent = try Bursts.make(subject: bot, destination: Destinations.github(), tools: [tool])
            #expect(Words.text(sent, .inspect) == "OpenClaw sent 2.1 MB to GitHub.")
            let held = try Bursts.make(
                subject: bot,
                destination: Destinations.drop(),
                line: Bursts.hold(.allowedOnce),
                tools: [tool]
            )
            #expect(Words.text(held, .inspect)?.hasPrefix("OpenClaw tried to send 1.2 MB") == true)
        }
    }

    /// A parenthesized letter, number or ideograph is one character that folds to a bracket, a letter and a bracket
    /// ("⒜" folds to "(a)"), so it holds a bracket as the class is read, after folding (a rule the independent review
    /// broke with no test failing).
    @Test func `a tool whose name holds a parenthesized letter or number holds a bracket once folded`() throws {
        let bot = try Subjects.bot("OpenClaw")
        for tool in ["npx\u{249C} x", "npx \u{2474}", "\u{3220}npx", "npx\u{1F110}"] {
            #expect(SentenceName.holdsBracket(tool))
            #expect(!ConnectionWording.fitsSlot(ObservedString(tool)))
            #expect(try Self.depths(Self.talked(bot, tools: [tool])) == [
                "OpenClaw talked to GitHub.", "Talked to GitHub", "OpenClaw talked to GitHub.",
            ])
        }
    }

    /// When the agent's name holds a bracket, the actor phrase that would add the tool in brackets takes the form
    /// without it: "a program left over from …'s session" with no tool, and no helper form.
    @Test func `an agent with a bracket never stands before the tool's brackets`() throws {
        let left = try Subjects.agent("Foo (beta)", rootRunning: .known(false))
        #expect(try Self.depths(Self.talked(left, tools: ["curl"])) == [
            "A program left over from Foo (beta)'s session talked to GitHub.",
            "Talked to GitHub",
            "A program left over from Foo (beta)'s session talked to GitHub.",
        ])
        let bot = try Subjects.bot("Foo (beta)")
        #expect(try Self.depths(Self.talked(bot, tools: ["npx"])) == [
            "Foo (beta) talked to GitHub.", "Talked to GitHub", "Foo (beta), through npx, talked to GitHub.",
        ])
        let new = try Bursts.make(
            subject: bot,
            destination: Destinations.github(),
            bytes: Self.unknown,
            firstContact: .known(true),
            tools: ["npx"]
        )
        #expect(Words.styled(new) == "New: Foo (beta) contacted GitHub for the first time.")
        #expect(Words.text(new) == "New: \u{201C}Foo (beta)\u{201D} contacted GitHub for the first time.")
        #expect(Words.text(new, .detail) == "Made first contact")
        // In the plain reading the name of more than one word stands in quotation marks (ruling G2).
        #expect(try Self.depths(Self.talked(bot, tools: ["npx"]), .plain) == [
            "\u{201C}Foo (beta)\u{201D} talked to GitHub.", "Talked to GitHub",
            "\u{201C}Foo (beta)\u{201D}, through npx, talked to GitHub.",
        ])
    }

    /// With the tool dropped, the agent's lines name no tool, so lines through different tools may join.
    @Test func `lines of an agent with a bracket name no tool, so they join whatever tools made them`() throws {
        let left = try Subjects.agent("Foo (beta)", rootRunning: .known(false))
        let gmail = try ConnectionActivityTests.service("gmail", "Gmail", host: "mail.google.com")
        let telegram = try ConnectionActivityTests.service("telegram", "Telegram", host: "api.telegram.org")
        let node = Bursts.make(id: 1, subject: left, destination: gmail, bytes: Self.unknown, tools: ["node"])
        let curl = Bursts.make(
            id: 2,
            subject: left,
            destination: telegram,
            bytes: Self.unknown,
            first: Bursts.start.addingTimeInterval(1),
            tools: ["curl"]
        )
        #expect(ConnectionJoinTests.lines([node, curl]).map(\.sentence.readings) == [[
            "A program left over from \u{201C}Foo (beta)\u{201D}'s session talked to Gmail and Telegram.",
            "A program left over from Foo (beta)'s session talked to Gmail and Telegram.",
        ]])
    }

    /// An actor whose name holds a bracket and that stands alone as the subject is shown whole: a real application has
    /// such a name.
    @Test func `an actor with a bracket that stands alone is shown whole`() throws {
        let teams = try Subjects.observed("Microsoft Teams (work or school)")
        #expect(try Self.depths(Self.talked(teams)) == [
            "Microsoft Teams (work or school) talked to GitHub.",
            "Talked to GitHub",
            "Microsoft Teams (work or school) talked to GitHub.",
        ])
        #expect(try Self.depths(Self.talked(teams), .plain) == [
            "\u{201C}Microsoft Teams (work or school)\u{201D} talked to GitHub.",
            "Talked to GitHub",
            "\u{201C}Microsoft Teams (work or school)\u{201D} talked to GitHub.",
        ])
    }

    // MARK: N5

    /// An owner whose name is marked, or holds a bracket, a quotation mark or N2's punctuation, reads "its scope", at
    /// 1× and 16×.
    static let ownersWithoutName: [String] = [
        "Zed, through curl,", "Microsoft Teams (work or school)", "Acme \"Pro\"", "You", "Dr. Cleaner", "Held - x",
        "Foo (beta", "x\u{FF0C} y", "Acme \u{AB}Pro\u{BB}", "You Need A Budget", "You and Zed",
    ]

    @Test(arguments: ownersWithoutName)
    func `an owner that could not stand in the scope's sentence as it is reads its scope`(_ text: String) throws {
        let burst = try Self.held(Subjects.observed(text), .addedToScope)
        #expect(Words.text(burst)?.hasSuffix(" You added it to its scope.") == true)
        #expect(Words.text(burst, .inspect)?.hasSuffix(" Sight held the connection and you added it to its scope.")
            == true)
        #expect(Words.text(burst, .detail) == "Tried to send 1.2 MB, added to its scope")
    }

    /// An owner whose name can stand there as it is keeps it, an apostrophe and a full stop inside a word included: in
    /// the styled reading as it is, and in the plain reading in quotation marks when it is of more than one word
    /// (ruling G2).
    static let ownersByName: [(String, [String])] = [
        ("Bob's App", ["\u{201C}Bob's App\u{201D}'s scope.", "Bob's App's scope."]),
        ("python3.12", ["python3.12's scope.", "python3.12's scope."]),
        ("Mail.app", ["Mail.app's scope.", "Mail.app's scope."]), ("YouTube", ["YouTube's scope.", "YouTube's scope."]),
    ]

    @Test(arguments: ownersByName)
    func `an owner whose name can stand there as it is is named`(_ text: String, _ ends: [String]) throws {
        let burst = try Self.held(Subjects.observed(text), .addedToScope)
        for (kind, end) in zip(SentenceReading.Kind.allCases, ends) {
            #expect(Words.text(burst, .glance, kind)?.hasSuffix(" You added it to \(end)") == true)
            #expect(Words.text(burst, .inspect, kind)?.hasSuffix(" you added it to \(end)") == true)
        }
        let registered = try Self.held(Subjects.registered("Claude Code"), .addedToScope)
        #expect(Words.text(registered)?.hasSuffix(" You added it to Claude Code's scope.") == true)
    }

    /// A made-up registry whose entries have names a data file may hold but a scope's sentence may not show as they
    /// are: a bracket, a colon, a comma.
    static let registryWithPunctuation = """
    {"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":[\
    {"key":"example-beta","name":"Example Agent (Beta)","vendor":"Example Vendor","kind":"agent","surface":"cli",\
    "sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM3","signingId":"com.example.beta"}],\
    "modelHosts":["api.beta.example"],"defaultScope":"coding-agent"},\
    {"key":"example-labs","name":"Example Labs: Agent","vendor":"Example Vendor","kind":"agent","surface":"cli",\
    "sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM4","signingId":"com.example.labs"}],\
    "modelHosts":["api.labs.example"],"defaultScope":"coding-agent"},\
    {"key":"example-inc","name":"Example, Inc.","vendor":"Example Vendor","kind":"agent","surface":"cli",\
    "sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM5","signingId":"com.example.inc"}],\
    "modelHosts":["api.inc.example"],"defaultScope":"coding-agent"}]}
    """

    /// The first round's decision 5, which the independent review broke with no test failing: a registry entry's name
    /// is held to the same rule as an observed one where it would stand as a scope's owner, so one with a bracket or
    /// punctuation reads "its scope" though a data file validated it; elsewhere it is shown whole, and never quoted.
    @Test func `a registry entry whose name could not stand in the scope's sentence reads its scope too`() throws {
        let registry = try AgentRegistry(decoding: Array(Self.registryWithPunctuation.utf8))
        #expect(registry.entries.count == 3)
        for entry in registry.entries {
            let agent = try Subject(
                id: ActorID(),
                session: SessionID(),
                kind: .agent,
                name: .registered(entry),
                basis: Subject.Basis(strength: .observed, rule: .codeSignature, sessionRootRunning: .known(true))
            )
            let burst = try Self.held(agent, .addedToScope)
            for kind in SentenceReading.Kind.allCases {
                #expect(Words.text(burst, .glance, kind) == "Held: \(entry.name.untrusted) tried to send 1.2 MB to "
                    + "files.drop.example. You added it to its scope.")
                #expect(Words.text(burst, .inspect, kind)?.hasSuffix(" you added it to its scope.") == true)
            }
        }
    }
}
