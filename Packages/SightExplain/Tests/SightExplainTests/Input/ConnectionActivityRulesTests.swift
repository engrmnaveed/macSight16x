// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What a connection input refuses, what it keeps unknown, and what it never prints.
struct ConnectionActivityRulesTests {
    typealias Fixture = ConnectionActivityTests

    static func destination() throws -> Destination {
        try DestinationTests.service("anthropic", "Anthropic", host: "api.anthropic.com", category: "model-providers")
    }

    // MARK: Unknown stays unknown

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a direction and a byte count that are not known keep why`(_ reason: UnknownReason) throws {
        // `notCovered` is a fact only where the provider cannot know the fact at all.
        let activity = try Fixture.activity(
            subject: Subjects.registered("Claude Code"),
            destination: Self.destination(),
            direction: .unknown(reason),
            bytes: .unknown(reason),
            coverage: reason == .notCovered ? Fixture.blindCoverage : Fixture.exactCoverage
        )
        #expect(activity.direction.unknownReason == reason)
        #expect(activity.bytes.unknownReason == reason)
        #expect(activity.bytes != .known(ByteCounts(sent: 0, received: 0)))
    }

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a tool that is not known, a first contact that is not known and a held amount that is not known keep why`(
        _ reason: UnknownReason
    ) throws {
        let hold = HoldFacts(id: HoldID(), attempted: .unknown(reason), outcome: .waiting)
        let contact = try ConnectionActivity.FirstContact(forActor: .unknown(reason), forMac: .unknown(reason))
        let activity = try Fixture.activity(
            subject: Subjects.registered("Claude Code"),
            tool: .notKnown(reason),
            destination: Self.destination(),
            firstContact: contact,
            verdict: .hold,
            reason: .scored,
            hold: hold
        )
        #expect(activity.tool == .notKnown(reason))
        #expect(activity.firstContact.forActor == .unknown(reason))
        #expect(activity.firstContact.forMac == .unknown(reason))
        #expect(activity.firstContact.forActor != .known(false))
        #expect(activity.hold?.attempted == .unknown(reason))
        #expect(activity.hold?.attempted != .known(0))
    }

    // MARK: Refusals

    @Test func `a connection last seen before it was first seen is refused`() throws {
        #expect(throws: InputRefusal.lastSeenBeforeFirstSeen) {
            try Fixture.activity(
                subject: Subjects.registered("Claude Code"),
                destination: Self.destination(),
                firstSeen: SampleTime.at(10, 1, 1),
                lastSeen: SampleTime.at(10, 1)
            )
        }
    }

    @Test func `a connection seen at one moment is not refused`() throws {
        _ = try Fixture.activity(
            subject: Subjects.registered("Claude Code"),
            destination: Self.destination(),
            firstSeen: SampleTime.at(10, 1),
            lastSeen: SampleTime.at(10, 1)
        )
    }

    /// A direction or byte count against what the provider can know.
    struct Disagreement: Sendable, CustomTestStringConvertible {
        let what: String
        let bytes: Observed<ByteCounts>
        let direction: Observed<Direction>
        let coverage: ConnectionCoverage

        var testDescription: String {
            what
        }
    }

    static let disagreements: [Disagreement] = [
        Disagreement(
            what: "byte counts the provider cannot know",
            bytes: .known(ByteCounts(sent: 1, received: 1)),
            direction: .known(.outbound),
            coverage: Fixture.samplingCoverage
        ),
        Disagreement(
            what: "no byte counts, said not covered, from a provider that counts",
            bytes: .unknown(.notCovered),
            direction: .known(.outbound),
            coverage: Fixture.exactCoverage
        ),
        Disagreement(
            what: "a direction no provider here can know",
            bytes: .known(ByteCounts(sent: 1, received: 1)),
            direction: .known(.inbound),
            coverage: Fixture.coverage(bytes: .exact, direction: .unavailable)
        ),
        Disagreement(
            what: "a direction left out, said not covered, from a provider that reports it",
            bytes: .known(ByteCounts(sent: 1, received: 1)),
            direction: .unknown(.notCovered),
            coverage: Fixture.exactCoverage
        ),
    ]

    @Test(arguments: disagreements)
    func `a fact that disagrees with the provider's coverage is refused`(_ example: Disagreement) throws {
        #expect(throws: InputRefusal.factDisagreesWithCoverage) {
            try Fixture.activity(
                subject: Subjects.registered("Claude Code"),
                destination: Self.destination(),
                direction: example.direction,
                bytes: example.bytes,
                coverage: example.coverage
            )
        }
    }

    @Test(arguments: Verdict.allCases)
    func `a reason with no verdict is refused, and a verdict with no reason is not`(_ verdict: Verdict) throws {
        #expect(throws: InputRefusal.reasonWithoutVerdict) {
            try Fixture.activity(
                subject: Subjects.registered("Claude Code"),
                destination: Self.destination(),
                verdict: nil,
                reason: .rule
            )
        }
        let activity = try Fixture.activity(
            subject: Subjects.registered("Claude Code"),
            destination: Self.destination(),
            verdict: verdict,
            reason: nil
        )
        #expect(activity.verdict == verdict)
        #expect(activity.reason == nil)
    }

    // MARK: First contact

    /// Whether a first contact for the Mac and for the actor can both be true.
    struct Contact: Sendable, CustomTestStringConvertible {
        let forActor: Observed<Bool>
        let forMac: Observed<Bool>
        let fits: Bool

        var testDescription: String {
            "actor \(forActor), Mac \(forMac)"
        }
    }

    static let contacts: [Contact] = [
        Contact(forActor: .known(true), forMac: .known(true), fits: true),
        Contact(forActor: .known(true), forMac: .known(false), fits: true),
        Contact(forActor: .known(false), forMac: .known(false), fits: true),
        Contact(forActor: .known(false), forMac: .known(true), fits: false),
        Contact(forActor: .unknown(.notReported), forMac: .known(true), fits: true),
        Contact(forActor: .known(false), forMac: .unknown(.notReported), fits: true),
        Contact(forActor: .unknown(.notReported), forMac: .unknown(.notCovered), fits: true),
    ]

    @Test(arguments: contacts)
    func `a first contact for the Mac is a first contact for the actor`(_ contact: Contact) {
        if contact.fits {
            #expect(throws: Never.self) {
                try ConnectionActivity.FirstContact(forActor: contact.forActor, forMac: contact.forMac)
            }
        } else {
            #expect(throws: InputRefusal.macContactWithoutActorContact) {
                try ConnectionActivity.FirstContact(forActor: contact.forActor, forMac: contact.forMac)
            }
        }
    }

    // MARK: Hold

    @Test(arguments: HoldFacts.Outcome.allCases)
    func `every outcome of a hold can be held`(_ outcome: HoldFacts.Outcome) {
        let facts = HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: outcome)
        #expect(facts.outcome == outcome)
        #expect(facts.attempted == .known(1_200_000))
    }

    @Test func `two holds are the same hold when their identifiers are`() {
        let id = HoldID()
        let first = HoldFacts(id: id, attempted: .known(1), outcome: .waiting)
        let later = HoldFacts(id: id, attempted: .known(1), outcome: .allowedOnce)
        #expect(first.id == later.id)
        #expect(first != later)
        #expect(first.id != HoldFacts(id: HoldID(), attempted: .known(1), outcome: .waiting).id)
    }

    // MARK: Printing

    @Test func `printing a connection shows no name and no address`() throws {
        let secret = "do-not-print-tool"
        let activity = try Fixture.activity(
            subject: Subjects.observed("do-not-print-program"),
            tool: .named(ObservedString(secret)),
            destination: Destination(
                naming: .address(.ipv4(203, 0, 113, 42), nameUnknown: .notReported),
                claim: nil,
                category: nil,
                ownerKnown: false
            )
        )
        var dumped = ""
        dump(activity, to: &dumped)
        for output in [dumped, "\(activity)", String(reflecting: activity), String(reflecting: activity.tool)] {
            #expect(!output.contains("do-not-print"))
            #expect(!output.contains("203.0.113.42"))
            #expect(!output.contains("3405803818"))
        }
        #expect(String(describing: activity) == "<connection>")
        #expect(Mirror(reflecting: activity).children.isEmpty)
    }
}
