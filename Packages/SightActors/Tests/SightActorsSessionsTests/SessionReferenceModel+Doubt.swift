// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// The reference's own statement of when the doubt of a change of registry file ends (actors-and-agents §2, "When the
/// doubt of a change ends"), written apart from the memory's and the resolver's.
///
/// It keeps a second memory that is never told of a change, resolved in step with the reference's own, so that what a
/// change alone does to an answer can be told from every other cause of doubt. It walks the table itself to see what
/// lies above a process, and keeps for each process the earliest start it ever saw in its lineage. Then:
/// - a change is compared with the latest start the model's own walks read before it, and the memory says the same;
/// - a change never alters which session an answer names or what its chain lists, only whether the chain is complete,
///   and never makes a chain complete;
/// - an answer whose lineage ever held a process that started no later than that time never reads complete;
/// - an answer whose walk reached launchd and met only later starts reads exactly as it would without any change;
/// - an answer of no session is in doubt when the second memory dropped a process, or, after a change, when a session
///   may have been missed by what every process above it was ever seen to run (`mayHide(_:)`).
struct ChangeDoubt {
    /// A memory never told of a change, resolved in step with the reference's own.
    var shadow: AttributionMemory
    /// The latest start any of the model's walks read.
    var latestRead = Int64.min
    /// The time the latest change is compared with, or `nil` before the first change.
    var changedAfter: Int64?
    /// For each process resolved, the earliest start the model ever saw in its lineage.
    var floors: [ProcessKey: Int64] = [:]
    /// Every record the table held of each process it holds, but for those that say what the one before them said.
    var seen: [ProcessKey: [ObservedProcess]] = [:]
    /// The answers of no session kept over a change that are asked about when the moment under way ends.
    var waiting: Set<ProcessKey> = []
    /// The first answer that broke the rule, if any.
    var problem: String?
    /// The cases met, for the property test's counts.
    var met: Set<String> = []

    /// Forgets a process the table let go of.
    mutating func forget(_ key: ProcessKey) {
        shadow.forget(key)
        floors[key] = nil
        waiting.remove(key)
    }
}

/// One process resolved in both memories: with the reference's own, without any change, and what the model's own walk
/// showed above it.
struct Resolved {
    var answer: Attribution
    var plain: Attribution
    var shown: Lineage
}

/// What the model's own walk shows above a process.
struct Lineage {
    enum End {
        case launchd
        case remembered
        case elsewhere
    }

    /// The earliest start among the processes the walk read and the parents it named.
    var earliest: Int64
    /// The latest start among the processes the walk read.
    var latest: Int64
    /// The processes the walk read, nearest first.
    var keys: [ProcessKey] = []
    var end = End.elsewhere
}

extension SessionReferenceModel {
    /// The model's own walk up the table from a process, by the links the resolver follows and at most its limit: a
    /// parent known, with a pid above 1, that started strictly before its child. It ends at launchd, at a parent gone
    /// from the table that the memory remembers, or, cut at the limit, remembered if a process it read is.
    func lineage(of key: ProcessKey) -> Lineage {
        var line = Lineage(earliest: key.startMicroseconds, latest: key.startMicroseconds)
        var current = key
        var rememberedOnTheWay = false
        for links in 0 ... LineageResolver<AgentMatcher>.depthLimit {
            guard let record = table.process(current), record.key == current else { break }
            line.keys.append(current)
            line.earliest = min(line.earliest, current.startMicroseconds)
            line.latest = max(line.latest, current.startMicroseconds)
            rememberedOnTheWay = rememberedOnTheWay || memory.session(of: current) != nil
            guard case let .known(parent) = record.parent else { break }
            if parent.pid == 1 || parent.pid == 0 && current.pid == 1 {
                line.end = .launchd
                break
            }
            guard parent.pid > 1, parent.startMicroseconds < current.startMicroseconds else { break }
            line.earliest = min(line.earliest, parent.startMicroseconds)
            if links == LineageResolver<AgentMatcher>.depthLimit {
                line.end = rememberedOnTheWay ? .remembered : .elsewhere
                break
            }
            guard table.process(parent)?.key == parent else {
                line.end = memory.session(of: parent) != nil ? .remembered : .elsewhere
                break
            }
            current = parent
        }
        return line
    }

    /// The earliest start the model ever saw in a process's lineage, through the table's parent links and what it
    /// kept for parents the table let go of; the lowest it has given for the process before is kept.
    mutating func floor(of key: ProcessKey) -> Int64 {
        var lowest = doubt.floors[key] ?? key.startMicroseconds
        if let record = table.process(key), record.key == key, case let .known(parent) = record.parent,
           parent.pid > 1, parent.startMicroseconds < key.startMicroseconds
        {
            lowest = min(lowest, parent.startMicroseconds)
            if table.process(parent)?.key == parent {
                lowest = min(lowest, floor(of: parent))
            } else if let kept = doubt.floors[parent] {
                lowest = min(lowest, kept)
            }
        }
        doubt.floors[key] = lowest
        return lowest
    }

    /// Notes a change of file: the time it is compared with, from the model's own walks, which the memory must give
    /// too. Only running processes are resolved again, so every answer kept for another, which a file used before gave,
    /// is in doubt from now on: one in a session for good, and one of no session until it is asked about.
    mutating func noteChange() {
        doubt.changedAfter = max(doubt.changedAfter ?? .min, doubt.latestRead)
        if memory.latestStartBeforeChange != doubt.changedAfter {
            doubt.problem = doubt.problem ?? "the memory compares a change with another time than the model"
        }
        for (key, answer) in answers where !table.isRunning(key) {
            guard var chain = answer.enclosing else {
                if doubts[key] != true {
                    doubt.met.insert("a change put a kept answer of no session in doubt")
                    doubt.waiting.insert(key)
                }
                doubts[key] = true
                continue
            }
            if chain.isComplete {
                doubt.met.insert("a change put a kept answer's chain in doubt")
            }
            chain.isComplete = false
            answers[key] = Attribution(
                process: key, actor: answer.actor, enclosing: chain, link: answer.link, walkEnd: answer.walkEnd,
                responsibility: answer.responsibility
            )
        }
    }

    /// Marks a session ended in both memories.
    mutating func markEnded(_ root: SessionRoot) {
        memory.markEnded(root)
        doubt.shadow.markEnded(root)
    }

    /// Resolves a process in both memories, with what the model's own walk showed above it just before.
    mutating func resolveBoth(_ key: ProcessKey) -> Resolved {
        let shown = lineage(of: key)
        doubt.latestRead = max(doubt.latestRead, shown.latest)
        noteWalk(shown, of: key)
        let ranUnknown = reported[key]?.isCorrection == true && table.process(key)?.exit != nil
            && past.programs[key].map { $0.isAgentSince == nil } ?? false
        let (answer, plain) = ranUnknown
            ? resolveBoth(key, in: ProgramUnsaid(table: table, process: key)) : resolveBoth(key, in: table)
        noteStays(answer)
        return Resolved(answer: answer, plain: plain, shown: shown)
    }

    private mutating func resolveBoth(
        _ key: ProcessKey, in table: some ProcessTable
    ) -> (answer: Attribution, plain: Attribution) {
        let answer = resolver.resolve(key, in: table, memory: &memory)
        return (answer, resolver.resolve(key, in: table, memory: &doubt.shadow))
    }

    /// The table for a process that had exited before a file knew its agent. When a program read late moves it, it is
    /// where it would have been then, so what it ran is left unsaid.
    private struct ProgramUnsaid: ProcessTable {
        let table: ProcessTableState
        let process: ProcessKey

        func process(_ key: ProcessKey) -> ObservedProcess? {
            var record = table.process(key)
            if key == process {
                record?.signing = .unknown(.notReported)
                record?.executablePath = .unknown(.notReported)
            }
            return record
        }
    }

    /// Holds an answer to the rule, against the same answer without any change (`plain`), and gives whether an answer
    /// of no session is in doubt.
    mutating func check(_ resolved: Resolved, key: ProcessKey) -> Bool {
        let (answer, plain, shown) = (resolved.answer, resolved.plain, resolved.shown)
        doubt.waiting.remove(key)
        // A chain let go for a root holds no process, so it costs no answer its session: only a drop can.
        let lost = doubt.shadow.evictions > 0
        guard let changedAfter = doubt.changedAfter else {
            if answer != plain {
                fail("an answer differs from the one without a change, before any change")
            }
            return answer.session == nil && lost
        }
        let readBefore = floor(of: key) <= changedAfter
        let shownLater = shown.end != .elsewhere && shown.earliest > changedAfter
        if shown.end == .launchd, shown.earliest == changedAfter {
            doubt.met.insert("after a change, a walk met the change's very microsecond")
        }
        var same = answer.enclosing
        same?.isComplete = plain.enclosing?.isComplete ?? false
        if answer.actor != plain.actor || same != plain.enclosing || answer.link != plain.link
            || answer.walkEnd != plain.walkEnd
        {
            fail("a change altered an answer beyond whether its chain is complete")
        }
        guard let chain = answer.enclosing else {
            let inDoubt = lost || mayHide(shown)
            if !inDoubt {
                doubt.met.insert("after a change, an answer of no session not in doubt")
                if readBefore {
                    doubt.met.insert("after a change, no session known below one read before it")
                }
            }
            return answer.session == nil && inDoubt
        }
        check(chain, plain: plain.enclosing, readBefore: readBefore, endsLater: shown.end == .launchd && shownLater)
        return false
    }

    /// Holds a chain after a change to the rule: `readBefore` when its lineage ever held a process that started no
    /// later than the change, `endsLater` when its walk reached launchd and met only later starts.
    private mutating func check(_ chain: SessionChain, plain: SessionChain?, readBefore: Bool, endsLater: Bool) {
        let plainComplete = plain?.isComplete ?? false
        if chain.isComplete, !plainComplete {
            fail("a change made a chain complete")
        }
        if chain.isComplete, readBefore {
            fail("a chain reads complete though its lineage held a process that started no later than the change")
        }
        if endsLater, !readBefore, chain != plain {
            fail("a chain whose walk reached launchd and met only later starts reads otherwise than with no change")
        }
        if chain.isComplete {
            doubt.met.insert("after a change, a chain reads complete")
        } else if plainComplete {
            doubt.met.insert("after a change, a chain keeps the change's doubt alone")
        }
    }

    private mutating func fail(_ problem: String) {
        doubt.problem = doubt.problem ?? problem
    }
}
