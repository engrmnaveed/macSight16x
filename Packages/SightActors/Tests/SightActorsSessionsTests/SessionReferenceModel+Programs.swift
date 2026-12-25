// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// What the reference makes of the programs each process was seen to run, for an answer of no session after a change of
/// registry file (actors-and-agents §2, "An answer of no session has a rule of its own"). It keeps its own record of
/// them, by looking at the table after every event, and never asks the table what it kept.
extension SessionReferenceModel {
    /// How many different programs a process may have left before the reference, too, gives up on them.
    static let programsKept = 4

    /// Applies an event to the table and notes what the process it is about, or, at a marker, every process in the
    /// table, is seen to run now. Returns what the table let go of.
    mutating func takeIntoTable(_ event: ProcessEvent) -> [ProcessKey] {
        let letGo = table.apply(event)
        for key in letGo {
            doubt.seen[key] = nil
        }
        let touched: [ObservedProcess] = switch event {
        case let .appeared(process), let .changed(process), let .exited(process):
            table.process(process.key).map { [$0] } ?? []
        case .gap, .firstPassEnded: []
        case .resynchronized: table.processes
        }
        for record in touched {
            let last = doubt.seen[record.key]?.last
            if last?.executablePath != record.executablePath || last?.signing != record.signing
                || last?.parent != record.parent
            {
                doubt.seen[record.key, default: []].append(record)
            }
        }
        return letGo
    }

    /// Whether the walk may hide a session the file in use would have found, though the file finds none on it: it did
    /// not reach launchd; or one of its processes, no newer than the latest one read before the change, was seen to run
    /// an agent of that file and then something else, or more programs than are kept, or to change its parent.
    mutating func mayHide(_ line: Lineage) -> Bool {
        guard let changedAfter = doubt.changedAfter else { return false }
        guard line.end == .launchd else { return true }
        for key in line.keys where key.startMicroseconds <= changedAfter {
            let seen = doubt.seen[key] ?? []
            if Set(seen.map(\.parent)).count > 1 {
                return true
            }
            // Each program that a later record contradicts: one told more of, as when its signature is read, is not.
            var left: Set<EngineProgram> = []
            for (before, after) in zip(seen, seen.dropFirst()) {
                let samePath = !before.executablePath.isKnown || before.executablePath == after.executablePath
                let sameSignature = !before.signing.isKnown || before.signing == after.signing
                if !samePath || !sameSignature {
                    left.insert(EngineProgram(path: before.executablePath, signing: before.signing))
                    if resolver.recognizer.sessionRoot(before) != nil {
                        doubt.met.insert("after a change, a process above left an agent of the file in use")
                        return true
                    }
                }
            }
            if left.count > Self.programsKept {
                doubt.met.insert("after a change, a process above left more programs than are kept")
                return true
            }
        }
        return false
    }

    /// Asks about each answer of no session kept over a change of file: it stays in doubt if the file finds an agent
    /// above the process now, or if the walk may hide one. The answer itself is not worked out again.
    mutating func askKeptAnswers() {
        for key in doubt.waiting.sorted(by: Self.startsFirst) {
            let line = lineage(of: key)
            let finds = line.keys.contains { above in
                table.process(above).map { resolver.recognizer.sessionRoot($0) != nil } ?? false
            }
            let inDoubt = finds || mayHide(line)
            doubts[key] = inDoubt
            doubt.met.insert(
                inDoubt ? "a kept answer of no session stayed in doubt" : "a kept answer of no session left its doubt"
            )
        }
        doubt.waiting = []
    }
}
