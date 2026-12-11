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

    /// The session remembered for a parent that is no longer in the table, when the walk ended there.
    var seed: SessionRoot?

    /// On a walk cut short, the place of the highest process on it with a remembered session. Its entry
    /// stands for everything above it, and what lies below it is decided from there.
    var anchor: Int?

    /// How many parent links it followed.
    var links: Int {
        count - 1
    }

    init(first key: ProcessKey) {
        keys = InlineArray(repeating: key)
        matches = InlineArray(repeating: nil)
        exited = InlineArray(repeating: false)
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
