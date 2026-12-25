// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Synchronization

/// Holds a thread until it is let go, for a test of what happens while the main actor is busy. Nothing stands there
/// for more than a minute, whatever becomes of the test: the others need the main actor too.
final class ThreadHold: Sendable {
    private let held = Mutex<DispatchSemaphore?>(nil)

    /// Whoever passes from now on stands there.
    func hold() {
        held.withLock { $0 = $0 ?? DispatchSemaphore(value: 0) }
    }

    /// Lets go whoever stands there. The next ones pass.
    func letGo() {
        held.withLock { $0.take() }?.signal()
    }

    /// Stands there while it is held.
    func pass() {
        guard let gate = held.withLock({ $0 }) else { return }
        _ = gate.wait(timeout: .now() + 60)
        // The next one that stands at the same gate goes too.
        gate.signal()
    }

    /// Keeps the main actor busy until it is let go, and comes back once it is.
    func keepMainActorBusy() async {
        hold()
        await withCheckedContinuation { call in
            Task { @MainActor in
                call.resume()
                pass()
            }
        }
    }
}
