// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What a held line says of its amount, its answer and what was sent (hard rule 12, and the points the lead's rulings
/// on M2-10's grouping left for its templates): no amount that is not known and complete, no answer to a hold that has
/// none, and "Nothing was sent." only when nothing was.
struct ConnectionHoldTests {
    static let watermark = ConnectionAmountTests.watermark

    static func agent(root: Observed<Bool> = .known(true)) throws -> Subject {
        try ConnectionAmountTests.agent(root: root)
    }

    @Test func `a hold with a gap inside never states its amount as complete`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.waiting, gapInside: true),
            open: 1
        )
        #expect(Words.text(burst) == "Held: Claude Code tried to send data to files.drop.example. Waiting for you.")
        #expect(Words.text(burst, .detail) == "Tried to send at least 1.2 MB, waiting for you")
        #expect(Words.text(burst, .inspect)?.contains("tried to send at least 1.2 MB to") == true)
    }

    /// Sight does not know what the connections it may have missed tried to send, so a zero with a gap inside is no
    /// amount: "at least 0 bytes" says nothing and reads as zero.
    @Test(arguments: [HoldFacts.Outcome.waiting, .keptStoppedByYou, .allowedOnce])
    func `a hold with a gap inside and nothing counted never says at least 0 bytes`(
        _ outcome: HoldFacts.Outcome
    ) throws {
        for destination in try [Destinations.drop(), .notKept] {
            let burst = try Bursts.make(
                subject: Self.agent(),
                destination: destination,
                line: Bursts.hold(outcome, attempted: .known(0), gapInside: true),
                bytes: .known(ByteCounts(sent: 0, received: 0))
            )
            for depth in Depth.allCases {
                let text = try #require(Words.text(burst, depth))
                #expect(!text.contains("0 bytes"), "\(depth)")
                #expect(!text.contains("at least"), "\(depth)")
            }
            #expect(Words.text(burst, .detail)?.hasPrefix("Tried to send data") == true)
        }
        let whole = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(outcome, attempted: .known(0)),
            bytes: .known(ByteCounts(sent: 0, received: 0))
        )
        #expect(Words.text(whole, .detail)?.hasPrefix("Tried to send 0 bytes") == true)
    }

    @Test func `a hold whose connections the grouper could not all follow states no amount`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.keptStoppedByYou),
            untracked: 1
        )
        #expect(Words.text(burst)
            == "Stopped: Claude Code tried to send data to files.drop.example. You kept it stopped.")
        #expect(Words.text(burst, .detail) == "Tried to send data, kept stopped by you")
    }

    @Test func `a hold whose amount is not known tries to send data`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.waiting, attempted: .unknown(.notReported)),
            open: 1
        )
        #expect(Words.text(burst) == "Held: Claude Code tried to send data to files.drop.example. Waiting for you.")
    }

    @Test func `a closed line whose hold still reads as waiting is never worded waiting for you`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.waiting)
        )
        #expect(burst.isClosed)
        #expect(Words.text(burst) == "Held: Claude Code tried to send 1.2 MB to files.drop.example.")
        #expect(Words.text(burst, .detail) == "Tried to send 1.2 MB")
        #expect(Words.text(burst, .inspect)?.hasSuffix("Sight held the connection.") == true)
    }

    @Test func `nothing was sent only when nothing was sent at all, before the hold too`() throws {
        let agent = try Self.agent()
        let drop = try Destinations.drop()
        let line = Bursts.hold(.keptStoppedByYou)
        let before = Observed.known(ByteCounts(sent: 500, received: 0))
        let sentBefore = Bursts.make(subject: agent, destination: drop, line: line, bytes: before)
        #expect(Words.text(sentBefore, .inspect)?.contains("Nothing was sent.") == false)
        // The amount is what the hold stopped, never the bytes that went before it.
        #expect(Words.text(sentBefore)
            == "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped.")
        let unknown = Bursts.make(subject: agent, destination: drop, line: line, bytes: .unknown(.notReported))
        #expect(Words.text(unknown, .inspect)?.contains("Nothing was sent.") == false)
        let none = Bursts.make(
            subject: agent,
            destination: drop,
            line: line,
            bytes: .known(ByteCounts(sent: 0, received: 0))
        )
        #expect(Words.text(none, .inspect)?.hasSuffix("Nothing was sent.") == true)
    }

    /// Ruling R1, with the input of the review's B1: a gap inside the hold means connections joined to it may not have
    /// been seen, the reason its amount says "at least", so nothing is said of what was sent either.
    @Test(arguments: [HoldFacts.Outcome.keptStoppedByYou, .allowedOnce, .waiting])
    func `nothing was sent is never said when a gap fell inside the hold`(_ outcome: HoldFacts.Outcome) throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(outcome, gapInside: true),
            bytes: .known(ByteCounts(sent: 0, received: 0))
        )
        for depth in Depth.allCases {
            let text = try #require(Words.text(burst, depth))
            #expect(!text.contains("Nothing was sent"), "\(depth)")
        }
        #expect(Words.text(burst, .inspect)?.contains("tried to send at least 1.2 MB to files.drop.example.") == true)
    }

    @Test(arguments: [
        (HoldFacts.Outcome.stoppedAtTimeout, "Stopped:"),
        (.allowedOnce, "Held:"),
        (.allowedForSession, "Held:"),
        (.addedToScope, "Held:"),
    ])
    func `the hold's answers each have their words and lead`(_ outcome: HoldFacts.Outcome, _ lead: String) throws {
        let ends: [HoldFacts.Outcome: String] = [
            .stoppedAtTimeout: "No one answered, so it stopped by itself.",
            .allowedOnce: "You allowed it once.",
            .allowedForSession: "You allowed it for that session.",
            .addedToScope: "You added it to Claude Code's scope.",
        ]
        let burst = try Bursts.make(subject: Self.agent(), destination: Destinations.drop(), line: Bursts.hold(outcome))
        let sentence = Sentence.connection(burst, at: Self.watermark, depth: .glance, context: Words.context)
        #expect(sentence?.lead == lead)
        #expect(try sentence?.body.hasSuffix(#require(ends[outcome])) == true)
    }

    @Test func `a scope is the agent's, named whether or not it acts, and its scope when it has no name to show`(
    ) throws {
        let drop = try Destinations.drop()
        let left = try Bursts.make(
            subject: Self.agent(root: .known(false)),
            destination: drop,
            line: Bursts.hold(.addedToScope)
        )
        #expect(Words.text(left)?.hasSuffix("You added it to Claude Code's scope.") == true)
        #expect(Words.text(left, .inspect)?.contains("you added it to Claude Code's scope.") == true)
        let unnamed = try Bursts.make(subject: Subjects.notKnown(), destination: drop, line: Bursts.hold(.addedToScope))
        #expect(Words.text(unnamed)?.hasSuffix("You added it to its scope.") == true)
        let marked = try Bursts.make(
            subject: Subjects.observed("macOS helper", kind: .program),
            destination: drop,
            line: Bursts.hold(.addedToScope)
        )
        #expect(Words.text(marked)?.hasSuffix("You added it to its scope.") == true)
    }

    /// Ruling R5: counts are worded as counts, "the connection" for one as B10 has it, "at least" where a gap fell
    /// inside the hold, and no count where the grouper could not follow every connection.
    @Test func `what Sight held is counted, and the answer agrees with the count`() throws {
        let agent = try Self.agent()
        let drop = try Destinations.drop()
        let none = Observed.known(ByteCounts(sent: 0, received: 0))
        let kept = Bursts.hold(.keptStoppedByYou)
        let three = Bursts.make(subject: agent, destination: drop, line: kept, connections: 3, bytes: none)
        #expect(Words.text(three, .inspect) == """
        Claude Code tried to send 1.2 MB to files.drop.example. Sight held 3 connections and you kept them stopped. \
        Nothing was sent.
        """)
        // At 1× the answer's "it" is what Claude Code tried.
        #expect(Words.text(three)
            == "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped.")
        let gap = Bursts.make(
            subject: agent,
            destination: drop,
            line: Bursts.hold(.allowedOnce, gapInside: true),
            connections: 3
        )
        #expect(Words.text(gap, .inspect)?
            .hasSuffix("Sight held at least 3 connections and you allowed them once.") == true)
        let oneWithGap = Bursts.make(
            subject: agent,
            destination: drop,
            line: Bursts.hold(.allowedOnce, gapInside: true)
        )
        #expect(Words.text(oneWithGap, .inspect)?.hasSuffix("Sight held a connection and you allowed it once.") == true)
        let untracked = Bursts.make(subject: agent, destination: drop, line: kept, connections: 3, untracked: 1)
        #expect(Words.text(untracked, .inspect)?.hasSuffix("Sight held a connection and you kept it stopped.") == true)
        let neutral = Bursts.make(subject: agent, destination: drop, line: kept, connections: 3, notOutbound: 1)
        #expect(Words.text(neutral) == """
        Stopped: Claude Code had 3 connections with files.drop.example and tried to send 1.2 MB. You kept them stopped.
        """)
        let timeout = Bursts.make(
            subject: agent,
            destination: drop,
            line: Bursts.hold(.stoppedAtTimeout),
            connections: 2
        )
        #expect(Words.text(timeout, .inspect)?
            .hasSuffix("Sight held 2 connections, and they stopped by themselves when no one answered.") == true)
    }
}
