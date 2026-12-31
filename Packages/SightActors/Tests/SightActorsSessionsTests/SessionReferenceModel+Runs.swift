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
        noteKnown(asOf: (counted ?? gap).from)
        released += takeIntoTable(.gap(gap))
        if gap.reason.startsResync {
            inResync = true
            isBehind = true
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
        isBehind = false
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

    /// What a session's root ran when it was found, unless its record tells of another program by then.
    func program(of root: SessionRoot, _ record: ObservedProcess) -> SessionRootProgram {
        resolver.recognizer.sessionRoot(record) == AgentMatch(agent: root.agent, rule: root.rule)
            ? SessionRootProgram(path: record.executablePath, signing: record.signing) : .notKnown
    }

    /// A session first named, as the answer that names it found it. It began then only if its root was seen to start or
    /// to run another program; a root of which more became known had begun before.
    func found(_ named: SessionRoot, by key: ProcessKey, answer: Attribution, report: Report, left: SessionRoot?)
        -> Expected?
    {
        guard let rootRecord = table.process(named.process) else { return nil }
        let own = named.process == key
        var expected = Expected(
            firstSeen: rootRecord.lastSeen,
            firstSeenIsStart: startsAreExact && own && report.live && report.sawProgramBegin(in: rootRecord),
            host: HostApp.find(above: named.process, in: table),
            rootProgram: program(of: named, rootRecord),
            owner: rootRecord.ownerUserID,
            chain: answer.enclosing ?? .notKnown,
            replaced: own && left != named ? left : nil
        )
        expected.project.observe(rootRecord.workingDirectory, rule: ProjectFixture.rule)
        // It may have begun unseen inside the latest gap, and its root may have run other agents in its place there,
        // unless all of it came after: the root itself, or the program the root was just seen to change to.
        if let gap = latestGap {
            let rootCameAfter = rootRecord.firstSeen > gap.to
            let programCameAfter = own && report.ranAnother && rootRecord.lastSeen > gap.to
            if !rootCameAfter, !programCameAfter {
                expected.gaps.count(gap)
                expected.chain.isComplete = false
            }
        }
        return expected
    }
}

extension SessionReferenceModel.Report {
    func sawProgramBegin(in record: ObservedProcess) -> Bool {
        ranAnother || appeared && record.firstSeen == time
    }
}

extension SessionReferenceModel.Expected {
    /// Whether its host has exited: at the end of some moment since it was found, the table did not have the host's
    /// process running.
    mutating func noteHost(in table: ProcessTableState) {
        switch host {
        case let .app(process, _), let .program(process):
            hostHasExited = hostHasExited || !table.isRunning(process.process)
        case .launchd, .notKnown: break
        }
    }

    /// Its account after a record of its root: the one that record gives, if it is known and the root is in it.
    func owner(after record: ObservedProcess, whichIsInIt isInIt: Bool) -> Observed<UInt32> {
        isInIt && record.ownerUserID.isKnown ? record.ownerUserID : owner
    }
}
