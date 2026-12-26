// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions
import SightCore

/// A session engine whose word a test gives, and can hold back.
actor MadeEngine: SessionSource {
    /// What it says now.
    private var word: SessionSnapshot
    /// How often it was asked.
    private(set) var asked = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    private var isHeld = false

    init(_ word: SessionSnapshot) {
        self.word = word
    }

    func say(_ word: SessionSnapshot) {
        self.word = word
    }

    /// Asks wait from now on until `release()`, or until the test's time is over (`LetsGoWithItsTime`), and are given
    /// its word of then.
    func hold() {
        isHeld = Holds.begin { await self.release() }
    }

    func release() {
        isHeld = false
        held.forEach { $0.resume() }
        held = []
    }

    /// How many asks wait.
    var waiting: Int {
        held.count
    }

    func snapshot() async -> SessionSnapshot {
        asked += 1
        if isHeld {
            await withCheckedContinuation { held.append($0) }
        }
        return word
    }

    nonisolated func events() -> AsyncStream<SessionEvent> {
        AsyncStream { $0.finish() }
    }

    func attribution(of _: ProcessKey) -> SessionAttribution {
        .notYetSeen
    }
}
