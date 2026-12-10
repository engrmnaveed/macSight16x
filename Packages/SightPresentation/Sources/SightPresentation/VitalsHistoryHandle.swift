// SPDX-License-Identifier: Apache-2.0

import SightVitals
import Synchronization

/// Where the charts read history older than the sampler's hour, as the store session publishes it: still opening,
/// open, or closed (docs/engineering/views.md §10).
///
/// Live, the store is opened off the main actor after launch, so a chart can ask before it is open; the session puts
/// the store here once it is open and takes it away before closing it. A store that did not open, and demo mode without
/// a history fixture, are closed: there is no history to read. Each change counts a generation, so a reader can tell
/// that what it read last came from another state. Any thread may read or change it.
public final class VitalsHistoryHandle: Sendable {
    /// Where history stands.
    public enum State: Sendable {
        /// The store is being opened: nothing can be read yet, and nothing can be said to be missing.
        case opening
        /// History can be read from here.
        case open(any VitalsHistoryProvider)
        /// There is no history: the store did not open or has closed, or demo mode has none.
        case closed
    }

    private let stored: Mutex<(state: State, generation: Int)>

    /// Makes a handle in a state.
    public init(_ state: State = .opening) {
        stored = Mutex((state, 0))
    }

    /// Where history stands now, and how many times it has changed.
    public var current: (state: State, generation: Int) {
        stored.withLock { $0 }
    }

    /// Puts an open store here.
    public func open(_ provider: any VitalsHistoryProvider) {
        set(.open(provider))
    }

    /// Takes history away: the store did not open, or is closing. Closing again changes nothing.
    public func close() {
        stored.withLock { value in
            if case .closed = value.state {
                return
            }
            value = (.closed, value.generation + 1)
        }
    }

    private func set(_ state: State) {
        stored.withLock { $0 = (state, $0.generation + 1) }
    }
}
