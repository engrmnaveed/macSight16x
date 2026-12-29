// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

extension SessionStreamHistory {
    /// The subscriber falls behind: what the provider sends at the next moment is lost. In its place come a gap from
    /// the last moment it was given, a resync of every process running at that moment as it stands and of the final
    /// record of each it held that exited (some left out, as over the limit), and the marker. Sometimes a resync is
    /// voided part-way by falling behind again before the world moves. The same world without falling behind gets the
    /// lost moment's events: one moment, so that what it shows is what a resync can tell. Where the stream loses more
    /// than one at once (`lostMoments`), the gap ends at the last of them, and a resync cannot tell all of it.
    mutating func fallBehind() {
        guard let given = deliveredLatest else { return }
        let held = Set(running)
        let heldRecords = world.records.filter { held.contains($0.key) }
        var from = given
        world.tick(Double(1 + random.below(30)) / 10)
        if random.chance(20), let gap = ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind) {
            // A resync voided part-way: it restates some of the world as it stands, unchanged so far.
            let partial = resync(held: held, leavingOut: [])
            events.append(.gap(gap))
            events += partial.prefix(random.below(partial.count + 1))
            from = gap.to
            world.tick(Double(1 + random.below(30)) / 10)
            cases.insert("a resync voided by falling behind again")
        }
        loseMoment()
        for _ in 1 ..< drawnLostMoments() {
            world.tick(Double(1 + random.below(30)) / 10)
            loseMoment()
            cases.insert("several moments lost at once")
        }
        guard let gap = ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind) else { return }
        // A final record left out, as over the resync's limit: unless a process running now holds its pid, or it
        // changed before it exited, which only its final record could tell.
        let pidsHeld = Set(running.map(\.pid))
        // In an order of their own: a set's changes from run to run, and each draw below would go to another process.
        let inOrder = held.sorted { ($0.startMicroseconds, $0.pid) < ($1.startMicroseconds, $1.pid) }
        let leftOut = Set(inOrder.filter { key in
            guard let before = heldRecords[key], var after = world.records[key], after.exit != nil else { return false }
            after.exit = nil
            after.lastSeen = before.lastSeen
            return after == before && !pidsHeld.contains(key.pid) && random.chance(30)
        })
        if !leftOut.isEmpty {
            cases.insert("a resync left out an exit")
        }
        events.append(.gap(gap))
        events += resync(held: held, leavingOut: leftOut)
        events.append(.resynchronized)
        liveIndex[events.count - 1] = world.events.count - 1
        markers.append(events.count - 1)
        synced = world.events.count
        deliveredLatest = world.time
        mustTick = true
        cases.insert("a resync")
    }

    /// How many moments are lost now. A stream that always loses one draws nothing for it, so it is as it was before
    /// streams could lose more.
    private mutating func drawnLostMoments() -> Int {
        lostMoments.lowerBound + (lostMoments.count > 1 ? random.below(lostMoments.count) : 0)
    }

    /// What the world does at one lost moment.
    private mutating func loseMoment() {
        let held = Set(running)
        var touched: Set<ProcessKey> = []
        let lostFrom = world.events.count
        for _ in 0 ..< 1 + random.below(6) {
            lostStep(held: held, touched: &touched)
        }
        // At least one event, so that the clock of the same world without falling behind reaches the lost moment too.
        if world.events.count == lostFrom {
            start()
        }
    }

    /// One thing the world does at a lost moment: a start that stays running past it, a change of program or folder, or
    /// the exit of a process that was `held` running before it. Nothing both starts and exits there, and one that was
    /// held changes once at most, which no resync could tell from no change: one that ran another program and came back
    /// to its own. Over several lost moments a process can do either.
    private mutating func lostStep(held: Set<ProcessKey>, touched: inout Set<ProcessKey>) {
        let roll = random.below(100)
        let free = running.filter { !touched.contains($0) }
        let exitable = free.filter { held.contains($0) }
        if roll < 35 || free.isEmpty {
            start()
            return
        }
        let chosen = free[random.below(free.count)]
        if roll < 60 {
            exec(chosen)
        } else if roll < 70 {
            chdir(chosen)
        } else if !exitable.isEmpty {
            let leaving = exitable[random.below(exitable.count)]
            exit(leaving)
            touched.insert(leaving)
            return
        }
        if held.contains(chosen) {
            touched.insert(chosen)
        }
    }

    /// The resync of the world as it stands: every process running, and the final record of each the subscriber held
    /// that has exited since, unless left out; exits and reports together, in ancestor order. That is the order the
    /// world started them in, which is the order of their start times unless a start read as no later than the one
    /// before it.
    func resync(held: Set<ProcessKey>, leavingOut leftOut: Set<ProcessKey>) -> [ProcessEvent] {
        var startedAt: [ProcessKey: Int] = [:]
        for (index, event) in world.events.enumerated() {
            if case let .appeared(record) = event, startedAt[record.key] == nil {
                startedAt[record.key] = index
            }
        }
        let keys = world.records.keys.sorted { (startedAt[$0] ?? .max, $0.pid) < (startedAt[$1] ?? .max, $1.pid) }
        return keys.compactMap { key -> ProcessEvent? in
            guard let record = world.records[key] else { return nil }
            if record.exit == nil {
                return .appeared(record)
            }
            return held.contains(key) && !leftOut.contains(key) ? .exited(record) : nil
        }
    }
}
