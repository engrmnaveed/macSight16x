// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

extension BurstGrouperPropertyTests {
    /// The five other deliveries: one batch in a random order, one input a call in time order, time order cut at
    /// random points with each piece shuffled, one call a moment with each shuffled, and the last again with stretches
    /// seen only at looks among them.
    static func deliveries(_ stream: GeneratedStream, byCalls: [Burst], batch: [Burst]) -> String? {
        let configuration = stream.configuration
        var random = SplitMix(seed: stream.seed ^ 0x5EED)
        let all = stream.calls.flatMap(\.self)
        if let difference = difference(
            BurstGrouper.group(all.shuffled(using: &random), configuration: configuration),
            batch
        ) {
            return "one batch in a random order: \(difference)"
        }
        let ordered = ReferenceGrouper.ordered(all).map(\.0)
        var single = BurstGrouper(configuration: configuration)
        var closed: [Burst] = []
        for input in ordered {
            closed += single.apply([input])
            if let failure = momentFailure(single) {
                return "one input a call: \(failure)"
            }
        }
        if let difference = difference((closed + single.bursts).sorted { $0.id < $1.id }, batch) {
            return "one input a call: \(difference)"
        }
        var pieces: [[BurstGrouper.Input]] = [[]]
        for input in ordered {
            pieces[pieces.count - 1].append(input)
            if Int.random(in: 0 ..< 100, using: &random) < 30 {
                pieces.append([])
            }
        }
        if let difference = difference(run(pieces, configuration, &random), batch) {
            return "time order cut and shuffled: \(difference)"
        }
        if let difference = difference(run(stream.calls, configuration, &random), byCalls) {
            return "each moment shuffled: \(difference)"
        }
        // A stretch seen only at looks changes no burst, wherever it comes.
        let looked = stream.calls.map { call in
            call + stretch(from: call.compactMap(\.moment).first ?? Clock.start, &random)
        }
        if let difference = difference(run(looked, configuration, &random), byCalls) {
            return "with stretches seen only at looks: \(difference)"
        }
        return nil
    }

    /// A stretch seen only at looks that began at a moment, over by some later one or not.
    static func stretch(from: Date, _ random: inout SplitMix) -> [BurstGrouper.Input] {
        let to = Bool.random(using: &random) ? from + Double.random(in: 0 ... 60, using: &random) : nil
        return LookedOnly(from: from, to: to, interval: .seconds(5)).map { [.lookedOnly($0)] } ?? []
    }

    /// Every burst from calls each shuffled.
    static func run(
        _ calls: [[BurstGrouper.Input]],
        _ configuration: BurstGrouper.Configuration,
        _ random: inout SplitMix
    ) -> [Burst] {
        var grouper = BurstGrouper(configuration: configuration)
        var closed: [Burst] = []
        for call in calls {
            closed += grouper.apply(call.shuffled(using: &random))
        }
        return (closed + grouper.bursts).sorted { $0.id < $1.id }
    }

    /// Every connection in exactly one burst; no burst but a held line with connections placed on both sides of a gap;
    /// every connection placed in a flowing or stopped burst less than M after its first sighting; and each burst's
    /// subject its key's actor and session.
    static func propertyFailure(_ stream: GeneratedStream, _ reference: ReferenceGrouper) -> String? {
        let ids = Set(stream.calls.flatMap(\.self).compactMap { input -> ConnectionID? in
            if case let .connection(record) = input {
                record.id
            } else {
                nil
            }
        })
        let counted = reference.items.reduce(0) { $0 + $1.members.count }
        if counted != ids.count {
            return "the bursts count \(counted) connections of \(ids.count)"
        }
        for item in reference.items {
            let placed = item.members.compactMap { item.placed[$0]?.time }
            for gap in stream.gaps where !item.isHeld && placed.contains(where: { $0 <= gap.from })
                && placed.contains(where: { $0 > gap.from })
            {
                return "burst \(item.serial) has connections placed on both sides of a gap"
            }
            if !item.isHeld, let first = reference.earliest(item), let last = reference.newest(item),
               last.time >= first.time.adding(stream.configuration.span)
            {
                return "burst \(item.serial) has connections placed M or more apart"
            }
            let subject = reference.subject(item)
            if subject.id != item.actor || subject.session != item.session {
                return "burst \(item.serial) shows a subject that is not its key's"
            }
        }
        return nil
    }

    static func note(_ reference: ReferenceGrouper, into reached: inout Reached) {
        for item in reference.items {
            switch item.seal?.reason {
            case .quiet: reached.seals.insert("quiet")
            case .span: reached.seals.insert("span")
            case .gap: reached.seals.insert("gap")
            case .limit: reached.seals.insert("limit")
            case nil: break
            }
            if item.members.isEmpty {
                reached.emptied += 1
            }
            if item.gapInside {
                reached.gapInside += 1
            }
            if item.destination.naming == .notKept, item.members.count > 1 {
                reached.notKept += 1
            }
            reached.acrossGap += item.members.count { reference.acrossGap.contains($0) }
            reached.moved += item.joinings.count { !$0.isStart && $0.time != $0.record.firstSeen }
        }
        reached.relocated += reference.relocations
        reached.alone += reference.alone
    }

    /// Where two lists of bursts first differ, by fact, with nothing observed in the message.
    static func difference(_ mine: [Burst], _ theirs: [Burst]) -> String? {
        guard let facts = differingFacts(mine, theirs) else { return nil }
        return "\(facts.joined(separator: ", "))\n\(outline(mine))\n--\n\(outline(theirs))"
    }

    /// The facts in which two lists of bursts first differ, or `nil` when they are the same.
    static func differingFacts(_ mine: [Burst], _ theirs: [Burst]) -> [String]? {
        guard mine.count == theirs.count else {
            return ["the number of bursts"]
        }
        for (one, two) in zip(mine, theirs) where one != two {
            let facts: [(String, Bool)] = [
                ("id", one.id == two.id), ("subject", one.subject == two.subject),
                ("destination", one.destination == two.destination), ("line", one.line == two.line),
                ("connections", one.connections == two.connections), ("bytes", one.bytes == two.bytes),
                ("across a gap", one.acrossGap == two.acrossGap),
                ("first sighting", one.firstSighting == two.firstSighting),
                ("newest sighting", one.newestSighting == two.newestSighting),
                ("last activity", one.lastActivity == two.lastActivity),
                ("last known open", one.lastKnownOpen == two.lastKnownOpen),
                ("open", one.openConnections == two.openConnections), ("talking", one.talking == two.talking),
                ("first contact", one.firstContact == two.firstContact), ("tools", one.tools == two.tools),
                ("hosts", one.hosts == two.hosts), ("seal", one.seal == two.seal),
            ]
            return facts.filter { !$0.1 }.map(\.0)
        }
        return nil
    }
}
