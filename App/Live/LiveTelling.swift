// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// Tells the pages that the day may have new data, until it is closed, and never after that
/// (docs/engineering/architecture.md §17).
///
/// They are told on the main actor, which can be busy for as long as it likes, and may even be waiting for the stop
/// itself as the app quits. So whether all is over is asked there, right before the pages are called, and a telling
/// that has not begun when it is closed is waited for by nobody.
final class LiveTelling: Sendable {
    private struct State {
        var isClosed = false
        /// The pages are being called now.
        var hasBegun = false
        /// Who asked for the telling that is under way.
        var asker: CheckedContinuation<Void, Never>?
    }

    private let state = Mutex(State())
    private let pages: LivePages

    /// Makes it. Nothing is told before `tell()`.
    init(_ pages: LivePages) {
        self.pages = pages
    }

    /// Tells the pages, and comes back when they have been told, or once it is closed and they have not. It is asked
    /// for one telling at a time.
    func tell() async {
        await withCheckedContinuation { asker in
            let isClosed = state.withLock { state in
                if !state.isClosed {
                    state.asker = asker
                }
                return state.isClosed
            }
            guard !isClosed else { return asker.resume() }
            Task { @MainActor in tellNow() }
        }
    }

    @MainActor private func tellNow() {
        let begins = state.withLock { state in
            state.hasBegun = !state.isClosed
            return state.hasBegun
        }
        guard begins else { return }
        pages.dayHasNewData()
        let asker = state.withLock { state in
            state.hasBegun = false
            return state.asker.take()
        }
        asker?.resume()
    }

    /// From now on nothing is told. Pages that are being called at this moment are let finish, and whoever asked for
    /// that still waits for them.
    func close() {
        let unheard = state.withLock { state in
            state.isClosed = true
            return state.hasBegun ? nil : state.asker.take()
        }
        unheard?.resume()
    }
}
