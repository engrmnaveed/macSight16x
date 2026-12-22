// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The process that made a connection and the ones above it, nearest first (B10's Parent chain), read from the process
/// table by a walk that always ends.
///
/// Each link follows the attribution's own rules (actors-and-agents §2): a record is found by its whole key, never by
/// its pid alone; a parent must have started strictly before its child, which turns away a reused pid and a loop in bad
/// records; and `launchd` is known by its pid, 1, and is not listed. No process is passed through twice, whatever a
/// table says of the order, and no more than `mostLinks` links are followed. The nearest `mostParents` are kept and the
/// rest counted.
///
/// **Another account's process in the chain has no name here.** A chain can pass through a program of another account
/// (a shell started with `su`). Only a process of the account that made the connection, or of root (which runs `login`
/// between a terminal and its shell), is named; any other, and one whose account is not known, keeps its identifier
/// alone (`../decisions.md` #62 a).
public struct ProcessChain: Sendable, Equatable {
    /// Why the chain ends where it does.
    public enum End: Sendable, Hashable, CaseIterable {
        /// It reached `launchd`, which starts everything else: nothing is missing.
        case launchd
        /// What started the last process is not known, or the table's record of it cannot be right.
        case notKnown
        /// There were more links than the walk follows, so `leftOut` is the least it can be.
        case cutShort
    }

    /// The most parents kept.
    public static let mostParents = 16

    /// The most links followed, so that the rest can be counted and a broken table cannot hold the walk.
    static let mostLinks = 256

    /// The process that made the connection.
    public let process: InspectedProcess

    /// The processes above it, its parent first: at most `mostParents`.
    public let parents: [InspectedProcess]

    /// How many more were passed above the ones kept.
    public let leftOut: Int

    /// Why the chain ends where it does.
    public let end: End

    /// The chain of the process `key` in `table`, or `nil` when the table does not hold that very process.
    public init?(of key: ProcessKey, in table: some ProcessTable) {
        guard let first = Self.record(key, in: table) else { return nil }
        var parents: [InspectedProcess] = []
        var leftOut = 0
        var end = End.cutShort
        var passed: Set<ProcessKey> = [key]
        var current = first
        for _ in 0 ..< Self.mostLinks {
            guard case let .known(parent) = current.parent else {
                end = .notKnown
                break
            }
            // Only `launchd` itself has pid 0 above it.
            if parent.pid == 1 || (parent.pid == 0 && current.key.pid == 1) {
                end = .launchd
                break
            }
            guard parent.pid > 1, table.started(parent, before: current.key), passed.insert(parent).inserted,
                  let next = Self.record(parent, in: table)
            else {
                end = .notKnown
                break
            }
            if parents.count < Self.mostParents {
                parents.append(Self.mayBeNamed(next, beside: first) ? InspectedProcess(next) : .init(unnamed: next))
            } else {
                leftOut += 1
            }
            current = next
        }
        process = InspectedProcess(first)
        self.parents = parents
        self.leftOut = leftOut
        self.end = end
    }

    /// The table's record of this very process: the same pid and the same start.
    private static func record(_ key: ProcessKey, in table: some ProcessTable) -> ObservedProcess? {
        guard let record = table.process(key), record.key == key else { return nil }
        return record
    }

    /// Whether a process above `first` may be named: it runs as the same account, or as root.
    private static func mayBeNamed(_ record: ObservedProcess, beside first: ObservedProcess) -> Bool {
        guard case let .known(account) = record.ownerUserID else { return false }
        return account == 0 || first.ownerUserID == .known(account)
    }
}

extension ProcessChain: PlaceholderPrinting {
    /// A fixed placeholder. The names and the paths are never printed.
    public static let placeholder = "<process chain>"
}
