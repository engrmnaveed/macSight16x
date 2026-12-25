// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a day's sources can tell of its connections, as the timeline goes by it: the verb of its lines, and what its
/// page says once.
struct TimelineCoverageTests {
    typealias Sampled = LedgerSummarySampledTests

    static func coverage(_ inputs: [BurstGrouper.Input]) -> TimelineCoverage {
        var coverage = TimelineCoverage()
        for input in inputs {
            switch input {
            case let .connection(connection): coverage.count(connection)
            case let .lookedOnly(stretch): coverage.count(stretch)
            case .gap, .watermark: break
            }
        }
        return coverage
    }

    static func notes(_ inputs: [BurstGrouper.Input]) -> [String] {
        coverage(inputs).notes(of: BurstGrouper.group(inputs), context: Words.context)
    }

    static func agent() throws -> Subject {
        try Actors.agent(ActorID(), session: SessionID())
    }

    /// A source that counts what a connection carries, with a name for it.
    static func counted(by subject: Subject) throws -> BurstGrouper.Input {
        try Record(subject, Destinations.github()).input
    }

    static func sampled(_ count: Int, by subject: Subject) throws -> [BurstGrouper.Input] {
        try Sampled.addresses(count, by: subject).map { try $0.input }
    }

    // MARK: The verb

    /// "Talk" is said once any source of the day counts what a connection carries, whatever the rows hold.
    @Test func `the verb goes by whether any source counts what a connection carries`() throws {
        let agent = try Self.agent()
        let sampled = try Self.sampled(3, by: agent)
        #expect(Self.coverage(sampled).verb == .connected)
        #expect(try Self.coverage(sampled + [Self.counted(by: agent)]).verb == .talking)
        #expect(try Self.coverage([Self.counted(by: agent)] + sampled).verb == .talking)
        // One that counts and could not say this time is still one that counts.
        let missing = try Record(agent, Destinations.github()).with { $0.bytes = .unknown(.notReported) }
        #expect(try Self.coverage([missing.input]).verb == .talking)
    }

    /// A session can have started before anything connected, and before Sight's first look. Nothing shows then that a
    /// source of the day counts, so its start says no more than a day of looks says.
    @Test func `with no connection yet the verb is the one that says less`() throws {
        let counted = try Self.counted(by: Self.agent())
        #expect(Self.coverage([]).verb == .connected)
        for looked in try [Sampled.lookedAllDay(), .lookedOnly(Marks.looks(0, 600))] {
            #expect(Self.coverage([looked]).verb == .connected)
            #expect(Self.coverage([looked, counted]).verb == .talking)
        }
    }

    // MARK: Whether a connection can have been missed

    /// One look is enough, whether or not Sight still looks and whatever else sees the day.
    @Test func `any look of a day can have missed one, though no note is left to say it`() throws {
        let agent = try Self.agent()
        let counted = try Self.counted(by: agent)
        #expect(!Self.coverage([counted]).mayHaveMissed)
        let over = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 600))
        #expect(Self.notes([over, counted]).isEmpty)
        #expect(Self.coverage([over, counted]).mayHaveMissed)
        #expect(try Self.coverage([Sampled.lookedAllDay()]).mayHaveMissed)
        #expect(try Self.coverage(Self.sampled(1, by: agent) + [counted]).mayHaveMissed)
    }

    /// Only a source that sees every connection leaves nothing to miss, and nothing says that one is there until it
    /// has told of a connection. One that works them out may be wrong.
    @Test func `with no connection yet one can have been missed, and with any not seen as it was made`() throws {
        #expect(Self.coverage([]).mayHaveMissed)
        let agent = try Self.agent()
        for existence in Coverage.allCases {
            let connection = try Record(agent, Destinations.github()).with { $0.coverage.existence = existence }
            #expect(try Self.coverage([connection.input]).mayHaveMissed == (existence != .exact), "\(existence)")
        }
    }

    // MARK: The notes

    @Test func `a day of looks says that it looks, and that its addresses have no names`() throws {
        let agent = try Self.agent()
        let looked = try Sampled.lookedAllDay()
        #expect(try Self.notes(Self.sampled(2, by: agent) + [looked]) == [Sampled.looks, Sampled.noNames])
        #expect(try Self.notes(Self.sampled(1, by: agent) + [looked]) == [Sampled.looks, Sampled.noName])
        #expect(Self.notes([looked]) == [Sampled.looks], "nothing listed is not nothing happened")
        let safari = try Sampled.record(Actors.app("Safari"), .ofBrowser).input
        #expect(Self.notes([looked, safari]) == [Sampled.looks], "no address to have no name")
        let port = try Sampled.record(agent, Places.thisMac(5432)).input
        #expect(Self.notes([looked, port]) == [Sampled.looks])
    }

    /// The Now page says the first of the two and not the second, by the same rule: while Sight looks, and not after.
    @Test func `that it looks can be had without what is said of the addresses`() throws {
        let goingOn = try BurstGrouper.Input.lookedOnly(Marks.looks(0, nil))
        let over = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 600))
        func looking(_ inputs: [BurstGrouper.Input]) -> String? {
            Self.coverage(inputs).looking(source: nil, context: Words.context)?.text
        }
        let sampled = try Self.sampled(2, by: Self.agent())
        #expect(looking(sampled) == Sampled.looks && looking(sampled + [goingOn]) == Sampled.looks)
        #expect(looking(sampled + [goingOn, over]) == nil)
        #expect(try looking([Self.counted(by: Self.agent())]) == nil && looking([]) == nil)
    }

    /// Two connections to one address are one address.
    @Test func `an address reached twice is one address`() throws {
        let agent = try Self.agent()
        let place = try LedgerWords.address(1, .notCovered)
        let twice = try [11000, 20000].map { try Sampled.record(agent, place, at: $0).input }
        #expect(try Self.notes(twice + [Sampled.lookedAllDay()]) == [Sampled.looks, Sampled.noName])
    }

    @Test func `a day whose sources see every connection and its name says nothing`() throws {
        #expect(try Self.notes([Self.counted(by: Self.agent())]).isEmpty)
        #expect(Self.notes([]).isEmpty)
    }

    /// That Sight looks is said while it does. A stretch is given again once it is over, whichever comes first.
    @Test func `a stretch of looks that is over is not told of as going on`() throws {
        let goingOn = try BurstGrouper.Input.lookedOnly(Marks.looks(0, nil))
        let over = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 600))
        #expect(Self.notes([goingOn]) == [Sampled.looks])
        #expect(Self.notes([goingOn, over]).isEmpty)
        #expect(Self.notes([over, goingOn]).isEmpty)
        let next = try BurstGrouper.Input.lookedOnly(Marks.looks(700, nil))
        #expect(Self.notes([goingOn, over, next]) == [Sampled.looks])
    }

    /// What was learned of at a look, on a day with no stretch given, is told as looks of no known time. A stretch that
    /// is given and over says when they were, so they are not going on.
    @Test func `connections of a stretch of looks that is over do not say that Sight looks`() throws {
        let port = try Sampled.record(Self.agent(), Places.thisMac(5432)).input
        #expect(Self.notes([port]) == [Sampled.looks])
        let over = try BurstGrouper.Input.lookedOnly(Marks.looks(0, 600))
        for inputs in [[port, over], [over, port]] {
            #expect(Self.notes(inputs).isEmpty)
        }
    }

    /// The page of a day and its list of destinations never say two things of one day.
    @Test func `the notes are the ones the day's list of destinations gives`() throws {
        let agent = try Self.agent()
        let looked = try Sampled.lookedAllDay()
        let days = try [
            Self.sampled(1, by: agent), Self.sampled(4, by: agent), Self.sampled(4, by: agent) + [looked],
            Self.sampled(2, by: agent) + [Self.counted(by: agent)],
            Self.sampled(2, by: agent) + [Self.counted(by: agent), looked],
        ]
        for (place, inputs) in days.enumerated() {
            let ledger = LedgerNotes.lines(
                Ledgers.day(inputs), counting: Ledgers.day(inputs).entries.count, isSampled: false, erased: nil,
                Words.context
            )
            let both = [Sampled.looks, Sampled.noName, Sampled.noNames]
            #expect(Self.notes(inputs) == ledger.filter(both.contains), "day \(place)")
        }
    }
}
