// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Another account's connection is there to be seen, and the person's policy decides nothing for it (`decisions.md`
/// #62 a). So a burst of its connections is the burst they would make with nothing decided, whatever their records
/// say, and no word made from it, at any depth, can tell of a pass, a hold or a stop.
struct BurstGrouperOtherAccountTests {
    /// What a record can say was decided: a verdict with a reason it can have, and a hold or none.
    struct Decided {
        let verdict: Verdict
        let reason: ReasonCode?
        let hold: HoldFacts?

        /// Each verdict with each reason it goes with and with none, in no hold and in one of each outcome.
        static var all: [Decided] {
            Verdict.allCases.flatMap { verdict in
                let reasons = [nil] + ReasonCode.allCases.filter { $0.possibleVerdicts.contains(verdict) }
                let holds = [nil] + HoldFacts.Outcome.allCases.map {
                    HoldFacts(id: HoldID(), attempted: .known(600), outcome: $0)
                }
                return reasons.flatMap { reason in
                    holds.map { Decided(verdict: verdict, reason: reason, hold: $0) }
                }
            }
        }
    }

    /// The words that tell of a decision, in any sentence, cell or lead of a connection.
    static let decisionWords = ["allow", "in scope", "its scope", "noted", "held", "stop", "waiting", "tried"]

    static func other(_ name: String = "helperd", id: ActorID = ActorID()) throws -> Subject {
        try Subject(
            id: id,
            session: nil,
            kind: .program,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
            account: .another
        )
    }

    /// Everything the package says of a burst: its line at each depth in both readings, and its row's cells and fields.
    static func said(of burst: Burst, at watermark: Watermark) throws -> [String] {
        let row = try #require(ConnectionRow(burst, session: nil, context: Words.context))
        let kinds = [SentenceReading.Kind.plain, .styled]
        let lines = Depth.allCases.flatMap { depth in
            kinds.compactMap { Words.text(burst, depth, at: watermark, $0) }
        }
        #expect(lines.count == 2 * Depth.allCases.count, "a line at each depth, in both readings")
        let sentences = [
            row.destination.title, row.destination.detail, row.detail.who, row.detail.account, row.detail.tool,
            row.detail.host,
        ].compactMap(\.self)
        return lines + sentences.flatMap { sentence in kinds.map { sentence.reading($0).text } }
            + [row.sent.text, row.received.text, row.detail.firstSeen.text, row.verdict.text]
    }

    @Test func `another account's connection makes the burst it would make with nothing decided`() throws {
        let other = try Self.other()
        let address = try Places.address(Destinations.codexAddress)
        // Open and ended, with the decision in its first record and in a later one.
        for (end, isLater) in [(nil, false), (3.0, false), (nil, true), (3.0, true)] {
            let id = ConnectionID()
            func inputs(_ decided: Decided?) throws -> [BurstGrouper.Input] {
                let before = try Flow.record(id, subject: other, destination: address, firstSeen: 0)
                let record = try Flow.record(
                    id, subject: other, destination: address, firstSeen: 0, lastSeen: 3, end: end,
                    verdict: decided?.verdict, reason: decided?.reason, hold: decided?.hold
                )
                return (isLater ? [.connection(before)] : []) + [.connection(record), Marks.watermark(4)]
            }
            let undecided = try BurstGrouper.group(inputs(nil))
            #expect(undecided.map(\.line) == [.flowing] && undecided.map(\.decisions.notDecided) == [1])
            for decided in Decided.all {
                let given = try inputs(decided)
                let bursts = BurstGrouper.group(given)
                #expect(bursts == undecided, "\(decided.verdict) \(outline(bursts))")
                // And by the tests' own grouper, which is written apart from it.
                var reference = ReferenceGrouper(configuration: .standard)
                reference.apply(given)
                #expect(reference.all == bursts)
            }
        }
    }

    @Test func `no word at any depth says another account's connection was allowed, held or stopped`() throws {
        let other = try Self.other()
        let address = try Places.address(Destinations.codexAddress)
        let watermark = Marks.watermark(at: 4)
        for decided in Decided.all {
            for (end, isNew) in [(nil, false), (3.0, false), (nil, true), (3.0, true)] {
                let record = try Flow.record(
                    subject: other, destination: address, firstSeen: 0, lastSeen: 3, end: end,
                    firstContact: ConnectionActivity.FirstContact(forActor: .known(isNew), forMac: .known(false)),
                    verdict: decided.verdict, reason: decided.reason, hold: decided.hold
                )
                let bursts = BurstGrouper.group([.connection(record), .watermark(watermark)])
                let burst = try #require(bursts.first)
                #expect(VerdictWord(burst)?.text == "Seen only")
                let said = try Self.said(of: burst, at: watermark)
                for word in Self.decisionWords {
                    #expect(!said.contains { $0.lowercased().contains(word) }, "\(decided.verdict): \(word)")
                }
                let notices = ConnectionTimeline
                    .lines(of: bursts, at: watermark, depth: .glance, context: Words.context).map(\.notice)
                #expect(notices == [nil], "nothing of it is worth a look")
            }
        }
    }

    /// The words that tell of a first contact, or of there having been one before, in any sentence, cell or lead.
    static let firstContactWords = ["new", "first", "seen before"]

    /// What a record can say of a first contact: every pair that `ConnectionActivity.FirstContact` takes.
    static var firstContacts: [ConnectionActivity.FirstContact] {
        let answers: [Observed<Bool>] = [
            .known(true), .known(false), .unknown(.notReported), .unknown(.notCovered),
        ]
        return answers.flatMap { forActor in
            answers.compactMap { try? ConnectionActivity.FirstContact(forActor: forActor, forMac: $0) }
        }
    }

    /// One connection's inputs with a first contact: open and ended, in one record and in two, and through a tool.
    static func inputs(_ contact: ConnectionActivity.FirstContact, subject: Subject) throws -> [[BurstGrouper.Input]] {
        let address = try Places.address(Destinations.codexAddress)
        return try [(nil, false), (3.0, false), (nil, true), (3.0, true)].map { end, isLater in
            let id = ConnectionID()
            let before = try Flow.record(
                id, subject: subject, destination: address, firstSeen: 0, firstContact: contact
            )
            let record = try Flow.record(
                id, subject: subject, destination: address, tool: .named(ObservedString("curl")),
                firstSeen: 0, lastSeen: 3, end: end, firstContact: contact
            )
            return (isLater ? [.connection(before)] : []) + [.connection(record), Marks.watermark(4)]
        }
    }

    /// Ruled for the day's ledger and for every line: another account's connection has no "New" mark and no time, and
    /// says "Not known" where a field must say something.
    @Test func `another account's connection says nothing of a first contact, whatever its record says`() throws {
        let other = try Self.other()
        let watermark = Marks.watermark(at: 4)
        for contact in Self.firstContacts {
            for inputs in try Self.inputs(contact, subject: other) {
                let bursts = BurstGrouper.group(inputs)
                let burst = try #require(bursts.first)
                #expect(!burst.firstContact.forActor.isKnown && !burst.firstContact.forMac.isKnown)
                let row = try #require(ConnectionRow(burst, session: nil, context: Words.context))
                #expect(row.detail.firstSeen.kind == .notKnown && row.detail.firstSeen.text == "Not known")
                let said = try Self.said(of: burst, at: watermark)
                let time = Words.context.formatter.clockTime(burst.firstSighting.time)
                for word in Self.firstContactWords + [time] {
                    #expect(!said.contains { $0.lowercased().contains(word.lowercased()) }, "\(word)")
                }
                let notices = ConnectionTimeline
                    .lines(of: bursts, at: watermark, depth: .glance, context: Words.context).map(\.notice)
                #expect(notices == [nil])
                var reference = ReferenceGrouper(configuration: .standard)
                reference.apply(inputs)
                #expect(reference.all == bursts)
            }
        }
    }

    /// The same connections of the person's own say so, with the time, so the check above can fail.
    @Test func `the person's own connections say what is known of a first contact`() throws {
        let person = try Subjects.observed("helperd", kind: .program)
        let watermark = Marks.watermark(at: 4)
        var untold = Set(Self.firstContactWords + [Words.context.formatter.clockTime(Clock.at(0)).lowercased()])
        for contact in Self.firstContacts {
            for inputs in try Self.inputs(contact, subject: person) {
                let burst = try #require(BurstGrouper.group(inputs).first)
                let said = try Self.said(of: burst, at: watermark)
                untold = untold.filter { word in !said.contains { $0.lowercased().contains(word) } }
            }
        }
        #expect(untold.isEmpty, "never said: \(untold.sorted())")
    }

    /// A record can name another subject than the last did: nothing of the first contact goes with the connection into
    /// another account's line, and the person's own has what the record that names it says.
    @Test func `a first contact is the person's alone, whichever record names the account first`() throws {
        let person = try Subjects.observed("helperd", kind: .program)
        let other = try Self.other(id: person.id)
        let new = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        for (first, second) in [(person, other), (other, person)] {
            let id = ConnectionID()
            let inputs: [BurstGrouper.Input] = try [first, second].enumerated().map { index, subject in
                try .connection(Flow.record(
                    id, subject: subject, destination: Places.address(Destinations.codexAddress), firstSeen: 0,
                    lastSeen: Double(index), firstContact: new
                ))
            } + [Marks.watermark(2)]
            let last = try #require(BurstGrouper.group(inputs).last)
            #expect(last.connections == 1 && last.subject.account == second.account)
            #expect((last.firstContact.forActor == .known(true)) == (second.account == .person))
            var reference = ReferenceGrouper(configuration: .standard)
            reference.apply(inputs)
            #expect(reference.all == BurstGrouper.group(inputs))
        }
    }

    /// The words above are the ones the person's own connections are told with, so the check above can fail.
    @Test func `the person's own connections are told with those words`() throws {
        let person = try Subjects.observed("helperd", kind: .program)
        let address = try Places.address(Destinations.codexAddress)
        let watermark = Marks.watermark(at: 4)
        var untold = Set(Self.decisionWords)
        for decided in Decided.all {
            let record = try Flow.record(
                subject: person, destination: address, firstSeen: 0, lastSeen: 3,
                verdict: decided.verdict, reason: decided.reason, hold: decided.hold
            )
            let burst = try #require(BurstGrouper.group([.connection(record), .watermark(watermark)]).first)
            #expect(VerdictWord(burst)?.text != "Seen only")
            let said = try Self.said(of: burst, at: watermark)
            untold = untold.filter { word in !said.contains { $0.lowercased().contains(word) } }
        }
        #expect(untold.isEmpty, "never said: \(untold.sorted())")
    }

    /// A record can name another subject than the last did. A connection that was the person's, held or stopped, leaves
    /// that line when a record says it is another account's; one that turns out to be the person's has its decision.
    @Test(arguments: [
        Decided(verdict: .hold, reason: nil, hold: HoldFacts(id: HoldID(), attempted: .known(600), outcome: .waiting)),
        Decided(verdict: .stop, reason: .never, hold: nil),
    ])
    func `a connection takes its line from the account its record names`(_ decided: Decided) throws {
        let person = try Subjects.observed("helperd", kind: .program)
        let other = try Self.other(id: person.id)
        let address = try Places.address(Destinations.codexAddress)
        for (first, second) in [(person, other), (other, person)] {
            let id = ConnectionID()
            let inputs: [BurstGrouper.Input] = try [first, second].enumerated().map { index, subject in
                try .connection(Flow.record(
                    id, subject: subject, destination: address, firstSeen: 0, lastSeen: Double(index),
                    verdict: decided.verdict, reason: decided.reason, hold: decided.hold
                ))
            } + [Marks.watermark(2)]
            let bursts = BurstGrouper.group(inputs)
            #expect(bursts.map(\.subject.account) == [first.account, second.account], "\(outline(bursts))")
            #expect(bursts.map(\.connections) == [0, 1])
            let others = bursts.filter { $0.subject.account == .another }
            #expect(others.map(\.line) == [.flowing], "\(outline(bursts))")
            #expect(bursts.filter { $0.subject.account == .person }.allSatisfy { $0.line != .flowing })
            var reference = ReferenceGrouper(configuration: .standard)
            reference.apply(inputs)
            #expect(reference.all == bursts)
        }
    }
}
