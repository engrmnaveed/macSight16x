// SPDX-License-Identifier: Apache-2.0

/// Tells whoever looks at connections whether somebody is looking at them (docs/engineering/views.md §11.1).
///
/// It is apart from what the vitals' providers are told, so that a source of connections that does not answer can
/// never keep the vitals from being watched. It tells one change at a time, only the latest, and only what differs
/// from what the listener was last told. A listener starts out told nothing, which stands for nobody looking.
@MainActor
final class ConnectionWatch {
    /// Takes whether connections are watched.
    typealias Listener = @Sendable (Bool) async -> Void

    private var listener: Listener?
    /// The number of the listener told, so that a listener before it changes nothing by answering late.
    private var number = 0
    private var wanted = false
    private var told = false
    private var isTelling = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Tells `listener` from now on, or nobody. The one before is told nothing more.
    func setListener(_ listener: Listener?) {
        number += 1
        self.listener = listener
        told = false
        isTelling = false
        tell()
    }

    /// Takes whether connections are watched now.
    func want(_ isWatched: Bool) {
        wanted = isWatched
        tell()
    }

    /// Returns once the listener has been told what is wanted now. For tests.
    func settle() async {
        guard isOwed || isTelling else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private var isOwed: Bool {
        listener != nil && told != wanted
    }

    private func tell() {
        guard isOwed, !isTelling else { return finish() }
        isTelling = true
        let number = number
        Task { await self.tell(as: number) }
    }

    private func tell(as number: Int) async {
        while number == self.number, isOwed, let listener {
            let next = wanted
            await listener(next)
            guard number == self.number else { return }
            told = next
        }
        guard number == self.number else { return }
        isTelling = false
        finish()
    }

    /// Lets go of whoever waits, once nothing is owed.
    private func finish() {
        guard !isOwed, !isTelling else { return }
        let waiting = waiters
        waiters = []
        for waiter in waiting {
            waiter.resume()
        }
    }
}
