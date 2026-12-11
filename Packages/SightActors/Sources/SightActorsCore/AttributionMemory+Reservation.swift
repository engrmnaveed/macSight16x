// SPDX-License-Identifier: Apache-2.0

public extension AttributionMemory {
    /// When a memory sets its storage aside. The choice changes what it costs, never what it remembers.
    enum Reservation: Sendable, Hashable {
        /// All of it when it is made, for its whole capacity, so that remembering never allocates: for an owner on a
        /// path that must not allocate.
        case whenMade
        /// As it fills, growing with what it holds: for an owner that should not hold room it does not use.
        case asNeeded
    }
}

extension AttributionMemory {
    /// How many entries a memory's storage has room for without growing.
    struct Room: Equatable {
        /// Remembered processes.
        var slots: Int
        /// Its index of them, by key.
        var index: Int
        /// Chains of sessions.
        var chains: Int
    }

    /// How many entries its storage has room for now without growing.
    var room: Room {
        Room(slots: slots.capacity, index: slotOf.capacity, chains: chainOf.capacity)
    }
}
