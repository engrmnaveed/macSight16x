// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The words of a line on a day whose sources see that a connection was open and no more (`ConnectionVerb.connected`):
/// a state, whoever opened the connection, and never that anything was said over it.
struct ConnectionVerbTests {
    /// How a burst of one kind reads by each verb.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var isNotKept = false
        var isOpen = false
        var isStale = false
        var isNew = false
        var tools: [String] = []
        let connected: String
        let talking: String
    }

    static let cases = [
        Case(
            testDescription: "over",
            connected: "Claude Code was connected to GitHub.", talking: "Claude Code talked to GitHub."
        ),
        Case(
            testDescription: "open", isOpen: true,
            connected: "Claude Code is connected to GitHub.", talking: "Claude Code is talking to GitHub."
        ),
        Case(
            testDescription: "open and not seen lately", isOpen: true, isStale: true,
            connected: "Claude Code was last seen connected to GitHub 4 min ago.",
            talking: "Claude Code was last seen talking to GitHub 4 min ago."
        ),
        Case(
            testDescription: "a tool's", tools: ["npx"],
            connected: "A tool Claude Code ran (npx) was connected to GitHub.",
            talking: "A tool Claude Code ran (npx) talked to GitHub."
        ),
        Case(
            testDescription: "a first contact", isNew: true,
            connected: "New: Claude Code was connected to GitHub for the first time.",
            talking: "New: Claude Code talked to GitHub for the first time."
        ),
        Case(
            testDescription: "a tool's first contact", isNew: true, tools: ["npx"],
            connected: "New: a tool Claude Code ran (npx) was connected to GitHub for the first time.",
            talking: "New: a tool Claude Code ran (npx) talked to GitHub for the first time."
        ),
        Case(
            testDescription: "not kept, over", isNotKept: true,
            connected: "Claude Code was online.", talking: "Claude Code talked to an address."
        ),
        Case(
            testDescription: "not kept, open", isNotKept: true, isOpen: true,
            connected: "Claude Code is online.", talking: "Claude Code is talking to an address."
        ),
        Case(
            testDescription: "not kept, not seen lately", isNotKept: true, isOpen: true, isStale: true,
            connected: "Claude Code was last seen online 4 min ago.",
            talking: "Claude Code was last seen talking to an address 4 min ago."
        ),
        Case(
            testDescription: "not kept, a tool's", isNotKept: true, tools: ["npx"],
            connected: "A tool Claude Code ran (npx) was online.",
            talking: "A tool Claude Code ran (npx) talked to an address."
        ),
    ]

    /// The burst of a case. Its connections were taken for incoming ones, which the words by either verb leave unsaid.
    static func burst(_ item: Case, notOutbound: Int = 1) throws -> Burst {
        let seen = SampleTime.now.addingTimeInterval(-240)
        return try Bursts.make(
            subject: Subjects.registered("Claude Code"),
            destination: item.isNotKept ? .notKept : Destinations.github(),
            bytes: .unknown(.notCovered),
            first: seen,
            lastActivity: seen,
            open: item.isOpen ? 1 : 0,
            talking: item.isOpen ? (item.isStale ? .through(seen) : .whileOpen) : nil,
            firstContact: .known(item.isNew),
            notOutbound: notOutbound,
            tools: item.tools,
            unsealed: item.isOpen
        )
    }

    static func text(_ burst: Burst, _ verb: ConnectionVerb, _ depth: Depth = .glance) throws -> String {
        let lines = ConnectionTimeline.lines(
            of: [burst], at: ConnectionTimelineTests.watermark, depth: depth, context: Words.context, verb: verb
        )
        return try #require(lines.count == 1 ? lines[0] : nil).sentence.text
    }

    @Test(arguments: cases)
    func `each state has its words by each verb`(_ item: Case) throws {
        let burst = try Self.burst(item)
        #expect(try Self.text(burst, .connected) == item.connected)
        #expect(try Self.text(burst, .talking) == item.talking)
    }

    /// A source that sees a connection was open says nothing of who opened it, so neither do the words, whichever side
    /// it was taken for (the lead's ruling R3 on M2-10).
    @Test(arguments: cases)
    func `the words are the same whichever side a connection was taken to be opened by`(_ item: Case) throws {
        for depth in [Depth.glance, .inspect] {
            let texts = try [0, 1].map { try Self.text(Self.burst(item, notOutbound: $0), .connected, depth) }
            #expect(texts[0] == texts[1])
            #expect(!texts[0].contains("talk") && !texts[0].contains("contacted"))
        }
    }

    /// At 16× the tool stands beside the actor, as in every line there.
    @Test func `at 16x the one tool stands beside the actor`() throws {
        let item = try #require(Self.cases.first { !$0.tools.isEmpty })
        #expect(try Self.text(Self.burst(item), .connected, .inspect)
            == "Claude Code, through npx, was connected to GitHub.")
    }

    /// Another account's connection says whose it is, and its tool is not named at 1×.
    @Test func `another account's says whose it is`() throws {
        let agent = try Subjects.registered("Claude Code")
        let other = try Subject(
            id: agent.id, session: agent.session, kind: agent.kind, name: agent.name, basis: agent.basis,
            account: .another
        )
        let burst = try Bursts.make(
            subject: other, destination: Places.address(.ipv4(192, 0, 2, 17), .notCovered),
            bytes: .unknown(.notCovered), tools: ["npx"]
        )
        #expect(try Self.text(burst, .connected)
            == "Claude Code, in another account on this Mac, was connected to 192.0.2.17.")
    }
}
