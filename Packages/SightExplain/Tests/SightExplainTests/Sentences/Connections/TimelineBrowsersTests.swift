// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// No line of a day tells where a browser connected (`../decisions.md` #98), whenever Sight came to know that it is
/// one: the timeline's bursts and the day's list by program (`LedgerByProgram`) have the same places.
struct TimelineBrowsersTests {
    typealias Sampled = LedgerSummarySampledTests

    /// The bursts of these inputs as the timeline words them.
    static func bursts(_ inputs: [BurstGrouper.Input]) -> [Burst] {
        var browsers = TimelineBrowsers()
        for case let .connection(connection) in inputs {
            browsers.count(connection)
        }
        return browsers.withoutPlaces(BurstGrouper.group(inputs))
    }

    /// Where each program was connected, as one of the two has it.
    struct Reach: Equatable {
        var addresses: [LedgerProgram.Key: Set<InternetAddress>] = [:]
        var onThisMac: Set<LedgerProgram.Key> = []

        init(_ bursts: [Burst]) {
            for burst in bursts where burst.subject.account == .person && burst.connections > 0 {
                let key = LedgerProgram.Key(burst.subject)
                switch burst.destination.naming {
                case .thisMac: onThisMac.insert(key)
                case let .address(address, _): addresses[key, default: []].insert(address)
                default: addresses[key, default: []].formUnion([])
                }
            }
        }

        init(_ list: LedgerByProgram) {
            for program in list.programs {
                addresses[program.key] = Set(program.places.compactMap(\.destination.unnamedAddress))
            }
            onThisMac = Set(list.thisMacOnly?.named.map { LedgerProgram.Key($0.subject) } ?? [])
        }
    }

    /// Days of six programs, of which one or two are found to be browsers at a random time of the day.
    @Test(arguments: (1 ... 60).map(UInt64.init))
    func `the timeline has the places of the list by program, and no other`(seed: UInt64) throws {
        var random = SplitMix(seed: seed)
        let agent = ActorID()
        let programs = try [
            Actors.agent(agent, session: SessionID()),
            Actors.agent(agent, session: SessionID(), running: .known(false)),
            Actors.app("app-a"), Actors.app("app-b"), Actors.app("app-c"), Actors.otherAccount(),
        ]
        var records = try (0 ..< 60).map { _ in
            let program = programs[Int.random(in: 0 ..< programs.count, using: &random)]
            let number = UInt8.random(in: 1 ... 12, using: &random)
            let place = switch Int.random(in: 0 ... 9, using: &random) {
            case 0: Places.thisMac(UInt16(number))
            case 1: Destination.notKept
            default: try LedgerWords.address(number, .notCovered)
            }
            return Sampled.record(program, place, at: Double.random(in: 0 ... 30000, using: &random))
        }
        let browsers = seed.isMultiple(of: 2) ? [programs[2]] : [programs[2], programs[3]]
        records += browsers.map { Sampled.record($0, .ofBrowser, at: Double.random(in: 0 ... 30000, using: &random)) }
        // A session treated as a browser takes nothing from the agent's others, on either page.
        let session = try Actors.agent(agent, session: SessionID())
        records.append(Sampled.record(session, .ofBrowsersSession, at: Double.random(in: 0 ... 30000, using: &random)))
        records.shuffle(using: &random)
        let inputs = try records.map { try $0.input } + [Marks.watermark(40000)]
        let list = LedgerByProgram(Ledgers.day(inputs))
        #expect(Reach(Self.bursts(inputs)) == Reach(list), "seed \(seed)")
        #expect(Reach(BurstGrouper.group(inputs)) != Reach(list), "a day with nothing to leave out")
    }

    /// Only the place goes. A burst keeps its identity, so its line keeps its own, and what it carried is said as a
    /// browser's is.
    @Test func `a browser's burst is the one the grouper makes of connections that are not kept`() throws {
        let app = try Actors.app("app-a")
        let first = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        func day(to place: Destination, contact: ConnectionActivity.FirstContact?) throws -> [BurstGrouper.Input] {
            try [
                .connection(Flow.record(
                    subject: app, destination: place, tool: .named(ObservedString("helper")), firstSeen: 0, end: 5,
                    firstContact: contact, verdict: .stop, reason: .lockdown
                )),
                .connection(Flow.record(
                    subject: app, destination: place, firstSeen: 1000, lastSeen: 1200, interval: .seconds(5)
                )),
                Marks.watermark(5000),
                Flow.ended(app, .ofBrowser, from: 6000, to: 6001),
            ]
        }
        let seen = try Self.bursts(day(to: Places.service("svc-a", host: "api.a.example"), contact: first))
        let known = try Self.bursts(day(to: .ofBrowser, contact: nil))
        #expect(seen.count == 3 && seen == known, "\(outline(seen))\n\(outline(known))")
    }

    /// Its connections can still have places, until the source has cleared them. The agents' day knows of the session,
    /// and no other session of the agent loses anything by it. The connections being counted anew changes nothing.
    @Test func `a session that the agents' day treats as a browser's has no place, and the agent's others keep theirs`()
        throws
    {
        let agent = ActorID()
        let sessions = try (0 ..< 2).map { _ in try Actors.agent(agent, session: SessionID()) }
        func inputs(_ first: Destination) throws -> [BurstGrouper.Input] {
            try [
                Sampled.record(sessions[0], first, at: 11000).input,
                Sampled.record(sessions[1], LedgerWords.address(2, .notCovered), at: 12000).input,
            ]
        }
        let seen = try inputs(LedgerWords.address(1, .notCovered))
        var agents = ActorsLedger(dayStart: .distantPast)
        try agents.apply(seen, treatedAsBrowsers: [#require(sessions[0].session)])
        var browsers = TimelineBrowsers()
        browsers.count(of: agents)
        browsers.beginAgain()
        let bursts = browsers.withoutPlaces(BurstGrouper.group(seen))
        #expect(try bursts == BurstGrouper.group(inputs(.ofBrowsersSession)))
        #expect(try bursts.map(\.destination) == [.ofBrowsersSession, LedgerWords.address(2, .notCovered)])
    }

    /// A read of the agents' day that began before a session was found to be a browser's can end after one that knows
    /// of it, and its day has fewer of them. What was told before stays told, or that read would give a place back.
    @Test func `the sessions of each day add up, and none is taken back by a day that has fewer`() throws {
        let agent = ActorID()
        let sessions = try (0 ..< 3).map { _ in try Actors.agent(agent, session: SessionID()) }
        let seen = try sessions.enumerated().map { number, session in
            try Sampled.record(session, LedgerWords.address(UInt8(number + 1), .notCovered)).input
        }
        var browsers = TimelineBrowsers()
        for found in [[sessions[0]], [sessions[1]], []] {
            var agents = ActorsLedger(dayStart: .distantPast)
            agents.apply(seen, treatedAsBrowsers: Set(found.compactMap(\.session)))
            browsers.count(of: agents)
        }
        let bursts = browsers.withoutPlaces(BurstGrouper.group(seen))
        let places = sessions.map { session in bursts.first { $0.subject == session }?.destination }
        #expect(try places == [.ofBrowsersSession, .ofBrowsersSession, LedgerWords.address(3, .notCovered)])
    }

    /// What an agent's session ran is the agent's, a browser included, and another account's programs are never said
    /// to be anything.
    @Test func `only the program that is known to be a browser loses its places`() throws {
        let others = try [
            Actors.agent(ActorID(), session: SessionID()), Actors.app("app-b"), Actors.otherAccount(),
        ]
        let records = try others.map { try Sampled.record($0, LedgerWords.address(1, .notCovered)) }
            + others.prefix(1).map { Sampled.record($0, .ofBrowser) }
            + [Sampled.record(Actors.app("app-a"), .ofBrowser)]
        let bursts = try Self.bursts(records.map { try $0.input })
        #expect(bursts.compactMap(\.destination.unnamedAddress).count == 3)
    }
}
