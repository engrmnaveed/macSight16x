// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The sentence of another account's connection (`decisions.md` #62 a): it says whose the program is, and names the
/// address as it is. Sight looks for no name there, so no line says that it doesn't recognize the address, the words
/// that mark a destination worth a look, or that it can't name it yet.
struct ConnectionOtherAccountTests {
    /// A line's facts, and its sentence after the actor's words, which 1× and 16× share.
    struct Form: CustomTestStringConvertible {
        let testDescription: String
        let bytes: Observed<ByteCounts>
        let connections: Int
        let open: Int
        let talking: Burst.Talking?
        let notOutbound: Int
        let sentence: String

        init(
            _ name: String,
            _ bytes: Observed<ByteCounts>,
            connections: Int = 1,
            open: Int = 0,
            talking: Burst.Talking? = nil,
            notOutbound: Int = 0,
            _ sentence: String
        ) {
            testDescription = name
            self.bytes = bytes
            self.connections = connections
            self.open = open
            self.talking = talking
            self.notOutbound = notOutbound
            self.sentence = sentence
        }
    }

    static let notKnown = Observed<ByteCounts>.unknown(.notReported)

    static func counts(_ sent: UInt64, _ received: UInt64) -> Observed<ByteCounts> {
        .known(ByteCounts(sent: sent, received: received))
    }

    /// Each form of a flowing line, in both families of words.
    static let forms: [Form] = [
        Form("both ways", counts(12000, 48000), "sent 12 KB to 192.0.2.17 and received 48 KB."),
        Form("sent", counts(12000, 100), "sent 12 KB to 192.0.2.17."),
        Form("received", counts(100, 48000), "received 48 KB from 192.0.2.17."),
        Form(
            "nothing", counts(0, 0), connections: 3,
            "made 3 connections to 192.0.2.17. Nothing was sent or received."
        ),
        Form("no amount", notKnown, "talked to 192.0.2.17."),
        Form("open", notKnown, open: 1, talking: .whileOpen, "is talking to 192.0.2.17."),
        Form("open, not seen lately", notKnown, open: 1, "was last seen talking to 192.0.2.17 at 9:00\u{202F}AM."),
        Form(
            "both ways, neutral", counts(12000, 48000), notOutbound: 1,
            "talked to 192.0.2.17, sent 12 KB, and received 48 KB."
        ),
        Form("sent, neutral", counts(12000, 100), notOutbound: 1, "talked to 192.0.2.17 and sent 12 KB."),
        Form("received, neutral", counts(100, 48000), notOutbound: 1, "talked to 192.0.2.17 and received 48 KB."),
        Form(
            "nothing, neutral", counts(0, 0), connections: 3, notOutbound: 3,
            "had 3 connections with 192.0.2.17. Nothing was sent or received."
        ),
        Form("no amount, neutral", notKnown, notOutbound: 1, "talked to 192.0.2.17."),
    ]

    static func burst(
        _ form: Form,
        subject: Subject,
        nameUnknown reason: UnknownReason = .notReported,
        tools: [String] = []
    ) throws -> Burst {
        try Bursts.make(
            subject: subject,
            destination: Places.address(.ipv4(192, 0, 2, 17), reason),
            connections: form.connections,
            bytes: form.bytes,
            open: form.open,
            talking: form.talking,
            notOutbound: form.notOutbound,
            tools: tools
        )
    }

    @Test(arguments: forms, [UnknownReason.notReported, .notCovered])
    func `it says whose the program is, and the address as it is`(_ form: Form, _ reason: UnknownReason) throws {
        let burst = try Self.burst(
            form,
            subject: BurstGrouperOtherAccountTests.other("sync-helper"),
            nameUnknown: reason
        )
        for depth in [Depth.glance, .inspect] {
            for kind in [SentenceReading.Kind.plain, .styled] {
                #expect(
                    Words.text(burst, depth, kind) == "sync-helper, in another account on this Mac, " + form.sentence
                )
            }
        }
    }

    /// The same line of the person's own program keeps the guide's words, so the check above can fail.
    @Test func `the person's own program at the same address reads as the guide has it`() throws {
        let person = try Subjects.observed("sync-helper", kind: .program)
        #expect(
            try Words.text(Self.burst(Self.forms[0], subject: person))
                == "sync-helper sent 12 KB to an address Sight doesn't recognize (192.0.2.17) and received 48 KB."
        )
    }

    @Test func `a gap leaves the amount out at 1x, and says at least at 16x`() throws {
        let burst = try Bursts.make(
            subject: BurstGrouperOtherAccountTests.other("sync-helper"),
            destination: Places.address(.ipv4(192, 0, 2, 17)),
            bytes: Self.counts(12000, 48000),
            acrossGap: 1
        )
        #expect(Words.text(burst) == "sync-helper, in another account on this Mac, talked to 192.0.2.17.")
        #expect(Words.text(burst, .inspect) == "sync-helper, in another account on this Mac, sent at least 12 KB to "
            + "192.0.2.17 and received at least 48 KB.")
    }

    @Test func `a destination that is not kept is left out, as in any line`() throws {
        let notKept = try Inspections.notKept().destination
        let other = try BurstGrouperOtherAccountTests.other("sync-helper")
        let sent = Bursts.make(subject: other, destination: notKept, bytes: Self.counts(12000, 48000))
        #expect(
            Words.text(sent) == "sync-helper, in another account on this Mac, sent 12 KB and received 48 KB."
        )
        let talked = Bursts.make(subject: other, destination: notKept, bytes: Self.notKnown)
        #expect(Words.text(talked) == "sync-helper, in another account on this Mac, talked to an address.")
    }

    /// One tool behind its connections is named beside the program at 16×, in one run of commas. The form that starts
    /// with the tool ("A tool … ran (npx)") has no place to say whose the agent is, so the line takes the form without.
    @Test func `a tool is named at 16x alone`() throws {
        let agent = try Subjects.registered("Claude Code").ofAnotherAccount()
        let burst = try Self.burst(Self.forms[4], subject: agent, tools: ["npx"])
        #expect(Words.text(burst) == "Claude Code, in another account on this Mac, talked to 192.0.2.17.")
        #expect(
            Words.text(burst, .inspect)
                == "Claude Code, in another account on this Mac, through npx, talked to 192.0.2.17."
        )
    }

    @Test func `a subject whose words are not a name is said to be of that account too`() throws {
        let left = try Subjects.registered("Claude Code", rootRunning: .known(false)).ofAnotherAccount()
        #expect(
            try Words.text(Self.burst(Self.forms[4], subject: left, tools: ["curl"]))
                == "A program left over from Claude Code's session (curl), in another account on this Mac, "
                + "talked to 192.0.2.17."
        )
        let unnamed = try Subjects.notKnown().ofAnotherAccount()
        #expect(
            try Words.text(Self.burst(Self.forms[4], subject: unnamed))
                == "A program Sight couldn't identify, in another account on this Mac, talked to 192.0.2.17."
        )
    }

    /// The Actor column and the strip's Who name the program alone: the cells beside them say whose it is.
    @Test func `a column names the program alone`() throws {
        let burst = try Self.burst(Self.forms[0], subject: BurstGrouperOtherAccountTests.other("sync-helper"))
        #expect(Sentence.connectionActor(burst, context: Words.context).text == "sync-helper")
        let row = try #require(ConnectionRow(burst, session: nil, context: Words.context))
        #expect(row.detail.who.text == "sync-helper")
        #expect(row.detail.account?.text == "Another account on this Mac")
        #expect(Words.text(burst, .detail) == "Exchanged data with an address")
    }
}

extension Subject {
    /// The same subject, its program running as another account on this Mac.
    func ofAnotherAccount() throws -> Subject {
        try Subject(id: id, session: session, kind: kind, name: name, basis: basis, account: .another)
    }
}
