// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The processes a walk passed through, nearest first, held in fixed storage so the walk does not allocate.
struct Walk {
    /// Fixed storage for one entry per process on a walk. Its size sets `linkLimit`.
    typealias Storage<Element> = InlineArray<33, Element>

    /// The most parent links a walk follows: one fewer than the processes its storage holds.
    static let linkLimit = Storage<ProcessKey>.count - 1

    /// The processes on the walk, the one it started from first.
    var keys: Storage<ProcessKey>

    /// The accepted agent match for each process on the walk.
    var matches: Storage<AgentMatch?>

    /// Whether the table holds each process on the walk as exited.
    var exited: Storage<Bool>

    /// How many processes the walk passed through.
    var count = 0

    /// Why it stopped.
    var end = WalkEnd.launchd

    /// A parent that is no longer in the table and the session remembered for it, when the walk ended there.
    var seed: (process: ProcessKey, session: SessionRoot)?

    /// On a walk cut short, the place of the highest process on it with a remembered session. Its entry
    /// stands for everything above it, and what lies below it is decided from there.
    var anchor: Int?

    /// The earliest start among the processes the walk read and every parent it named, the one it stopped at
    /// included: its top, since start times rise down a walk, or a parent gone from the table above it.
    var earliest: Int64

    /// The latest start among the processes the walk read: those the recognizer was applied to.
    var latest: Int64

    /// How many parent links it followed.
    var links: Int {
        count - 1
    }

    /// What the walk shows of everything above the process it started from, for the doubt a change of registry file
    /// brings: `earliest` when it reached `launchd` or a process the memory remembers, whose entry carries its own
    /// doubt (a parent gone from the table, or the anchor of a walk cut short); `nil` when it stopped anywhere else,
    /// since what lies above was not compared.
    var reach: Int64? {
        switch end {
        case .launchd, .remembered, .depthLimitAnchored:
            earliest
        case .parentUnknown, .parentGone, .parentNotOlder, .depthLimit, .notInTable:
            nil
        }
    }

    init(first key: ProcessKey) {
        keys = InlineArray(repeating: key)
        matches = InlineArray(repeating: nil)
        exited = InlineArray(repeating: false)
        earliest = key.startMicroseconds
        latest = key.startMicroseconds
    }

    /// What two walks together show above an answer that rests on both: the earlier of the two, or nothing if either
    /// shows nothing.
    static func reach(_ first: Int64?, _ second: Int64?) -> Int64? {
        guard let first, let second else { return nil }
        return min(first, second)
    }

    /// The parent a walk may follow up from a process, or why the walk stops there.
    ///
    /// `launchd` is known by its pid, never by a name. Only `launchd` itself has pid 0 above it; any other
    /// parent below 2 is not one a walk can follow. A parent must have started strictly before its child, as the
    /// table orders them. Both the resolver's walk and the host walk take each link by this rule.
    static func parentLink(of record: ObservedProcess, in table: some ProcessTable) -> ParentLink {
        guard case let .known(parent) = record.parent else {
            return .end(.parentUnknown(record.parent.unknownReason ?? .notReported))
        }
        guard parent.pid > 1 else {
            let reachedLaunchd = parent.pid == 1 || (parent.pid == 0 && record.key.pid == 1)
            return .end(reachedLaunchd ? .launchd : .parentUnknown(.notReported))
        }
        guard table.started(parent, before: record.key) else {
            return .end(.parentNotOlder)
        }
        return .parent(parent)
    }

    /// The place of the highest process on the walk with a remembered session, if any has one.
    func highestRemembered(in memory: AttributionMemory) -> Int? {
        var index = count - 1
        while index >= 0 {
            if memory.session(of: keys[index]) != nil {
                return index
            }
            index -= 1
        }
        return nil
    }
}

/// Where a walk goes from one process: up to its parent, or nowhere, and why.
enum ParentLink {
    /// The parent, which the walk may follow if it has links left and the table holds the parent's record.
    case parent(ProcessKey)

    /// The walk stops here.
    case end(WalkEnd)
}
