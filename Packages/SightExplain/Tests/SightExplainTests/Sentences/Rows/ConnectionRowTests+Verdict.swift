// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The Verdict cell: a flowing line's strictest word, a held line's word and the stricter one its connections earn,
/// and a stopped line's.
extension ConnectionRowTests {
    static func decisions(
        inScope: Int = 0,
        otherwise: Int = 0,
        noted: Int = 0,
        held: Int = 0,
        stopped: Int = 0,
        none: Int = 0
    ) -> Burst.Decisions {
        Burst.Decisions(
            passedInScope: inScope,
            passedOtherwise: otherwise,
            noted: noted,
            held: held,
            stopped: stopped,
            notDecided: none
        )
    }

    @Test func `a flowing line's word is the strictest its connections earn, and for passes one true of all`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Destinations.github()
        func word(
            _ decisions: Burst.Decisions,
            connections: Int? = nil,
            firstContact: Observed<Bool> = .known(false)
        ) -> String? {
            let counted = decisions.passedInScope + decisions.passedOtherwise + decisions.noted + decisions.held
                + decisions.stopped + decisions.notDecided
            return VerdictWord(Bursts.make(
                subject: agent,
                destination: github,
                connections: connections ?? counted,
                firstContact: firstContact,
                decisions: decisions
            ))?.text
        }
        #expect(word(Self.decisions(inScope: 3)) == "In scope")
        #expect(word(Self.decisions(inScope: 2, otherwise: 1)) == "Allowed")
        #expect(word(Self.decisions(otherwise: 1)) == "Allowed")
        #expect(word(Self.decisions(inScope: 1, none: 1)) == "Seen only")
        #expect(word(Self.decisions(none: 2)) == "Seen only")
        #expect(word(Self.decisions(inScope: 1, noted: 1, none: 1), firstContact: .known(true)) == "New")
        #expect(word(Self.decisions(noted: 1), firstContact: .known(false)) == "Noted")
        #expect(word(Self.decisions(noted: 1), firstContact: .unknown(.notCovered)) == "Noted")
        #expect(word(Self.decisions(noted: 1, held: 1), firstContact: .known(true)) == "Held")
        #expect(word(Self.decisions(inScope: 1, held: 1, stopped: 1)) == "Stopped")
        // A first contact that nothing noted is not "New" in the Verdict column: the strip's First seen says it.
        #expect(word(Self.decisions(inScope: 1), firstContact: .known(true)) == "In scope")
        // Nothing counted reads as no decision, never as the strongest claim (R6).
        #expect(word(Self.decisions(), connections: 2) == "Seen only")
        #expect(VerdictWord(Bursts.make(subject: agent, destination: github, connections: 0)) == nil)
    }

    @Test(arguments: [
        (HoldFacts.Outcome.waiting, "Held", "Held, answer not known"),
        (.keptStoppedByYou, "Stopped by you", "Stopped by you"),
        (.stoppedAtTimeout, "Stopped", "Stopped"),
        (.allowedOnce, "Allowed", "Allowed"),
        (.allowedForSession, "Allowed", "Allowed"),
        (.addedToScope, "Allowed", "Allowed"),
    ])
    func `a held line's word is its hold's, or a stricter one its connections' latest records earn`(
        _ outcome: HoldFacts.Outcome,
        _ open: String,
        _ closed: String
    ) throws {
        let agent = try Subjects.registered("Claude Code")
        let drop = try Destinations.drop()
        func word(_ connections: Int, isOpen: Bool, _ decisions: Burst.Decisions) -> String? {
            VerdictWord(Bursts.make(
                subject: agent,
                destination: drop,
                line: Bursts.hold(outcome),
                connections: connections,
                open: isOpen ? connections : 0,
                unsealed: isOpen,
                decisions: decisions
            ))?.text
        }
        for connections in [0, 1, 3] {
            // Passes and notes are never stricter than the hold's own word.
            for decisions in [Self.decisions(inScope: connections), Self.decisions(noted: connections)] {
                #expect(word(connections, isOpen: true, decisions) == open)
                #expect(word(connections, isOpen: false, decisions) == closed)
            }
        }
        // A connection stopped since makes the row Stopped, unless the person kept it stopped (R2).
        let stopped = outcome == .keptStoppedByYou ? "Stopped by you" : "Stopped"
        for isOpen in [true, false] {
            #expect(word(2, isOpen: isOpen, Self.decisions(inScope: 1, stopped: 1)) == stopped)
        }
        // A connection still held makes a line the person let through Held, and no other line less strict.
        let stillHeld = open == "Allowed" ? ("Held", "Held, answer not known") : (open, closed)
        #expect(word(2, isOpen: true, Self.decisions(inScope: 1, held: 1)) == stillHeld.0)
        #expect(word(2, isOpen: false, Self.decisions(inScope: 1, held: 1)) == stillHeld.1)
    }

    @Test func `a hold allowed once and then stopped never reads Allowed`() throws {
        let agent = try Subjects.registered("Claude Code")
        let drop = try Destinations.drop()
        let hold = HoldID()
        let id = ConnectionID()
        func facts(_ outcome: HoldFacts.Outcome) -> HoldFacts {
            HoldFacts(id: hold, attempted: .known(100), outcome: outcome)
        }
        let records = try [
            SampleDay.record(
                id: id,
                agent,
                drop,
                from: Clock.at(0),
                verdict: .hold,
                reason: .scored,
                hold: facts(.waiting)
            ),
            SampleDay.record(
                id: id,
                agent,
                drop,
                from: Clock.at(0),
                seen: Clock.at(1),
                verdict: .pass,
                hold: facts(.allowedOnce)
            ),
            // The policy stops an observed flow at its next look, here for a pause (policy-engine §5 and §7).
            SampleDay.record(
                id: id,
                agent,
                drop,
                from: Clock.at(0),
                seen: Clock.at(2),
                verdict: .stop,
                reason: .pausedActor
            ),
        ]
        let expected: [VerdictWord] = [.held, .allowed, .stopped]
        for count in 1 ... records.count {
            var grouper = BurstGrouper()
            _ = grouper.apply(Array(records.prefix(count)) + [Marks.watermark(3)])
            try #require(grouper.bursts.count == 1, "\(outline(grouper.bursts))")
            #expect(grouper.bursts.first.flatMap(VerdictWord.init) == expected[count - 1])
        }
        var grouper = BurstGrouper()
        _ = grouper.apply(records + [Marks.watermark(3)])
        let burst = try #require(grouper.bursts.first)
        #expect(burst.decisions == Self.decisions(stopped: 1))
        #expect(VerdictWord(burst) != .allowed)
    }

    @Test func `a stopped line reads Stopped for any reason, and only a stopped line or a hold does`() throws {
        let agent = try Subjects.registered("Codex")
        let address = try Places.address(Destinations.codexAddress)
        for reason in [nil] + ReasonCode.allCases {
            let burst = Bursts.make(subject: agent, destination: address, line: .stopped(reason: reason))
            #expect(VerdictWord(burst) == .stopped)
        }
        #expect(VerdictWord(Bursts.make(
            subject: agent,
            destination: address,
            line: .stopped(reason: nil),
            connections: 0
        )) == nil)
        let flowing = try (0 ... 4).map { held in
            try VerdictWord(Bursts.make(
                subject: agent,
                destination: Destinations.github(),
                connections: 5,
                decisions: Self.decisions(inScope: 5 - held - 1, noted: 1, held: held)
            ))
        }
        #expect(!flowing.contains(.stopped) && !flowing.contains(.stoppedByYou))
        #expect(VerdictWord.notAConnection.text == "Not a connection")
    }

    @Test func `the grouper counts each connection's decision by its latest record`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Places.service("github", host: "api.github.com")
        let first = ConnectionID()
        let second = ConnectionID()
        var grouper = BurstGrouper()
        _ = try grouper.apply([
            SampleDay.record(id: first, agent, github, from: Clock.at(0), verdict: .pass, reason: .inScope),
            SampleDay.record(id: second, agent, github, from: Clock.at(1), verdict: nil),
            SampleDay.record(id: first, agent, github, from: Clock.at(0), seen: Clock.at(2), verdict: .note),
            Marks.watermark(3),
        ])
        let burst = try #require(grouper.bursts.first)
        #expect(burst.decisions == Self.decisions(noted: 1, none: 1))
        #expect(VerdictWord(burst) == .noted)
    }
}
