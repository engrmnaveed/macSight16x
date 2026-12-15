// SPDX-License-Identifier: Apache-2.0

import Dispatch

/// What wakes the background reader: a seam, so that tests can count the wakes and look at the locks when one comes.
protocol ReaderWaking {
    /// Asks for the reader to run soon, on its own queue. Returns at once: it never runs the reader here and never
    /// waits for it.
    func wake()
}

/// Wakes the background reader from `handleNewFlow` (ruling G2).
///
/// A Dispatch source of the `DATA_ADD` kind, made and started once, when the filter starts, whose handler is the
/// reader, on the filter's work queue. `wake()` is `dispatch_source_merge_data`: it adds to the source's pending
/// count and submits the source to its queue, if it is not there already. Wakes that come before the reader runs are
/// merged into one run, and a wake that comes while it runs makes it run once more, so no wake is lost.
///
/// It takes none of the filter's locks. That it neither waits nor allocates is **Verify**: in libdispatch's published
/// source (`dispatch_source_merge_data`) the merge is an atomic add, then a wakeup that submits the source object
/// itself, made at start, with no allocation and no lock in that file; the push onto the queue is in a part not read,
/// and the header says none of this. Asking the system for a thread to run the queue on may be a system call, which
/// returns without waiting for that thread. It is the one call `handleNewFlow` makes beyond part 1's, made only on a
/// miss and outside every lock, and `newFlowWithMissNs` holds its cost.
final class ReaderWake: ReaderWaking, @unchecked Sendable {
    // Unchecked: `source` is set once, in `init`, and never changed. A Dispatch source is made to be used from any
    // thread: merging data into one is how other threads tell its handler to run.
    private let source: any DispatchSourceUserDataAdd

    /// A source on `queue`, not started.
    init(queue: DispatchQueue) {
        source = DispatchSource.makeUserDataAddSource(queue: queue)
    }

    /// Sets what runs when woken, and starts the source. Called once, at start, before any flow is handled; a second
    /// call only replaces the handler.
    func start(_ handler: @escaping @Sendable () -> Void) {
        source.setEventHandler(handler: handler)
        source.activate()
    }

    func wake() {
        source.add(data: 1)
    }
}
