// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The grouper held to the plain reference over generated streams, with the properties every grouping keeps.
///
/// It names the seed of the first stream that fails. `SIGHT_FUZZ_SEED` sets the first seed (default 0) and
/// `SIGHT_FUZZ_COUNT` the number of streams (default 150); to run one failing stream again, set the seed it names and
/// a count of 1.
struct BurstGrouperPropertyTests {
    static let environment = ProcessInfo.processInfo.environment
    static let firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap(UInt64.init) ?? 0
    static let count = environment["SIGHT_FUZZ_COUNT"].flatMap(Int.init) ?? 150

    @Test func `the grouper gives what the plain reference gives, in any order a batch or a moment comes in`() throws {
        var reached = Reached()
        for offset in 0 ..< Self.count {
            let seed = Self.firstSeed &+ UInt64(offset)
            let stream = try GeneratedStream(seed: seed)
            if let failure = Self.check(stream, &reached) {
                Issue.record("seed \(seed): \(failure)")
                return
            }
        }
        // The streams reach every rule: each way of sealing, a stricter line, a late connection.
        if Self.count >= 100 {
            #expect(reached.seals == ["quiet", "span", "gap", "limit"])
            #expect(reached.moved > 0)
            #expect(reached.emptied > 0)
        }
    }

    /// What the streams reached, to show that the test exercises each rule.
    struct Reached {
        var seals: Set<String> = []
        var moved = 0
        var emptied = 0
    }

    static func check(_ stream: GeneratedStream, _ reached: inout Reached) -> String? {
        let configuration = stream.configuration
        var grouper = BurstGrouper(configuration: configuration)
        var reference = ReferenceGrouper(configuration: configuration)
        var closed: [Burst] = []
        for (number, call) in stream.calls.enumerated() {
            closed += grouper.apply(call)
            reference.apply(call)
            // The bursts not closed are checked after every call, as they stand then; a closed burst never changes
            // again, so the closed ones are checked once, at the end.
            if let difference = difference(grouper.bursts, reference.live) {
                return "after call \(number), the bursts not closed: \(difference)"
            }
            if grouper.open.count > configuration.openBursts
                || grouper.groups.values.contains(where: { $0.count > configuration.openBurstsPerSubjectAndClass })
            {
                return "after call \(number): more bursts open than the limits allow"
            }
        }
        let final = (closed + grouper.bursts).sorted { $0.id < $1.id }
        if let difference = difference(final, reference.all) {
            return "at the end: \(difference)"
        }
        if closed.contains(where: { !$0.isClosed }) {
            return "a burst was handed back before it closed"
        }
        note(final, reference, into: &reached)
        return orderFailure(stream, final) ?? propertyFailure(stream, final, reference)
    }

    /// The same bursts from the whole stream as one batch in a random order, and with each moment's inputs shuffled.
    static func orderFailure(_ stream: GeneratedStream, _ final: [Burst]) -> String? {
        var random = SplitMix(seed: stream.seed ^ 0x5EED)
        let batch = BurstGrouper.group(
            stream.calls.flatMap(\.self).shuffled(using: &random),
            configuration: stream.configuration
        )
        if let difference = difference(batch, final) {
            return "the batch in a random order differs: \(difference)"
        }
        var shuffled = BurstGrouper(configuration: stream.configuration)
        var closed: [Burst] = []
        for call in stream.calls {
            closed += shuffled.apply(call.shuffled(using: &random))
        }
        if let difference = difference((closed + shuffled.bursts).sorted { $0.id < $1.id }, final) {
            return "a moment in another order differs: \(difference)"
        }
        return nil
    }

    /// Every connection in exactly one burst, and no burst with connections first seen on both sides of a gap.
    static func propertyFailure(_ stream: GeneratedStream, _ final: [Burst], _ reference: ReferenceGrouper) -> String? {
        let ids = Set(stream.calls.flatMap(\.self).compactMap { input -> ConnectionID? in
            if case let .connection(record) = input {
                record.id
            } else {
                nil
            }
        })
        if final.reduce(0, { $0 + $1.connections }) != ids.count {
            return "the bursts count \(final.reduce(0) { $0 + $1.connections }) connections of \(ids.count)"
        }
        for item in reference.items {
            let firstSeen = item.members.compactMap { reference.firstRecords[$0]?.firstSeen }
            for gap in stream.gaps where firstSeen.contains(where: { $0 <= gap.from })
                && firstSeen.contains(where: { $0 > gap.from })
            {
                return "burst \(item.serial) has connections on both sides of a gap"
            }
        }
        return nil
    }

    static func note(_ final: [Burst], _ reference: ReferenceGrouper, into reached: inout Reached) {
        for burst in final {
            switch burst.seal?.reason {
            case .quiet: reached.seals.insert("quiet")
            case .span: reached.seals.insert("span")
            case .gap: reached.seals.insert("gap")
            case .limit: reached.seals.insert("limit")
            case nil: break
            }
            if burst.connections == 0 {
                reached.emptied += 1
            }
        }
        reached.moved += reference.items.reduce(0) { $0 + $1.everJoined.count - $1.members.count }
    }

    /// Where two lists of bursts first differ, by fact, with nothing observed in the message.
    static func difference(_ mine: [Burst], _ theirs: [Burst]) -> String? {
        guard mine.count == theirs.count else {
            return "\(mine.count) bursts, expected \(theirs.count)\n\(outline(mine))\n--\n\(outline(theirs))"
        }
        for (one, two) in zip(mine, theirs) where one != two {
            let facts: [(String, Bool)] = [
                ("id", one.id == two.id), ("subject", one.subject == two.subject),
                ("destination", one.destination == two.destination), ("line", one.line == two.line),
                ("connections", one.connections == two.connections), ("bytes", one.bytes == two.bytes),
                ("first sighting", one.firstSighting == two.firstSighting),
                ("newest sighting", one.newestSighting == two.newestSighting),
                ("last activity", one.lastActivity == two.lastActivity),
                ("open", one.openConnections == two.openConnections), ("talking", one.talking == two.talking),
                ("first contact", one.firstContact == two.firstContact), ("tools", one.tools == two.tools),
                ("hosts", one.hosts == two.hosts), ("seal", one.seal == two.seal),
            ]
            let differing = facts.filter { !$0.1 }.map(\.0).joined(separator: ", ")
            return "\(one.id) differs in \(differing)\n\(outline(mine))\n--\n\(outline(theirs))"
        }
        return nil
    }
}
