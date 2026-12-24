// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The streams in which many programs are read late: four in ten are drawn unreadable, and what happens next is drawn
/// where such a program matters. In the other streams one in twelve is, and nothing here is asked.
extension SessionStreamHistory {
    /// Whether this is one of them.
    var isReadLate: Bool {
        programs.count > Self.programs.count
    }

    /// Which process runs another program next: every second time one still to be read, which then is, and otherwise
    /// one with children, which so come to be below a program they were there before.
    mutating func nextToRun() -> ProcessKey {
        guard isReadLate else { return running[random.below(running.count)] }
        let wantsUnread = random.chance(50)
        let some = running.filter { key in
            wantsUnread ? programOf[key] == .unreadable : running.contains { parent(of: $0) == key }
        }
        return some.isEmpty ? running[random.below(running.count)] : some[random.below(some.count)]
    }

    /// Which process starts the next one: every second time one with a program still to be read above it.
    mutating func nextToStart() -> ProcessKey {
        guard isReadLate, random.chance(50) else { return running[random.below(running.count)] }
        let some = running.filter(isBelowUnread)
        return some.isEmpty ? running[random.below(running.count)] : some[random.below(some.count)]
    }

    private func isBelowUnread(_ key: ProcessKey) -> Bool {
        var next = parent(of: key)
        for _ in running.indices {
            guard let above = next else { return false }
            if programOf[above] == .unreadable, running.contains(above) {
                return true
            }
            next = parent(of: above)
        }
        return false
    }

    private func parent(of key: ProcessKey) -> ProcessKey? {
        guard case let .known(parent) = world.records[key]?.parent else { return nil }
        return parent
    }
}
