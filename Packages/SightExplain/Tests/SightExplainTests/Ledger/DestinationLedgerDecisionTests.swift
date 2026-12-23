// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the policy decided for an entry's connections, and which of them were a first contact.
struct DestinationLedgerDecisionTests {
    let app: Subject
    let service: Destination

    init() throws {
        app = try Actors.app("app-a")
        service = try Places.service("svc-a", host: "api.a.example")
    }

    static func hold(_ outcome: HoldFacts.Outcome) -> HoldFacts {
        HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: outcome)
    }

    // MARK: Decisions

    @Test func `each connection counts once, by what its latest record says was decided`() throws {
        let decided: [(Verdict?, ReasonCode?)] = [
            (.pass, .inScope), (.pass, .noScope), (.pass, nil), (.note, .inScopeNew), (.hold, .scored),
            (.stop, .lockdown), (nil, nil),
        ]
        let records = decided.map { verdict, reason in
            Record(app, service).with {
                $0.verdict = verdict
                $0.reason = reason
            }
        }
        let decisions = try Ledgers.only(Ledgers.day(of: records)).decisions
        #expect(decisions.holds.isEmpty)
        #expect(decisions.withoutHold == Burst.Decisions(
            passedInScope: 1, passedOtherwise: 2, noted: 1, held: 1, stopped: 1, notDecided: 1
        ))
    }

    @Test func `a connection stopped after it was let through is stopped`() throws {
        let last = Record(app, service).with {
            $0.verdict = .stop
            $0.reason = .pausedActor
        }
        let passed = last.open(at: 12).with {
            $0.verdict = .pass
            $0.reason = .inScope
        }
        let decisions = try Ledgers.only(Ledgers.day(of: [passed, last])).decisions
        #expect(decisions.withoutHold.stopped == 1)
        #expect(decisions.withoutHold.passedInScope == 0)
    }

    @Test func `a hold is counted by how it stands, with what was decided since and whether it is still open`() throws {
        let kept = Record(app, service).with {
            $0.hold = Self.hold(.keptStoppedByYou)
            $0.verdict = .stop
        }
        let waiting = Record(app, service).open(at: 12).with {
            $0.hold = Self.hold(.waiting)
            $0.verdict = .hold
        }
        let closed = waiting.with {
            $0.id = ConnectionID()
            $0.end = 20
        }
        let allowed = Record(app, service).with {
            $0.hold = Self.hold(.allowedOnce)
            $0.verdict = .pass
        }
        let stopped = allowed.with {
            $0.id = ConnectionID()
            $0.verdict = .stop
        }
        let records = [allowed, stopped, closed, waiting, kept, Record(app, service)]
        let decisions = try Ledgers.only(Ledgers.day(of: records)).decisions
        #expect(decisions.holds.map(\.outcome) == [.waiting, .keptStoppedByYou, .allowedOnce])
        #expect(decisions.holds.map(\.openConnections) == [1, 0, 0])
        #expect(decisions.holds.map(\.decisions.held) == [2, 0, 0])
        #expect(decisions.holds.map(\.decisions.stopped) == [0, 1, 1])
        #expect(decisions.holds.map(\.decisions.passedOtherwise) == [0, 0, 1])
        #expect(decisions.withoutHold.notDecided == 1)
    }

    @Test func `a record that says nothing of the hold does not take it away`() throws {
        let last = Record(app, service).with { $0.verdict = .stop }
        let held = last.open(at: 12).with {
            $0.hold = Self.hold(.keptStoppedByYou)
            $0.verdict = .stop
        }
        let decisions = try Ledgers.only(Ledgers.day(of: [held, last])).decisions
        #expect(decisions.holds.map(\.outcome) == [.keptStoppedByYou])
        #expect(decisions.withoutHold.stopped == 0)
    }

    // MARK: First contact

    @Test func `an entry is new from the first of its connections that was a first contact`() throws {
        let other = try Actors.app("app-b")
        let day = try Ledgers.day(of: [
            Record(app, service),
            Record(other, service).with {
                $0.firstSeen = 15
                $0.firstContact = try? Record.contact(forActor: .known(true), forMac: .known(false))
            },
            Record(other, service).with {
                $0.firstSeen = 14
                $0.firstContact = try? Record.contact(forActor: .known(true), forMac: .known(false))
            },
        ])
        let contact = try #require(Ledgers.only(day).kept?.firstContact)
        #expect(contact.forActor == .first(Clock.at(14)))
        #expect(contact.forMac == .seenBefore)
    }

    @Test func `an entry is not known to be new or seen before when one of its connections is not`() throws {
        let day = try Ledgers.day(of: [
            Record(app, service),
            Record(app, service).with {
                $0.firstContact = try? Record.contact(
                    forActor: .unknown(.notReported),
                    forMac: .unknown(.notCovered)
                )
            },
        ])
        let contact = try #require(Ledgers.only(day).kept?.firstContact)
        #expect(contact.forActor == .notKnown(.notReported))
        #expect(contact.forMac == .notKnown(.notCovered))
    }

    /// Sight can know a place to be new for this Mac and hold no history of the actor that reached it.
    @Test func `a first contact for this Mac stands beside an actor's that is not known, or that came later`() throws {
        let unknown = Record(app, service).with {
            $0.firstContact = try? Record.contact(forActor: .unknown(.notCovered), forMac: .known(true))
            $0.verdict = .note
        }
        let alone = try Ledgers.only(Ledgers.day(of: [unknown]))
        #expect(alone.kept?.firstContact == LedgerFirstContact(
            forActor: .notKnown(.notCovered), forMac: .first(Clock.at(10)), noted: 0
        ))
        let later = try Record(Actors.app("app-b"), service).with {
            $0.firstSeen = 15
            $0.firstContact = try Record.contact(forActor: .known(true), forMac: .known(false))
        }
        let both = try Ledgers.only(Ledgers.day(of: [unknown, later]))
        #expect(both.kept?.firstContact == LedgerFirstContact(
            forActor: .first(Clock.at(15)), forMac: .first(Clock.at(10)), noted: 0
        ))
    }

    @Test func `only a note on a first contact is counted as one`() throws {
        let new = try Record.contact(forActor: .known(true), forMac: .known(true))
        let records = [
            Record(app, service).with {
                $0.firstContact = new
                $0.verdict = .note
            },
            Record(app, service).with { $0.verdict = .note },
            Record(app, service).with { $0.firstContact = new },
        ]
        let entry = try Ledgers.only(Ledgers.day(of: records))
        #expect(entry.kept?.firstContact.noted == 1)
        #expect(entry.decisions.withoutHold.noted == 2)
    }

    @Test func `a first contact is the first record's, which a later one need not repeat`() throws {
        let last = Record(app, service).with { $0.verdict = .note }
        let first = last.open(at: 12).with {
            $0.firstContact = try? Record.contact(forActor: .known(true), forMac: .known(true))
        }
        let contact = try #require(Ledgers.only(Ledgers.day(of: [first, last])).kept?.firstContact)
        #expect(contact == LedgerFirstContact(
            forActor: .first(Clock.at(10)), forMac: .first(Clock.at(10)), noted: 1
        ))
        // It is of a subject and a place: a record that names another brings its own.
        let moved = try last.with { $0.destination = try Places.host("files.drop.example") }
        let other = try #require(Ledgers.only(Ledgers.day(of: [first, moved])).kept?.firstContact)
        #expect(other.forActor == .seenBefore)
    }

    @Test(arguments: [Observed<Bool>.known(true), .known(false), .unknown(.notReported)])
    func `a place contacted before the day began is not new in it`(_ answer: Observed<Bool>) throws {
        let record = Record(app, service).with {
            $0.firstSeen = -50
            $0.firstContact = try? Record.contact(forActor: answer, forMac: answer)
            $0.verdict = .note
        }
        let contact = try #require(Ledgers.only(Ledgers.day(of: [record])).kept?.firstContact)
        #expect(contact == LedgerFirstContact(forActor: .seenBefore, forMac: .seenBefore, noted: 0))
    }
}
