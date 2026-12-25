// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet

/// A Mac that the sampling provider looks at for some hours around a midnight, made entirely from a seed, and what the
/// store has of it after each look, as the pipeline writes it.
///
/// Programs connect to a few addresses, to this Mac and to places that are not kept, and one is a browser. A connection
/// is stored some looks after it was first seen, and until then the run is not read past it. Sight crashes and starts
/// again, sometimes slowly; and the Mac sleeps, so that a look comes late. What was open then has ended somewhere in
/// the gap, or goes on.
struct DayWorld {
    /// The time between two looks.
    static let interval = 5.0

    private(set) var day = MadeDay()
    /// The moment of the latest look.
    private(set) var now: Double
    /// How often each thing happened, to show that a test meets them.
    private(set) var crashes = 0
    private(set) var sleeps = 0
    /// How often a gap became longer: Sight was gone before what it saw after the gap was stored, so the time until it
    /// started again was not read either.
    private(set) var gapsGrown = 0
    /// How often a run turned out to have been over before midnight, though Sight had looked since: what a look saw was
    /// still waiting, so the run was not read past it.
    private(set) var runsOverBefore = 0

    private var random: SplitMix
    private var run: FlowRunID
    private var number = 0
    /// The connections seen and not stored yet.
    private var waiting: [Waiting] = []

    private struct Waiting {
        let number: Int
        let maker: MadeDay.Maker
        let facts: MadeFacts
        /// The look that found it, and the one before.
        let found: Double
        let readBefore: Double
    }

    init(seed: UInt64) throws {
        random = SplitMix(seed: seed)
        // Not on a whole second, so that nothing falls on the moment another thing begins at.
        now = -Double.random(in: 100 ..< 900, using: &random)
        run = try day.open(at: now)
    }

    /// What happens until the next look, and what that look leaves in the store.
    mutating func step() throws {
        let last = now
        let chance = Int.random(in: 0 ..< 100, using: &random)
        let isCrash = chance < 2
        let isSleep = chance >= 2 && chance < 5
        now += isCrash || isSleep
            ? Double.random(in: 10 ..< 900, using: &random)
            : Self.interval + Double.random(in: 0 ..< 0.2, using: &random)
        if isCrash {
            try crash(after: last)
        } else {
            if isSleep {
                sleeps += 1
                // What waited is stored before the gap is.
                try store(everything: true)
                try day.gap(last, now)
            }
            try endSome(after: last, isInsideGap: isSleep)
        }
        try appear(after: isCrash ? now : last)
        try store(everything: false)
        try day.read(run, through: waiting.map(\.readBefore).min() ?? now, look: now)
    }

    /// Sight is gone after its last look, and has started again by now.
    private mutating func crash(after last: Double) throws {
        crashes += 1
        let record = try day.record(of: run)
        let read = record.progress.readThrough.timeIntervalSince(Clock.start)
        let isSlow = Bool.random(using: &random)
        let started = isSlow ? read + (now - read) * 0.7 : now
        gapsGrown += day.gaps.contains { $0.from == record.progress.readThrough } ? 1 : 0
        try day.gap(read, started)
        if isSlow {
            try day.gap(started, now, .known(.notLooking))
        }
        for row in day.open(in: run) {
            let seen = max(record.lastSeen(of: row.record.facts), row.record.facts.firstSeen)
            try day.end(
                Int(row.number), lastSeen: seen.timeIntervalSince(Clock.start), at: now, isInsideGap: true
            )
        }
        // A run ends at the last moment that is stored under it.
        let stored = day.rows.values.filter { $0.record.run == run }.map(\.record.facts.firstSeen).max()
        let end = max(read, stored?.timeIntervalSince(Clock.start) ?? read)
        try day.end(run, at: end)
        runsOverBefore += last >= 0 && end < 0 ? 1 : 0
        number -= waiting.count
        waiting = []
        run = try day.open(at: now)
    }

    private mutating func endSome(after last: Double, isInsideGap: Bool) throws {
        for row in day.open(in: run) where Int.random(in: 0 ..< 100, using: &random) < (isInsideGap ? 50 : 6) {
            let seen = max(last, row.record.facts.firstSeen.timeIntervalSince(Clock.start))
            try day.end(Int(row.number), lastSeen: seen, at: now, isInsideGap: isInsideGap)
        }
    }

    private mutating func appear(after last: Double) throws {
        guard Int.random(in: 0 ..< 100, using: &random) < 25 else { return }
        for _ in 0 ..< Int.random(in: 1 ... 3, using: &random) {
            number += 1
            let kind = Int.random(in: 0 ..< 10, using: &random)
            let maker: MadeDay.Maker = kind == 0 ? .browser : .program(Int.random(in: 1 ... 3, using: &random))
            let facts: MadeFacts = switch kind {
            case 0, 1: .notKept
            case 2: .thisMac(port: 8080)
            default: .address(Int.random(in: 1 ... 4, using: &random))
            }
            waiting.append(Waiting(number: number, maker: maker, facts: facts, found: now, readBefore: last))
        }
    }

    /// Stores what has waited long enough, the oldest first.
    private mutating func store(everything: Bool) throws {
        while let first = waiting.first, everything || Int.random(in: 0 ..< 3, using: &random) == 0 {
            try day.add(first.number, by: first.maker, to: first.facts, in: run, at: first.found)
            waiting.removeFirst()
        }
    }
}
