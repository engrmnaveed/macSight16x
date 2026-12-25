// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Where a run of a stream reads a second registry file, which knows an agent that the first does not.
extension LateReadingHistory {
    enum NewFile: String, CaseIterable {
        /// It reads none: the file it begins with knows every agent.
        case none
        /// At a settle that the seed draws (`newFileAt`).
        case anywhere
        /// At one where the file meets a late reading: a process that runs that agent, or did when it exited, has
        /// started others, and a program above it is still to be read. A stream that has none reads it anywhere.
        case belowAnUnread
    }

    /// The step of the settle after which the second file is read, if one is.
    func settle(of file: NewFile) -> Int? {
        switch file {
        case .none:
            return nil
        case .anywhere:
            return newFileAt
        case .belowAnUnread:
            let fitting = settlesBelowAnUnread()
            return fitting.isEmpty ? newFileAt : fitting[Int(seed / 2 % UInt64(fitting.count))]
        }
    }

    private func settlesBelowAnUnread() -> [Int] {
        var latest: [ProcessKey: ObservedProcess] = [:]
        var unread: Set<ProcessKey> = []
        var parents: Set<ProcessKey> = []
        var found: [Int] = []
        for (index, step) in steps.enumerated() {
            guard let event = step.event else {
                let agents = parents.filter { latest[$0]?.executablePath == EngineProgram.otherAgent.path }
                if agents.contains(where: { !unread.isDisjoint(with: above($0)) }) {
                    found.append(index)
                }
                continue
            }
            guard let record = event.record else { continue }
            latest[record.key] = record
            let isUnread = record.exit == nil && !record.signing.isKnown
                && readLate[Run(process: record.key, program: step.program)] != nil
            if isUnread {
                unread.insert(record.key)
            } else {
                unread.remove(record.key)
            }
            if let parent = startedBy[record.key] {
                parents.insert(parent)
            }
        }
        return found
    }

    /// The processes above one, by who started whom.
    private func above(_ process: ProcessKey) -> [ProcessKey] {
        Array(sequence(first: process) { startedBy[$0] }.dropFirst())
    }
}
