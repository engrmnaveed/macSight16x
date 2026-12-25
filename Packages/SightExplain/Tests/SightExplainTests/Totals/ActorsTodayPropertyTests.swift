// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The Agents list and Activity agree on every number: over the grouper's own generated streams, what each actor's
/// connections add up to is what that actor's bursts add up to.
///
/// It names the seed of the first stream that fails. The streams are `BurstGrouperPropertyTests`', and so are the
/// environment variables that choose them.
struct ActorsTodayPropertyTests {
    /// What one actor's bursts say of its connections.
    struct Told: Equatable {
        var connections = 0
        /// The places with a name, and those that are an address alone.
        var services: Set<BurstKey.Destination> = []
        var addresses: Set<InternetAddress> = []
        /// Of the services, those new for the actor.
        var new: Set<BurstKey.Destination> = []
        var notKept = 0
        var isOnlineNow = false
        /// What they sent, or `nil` when a burst does not know.
        var sent: UInt128? = 0
    }

    static func told(by bursts: [Burst], at watermark: Watermark?) -> [BurstKey.Subject: Told] {
        var all: [BurstKey.Subject: Told] = [:]
        // A burst every connection of which moved away says nothing of its subject.
        for burst in bursts where burst.connections > 0 {
            let destination = BurstKey.Destination(burst.destination.naming)
            var told = all[BurstKey.Subject(burst.subject)] ?? Told()
            told.connections += burst.connections
            switch destination {
            case .notKept:
                told.notKept += burst.connections
            case let .address(address, _):
                told.addresses.insert(address)
            case .service, .host, .thisMac:
                told.services.insert(destination)
                if burst.firstContact.forActor == .known(true) {
                    told.new.insert(destination)
                }
            }
            if let watermark, burst.isTalking(at: watermark) {
                told.isOnlineNow = true
            }
            if let sent = told.sent, case let .known(bytes) = burst.bytes {
                told.sent = sent + UInt128(bytes.sent)
            } else {
                told.sent = nil
            }
            all[BurstKey.Subject(burst.subject)] = told
        }
        return all
    }

    static func told(by actor: ActorToday, sentIsKnown: Bool) -> Told {
        Told(
            connections: actor.sum.connections,
            services: Set(actor.sum.named.keys),
            addresses: actor.sum.addresses,
            new: Set(actor.sum.named.filter { $0.value.value == .known(true) }.keys),
            notKept: actor.sum.notKept,
            isOnlineNow: actor.isOnlineNow,
            sent: sentIsKnown ? actor.sum.sent.total : nil
        )
    }

    static func watermark(of inputs: [BurstGrouper.Input]) -> Watermark? {
        inputs.compactMap { input -> Watermark? in
            if case let .watermark(mark) = input {
                mark
            } else {
                nil
            }
        }.last
    }

    static func firstSeen(of inputs: [BurstGrouper.Input]) -> Date? {
        inputs.compactMap { input -> Date? in
            if case let .connection(record) = input {
                record.firstSeen
            } else {
                nil
            }
        }.min()
    }

    @Test func `an actor's figures are what its lines in Activity add up to`() throws {
        var online = 0
        var sums = 0
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let stream = try GeneratedStream(seed: seed)
            let inputs = stream.calls.flatMap(\.self)
            let bursts = BurstGrouper.group(inputs, configuration: stream.configuration)
            let expected = Self.told(by: bursts, at: Self.watermark(of: inputs))
            // The day begins with the first connection. Of one open since before the day, a line in Activity has all
            // it carried, and the list what it carried in the day (`LedgerCount`).
            let dayStart = Self.firstSeen(of: inputs) ?? Clock.start
            let today = ActorsToday(inputs, dayStart: dayStart, at: dayStart, configuration: stream.configuration)
            let given = Dictionary(uniqueKeysWithValues: today.actors.map { actor in
                let key = BurstKey.Subject(actor.subject)
                return (key, Self.told(by: actor, sentIsKnown: expected[key]?.sent != nil))
            })
            guard given == expected else {
                Issue.record("seed \(seed): the Agents list and Activity disagree")
                return
            }
            online += expected.values.count(where: \.isOnlineNow)
            sums += expected.values.count { $0.sent != nil }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(online > 0 && sums > 0, "the streams reach neither an open connection nor a whole sum")
        }
    }

    /// Over generated days with connections of both kinds that are not kept: an app none of whose records is a
    /// browser's is never called one, one with a connection every record of which is a browser's is, and nothing else
    /// is.
    @Test func `no program of a generated day is a browser but one its records say is`() throws {
        var browsers = 0
        var others = 0
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let inputs = try GeneratedStream(seed: seed).calls.flatMap(\.self)
            var connections: [ConnectionID: [ConnectionActivity]] = [:]
            for case let .connection(record) in inputs {
                connections[record.id, default: []].append(record)
            }
            for actor in ActorsToday(inputs).actors {
                func isOwn(_ record: ConnectionActivity) -> Bool {
                    BurstKey.Subject(record.subject) == BurstKey.Subject(actor.subject)
                }
                let isApp = actor.subject.account == .person && actor.subject.session == nil
                let sayBrowser = connections.values.contains { records in
                    records.contains { isOwn($0) && $0.destination.isOfBrowser }
                }
                let always = connections.values.contains { records in
                    records.allSatisfy { isOwn($0) && $0.destination.isOfBrowser }
                }
                if !isApp || !sayBrowser {
                    #expect(!actor.isBrowser, "seed \(seed): a program is called a browser, and no record says so")
                    others += isApp && !actor.keepsDestinations ? 1 : 0
                } else if always {
                    #expect(actor.isBrowser, "seed \(seed): a browser is not called one")
                    browsers += 1
                }
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(browsers > 0 && others > 0, "the streams reach neither a browser nor another app not kept")
        }
    }

    @Test func `no figure of a generated day disagrees with its coverage`() throws {
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let stream = try GeneratedStream(seed: BurstGrouperPropertyTests.firstSeed &+ UInt64(offset))
            let today = ActorsToday(stream.calls.flatMap(\.self))
            let totals = today.actors.map(\.totals) + [today.appsSummary?.totals, today.macOS].compactMap(\.self)
            for total in totals {
                // The refusing maker takes every one.
                _ = try ServiceTotals(
                    services: Figure(total.services.value, coverage: total.services.coverage),
                    newServices: Figure(total.newServices.value, coverage: total.newServices.coverage),
                    addresses: Figure(total.addresses.value, coverage: total.addresses.coverage),
                    connections: total.connections.map { try Figure($0.value, coverage: $0.coverage) },
                    sent: Figure(total.sent.value, coverage: total.sent.coverage)
                )
            }
            if let apps = today.appsSummary {
                _ = try AppsSummary(apps: apps.apps, onlineNow: apps.onlineNow, totals: apps.totals)
            }
        }
    }
}

/// The Apps row and the rows it opens to.
extension ActorsTodayPropertyTests {
    /// Over the ledger's generated days, which have programs of two accounts: the title counts the rows, those online
    /// now are among them, the places are theirs, each once, and what was sent is what they sent.
    @Test func `the Apps row says of its programs what the rows it opens to add up to`() throws {
        var (mixed, whole) = (0, 0)
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let generated = try GeneratedDay(seed: seed)
            let today = ActorsToday(generated.calls.flatMap(\.self), dayStart: Clock.at(generated.start))
            let rows = today.appsRow
            #expect((today.appsSummary == nil) == rows.isEmpty, "seed \(seed)")
            guard let row = today.appsSummary else { continue }
            #expect(row.apps.value == .known(rows.count), "seed \(seed)")
            if case let .known(online) = row.onlineNow.value {
                #expect(online == rows.count(where: \.isOnlineNow), "seed \(seed)")
            }
            // The places, each once however many rows reached it.
            let services = Set(rows.flatMap(\.sum.named.keys))
            let addresses = Set(rows.flatMap(\.sum.addresses))
            if services.isEmpty, addresses.isEmpty {
                #expect(!row.totals.services.value.isKnown && !row.totals.addresses.value.isKnown, "seed \(seed)")
            } else {
                #expect(row.totals.services.value == .known(services.count), "seed \(seed)")
                #expect(row.totals.addresses.value == .known(addresses.count), "seed \(seed)")
            }
            // Exact only where no row has a place that no line on the page says is left out.
            let isLeftOut = rows.contains { !$0.keepsDestinations && !$0.isBrowser }
            #expect(!isLeftOut || row.totals.services.exact == nil, "seed \(seed)")

            // Where nothing was counted and a row's amount is not known, "at least nothing" says nothing.
            let sent = rows.compactMap(\.totals.sent.number)
            let isWhole = rows.allSatisfy { $0.totals.sent.exact != nil }
            let saysNothing = !isWhole && sent.allSatisfy { $0 == 0 }
            #expect(row.totals.sent.number == (saysNothing ? nil : sent.sumClamped), "seed \(seed)")
            // A sum past the most a figure can hold is a lower bound, however well each amount is known.
            #expect((row.totals.sent.exact != nil) == (isWhole && sent.fitsAFigure), "seed \(seed)")
            // Every program of another account is listed, and no program twice.
            let listed = Set(rows.map { BurstKey.Subject($0.subject) })
            #expect(listed.count == rows.count, "seed \(seed): a program is listed twice")
            #expect(today.actors.allSatisfy { actor in
                actor.subject.account == .person || listed.contains(BurstKey.Subject(actor.subject))
            }, "seed \(seed): another account's program is not listed")
            mixed += Set(rows.map(\.subject.account)).count == 2 ? 1 : 0
            whole += isWhole ? 1 : 0
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(mixed > 0 && whole > 0, "no day has programs of both accounts, or none is seen whole")
        }
    }
}

private extension Figure {
    /// The number it holds, whole or not.
    var number: Value? {
        guard case let .known(value) = value else { return nil }
        return value
    }
}

private extension [UInt64] {
    /// Their sum, or the most a figure can hold.
    var sumClamped: UInt64 {
        UInt64(clamping: sum)
    }

    /// Whether a figure can hold their sum.
    var fitsAFigure: Bool {
        sum <= UInt128(UInt64.max)
    }

    private var sum: UInt128 {
        reduce(0) { $0 + UInt128($1) }
    }
}
