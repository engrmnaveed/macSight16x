// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

extension SessionReferenceModel {
    /// A gap ends the moment before the table takes it, as a settle does, and counts against every session going on, as
    /// `counted` when its owner gave another reason for it.
    mutating func take(_ gap: ObservationGap, countedAs counted: ObservationGap? = nil) {
        settle()
        released += takeIntoTable(.gap(gap))
        if gap.reason.startsResync {
            inResync = true
            seenInRun = []
        }
        latestGap = counted ?? gap
        for (root, expected) in sessions where !expected.life.isEnded {
            sessions[root]?.gaps.count(counted ?? gap)
        }
    }

    /// The marker resolves what the run held: the opening's records, or the world as a resync gives it, what it shows
    /// started or changed against what the subscriber held, ended or left out included, each with when the subscriber
    /// last saw it. One the subscriber held whose record the table let go at the marker left what it held open, inside
    /// the gap. The moment it ends at is not over: an event of that moment may still come.
    mutating func finishRun() {
        let wasResync = inResync
        let heldBefore = Dictionary(uniqueKeysWithValues: table.processes.filter { $0.exit == nil }.map {
            ($0.key, $0)
        })
        released += takeIntoTable(.resynchronized)
        inOpening = false
        inResync = false
        moment = table.latest
        isOver = false
        if wasResync, let time = table.latest {
            // News of the resync's moment: what it shows started, or other than the subscriber held it.
            for record in table.processes where Self.isNews(record, held: heldBefore[record.key]) {
                var report = reported[record.key] ?? Report(live: false, restated: true, time: time)
                report.since = report.since ?? heldBefore[record.key]?.lastSeen
                report.leftOut = heldBefore[record.key] != nil && !seenInRun.contains(record.key)
                reported[record.key] = report
            }
            for key in heldBefore.keys.sorted(by: Self.startsFirst) where table.process(key) == nil {
                guard let held = heldBefore[key] else { continue }
                letGo(key, lastSeen: held.lastSeen, at: time)
            }
        }
        endMoment()
    }

    /// A process the subscriber held that the table let go of at a resync's marker stopped holding open the sessions it
    /// held, at some time between its last sighting and the resync's moment.
    mutating func letGo(_ key: ProcessKey, lastSeen: Date, at time: Date) {
        let window = AgentSession.End(lastSeen: lastSeen, foundGone: time, isExact: false, isInsideGap: true)
        for root in sessions.keys where root.process == key || root == holding[key] {
            if holderExits[root].map({ $0.foundGone < time }) ?? true {
                holderExits[root] = window
            }
        }
    }

    static func startsFirst(_ lhs: ProcessKey, _ rhs: ProcessKey) -> Bool {
        (lhs.startMicroseconds, lhs.pid) < (rhs.startMicroseconds, rhs.pid)
    }

    /// Whether a resync's record is news against the one the subscriber held, if it held one.
    static func isNews(_ record: ObservedProcess, held: ObservedProcess?) -> Bool {
        guard let held else { return record.exit == nil }
        return held.exit != record.exit || held.executablePath != record.executablePath
            || held.signing != record.signing || held.workingDirectory != record.workingDirectory
            || held.name != record.name || held.ownerUserID != record.ownerUserID
            || held.responsible != record.responsible
    }

    /// A session first named, as the answer that names it found it.
    func found(_ named: SessionRoot, by key: ProcessKey, answer: Attribution, report: Report, left: SessionRoot?)
        -> Expected?
    {
        guard let rootRecord = table.process(named.process) else { return nil }
        let own = named.process == key
        var expected = Expected(
            firstSeen: rootRecord.lastSeen,
            firstSeenIsStart: startsAreExact && own && report.live && (report.started || report.replaced),
            host: HostApp.find(above: named.process, in: table),
            chain: answer.enclosing ?? .notKnown,
            replaced: own && left != named ? left : nil
        )
        expected.project.observe(rootRecord.workingDirectory, rule: ProjectFixture.rule)
        // First seen by the end of the latest gap: it may have begun unseen inside it, and its root may have run other
        // agents in its place there.
        if let gap = latestGap, rootRecord.lastSeen <= gap.to {
            expected.gaps.count(gap)
            expected.chain.isComplete = false
        }
        return expected
    }
}
