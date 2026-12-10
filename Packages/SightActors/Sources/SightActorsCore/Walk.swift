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
