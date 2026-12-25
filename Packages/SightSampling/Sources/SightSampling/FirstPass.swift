// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The first pass over the signatures: whether every process that ran at the first look has been asked who signed its
/// program (architecture §16.9). Pure.
///
/// An agent is known by its signature, so until the pass is over one may run that nobody can know as one yet.
/// - **It begins** with the first completed look whose list of processes was whole, and takes in every process the
///   provider then knows to run, those waiting over the open-record limit among them. A process seen later is none of
///   it.
/// - **A process is done with** once it is gone, its path is not known, so that nothing can be asked, its record
///   carries its signature, or a check of the very program it runs failed. One that runs another program by then waits
///   for that one's answer. One over the open-record limit is not done with: no reader was told of it.
/// - **It is over** at the first look that finds every one of them done with, and stays so. Nothing ends it by time, so
///   some things hold it open for as long as they last: a list of processes always cut short, a check that never
///   returns, a process that every check finds gone and every look lists, and one that waits over the limit.
public struct FirstPass: Sendable, Equatable {
    /// The processes it takes in, from the look it began with until it is over.
    private var processes: Set<ProcessKey>?

    /// Whether it is over.
    public private(set) var isOver = false

    /// Makes a pass that has not begun.
    public init() {}

    /// Takes in a completed look: the provider's `state` after it, and the programs whose signature could not be read
    /// as of that look. Returns whether the first pass is over with this look, which it is once.
    mutating func endsWithLook(
        _ state: SamplingState,
        unreadable: [ProcessKey: SigningBook.Unreadable]
    ) -> Bool {
        guard !isOver else { return false }
        if processes == nil, state.latestCounts?.processListHitCap == false {
            processes = Set(state.running.keys).union(state.waiting.keys)
        }
        // Every one is asked about at each look, not only those that were left: one that had its answer may run
        // another program by now.
        guard let processes, processes.allSatisfy({ Self.isDone($0, state, unreadable) }) else { return false }
        self.processes = nil
        isOver = true
        return true
    }

    /// Whether nothing more is to be asked about a process it took in.
    private static func isDone(
        _ key: ProcessKey,
        _ state: SamplingState,
        _ unreadable: [ProcessKey: SigningBook.Unreadable]
    ) -> Bool {
        guard state.waiting[key] == nil else { return false }
        guard let record = state.running[key], case let .known(path) = record.executablePath else { return true }
        return record.signing.isKnown || unreadable[key]?.path == path
    }
}
