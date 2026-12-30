// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A random day of ledger inputs, in calls of one moment each, made entirely from a seed, identifiers too.
///
/// It keeps the ledger's contract on order and reaches what the grouper's streams do not: counts that grow, a day
/// that begins in the middle of connections, ends that are not exact, counts read at looks or worked out, another
/// account's programs, a program found to be a browser while its connection is open, several addresses and ports for
/// one host, and a relaunch after which the clock reads earlier. Its limits are small, so that every one is reached
/// but the one on open connections. Half the days have no gap, half have no stretch seen only at looks, and half have
/// only providers that miss no connection, so that some totals are exact, and on a third every start, end and count
/// is seen. A quarter are one busy session's. A session's life begins and ends at any moment of the day, whatever its
/// connections do.
struct GeneratedDay {
    let start: Double
    let limits: DestinationLedger.Limits
    let scopes: [LedgerScope]
    let calls: [[BurstGrouper.Input]]

    init(seed: UInt64) throws {
        var maker = try Maker(random: SplitMix(seed: seed))
        maker.seesAll = seed.isMultiple(of: 3)
        maker.isOneSessions = seed.isMultiple(of: 4)
        let moments = Int.random(in: 10 ... 45, using: &maker.random)
        var given = try maker.calls(moments: moments)
        // Four days in five end as a source ends what it tells: with how far it was read, which is up to then.
        if seed % 5 != 1, !given.isEmpty {
            given[given.count - 1].append(maker.readUpToNow())
        }
        calls = given
        // Half the days begin with the first record, and the rest at some call's moment or between two.
        let moment = calls.randomElement(using: &maker.random)?.compactMap(\.moment).first ?? Clock.start
        let inside = moment.timeIntervalSince(Clock.start) + (Bool.random(using: &maker.random) ? 0 : 0.1)
        start = Bool.random(using: &maker.random) ? 0 : inside
        limits = Ledgers.limits(
            places: [2, 5, 9, 1024, 1024, 1024].randomElement(using: &maker.random) ?? 1024,
            thisMacPorts: [0, 1, 1024, 1024].randomElement(using: &maker.random) ?? 1024,
            anotherAccountsPlaces: [0, 1, 1024, 1024].randomElement(using: &maker.random) ?? 1024,
            countedPlaces: [1, 3, 1024].randomElement(using: &maker.random) ?? 1024,
            users: Int.random(in: 0 ... 4, using: &maker.random),
            hosts: Int.random(in: 0 ... 3, using: &maker.random),
            endpoints: Int.random(in: 0 ... 3, using: &maker.random),
            gaps: [1, 2, 1024].randomElement(using: &maker.random) ?? 1
        )
        scopes = maker.subjects.map { LedgerScope($0, life: maker.life()) } + maker.subjects.map {
            LedgerScope.actor($0.id, account: $0.account)
        }
    }
}

extension GeneratedDay {
    struct Maker {
        var random: SplitMix
        let subjects: [Subject]
        let destinations: [Destination]
        /// How often of a hundred a moment has a gap, and a connection comes from a provider that can miss some.
        let gaps: Int
        let missed: Int
        /// How often of a hundred a moment gives a stretch seen only at looks, whatever its connections say.
        let looks: Int
        /// Whether every start, end and count of a connection is seen, as on a third of the days, so that what was sent
        /// can be exact over a whole day. It changes no draw, so the other days are what they would be without it.
        var seesAll = false
        /// Whether every connection begins as the first subject's, as on a quarter of the days, so that one session has
        /// more places than its page shows at once.
        var isOneSessions = false
        /// When the stretches given so far began.
        var stretches: [Double] = []
        var live: [Record] = []
        var time = 0.0
        /// The latest moment reached: after the clock went back, no gap starts before it.
        var latest = 0.0

        init(random seeded: SplitMix) throws {
            var random = seeded
            let ids = (0 ..< 4).map { _ in ActorID(rawValue: GeneratedStream.Maker.uuid(&random)) }
            let sessions = (0 ..< 3).map { _ in SessionID(rawValue: GeneratedStream.Maker.uuid(&random)) }
            subjects = try [
                Actors.agent(ids[0], session: sessions[0]),
                Actors.agent(ids[0], session: sessions[0], running: .known(false), strength: .remembered),
                Actors.agent(ids[0], session: sessions[1], running: .unknown(.notCovered), rule: .executablePath),
                Actors.agent(ids[0], session: sessions[1], strength: .remembered, named: "Cursor"),
                Actors.agent(ids[1], session: sessions[2], running: .unknown(.notReported), named: "Codex"),
                Actors.agent(ids[1], session: nil, named: "Codex"),
                Actors.app("app-a", ids[2]),
                Actors.app("app-b", ids[3]),
                // One actor's programs under two accounts.
                Actors.otherAccount(ids[2]),
                Actors.otherAccount(ActorID(rawValue: GeneratedStream.Maker.uuid(&random))),
            ]
            // Several hosts of one service, and enough places that a session can have more than its page shows at once.
            destinations = try GeneratedStream.Maker.destinations() + ["b", "c", "d", "e"].map {
                try Places.service("svc-a", host: "\($0).a.example")
            } + ["svc-c", "svc-d", "svc-e"].map { try Places.service($0) }
            gaps = Bool.random(using: &random) ? 10 : 0
            missed = Bool.random(using: &random) ? 30 : 0
            looks = Bool.random(using: &random) ? 15 : 0
            self.random = random
        }

        mutating func chance(_ percent: Int) -> Bool {
            Int.random(in: 0 ..< 100, using: &random) < percent
        }

        /// A session's life, once the day is made.
        mutating func life() -> LedgerScope.Life {
            let start = Double.random(in: -5 ... max(time, 0), using: &random)
            let end = Double.random(in: start ... max(time, start) + 5, using: &random)
            return LedgerScope.Life(
                start: chance(80) ? .began(Clock.at(start)) : .seenSince(Clock.at(start)),
                foundGone: chance(50) ? Clock.at(end) : nil
            )
        }

        mutating func calls(moments: Int) throws -> [[BurstGrouper.Input]] {
            var calls: [[BurstGrouper.Input]] = []
            for _ in 0 ..< moments {
                var call = try updates(endingAll: false)
                for _ in 0 ..< Int.random(in: 0 ... 3, using: &random) {
                    try call.append(newConnection().input)
                }
                if chance(gaps), time >= latest {
                    let end = time + Double(Int.random(in: 0 ... 20, using: &random))
                    let reason = Marks.reasons.randomElement(using: &random) ?? .known(.fellBehind)
                    let gap = try Marks.gap(time, end, because: reason)
                    // Now and then a gap is given twice, or is the process stream's.
                    call += chance(20) ? [gap, gap] : [gap]
                    try call.append(Marks.gap(time, end, .notRunning, stream: .processes))
                    // Sight was at one of its limits too, or at both, and is told of again once that has grown.
                    for limit in [GapReason.watchLimited, .lookLimited] where chance(70) {
                        for until in [(time + end) / 2, end] {
                            try call.append(Marks.gap(time, until, limit, stream: .processes))
                        }
                    }
                    time = end
                }
                if chance(40) {
                    call.append(watermark())
                }
                call += looksGiven()
                calls.append(call)
                latest = max(latest, time + 0.25)
                time += [0.5, 1, 3, 8, 20].randomElement(using: &random) ?? 1
                if chance(2) {
                    // The app was started again and the clock reads earlier: what was open then has ended.
                    try calls.append(updates(endingAll: true))
                    latest = max(latest, time + 0.25)
                    time -= Double(Int.random(in: 1 ... 30, using: &random))
                }
            }
            return calls
        }

        /// Now and then a stretch seen only at looks: one that goes on, or an earlier one again, over by now or not.
        mutating func looksGiven() -> [BurstGrouper.Input] {
            guard chance(looks) else { return [] }
            let again = chance(60) ? stretches.randomElement(using: &random) : nil
            let from = again ?? time - Double(Int.random(in: 0 ... 10, using: &random))
            if again == nil {
                stretches.append(from)
            }
            let stretch = LookedOnly(
                from: Clock.at(from),
                to: chance(70) ? Clock.at(max(from, time)) : nil,
                interval: chance(80) ? .seconds(Int.random(in: 1 ... 5, using: &random)) : nil
            )
            return stretch.map { [.lookedOnly($0)] } ?? []
        }

        mutating func watermark() -> BurstGrouper.Input {
            let read: Observed<Date> = chance(20)
                ? .unknown(chance(50) ? .notCovered : .notReported)
                : .known(Clock.at(time - Double(Int.random(in: 0 ... 10, using: &random))))
            return .watermark(Watermark(connections: read, processes: read, now: Clock.at(time)))
        }

        /// The watermark of streams read up to the latest moment reached. It draws nothing.
        func readUpToNow() -> BurstGrouper.Input {
            let now = Clock.at(max(time, latest))
            return .watermark(Watermark(connections: .known(now), processes: .known(now), now: now))
        }

        mutating func newConnection() throws -> Record {
            var record = Record(
                subjects.randomElement(using: &random) ?? subjects[0],
                destinations.randomElement(using: &random) ?? .notKept
            )
            if isOneSessions {
                record.subject = subjects[0]
            }
            record.id = ConnectionID(rawValue: GeneratedStream.Maker.uuid(&random))
            record.firstSeen = chance(15) ? time - Double(Int.random(in: 1 ... 30, using: &random)) : time
            record.firstSeenIsStart = chance(85) || seesAll
            record.interval = chance(missed) ? .seconds(Int.random(in: 1 ... 5, using: &random)) : nil
            record.bytes = Record.carrying(0, 0)
            place(&record)
            decide(&record)
            return next(&record, ends: chance(40))
        }

        /// Gives a record a far end and a first contact that fit its destination, and an address to another account's.
        mutating func place(_ record: inout Record) {
            while record.subject.account == .another, !record.destination.namesNoSite {
                record.destination = destinations.randomElement(using: &random) ?? .notKept
            }
            record.remote = nil
            record.firstContact = nil
            guard record.destination.naming != .notKept else { return }
            if chance(80), case let .known(end) = Flow.remote(of: record.destination) {
                let isNamed = record.destination.naming.boundHost != nil
                record.remote = .known(Endpoint(
                    address: isNamed ? .ipv4(198, 51, 100, UInt8.random(in: 1 ... 4, using: &random)) : end.address,
                    port: chance(70) ? end.port : 8443
                ))
            } else {
                record.remote = .unknown(.notReported)
            }
            let answers: [Observed<Bool>] = [
                .known(true), .known(false), .known(false), .unknown(.notReported), .unknown(.notCovered),
            ]
            let forActor = answers.randomElement(using: &random) ?? .known(false)
            let forMac = forActor == .known(false) ? forActor : answers.randomElement(using: &random) ?? .known(false)
            record.firstContact = try? Record.contact(forActor: forActor, forMac: forMac)
        }

        mutating func decide(_ record: inout Record) {
            let decisions: [(Verdict?, ReasonCode?)] = [
                (nil, nil), (.pass, .inScope), (.pass, nil), (.note, .scored), (.stop, .never), (.hold, .scored),
            ]
            (record.verdict, record.reason) = decisions.randomElement(using: &random) ?? (nil, nil)
            if chance(25) {
                record.hold = HoldFacts(
                    id: HoldID(rawValue: GeneratedStream.Maker.uuid(&random)),
                    attempted: .known(1),
                    outcome: HoldFacts.Outcome.allCases.randomElement(using: &random) ?? .waiting
                )
            } else if chance(50) {
                record.hold = nil
            }
        }

        /// A record for some of the open connections, or the end of every one.
        mutating func updates(endingAll: Bool) throws -> [BurstGrouper.Input] {
            var inputs: [BurstGrouper.Input] = []
            let open = live
            live = []
            for var record in open {
                guard endingAll || chance(40) else {
                    live.append(record)
                    continue
                }
                if chance(10) {
                    record.subject = subjects.randomElement(using: &random) ?? record.subject
                    place(&record)
                } else if chance(12) {
                    record.destination = destinations.randomElement(using: &random) ?? record.destination
                    place(&record)
                } else if chance(5) {
                    // Its program turns out to be a browser, or its session to be treated as one, or neither is known
                    // any more.
                    let browsers = record.subject.session == nil ? Destination.ofBrowser : .ofBrowsersSession
                    record.destination = chance(50) ? browsers : .notKept
                    place(&record)
                } else if chance(15), record.destination.naming != .notKept {
                    // A later record that repeats neither the far end nor the first contact.
                    record.remote = .unknown(.notReported)
                    record.firstContact = nil
                }
                if chance(20) {
                    decide(&record)
                }
                try inputs.append(next(&record, ends: endingAll || chance(30)).input)
            }
            return inputs
        }

        /// The record of a connection at this moment, its counts grown or not. It stays open unless it ends.
        mutating func next(_ record: inout Record, ends: Bool) -> Record {
            if case let .known(count) = record.bytes, chance(70) {
                let most: UInt64 = chance(3) ? .max : 100_000
                record.bytes = .known(ByteCounts(
                    sent: count.sent.addingReportingOverflow(.random(in: 0 ... most / 2, using: &random)).partialValue,
                    received: chance(30) ? count.received : UInt64.random(in: 0 ... most, using: &random)
                ))
            }
            let seenBefore = record.lastSeen
            record.lastSeen = time
            record.end = nil
            record.direction = chance(85) ? .known(.outbound) : .unknown(.notReported)
            var given = record
            if ends {
                given.end = time + (chance(30) ? 0.25 : 0)
                given.endIsExact = chance(85) || seesAll
                if !given.endIsExact, let seenBefore {
                    // It was only found gone, so it was last seen when its record before this one says.
                    given.lastSeen = seenBefore
                }
            } else {
                live.append(record)
            }
            given.coverage = Record.coverage(
                existence: record.interval == nil ? .exact : .sampled,
                processes: chance(missed / 3) ? .inferred : .exact,
                names: chance(90) ? .exact : .inferred
            )
            hideCount(&given)
            return given
        }

        /// Now and then a record gives no count, or one read at a look or worked out from other facts.
        mutating func hideCount(_ record: inout Record) {
            let drawn = Int.random(in: 0 ..< 100, using: &random)
            guard !seesAll else { return }
            switch drawn {
            case 0 ..< 8:
                record.bytes = .unknown(.notReported)
            case 8 ..< 14:
                record.bytes = .unknown(.notCovered)
                record.coverage = Record.coverage(existence: record.coverage.existence, bytes: .unavailable)
            case 14 ..< 20:
                record.coverage = Record.coverage(existence: record.coverage.existence, bytes: .sampled)
            case 20 ..< 24:
                record.coverage = Record.coverage(existence: record.coverage.existence, bytes: .inferred)
            default:
                break
            }
        }
    }
}
